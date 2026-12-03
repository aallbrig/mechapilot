// Site health: crawl the Marketing Site from a base URL in headless Chromium
// (Playwright) and report every page that has a problem.
//
// Usage: node tests/e2e/site-health.mjs [--external] [--mount </path/>] <base-url | site-dir>
//   <base-url>  e.g. http://localhost:1313/ (hugo server), the QA Environment
//               https://aallbrig.github.io/mechapilot/ or https://mechafighter.com/
//   <site-dir>  a built tree, served on 127.0.0.1 at --mount (default /) for the
//               run: build/pages at /mechapilot/ is the QA artifact, game included
//   --external  also check links to other origins (HEAD, then GET); off by
//               default, so a run never depends on third-party sites
//
// Starting from the base URL and the sitemap, every page under the base path
// is loaded in Chromium and observed until its network is idle, plus 2 s. A
// page has a problem on:
//   - any console error or uncaught page error
//   - any response with status >= 400, or a failed request, while it loads
//   - a link (a, link, img, source, video, script, srcset, og:image and the
//     URLs in structured data) on the site's origin that answers >= 400 or
//     cannot be fetched
//   - a link whose #fragment names no element on its target page
// The game is the target of the home page's schema.org PlayAction. It must
// not be a page of the site itself, the home page must link it with a visible
// anchor, and every visible anchor labelled "Play ..." must go to it. The game page is loaded in Chromium
// too, given time to boot: its canvas must appear and it must log no console
// error. With --external, links to other origins that answer >= 400 or fail
// at the network level (after one retry) are problems; timeouts are listed
// apart and do not fail the run. URLs under the home page's canonical URL (the
// build's baseURL) are checked against the base URL instead, so a local build
// checks its own absolute links.
//
// Exit status: 0 healthy, 1 problems found, 2 the check could not run (the
// base URL is unreachable, the browser failed), 64 usage.
import { chromium } from "playwright";
import { statSync } from "node:fs";
import { serveStatic } from "../../scripts/serve-static.mjs";

const MAX_PAGES = 500;
const PAGE_TIMEOUT_MS = 30_000;
// After load: wait for the network to go idle (at most IDLE_TIMEOUT_MS), then
// keep observing for SETTLE_TAIL_MS, so late errors and late requests count.
const IDLE_TIMEOUT_MS = 10_000;
const SETTLE_TAIL_MS = 2_000;
const GAME_CANVAS_TIMEOUT_MS = 60_000;
const GAME_SETTLE_MS = 5_000;
const EXTERNAL_TIMEOUT_MS = 15_000;

function usage() {
  console.error("usage: site-health.mjs [--external] [--mount </path/>] <base-url | site-dir>");
  process.exit(64);
}

const args = process.argv.slice(2);
let external = false;
let mount = "/";
let target = "";
while (args.length > 0) {
  const arg = args.shift();
  if (arg === "--external") external = true;
  else if (arg === "--mount") mount = args.shift() ?? usage();
  else if (arg.startsWith("-") || target) usage();
  else target = arg;
}
if (!target) usage();

let server = null;
let base;
if (/^https?:\/\//.test(target)) {
  base = new URL(target);
  if (!base.pathname.endsWith("/")) base.pathname += "/";
  base.hash = "";
  base.search = "";
} else if (statSync(target, { throwIfNoEntry: false })?.isDirectory()) {
  const served = await serveStatic(target, 0, {}, mount);
  server = served.server;
  base = new URL(served.url);
} else {
  console.error(`site-health: ${target} is neither an http(s) URL nor a directory`);
  process.exit(64);
}
const origin = base.origin;
// Remote targets and --external are for a human or the site-health skill: under
// CI only loopback runs, judged on the URL as parsed here, before any request.
if (process.env.CI) {
  const loopback = ["127.0.0.1", "localhost", "[::1]"].includes(base.hostname) && !base.username && !base.password;
  if (external || !loopback) {
    console.error(`site-health: refusing ${external ? "--external" : base.href} under CI: only loopback targets, without --external, run there`);
    server?.close();
    process.exit(3);
  }
}

// ---- findings ----
const problems = new Map(); // page -> Set of problems
const timeouts = new Map(); // external url -> pages linking it
function problem(page, text) {
  if (!problems.has(page)) problems.set(page, new Set());
  problems.get(page).add(text);
}
function couldNotRun(reason) {
  console.error(`site-health: could not run: ${reason}`);
  server?.closeAllConnections?.();
  server?.close();
  process.exit(2);
}

