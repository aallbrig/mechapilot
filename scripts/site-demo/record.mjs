// Demo capture, step 1 (scripts/site-demo): play the real Web build of
// Mecha Fighter in headless Chromium with a fixed input program
// (program.mjs) and record what a player sees.
//
// The game canvas is recorded in the page by the browser's own MediaRecorder
// (canvas.captureStream), so the recording is the game's frames as the browser
// drew them: no window chrome and no screencast scaling. Stills are cut from
// it afterwards (scripts/site-demo/capture), so taking one never stalls the game.
//
// It plays like a player, with keys and clicks only: no Developer mode and no
// test hooks, so nothing on screen says "test". First it turns Tutorial hints
// off in Settings (a hint box would cover the action) and reloads, so the Title
// opens on Play as it does for a returning player; then a click on the canvas
// (the audio-unlocking gesture), Enter on Play, and the flight program.
// The input is the same on every run; the game's own random seed is not (the
// web build takes no seed), so two runs fly the same way at different enemies.
//
// Writes into <out-dir>:
//   raw.webm      the recorded canvas, from the Level 1 play marker to the end
//   moments.json  the recording's length and frame rate, the renderer and the markers seen
//
// Usage: node scripts/site-demo/record.mjs <export-dir> <out-dir>
import { mkdir, rm, writeFile } from "node:fs/promises";
import path from "node:path";
import { chromium } from "playwright";
import { serveStatic } from "../serve-static.mjs";
import { CLIP_SECONDS, FLIGHT, STILL_COUNT, VIEWPORT, validateProgram } from "./program.mjs";

const BOOT_MARKER = "mechapilot: boot ok";
const PLAY_MARKER = "mechapilot: level 1 in play";
const BOOT_TIMEOUT_MS = 120_000;
const PLAY_TIMEOUT_MS = 30_000;
const MENU_PAUSE_MS = 900;
// The browser's frame rate is what the clip can show: under this it stutters.
const MIN_FPS = 30;
// The renderer: DEMO_GL=gpu or software. By default the GPU on macOS (ANGLE's
// Metal backend) and SwiftShader elsewhere. Headless Chromium paces frames
// slowly unless the frame-rate limit and vsync are off.
const UNCAPPED = ["--disable-frame-rate-limit", "--disable-gpu-vsync"];
const GL = {
  gpu: ["--use-angle=metal", "--enable-gpu", "--ignore-gpu-blocklist", ...UNCAPPED],
  software: ["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist", ...UNCAPPED],
};
// Title: PLAY, HOW TO PLAY, INTEL, SCOREBOARD, SETTINGS, CREDITS. Settings:
// Tab walks the controls in order from Master volume; Tutorial hints is the seventh.
const TO_SETTINGS = 4;
const TO_HINTS = 6;

const [dir, out] = process.argv.slice(2);
if (!dir || !out) {
  console.error("usage: record.mjs <export-dir> <out-dir>");
  process.exit(64);
}
const invalid = validateProgram();
if (invalid.length > 0) {
  for (const p of invalid) console.error(`site-demo: ${p}`);
  process.exit(1);
}
const glName = process.env.DEMO_GL ?? (process.platform === "darwin" ? "gpu" : "software");
if (!Object.hasOwn(GL, glName)) {
  console.error(`site-demo: DEMO_GL is gpu or software, not ${glName}`);
  process.exit(64);
}

await rm(out, { recursive: true, force: true });
await mkdir(out, { recursive: true });

