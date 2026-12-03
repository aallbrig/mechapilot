// Web smoke test: serve an exported build, load it in headless Chromium
// (Playwright, pinned in package-lock.json), and pass only if the canvas
// appears, the game prints its boot marker (the Events bus round trip ran in
// the browser), the game then reports it is ready for input (its first frames
// are drawn), the page's main thread then never stalls longer than
// MAX_STALL_MS while the Boot screen waits (#198), a player can start a Run
// from the Boot and Title screens and fly Level 1 (the game prints its play marker when the Skirmish begins; the
// smoke then flies and fires for a while, and the game must report that the
// player fired and that the mech flew under the move input), and there are no
// console errors, page errors or failed requests at any point, and no audio
// warning (audio started before the first user gesture, #26).
//
// Usage: node tests/e2e/web-smoke.mjs <export-dir>
import { chromium } from "playwright";
import { serveStatic } from "../../scripts/serve-static.mjs";

const BOOT_MARKER = "mechapilot: boot ok";
// Printed by godot/main.gd once the Boot screen's first frames are drawn. The
// page is only waited on from here: before it, the engine may still be making
// its render buffers and compiling the first frame's shaders.
const READY_MARKER = "mechapilot: ready for input";
const PLAY_MARKER = "mechapilot: level 1 in play";
// Printed once each by godot/game/run/play_markers.gd during the flight below.
const FLIGHT_MARKERS = ["mechapilot: player fired", "mechapilot: player steered"];
const BOOT_TIMEOUT_MS = Number(process.env.E2E_BOOT_TIMEOUT_MS ?? "90000");
const SETTLE_MS = 2_000;
// From the boot marker to the ready marker, at most this long.
const READY_TIMEOUT_MS = Number(process.env.E2E_READY_TIMEOUT_MS ?? "90000");
// While the Boot screen waits for its tap (IDLE_MS after the ready marker), no
// task may hold the page's main thread longer than this: a player's tap or key
// would go unanswered. Software WebGL on a loaded machine draws a frame in about
// half a second, so the bound leaves room for that and still fails a page that
// freezes for seconds.
const MAX_STALL_MS = Number(process.env.E2E_MAX_STALL_MS ?? "3000");
const IDLE_MS = 3_000;
const FLUSH_MS = 500;
// Chromium's notices for audio started before a user gesture (autoplay policy),
// at any console level: Chromium logs some of them as log or info, not warning.
const AUDIO_WARNING = /AudioContext|autoplay|user gesture/i;
const PLAY_TIMEOUT_MS = Number(process.env.E2E_PLAY_TIMEOUT_MS ?? "30000");
// Menus: a human pause between presses. Flight: keys held this long, in turn.
const MENU_PAUSE_MS = 800;
const FLIGHT_HOLD_MS = 1_500;
const FLIGHT_KEYS = [
  ["KeyD", "ArrowRight"],
  ["KeyW", "ArrowUp"],
  ["KeyA", "ArrowLeft"],
  ["KeyS", "Space"],
];

const dir = process.argv[2];
if (!dir) {
  console.error("usage: web-smoke.mjs <export-dir>");
  process.exit(64);
}