// ---- URL helpers ----
let canonicalBase = ""; // the build's own baseURL, from the home page
function rebase(url) {
  if (canonicalBase && canonicalBase !== base.href && url.startsWith(canonicalBase)) {
    return base.href + url.slice(canonicalBase.length);
  }
  return url;
}
function withoutHash(url) {
  const u = new URL(url);
  u.hash = "";
  return u.href;
}
const inScope = (url) => url.startsWith(base.href);
const sameOrigin = (url) => new URL(url).origin === origin;

const browser = await chromium.launch({
  headless: true,
  // WebGL 2 without a GPU, for the game page (as tests/e2e/web-smoke.mjs).
  args: ["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"],
}).catch((err) => couldNotRun(`Chromium did not start: ${err.message}`));
const context = await browser.newContext();
let closing = false;
browser.on("disconnected", () => closing || couldNotRun("Chromium exited"));

// links: target url (no hash) -> { from: Set<page>, fragments: Map<frag, Set<page>> }
const links = new Map();
function addLink(raw, from) {
  let url;
  try {
    url = new URL(rebase(raw));
  } catch {
    problem(from, `unparseable link: ${raw}`);
    return;
  }
  if (url.protocol !== "http:" && url.protocol !== "https:") return; // mailto:, data:, ...
  let fragment;
  try {
    fragment = decodeURIComponent(url.hash.slice(1));
  } catch {
    problem(from, `unparseable link: ${raw} (bad percent-escape in the fragment)`);
    return;
  }
  url.hash = "";
  if (!links.has(url.href)) links.set(url.href, { from: new Set(), fragments: new Map() });
  const entry = links.get(url.href);
  entry.from.add(from);
  if (fragment && !fragment.startsWith(":~:")) {
    if (!entry.fragments.has(fragment)) entry.fragments.set(fragment, new Set());
    entry.fragments.get(fragment).add(from);
  }
}

async function settle(page) {
  await page.waitForLoadState("networkidle", { timeout: IDLE_TIMEOUT_MS }).catch(() => {});
  await page.waitForTimeout(SETTLE_TAIL_MS);
}

// Open `url` in a fresh page, recording console errors, page errors and
// failed or >= 400 responses as problems of `label`; `ready` runs once loaded.
async function visit(url, label, ready) {
  const page = await context.newPage();
  page.on("console", (msg) => {
    if (msg.type() === "error") problem(label, `console error: ${msg.text()}`);
  });
  page.on("pageerror", (err) => problem(label, `page error: ${err.message}`));
  page.on("response", (res) => {
    if (res.status() >= 400) problem(label, `HTTP ${res.status()}: ${res.url()}`);
  });
  page.on("requestfailed", (req) => {
    const why = req.failure()?.errorText ?? "";
    // A media element or navigation dropping its own request is not a failure.
    if (why !== "net::ERR_ABORTED") problem(label, `request failed: ${req.url()} ${why}`);
  });
  try {
    const res = await page.goto(url, { waitUntil: "load", timeout: PAGE_TIMEOUT_MS });
    if (!res) problem(label, "no response");
    else if (res.status() >= 400) problem(label, `page answered HTTP ${res.status()}`);
    return await ready(page, res);
  } catch (err) {
    problem(label, `could not load: ${err.message.split("\n")[0]}`);
    return null;
  } finally {
    await page.close();
  }
}

