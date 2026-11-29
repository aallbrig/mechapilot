// Playtest: play an exported Web build in headless Chromium with a scripted
// scenario (scenarios.mjs) and keep what a player sees, in <out-dir>:
//
//   sheet.png      a contact sheet of every captured frame, each labelled with
//                  its number, moment and time (Chromium renders it from
//                  sheet.html, a local grid of the frames: no image tools)
//   frames/        the captured frames, one PNG per capture step
//   video.webm     the whole session (Playwright's recordVideo)
//   console.log    every console line, with its time
//   moments.json   each frame's name, time and file, and the game's markers
//
// The server, the browser and the failure rules are the web smoke test's
// (tests/e2e/harness.mjs): any console error, page error, CSP violation,
// failed request, HTTP error or early audio fails the playtest, as does a
// marker that never appears. The artifacts are written either way.
//
// Usage: node tests/e2e/playtest/run.mjs [--scenarios <file>] <export-dir> <scenario> <out-dir>
//        node tests/e2e/playtest/run.mjs [--scenarios <file>] --validate
import { mkdir, rm, writeFile } from "node:fs/promises";
import path from "node:path";
import { pathToFileURL } from "node:url";
import { METAL_GL, openGame, SOFTWARE_GL, webglRenderer } from "../harness.mjs";
import { validateScenario } from "./scenarios.mjs";

const UI_SHORT_SIDE = 640;
const PRESS_PAUSE_MS = 250;
const DEFAULT_VIEWPORT = { width: 1280, height: 720 };
const SHEET_COLUMNS = 4;

const args = process.argv.slice(2);
let scenariosFile = new URL("./scenarios.mjs", import.meta.url).href;
if (args[0] === "--scenarios") {
  scenariosFile = pathToFileURL(path.resolve(args[1] ?? "")).href;
  args.splice(0, 2);
}
// Every scenarios file is held to the real validator.
const { scenarios } = await import(scenariosFile);
function validateAll() {
  return Object.entries(scenarios).flatMap(([name, s]) => validateScenario(name, s));
}

if (args[0] === "--validate") {
  const problems = validateAll();
  for (const p of problems) console.error(`FAIL ${p}`);
  if (problems.length > 0) process.exit(1);
  console.log(`playtest: ${Object.keys(scenarios).length} scenarios valid: ${Object.keys(scenarios).join(", ")}`);
  process.exit(0);
}

const [dir, name, out] = args;
if (!dir || !name || !out) {
  console.error("usage: run.mjs [--scenarios <file>] <export-dir> <scenario> <out-dir>");
  process.exit(64);
}
const scenario = scenarios[name];
if (!scenario) {
  console.error(`playtest: no scenario "${name}" (have: ${Object.keys(scenarios).join(", ")})`);
  process.exit(64);
}
const invalid = validateScenario(name, scenario);
if (invalid.length > 0) {
  for (const p of invalid) console.error(`FAIL ${p}`);
  process.exit(1);
}

const viewport = scenario.viewport ?? DEFAULT_VIEWPORT;
await rm(out, { recursive: true, force: true });
const framesDir = path.join(out, "frames");
const videoDir = path.join(out, ".video");
await mkdir(framesDir, { recursive: true });

const started = Date.now();
const elapsed = () => Date.now() - started;
const consoleLines = [];
const markers = [];
const frames = [];
const contextOptions = {
  viewport,
  recordVideo: { dir: videoDir, size: viewport },
  ...(scenario.touch ? { hasTouch: true, isMobile: true, deviceScaleFactor: 1 } : {}),
};
// The renderer: PLAYTEST_GL=metal or software. By default the GPU on macOS,
// where it plays at the player's frame rate, and SwiftShader elsewhere.
const gl = process.env.PLAYTEST_GL ?? (process.platform === "darwin" ? "metal" : "software");
if (gl !== "metal" && gl !== "software") {
  console.error(`playtest: PLAYTEST_GL is metal or software, not ${gl}`);
  process.exit(64);
}
const csp = process.env.E2E_CSP ?? "";
const game = await openGame(dir, {
  csp,
  contextOptions,
  glArgs: gl === "metal" ? METAL_GL : SOFTWARE_GL,
  onConsole: (type, text) => {
    const t = elapsed();
    consoleLines.push(`${(t / 1000).toFixed(3)} [console.${type}] ${text}`);
    if (text.startsWith("mechapilot: ")) markers.push({ text, t_ms: t });
  },
});
const { browser, context, page, server, url, problems } = game;
if (csp) console.log(`playtest: serving with CSP: ${csp}`);

// The markers the marker steps have matched so far, and when the last one
// printed (the clock `hold` steps with `untilMs` count from).
let markerCursor = 0;
let lastMarkerAt = 0;
async function waitMarker(text, timeoutMs) {
  const deadline = Date.now() + timeoutMs;
  for (;;) {
    const i = markers.findIndex((m, k) => k >= markerCursor && m.text.includes(text));
    if (i >= 0) {
      markerCursor = i + 1;
      lastMarkerAt = markers[i].t_ms;
      return true;
    }
    if (Date.now() >= deadline) return false;
    await page.waitForTimeout(100);
  }
}

async function canvasBox() {
  const box = await page.locator("#canvas").boundingBox().catch(() => null);
  if (!box || box.width < 1 || box.height < 1) throw new Error("the game canvas is missing or has no size");
  return box;
}

