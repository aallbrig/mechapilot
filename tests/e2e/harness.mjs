// The browser harness shared by the web smoke test (web-smoke.mjs) and the
// playtest (playtest/run.mjs): serve an exported build, open it in headless
// Chromium (Playwright, pinned in package-lock.json) and collect every problem
// by the same failure rules: console errors, page errors, CSP violations,
// failed requests, HTTP errors, and audio started before the first user
// gesture (#26), at any console level.
import { chromium } from "playwright";
import { serveStatic } from "../../scripts/serve-static.mjs";

// Chromium's notices for audio started before a user gesture (autoplay policy),
// at any console level: Chromium logs some of them as log or info, not warning.
const AUDIO_WARNING = /AudioContext|autoplay|user gesture/i;

// The software renderer (SwiftShader via ANGLE): WebGL 2 without a GPU, the
// same on every machine. The smoke test always uses it.
export const SOFTWARE_GL = ["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"];
// The machine's GPU through ANGLE's Metal backend (macOS): a playtest at the
// frame rate a player gets, where SwiftShader manages a few frames a second.
export const METAL_GL = ["--use-angle=metal", "--enable-gpu", "--ignore-gpu-blocklist"];

// Serves `dir` and opens a page on it. `csp` (when set) is sent as the page's
// Content-Security-Policy. `contextOptions` goes to browser.newContext
// (viewport, touch, video); `glArgs` picks the renderer. Every console line is
// passed to `onConsole` as (type, text).
// Returns { browser, context, page, server, url, problems, seen }.
export async function openGame(dir, { csp = "", contextOptions = {}, glArgs = SOFTWARE_GL, onConsole = () => {} } = {}) {
  const problems = [];
  const seen = new Set();
  const { server, url } = await serveStatic(dir, 0, csp ? { "Content-Security-Policy": csp } : {});
  const browser = await chromium.launch({ headless: true, args: glArgs });
  const context = await browser.newContext(contextOptions);
  const page = await context.newPage();
  page.on("console", (msg) => {
    const text = msg.text();
    seen.add(text);
    onConsole(msg.type(), text);
    if (msg.type() === "error") problems.push(`console error: ${text}`);
    if (AUDIO_WARNING.test(text)) problems.push(`audio warning (console.${msg.type()}): ${text}`);
  });
  page.on("pageerror", (err) => problems.push(`page error: ${err.message}`));
  await page.exposeFunction("__reportCspViolation", (v) => problems.push(`CSP violation: ${v}`));
  await page.addInitScript(() => {
    document.addEventListener("securitypolicyviolation", (e) => {
      window.__reportCspViolation(`${e.violatedDirective} blocked ${e.blockedURI || "inline"}`);
    });
  });
  page.on("requestfailed", (req) => problems.push(`request failed: ${req.url()} ${req.failure()?.errorText ?? ""}`));
  page.on("response", (res) => {
    if (res.status() >= 400) problems.push(`HTTP ${res.status()}: ${res.url()}`);
  });
  return { browser, context, page, server, url, problems, seen };
}

// The page's WebGL renderer, for the evidence; "unknown" when it can't be read.
export function webglRenderer(page) {
  return page
    .evaluate(() => {
      const gl = document.createElement("canvas").getContext("webgl2");
      const info = gl?.getExtension("WEBGL_debug_renderer_info");
      return info ? String(gl.getParameter(info.UNMASKED_RENDERER_WEBGL)) : "unknown";
    })
    .catch(() => "unknown");
}