const problems = [];
const markers = [];
const started = Date.now();
const { server, url } = await serveStatic(dir, 0);
const browser = await chromium.launch({ headless: true, args: GL[glName] });
try {
  const context = await browser.newContext({ viewport: VIEWPORT, deviceScaleFactor: 1 });
  const page = await context.newPage();
  page.on("console", (msg) => {
    const text = msg.text();
    if (text.startsWith("mechapilot: ")) markers.push({ text, t_s: Number(((Date.now() - started) / 1000).toFixed(2)) });
    if (msg.type() === "error") problems.push(`console error: ${text}`);
  });
  page.on("pageerror", (err) => problems.push(`page error: ${err.message}`));
  // The recorder lives in the page: its chunks reach Node as base64 strings.
  const chunks = [];
  await page.exposeFunction("__demoChunk", (b64) => {
    chunks.push(Buffer.from(b64, "base64"));
  });

  let seen = 0;
  const waitFor = async (text, timeoutMs) => {
    const deadline = Date.now() + timeoutMs;
    while (Date.now() < deadline) {
      const i = markers.findIndex((m, k) => k >= seen && m.text.includes(text));
      if (i >= 0) {
        seen = i + 1;
        return;
      }
      await page.waitForTimeout(100);
    }
    throw new Error(`no "${text}" within ${timeoutMs} ms`);
  };
  const press = async (key, times = 1) => {
    for (let i = 0; i < times; i++) {
      await page.keyboard.press(key);
      await page.waitForTimeout(250);
    }
  };
  const clickCanvas = async () => {
    const box = await page.locator("#canvas").boundingBox();
    if (!box) throw new Error("the game canvas is missing");
    await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
    await page.waitForTimeout(MENU_PAUSE_MS);
  };

  await page.goto(`${url}index.html`, { waitUntil: "load" });
  await waitFor(BOOT_MARKER, BOOT_TIMEOUT_MS);
  await clickCanvas();
  await press("ArrowDown", TO_SETTINGS);
  await press("Enter");
  await page.waitForTimeout(MENU_PAUSE_MS);
  await press("Tab", TO_HINTS);
  await press("Enter");
  await press("Escape");
  // Settings save to IndexedDB; give the sync a moment before the reload.
  await page.waitForTimeout(2_000);
  await page.reload({ waitUntil: "load" });
  await waitFor(BOOT_MARKER, BOOT_TIMEOUT_MS);
  const renderer = await page.evaluate(() => {
    const gl = document.createElement("canvas").getContext("webgl2");
    const info = gl?.getExtension("WEBGL_debug_renderer_info");
    if (!info) return "unknown";
    return /swiftshader/i.test(String(gl.getParameter(info.UNMASKED_RENDERER_WEBGL))) ? "software" : "gpu";
  });
  await clickCanvas();
  await press("Enter");
  await waitFor(PLAY_MARKER, PLAY_TIMEOUT_MS);

  // Record from the first frame of play.
  await page.evaluate(() => {
    const stream = document.getElementById("canvas").captureStream(60);
    const type = ["video/webm;codecs=vp8", "video/webm"].find((t) => MediaRecorder.isTypeSupported(t));
    const rec = new MediaRecorder(stream, { mimeType: type, videoBitsPerSecond: 20_000_000 });
    window.__demoFrames = 0;
    const count = () => {
      window.__demoFrames++;
      requestAnimationFrame(count);
    };
    requestAnimationFrame(count);
    rec.ondataavailable = async (e) => {
      if (e.data.size === 0) return;
      const bytes = new Uint8Array(await e.data.arrayBuffer());
      let s = "";
      for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
      await window.__demoChunk(btoa(s));
    };
    window.__demoStop = () =>
      new Promise((ok) => {
        rec.onstop = () => setTimeout(ok, 1_000);
        rec.stop();
      });
    rec.start(1_000);
  });
  const recordStart = Date.now();
  for (const step of FLIGHT) {
    for (const key of step.keys) await page.keyboard.down(key);
    await page.waitForTimeout(step.ms);
    for (const key of step.keys) await page.keyboard.up(key);
  }
  const seconds = (Date.now() - recordStart) / 1000;
  const frames = await page.evaluate(() => window.__demoFrames);
  await page.evaluate(() => window.__demoStop());
  await writeFile(path.join(out, "raw.webm"), Buffer.concat(chunks));
  const fps = frames / seconds;
  console.log(`site-demo: recorded ${seconds.toFixed(1)} s of play; the page drew ${fps.toFixed(0)} fps (${renderer} renderer)`);
  if (fps < MIN_FPS) problems.push(`the page drew ${fps.toFixed(1)} fps, under ${MIN_FPS}: the clip would stutter (DEMO_GL=gpu needs a GPU)`);
  const moments = {
    recorded_s: Number(seconds.toFixed(2)),
    fps: Number(fps.toFixed(1)),
    renderer,
    clip_s: CLIP_SECONDS,
    stills: STILL_COUNT,
    markers,
  };
  await writeFile(path.join(out, "moments.json"), JSON.stringify(moments, null, 2) + "\n");
} catch (err) {
  problems.push(String(err?.message ?? err));
} finally {
  await browser.close();
  server.close();
}
for (const p of problems) console.error(`site-demo: ${p}`);
process.exit(problems.length > 0 ? 1 : 0);