// Fingers held at canvas fractions for `ms`, through the DevTools touch API
// (Playwright's touchscreen only taps).
async function holdTouches(points, ms) {
  const box = await canvasBox();
  const cdp = await context.newCDPSession(page);
  const touchPoints = points.map(([fx, fy], id) => ({ x: box.x + fx * box.width, y: box.y + fy * box.height, id }));
  await cdp.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints });
  const step = 250;
  for (let t = 0; t < ms; t += step) {
    await page.waitForTimeout(Math.min(step, ms - t));
    await cdp.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints });
  }
  await cdp.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  await cdp.detach();
}

async function run(step) {
  if ("marker" in step) {
    if (!(await waitMarker(step.marker, step.timeoutMs))) {
      throw new Error(`no "${step.marker}" within ${step.timeoutMs} ms`);
    }
  } else if ("capture" in step) {
    const n = frames.length + 1;
    const file = `frames/${String(n).padStart(2, "0")}-${step.capture}.png`;
    const t = elapsed();
    await page.screenshot({ path: path.join(out, file), clip: await canvasBox() });
    frames.push({ n, name: step.capture, t_ms: t, file });
  } else if ("wait" in step) {
    await page.waitForTimeout(step.wait);
  } else if ("tap" in step) {
    const box = await canvasBox();
    const x = box.x + box.width / 2;
    const y = box.y + box.height / 2;
    if (scenario.touch) await page.touchscreen.tap(x, y);
    else await page.mouse.click(x, y);
  } else if ("press" in step) {
    for (let i = 0; i < (step.times ?? 1); i++) {
      await page.keyboard.press(step.press);
      await page.waitForTimeout(PRESS_PAUSE_MS);
    }
  } else if ("hold" in step) {
    for (const key of step.hold) await page.keyboard.down(key);
    // `untilMs` holds until that long after the last marker, so a schedule of
    // captures keeps to the game's clock whatever each capture costs.
    const ms = step.ms ?? lastMarkerAt + step.untilMs - elapsed();
    if (ms > 0) await page.waitForTimeout(ms);
    for (const key of step.hold) await page.keyboard.up(key);
  } else if ("touch" in step) {
    await holdTouches(step.touch, step.ms);
  } else if ("click" in step) {
    const box = await canvasBox();
    const scale = Math.min(box.width, box.height) / UI_SHORT_SIDE;
    const x = box.x + step.from[0] * box.width + step.click[0] * scale;
    const y = box.y + step.from[1] * box.height + step.click[1] * scale;
    await page.mouse.click(x, y);
  }
}

let video = null;
let renderer = "unknown";
try {
  await page.goto(`${url}index.html`, { waitUntil: "load" });
  renderer = await webglRenderer(page);
  // Chromium falls back to software without a word when Metal is unavailable.
  const fellBack = gl === "metal" && !/Metal/.test(renderer);
  if (fellBack) problems.push(`PLAYTEST_GL=metal, but the renderer is ${renderer} (use PLAYTEST_GL=software)`);
  video = page.video();
  for (const [i, step] of fellBack ? [] : scenario.steps.entries()) {
    try {
      await run(step);
    } catch (err) {
      problems.push(`step ${i + 1} (${JSON.stringify(step)}): ${err.message}`);
      break;
    }
  }
} finally {
  await context.close();
  if (video) await video.saveAs(path.join(out, "video.webm")).catch((e) => problems.push(`video: ${e.message}`));
  await rm(videoDir, { recursive: true, force: true });
  server.close();
}

const label = (f) => `${String(f.n).padStart(2, "0")} ${f.name}  ${(f.t_ms / 1000).toFixed(1)} s`;
const escapeHtml = (s) => s.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);
const cellWidth = viewport.width >= viewport.height ? 480 : 240;
const sheetHtml = `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>playtest ${escapeHtml(name)}</title>
<style>
  body { margin: 0; padding: 16px; background: #111; color: #eee; font: 15px/1.3 system-ui, sans-serif; width: max-content; }
  h1 { font-size: 18px; margin: 0 0 12px; }
  .grid { display: grid; grid-template-columns: repeat(${SHEET_COLUMNS}, ${cellWidth}px); gap: 12px; }
  figure { margin: 0; }
  img { display: block; width: ${cellWidth}px; height: auto; border: 1px solid #444; }
  figcaption { margin-top: 4px; font-weight: 600; }
</style></head><body>
<h1>${escapeHtml(name)}: ${escapeHtml(scenario.description)} (${viewport.width}x${viewport.height}${scenario.touch ? ", touch" : ""}, ${escapeHtml(renderer)})</h1>
<div class="grid">
${frames.map((f) => `<figure><img src="${escapeHtml(f.file)}" alt=""><figcaption>${escapeHtml(label(f))}</figcaption></figure>`).join("\n")}
</div>
</body></html>
`;
await writeFile(path.join(out, "sheet.html"), sheetHtml);
const sheetPage = await browser.newPage({ viewport: { width: 400, height: 300 } });
try {
  await sheetPage.goto(pathToFileURL(path.resolve(out, "sheet.html")).href, { waitUntil: "load" });
  await sheetPage.screenshot({ path: path.join(out, "sheet.png"), fullPage: true });
} finally {
  await browser.close();
}

await writeFile(path.join(out, "console.log"), consoleLines.join("\n") + (consoleLines.length ? "\n" : ""));
const moments = {
  scenario: name,
  description: scenario.description,
  viewport,
  touch: scenario.touch === true,
  gl,
  renderer,
  frames,
  markers,
  problems,
};
await writeFile(path.join(out, "moments.json"), `${JSON.stringify(moments, null, 2)}\n`);

if (problems.length > 0) {
  for (const p of problems) console.error(`FAIL ${p}`);
  console.error(`playtest: ${name} failed; the evidence is in ${out}`);
  process.exit(1);
}
console.log(`playtest: ${name}: ${frames.length} frames in ${out} (sheet.png, video.webm, console.log, moments.json)`);