// Everything a page links to or loads by URL, its element ids, its game links
// and its canonical URL.
function extract() {
  const out = { refs: [], ids: [], game: [], anchors: [], playAnchors: [], badJson: [], canonical: "" };
  const add = (v) => v && out.refs.push(v);
  for (const el of document.querySelectorAll("a[href], area[href]")) add(el.href);
  for (const el of document.querySelectorAll("link[href]")) {
    const rel = (el.getAttribute("rel") ?? "").toLowerCase();
    if (!/\b(preconnect|dns-prefetch)\b/.test(rel)) add(el.href);
    if (rel === "canonical") out.canonical = el.href;
  }
  for (const el of document.querySelectorAll("img[src], source[src], video[src], audio[src], script[src], iframe[src], track[src]")) add(el.src);
  for (const el of document.querySelectorAll("video[poster]")) add(el.poster);
  for (const el of document.querySelectorAll("[srcset]")) {
    for (const part of el.getAttribute("srcset").split(",")) {
      const ref = part.trim().split(/\s+/)[0];
      if (ref) add(new URL(ref, document.baseURI).href);
    }
  }
  for (const el of document.querySelectorAll('meta[property="og:image"], meta[name="twitter:image"]')) {
    if (el.content) add(new URL(el.content, document.baseURI).href);
  }
  for (const el of document.querySelectorAll("[id]")) out.ids.push(el.id);
  for (const el of document.querySelectorAll("a[name]")) out.ids.push(el.getAttribute("name"));
  // Structured data: its URLs are links too, and its PlayAction names the game.
  const walk = (node) => {
    if (Array.isArray(node)) node.forEach(walk);
    else if (node && typeof node === "object") {
      if (node["@type"] === "PlayAction") {
        const target = typeof node.target === "string" ? node.target : node.target?.urlTemplate;
        if (target) out.game.push(new URL(target, document.baseURI).href);
      }
      for (const [key, value] of Object.entries(node)) {
        if (typeof value === "string" && ["url", "image", "target", "urlTemplate"].includes(key)) add(new URL(value, document.baseURI).href);
        else walk(value);
      }
    }
  };
  for (const el of document.querySelectorAll('script[type="application/ld+json"]')) {
    try {
      walk(JSON.parse(el.textContent));
    } catch {
      out.badJson.push(el.textContent.slice(0, 80));
    }
  }
  // Visible anchors only: a hidden link to the game is not a Play link.
  const visible = (a) =>
    a.checkVisibility({ opacityProperty: true, visibilityProperty: true }) && a.getClientRects().length > 0 && a.offsetWidth > 0 && a.offsetHeight > 0;
  for (const a of document.querySelectorAll("a[href]")) {
    if (!visible(a)) continue;
    out.anchors.push(a.href);
    // An anchor labelled "Play ..." (not "How to play") must open the game.
    if (/^play\b/i.test(a.textContent.trim())) out.playAnchors.push(a.href);
  }
  return out;
}

// ---- 1. is the base reachable at all? ----
try {
  await context.request.get(base.href, { timeout: PAGE_TIMEOUT_MS, maxRedirects: 5 });
} catch (err) {
  couldNotRun(`${base.href} is unreachable: ${err.message.split("\n")[0]}`);
}

// ---- 2. crawl the pages under the base ----
const pageIds = new Map(); // page url -> Set of ids
const gameLinks = new Set();
const queue = [base.href];
const queued = new Set(queue);
const enqueue = (url) => {
  if (!queued.has(url) && inScope(url)) {
    queued.add(url);
    queue.push(url);
  }
};
let homeAnchors = [];
let homePlayAnchors = [];
while (queue.length > 0) {
  if (pageIds.size >= MAX_PAGES) couldNotRun(`more than ${MAX_PAGES} pages under ${base.href}`);
  const url = queue.shift();
  // The game page is booted on its own below, with time to start.
  if (gameLinks.has(url)) continue;
  // Only HTML is opened in the browser; other files are checked as links.
  let type = "";
  try {
    const head = await context.request.get(url, { timeout: PAGE_TIMEOUT_MS });
    type = head.headers()["content-type"] ?? "";
  } catch {
    type = "";
  }
  if (url !== base.href && !type.includes("text/html")) continue;
  const found = await visit(url, url, async (page) => {
    await settle(page);
    return page.evaluate(extract);
  });
  if (!found) continue;
  pageIds.set(url, new Set(found.ids));
  if (url === base.href) {
    homeAnchors = found.anchors.map((a) => withoutHash(rebase(a)));
    homePlayAnchors = found.playAnchors.map((a) => withoutHash(rebase(a)));
    if (found.canonical) canonicalBase = found.canonical.endsWith("/") ? found.canonical : `${found.canonical}/`;
    // The sitemap's locations are absolute under the canonical base.
    const sitemap = `${base.href}sitemap.xml`;
    addLink(sitemap, url);
    try {
      const res = await context.request.get(sitemap, { timeout: PAGE_TIMEOUT_MS });
      if (res.ok()) {
        for (const m of (await res.text()).matchAll(/<loc>\s*([^<\s]+)\s*<\/loc>/g)) {
          const loc = rebase(new URL(m[1].replaceAll("&amp;", "&"), sitemap).href);
          addLink(loc, sitemap);
          enqueue(withoutHash(loc));
        }
      }
    } catch {
      // Reported as a broken link below.
    }
  }
  for (const ref of found.game) gameLinks.add(withoutHash(rebase(ref)));
  for (const text of found.badJson) problem(url, `structured data is not JSON: ${text}`);
  for (const ref of found.refs) {
    addLink(ref, url);
    const abs = rebase(ref);
    if (/^https?:/.test(abs)) enqueue(withoutHash(abs));
  }
}
if (!pageIds.has(base.href)) couldNotRun(`the home page ${base.href} did not load`);
// The Game Site is the target of the home page's schema.org PlayAction, and
// the home page must link it (the Play link).
if (gameLinks.size === 0) problem(base.href, "no game: the home page's structured data has no PlayAction target");
for (const game of gameLinks) {
  if (!homeAnchors.includes(game)) problem(base.href, `no Play link: the home page has no visible link to the game ${game}`);
  // The game is its own page: not the home page, nor any other crawled page.
  if (game === base.href || pageIds.has(game)) problem(base.href, `the game ${game} is a page of the site itself, not the game`);
}
for (const play of new Set(homePlayAnchors)) {
  if (!gameLinks.has(play)) problem(base.href, `a Play link goes to ${play}, not to the game`);
}