const problems = [];
// Serve with the production Game Site's Content-Security-Policy (scripts/e2e-web
// reads it from infra/), so a CSP that would block the game fails here first.
const csp = process.env.E2E_CSP ?? "";
const { server, url } = await serveStatic(dir, 0, csp ? { "Content-Security-Policy": csp } : {});
if (csp) console.log(`web-smoke: serving with CSP: ${csp}`);
// WebGL 2 without a GPU: Chromium's software renderer (SwiftShader via ANGLE).
const browser = await chromium.launch({
  headless: true,
  args: ["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"],
});
let booted = false;
let ready = false;
let played = false;
const seen = new Set();
try {
  const page = await browser.newPage();
  page.on("console", (msg) => {
    const text = msg.text();
    seen.add(text);
    console.log(`[console.${msg.type()}] ${text}`);
    if (msg.type() === "error") problems.push(`console error: ${text}`);
    if (AUDIO_WARNING.test(text)) problems.push(`audio warning (console.${msg.type()}): ${text}`);
  });
  page.on("pageerror", (err) => problems.push(`page error: ${err.message}`));
  await page.exposeFunction("__reportCspViolation", (v) => problems.push(`CSP violation: ${v}`));
  // The stall check's state lives here, in Node, not in the page: the page can
  // only add to it through these bindings, never edit or replace it. The ready
  // time is the earliest one reported, so a page cannot push it later to hide
  // a stall; a page that never reports it has every task judged.
  const longTasks = [];
  let readyAt;
  await page.exposeFunction("__reportLongTask", (start, duration) => longTasks.push([Number(start), Number(duration)]));
  await page.exposeFunction("__reportReady", (t) => {
    if (readyAt === undefined || Number(t) < readyAt) readyAt = Number(t);
  });
  await page.addInitScript((readyMarker) => {
    // Bound once, before any page script runs, so the page cannot swap them.
    const reportLongTask = window.__reportLongTask;
    const reportReady = window.__reportReady;
    const reportCsp = window.__reportCspViolation;
    // When the page printed the ready marker, on the page's own clock.
    const log = console.log;
    let readySent = false;
    console.log = (...args) => {
      if (!readySent && String(args[0]).includes(readyMarker)) {
        readySent = true;
        reportReady(performance.now());
      }
      return log.apply(console, args);
    };
    // Every task that held the main thread over 50 ms (the Long Tasks API).
    const send = (entries) => {
      for (const e of entries) reportLongTask(e.startTime, e.duration);
    };
    const observer = new PerformanceObserver((list) => send(list.getEntries()));
    observer.observe({ type: "longtask", buffered: true });
    // The smoke test asks for entries not yet delivered at the end of its window.
    window.addEventListener("__smokeFlush", () => send(observer.takeRecords()));
    document.addEventListener("securitypolicyviolation", (e) => {
      reportCsp(`${e.violatedDirective} blocked ${e.blockedURI || "inline"}`);
    });
  }, READY_MARKER);
  page.on("requestfailed", (req) => problems.push(`request failed: ${req.url()} ${req.failure()?.errorText ?? ""}`));
  page.on("response", (res) => {
    if (res.status() >= 400) problems.push(`HTTP ${res.status()}: ${res.url()}`);
  });

  const marker = page.waitForEvent("console", {
    predicate: (msg) => msg.text().includes(BOOT_MARKER),
    timeout: BOOT_TIMEOUT_MS,
  });
  await page.goto(`${url}index.html`, { waitUntil: "load" });
  await marker.then(() => (booted = true)).catch(() => problems.push(`no "${BOOT_MARKER}" within ${BOOT_TIMEOUT_MS} ms`));
  if (booted) {
    const bootedAt = Date.now();
    const readyMarker = seen.has(READY_MARKER)
      ? Promise.resolve()
      : page.waitForEvent("console", { predicate: (msg) => msg.text().includes(READY_MARKER), timeout: READY_TIMEOUT_MS });
    await readyMarker
      .then(() => (ready = true))
      .catch(() => problems.push(`no "${READY_MARKER}" within ${READY_TIMEOUT_MS} ms of "${BOOT_MARKER}"`));
    if (ready) {
      console.log(`web-smoke: ready for input ${Date.now() - bootedAt} ms after boot`);
      await page.waitForTimeout(IDLE_MS);
      await page.evaluate(() => window.dispatchEvent(new Event("__smokeFlush")));
      // Binding calls are asynchronous: let the flushed entries arrive.
      await page.waitForTimeout(FLUSH_MS);
      // Every task that ended after the ready marker (one running when it
      // printed counts too: the page was not answering).
      const from = readyAt ?? 0;
      const before = longTasks.filter(([start, duration]) => start + duration <= from);
      const stalls = longTasks.filter(([start, duration]) => start + duration > from);
      const longestOf = (tasks) => Math.round(Math.max(0, ...tasks.map(([, duration]) => duration)));
      const longest = longestOf(stalls);
      // Reported, not judged: engine start-up and the first frames' shader work.
      console.log(`web-smoke: longest main-thread task before ready ${longestOf(before)} ms`);
      console.log(`web-smoke: longest main-thread stall on the Boot screen ${longest} ms`);
      if (longest > MAX_STALL_MS) problems.push(`the main thread stalled ${longest} ms on the Boot screen (max ${MAX_STALL_MS} ms)`);
    }
  }

  const canvas = await page.locator("#canvas").boundingBox().catch(() => null);
  if (!canvas || canvas.width < 1 || canvas.height < 1) problems.push("the game canvas is missing or has no size");
  if (booted && ready && canvas) {
    // Boot: tap the canvas (the audio-unlocking gesture). Title: Enter on Play.
    const playing = page.waitForEvent("console", {
      predicate: (msg) => msg.text().includes(PLAY_MARKER),
      timeout: PLAY_TIMEOUT_MS,
    });
    await page.mouse.click(canvas.x + canvas.width / 2, canvas.y + canvas.height / 2);
    await page.waitForTimeout(MENU_PAUSE_MS);
    await page.keyboard.press("Enter");
    await playing.then(() => (played = true)).catch(() => problems.push(`no "${PLAY_MARKER}" within ${PLAY_TIMEOUT_MS} ms`));
    for (const keys of played ? FLIGHT_KEYS : []) {
      for (const key of keys) await page.keyboard.down(key);
      await page.waitForTimeout(FLIGHT_HOLD_MS);
      for (const key of keys) await page.keyboard.up(key);
    }
    if (played) {
      for (const marker of FLIGHT_MARKERS) {
        if (!seen.has(marker)) problems.push(`no "${marker}" while flying Level 1`);
      }
    }
  }
  await page.waitForTimeout(SETTLE_MS);
} finally {
  await browser.close();
  server.close();
}

if (problems.length > 0 || !booted || !ready || !played) {
  for (const p of problems) console.error(`FAIL ${p}`);
  process.exit(1);
}
console.log("web-smoke: the exported page booted and played Level 1 with no console errors");