// ---- 3. check every link ----
let checkedInternal = 0;
let checkedExternal = 0;
let skippedExternal = 0;
async function status(url) {
  // HEAD first; some servers refuse or mishandle HEAD, so a HEAD that fails
  // (>= 400, or an error) is retried as GET.
  const head = await context.request
    .fetch(url, { method: "HEAD", timeout: EXTERNAL_TIMEOUT_MS, maxRedirects: 10 })
    .catch(() => null);
  if (head && head.status() < 400) return head.status();
  return (await context.request.get(url, { timeout: EXTERNAL_TIMEOUT_MS, maxRedirects: 10 })).status();
}
for (const [url, { from, fragments }] of links) {
  const internal = sameOrigin(url);
  if (!internal && !external) {
    skippedExternal += 1;
    continue;
  }
  if (internal) checkedInternal += 1;
  else checkedExternal += 1;
  let code = 0;
  let error = "";
  for (let attempt = 0; attempt < (internal ? 1 : 2) && code === 0; attempt += 1) {
    try {
      code = await status(url);
      error = "";
    } catch (err) {
      error = err.message.split("\n")[0];
    }
  }
  if (code === 0 && !internal && /timeout/i.test(error)) {
    timeouts.set(url, from);
    continue;
  }
  for (const page of from) {
    if (code === 0) problem(page, `broken link: ${url} (${error})`);
    else if (code >= 400) problem(page, `broken link: ${url} (HTTP ${code})`);
  }
  // Fragments are checked on crawled pages (the only ones whose ids are known).
  const ids = pageIds.get(url);
  if (ids && code > 0 && code < 400) {
    for (const [fragment, pages] of fragments) {
      if (ids.has(fragment) || fragment.toLowerCase() === "top") continue;
      for (const page of pages) problem(page, `broken anchor: ${url}#${fragment} (no element with that id)`);
    }
  }
}

// ---- 4. the game page boots ----
let gamesChecked = 0;
for (const url of gameLinks) {
  if (!sameOrigin(url) && !external) {
    console.log(`site-health: game page ${url} is on another origin; checked only with --external`);
    continue;
  }
  gamesChecked += 1;
  await visit(url, url, async (page, res) => {
    if (!res || res.status() >= 400) {
      if (["127.0.0.1", "localhost", "[::1]"].includes(base.hostname)) {
        problem(url, "no game here: run task godot:export:web (hugo server serves build/web at /game/; restart it after the first export)");
      }
      return;
    }
    const canvas = page.locator("canvas").first();
    try {
      await canvas.waitFor({ state: "visible", timeout: GAME_CANVAS_TIMEOUT_MS });
      const box = await canvas.boundingBox();
      if (!box || box.width < 1 || box.height < 1) problem(url, "the game canvas has no size");
    } catch {
      problem(url, `the game canvas did not appear within ${GAME_CANVAS_TIMEOUT_MS / 1000} s`);
    }
    await page.waitForTimeout(GAME_SETTLE_MS);
  });
}

closing = true;
await browser.close().catch(() => {});
server?.closeAllConnections?.();
server?.close();

// ---- report ----
console.log(`site-health: ${base.href}`);
console.log(
  `site-health: ${pageIds.size} pages crawled, ${checkedInternal} same-origin links checked, ` +
    `${external ? `${checkedExternal} external links checked` : `${skippedExternal} external links skipped (no --external)`}, ` +
    `${gamesChecked} game page(s) booted`,
);
if (timeouts.size > 0) {
  console.log(`site-health: ${timeouts.size} external link(s) timed out twice (not counted as broken):`);
  for (const [url, from] of timeouts) console.log(`  ${url} (linked from ${[...from].join(", ")})`);
}
if (problems.size === 0) {
  console.log("site-health: healthy (no console errors, no failed requests, no broken links)");
  process.exit(0);
}
let count = 0;
for (const [page, list] of [...problems].sort(([a], [b]) => a.localeCompare(b))) {
  console.log(`\n${page}`);
  for (const text of [...list].sort()) {
    console.log(`  - ${text}`);
    count += 1;
  }
}
console.log(`\nsite-health: FAIL: ${count} problem(s) on ${problems.size} page(s)`);
process.exit(1);
