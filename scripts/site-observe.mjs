// Let the browser decide (#30): load every document of a built site in the
// pinned Chrome for Testing and fail on anything that is not a static,
// self-contained page.
//
// Usage: node scripts/site-observe.mjs <chrome-path> <site-root>...
//
// Exit status (fail closed):
//   0  every document was fully observed (its own load fired, then the whole
//      observation window passed) and none had a finding
//   1  at least one document had a finding (and every document was observed)
//   2  the check could not observe something: Chrome or a renderer crashed,
//      a target detached, a load did not fire in time, a CDP call timed out,
//      the CDP connection closed, the run exceeded its wall-clock limit, the
//      Chrome profile could not be removed, or any internal error, including
//      one thrown while shutting down. A broken observation never passes.
//
// The exit status starts at 2 and can only be raised: 0 or 1 is set once
// every document is observed, and nothing afterwards can lower it. A path
// that ends the process without a verdict exits 2, never 0 (#179: an error
// thrown while shutting down used to be swallowed, and Node then exited 0
// after printing a finding).
//
// Chrome is driven over raw CDP (Node's built-in WebSocket); no automation
// library runs anything inside the page. Each <site-root> is served on
// 127.0.0.1 by a minimal static server, and every .html/.svg/.xml file under it
// is opened in a fresh browser context. A document has a finding on:
//   - any Debugger.scriptParsed event in a page-controlled world. Nothing on
//     this site ever runs script; JSON-LD data blocks are never parsed as
//     script. The single exemption: for .xml documents, Chrome's own XML tree
//     viewer runs in an isolated world that Chrome creates and a page cannot.
//     It is recognised by the execution context (Runtime.executionContextCreated
//     auxData type "isolated", isDefault false), never by script URL, and it
//     does not apply to .html or .svg documents at all.
//   - any request whose URL is not on the local server's origin (data:, blob:
//     and every other scheme included); off-origin requests are also blocked.
//     Exemptions: the XML viewer's own arrow icons, matched byte-for-byte, and
//     the native video controls' button icons, matched by SHA-256.
//   - any console API call, uncaught exception, Log entry (CSP violations,
//     failed loads, deprecations) or HTTP error status on the local server
//   - a navigation away from the document, at any time while it is observed
// Chrome's automatic /favicon.ico probe for documents that declare no icon
// (standalone SVG/XML) is not a finding.
//
// The observation window opens on the load lifecycle event of the navigation
// this script started (matched by its loaderId), never on a load event of the
// tab's initial about:blank document.
//
// Test-only knobs (they can only make a run fail, never pass):
//   SITE_OBSERVE_LOAD_TIMEOUT_MS  shorten the load timeout
//   SITE_OBSERVE_FAULT            a comma-separated list of:
//     renderer|browser  crash the renderer / kill Chrome after the first
//                       document loads
//     hang              hold every subresource request open forever, as a
//                       stuck server would
//     profile           fail to remove the Chrome profile at shutdown, as
//                       Chrome's still-running processes once did (ENOTEMPTY)
import { spawn } from "node:child_process";
import { createHash } from "node:crypto";
import { rmSync } from "node:fs";
import { mkdtemp, readdir } from "node:fs/promises";
import { tmpdir } from "node:os";
import { extname, join, relative, resolve, sep } from "node:path";
import { createStaticServer } from "./lib-static-server.mjs";

const SETTLE_MS = 2500;
const LOAD_TIMEOUT_MS = Math.min(Number(process.env.SITE_OBSERVE_LOAD_TIMEOUT_MS) || 20000, 20000);
const CDP_TIMEOUT_MS = 15000;
const RUN_TIMEOUT_MS = 10 * 60 * 1000;
const FAULTS = new Set((process.env.SITE_OBSERVE_FAULT ?? "").split(",").filter(Boolean));
const DOC_EXTS = new Set([".html", ".svg", ".xml"]);
// Chrome's XML tree viewer (third_party/blink/renderer/core/xml/xml_viewer.css)
// draws its expand/collapse arrows with exactly these two data: URLs.
const XML_VIEWER_ICONS = new Set([
  "data:image/svg+xml,<svg xmlns='http://www.w3.org/2000/svg' fill='%23909090' width='10' height='10'><path d='M0 0 L8 0 L4 7 Z'/></svg>",
  "data:image/svg+xml,<svg xmlns='http://www.w3.org/2000/svg' fill='%23909090' width='10' height='10'><path d='M0 0 L0 8 L7 4 Z'/></svg>",
]);
// Chrome's native <video controls> (the media controls' own shadow DOM, #184)
// draw their buttons with base64 SVG data: URLs: these are the SHA-256 of each
// whole URL in the pinned Chrome for Testing. A Chrome update that redraws an
// icon fails here, closed, until the hash is added. An SVG in an image context
// runs no script and a data: URL reaches no server, so these leak nothing.
const MEDIA_CONTROLS_ICON_SHA256 = new Set([
  "6e9507b2fdf358e1da8766056477b2cb687dd3f854db9e11760d7ec6266aded4",
  "562063826c760bc08a14884bc355c3ffa3da93910ff13b72b80a5ca7fe0a658f",
  "2ae48d82087f99c487f1f2a9a5d91aac363ccc480f83edb41fe705ba7f9cd914",
  "9650c23900a7f176ce836489e0e7e5a78ad52dd1d0cd52668450ef3b0b5051c8",
  "7553b9d8ab59764be41ffd90cf3e84769d6fc94358278d6bbd551a48fe351b3a",
  "45ed1ccb8617180e8232d68eb867e968f57916988d08f19436db1718bc332278",
]);
const isMediaControlsIcon = (u) =>
  u.startsWith("data:image/svg+xml;base64,") && MEDIA_CONTROLS_ICON_SHA256.has(createHash("sha256").update(u).digest("hex"));

// ---- fail-closed process state ----
// Until a verdict is reached, every way out of the process exits 2.
process.exitCode = 2;
const servers = new Set();
let chrome = null;
let shutdown = null; // set once the run has ended and cleanup has begun
let verdict = -1; // the exit status decided so far; -1 while undecided

// Decide an exit status of at least `code`. A decided status is never lowered.
function raise(code) {
  verdict = Math.max(verdict, code);
  process.exitCode = verdict;
}

// Kill Chrome and every helper process it started: Chrome leads its own
// process group (see launchChrome).
function killChrome() {
  if (!chrome || chrome.proc.exitCode !== null || chrome.proc.signalCode !== null) return;
  try {
    process.kill(-chrome.proc.pid, "SIGKILL");
  } catch {
    chrome.proc.kill("SIGKILL");
  }
}

// Close the servers, kill Chrome, wait for its exit event, then remove its
// profile. Removing the profile before Chrome has exited raced its processes,
// which still write into it (ENOTEMPTY). A profile that cannot be removed
// fails the run.
async function cleanup() {
  for (const s of servers) {
    s.closeAllConnections?.();
    s.close();
  }
  servers.clear();
  if (!chrome) return;
  killChrome();
  await chrome.exited;
  try {
    if (FAULTS.has("profile")) throw new Error("ENOTEMPTY (SITE_OBSERVE_FAULT=profile)");
    rmSync(chrome.profile, { recursive: true, force: true });
  } catch (err) {
    console.error(`site-observe: could not observe: could not remove the Chrome profile: ${err.message}`);
    raise(2);
  }
}

// End the run with at least exit status `code`. The first call shuts down;
// a later call can only raise the status. The process exits with
// process.exitCode once cleanup has finished, whatever cleanup does.
function finish(code) {
  raise(code);
  if (shutdown) return;
  shutdown = cleanup()
    .catch((err) => {
      console.error(`site-observe: could not observe: internal error while shutting down: ${err?.stack ?? err}`);
      raise(2);
    })
    .finally(() => process.exit());
}

// Exit 2: something could not be observed. Once the run is shutting down,
// Chrome exiting and the CDP connection closing are its own doing.
function unobservable(reason) {
  if (shutdown) return;
  console.error(`site-observe: could not observe: ${reason}`);
  finish(2);
}

// An internal error fails the run, even one thrown during shutdown.
function internalError(err) {
  if (shutdown && verdict === 2) return; // already failing closed
  console.error(`site-observe: could not observe: internal error: ${err?.stack ?? err}`);
  finish(2);
}

// Thrown out of the main flow when a document cannot be observed.
class Unobservable extends Error {}

process.on("uncaughtException", internalError);
process.on("unhandledRejection", internalError);
// Chrome is in its own process group, so a terminal's or a timeout wrapper's
// group signal no longer reaches it: end the run (exit 2) and kill it here.
for (const signal of ["SIGINT", "SIGTERM", "SIGHUP"]) {
  process.on(signal, () => unobservable(`interrupted by ${signal}`));
}
// Last resort on every exit path: never leave Chrome running.
process.on("exit", killChrome);
const runTimer = setTimeout(() => {
  console.error(`site-observe: could not observe: run exceeded ${RUN_TIMEOUT_MS} ms`);
  raise(2);
  process.exit();
}, RUN_TIMEOUT_MS);

async function walk(dir) {
  const out = [];
  for (const entry of await readdir(dir, { withFileTypes: true })) {
    const full = join(dir, entry.name);
    if (entry.isDirectory()) out.push(...(await walk(full)));
    else out.push(full);
  }
  return out;
}

function serve(root) {
  const server = createStaticServer(root);
  servers.add(server);
  return new Promise((ok) => server.listen(0, "127.0.0.1", () => ok(server)));
}

async function launchChrome(chromePath) {
  const profile = await mkdtemp(join(tmpdir(), "site-observe-"));
  const proc = spawn(
    chromePath,
    [
      "--headless=new",
      "--no-sandbox",
      "--disable-gpu",
      "--no-first-run",
      "--no-default-browser-check",
      "--disable-background-networking",
      "--disable-component-update",
      "--disable-extensions",
      "--remote-debugging-port=0",
      `--user-data-dir=${profile}`,
      "about:blank",
    ],
    // detached: Chrome leads a new process group, so killChrome reaches its
    // helper processes too.
    { stdio: ["ignore", "ignore", "pipe"], detached: true },
  );
  const exited = new Promise((ok) => {
    proc.once("exit", ok);
    proc.once("error", ok);
  });
  chrome = { proc, profile, exited };
  proc.on("exit", (code, signal) => unobservable(`Chrome exited (code ${code}, signal ${signal})`));
  proc.on("error", (err) => unobservable(`Chrome failed to start: ${err.message}`));
  // Event-driven: wait for Chrome's DevTools line. If Chrome exits or fails
  // first, its exit/error handlers above end the run (exit 2); if it closes
  // stderr without the line, so does the end handler; if it hangs, the
  // run's wall-clock limit does. No startup timer races a loaded machine.
  const wsUrl = await new Promise((ok) => {
    let buf = "";
    let found = false;
    proc.stderr.on("data", (d) => {
      if (found) return;
      buf += d.toString();
      const m = buf.match(/DevTools listening on (ws:\/\/\S+)/);
      if (m) {
        found = true;
        ok(m[1]);
      }
    });
    proc.stderr.on("end", () => {
      if (!found) unobservable("Chrome closed its stderr without starting DevTools");
    });
  });
  return wsUrl;
}

// Minimal flat-session CDP client. Every call has a timeout; a closed or
// failed connection rejects every pending call and ends the run with exit 2.
function connect(wsUrl) {
  const ws = new WebSocket(wsUrl);
  let nextId = 0;
  const pending = new Map();
  const listeners = new Set();
  const dead = (reason) => {
    for (const { fail } of pending.values()) fail(new Error(reason));
    pending.clear();
    unobservable(reason);
  };
  ws.addEventListener("message", (ev) => {
    const msg = JSON.parse(ev.data);
    if (msg.id !== undefined && pending.has(msg.id)) {
      const { ok, fail } = pending.get(msg.id);
      pending.delete(msg.id);
      if (msg.error) fail(new Error(`${msg.error.message} (${msg.error.code})`));
      else ok(msg.result);
    } else if (msg.method) {
      for (const l of listeners) l(msg);
    }
  });
  ws.addEventListener("close", () => dead("CDP connection closed"));
  ws.addEventListener("error", () => dead("CDP connection error"));
  const send = (method, params = {}, sessionId = undefined) =>
    new Promise((ok, fail) => {
      nextId += 1;
      const id = nextId;
      const timer = setTimeout(() => {
        pending.delete(id);
        fail(new Error(`CDP ${method} timed out after ${CDP_TIMEOUT_MS} ms`));
      }, CDP_TIMEOUT_MS);
      pending.set(id, {
        ok: (v) => {
          clearTimeout(timer);
          ok(v);
        },
        fail: (e) => {
          clearTimeout(timer);
          fail(e);
        },
      });
      ws.send(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }));
    });
  const opened = new Promise((ok) => ws.addEventListener("open", () => ok()));
  return { opened, send, on: (l) => listeners.add(l), off: (l) => listeners.delete(l) };
}

async function observe(cdp, origin, url, isXml) {
  const problems = [];
  const probe = `${origin}/favicon.ico`;
  const { browserContextId } = await cdp.send("Target.createBrowserContext", { disposeOnDetach: true });
  const { targetId } = await cdp.send("Target.createTarget", { url: "about:blank", browserContextId });
  const { sessionId } = await cdp.send("Target.attachToTarget", { targetId, flatten: true });
  const contexts = new Map(); // executionContextId -> auxData
  // The navigation this function starts, from Page.navigate's reply. Commit
  // and load events can arrive before that reply, so both are recorded by
  // loaderId and matched once the reply names it.
  let navLoaderId = "";
  let loaded = false;
  const committedLoaders = new Set();
  const loadedLoaders = new Set();
  let resolveLoad = () => {};
  const loadFired = new Promise((ok) => {
    resolveLoad = ok;
  });
  const onEvent = (msg) => {
    const p = msg.params ?? {};
    // Lifecycle events that make the observation incomplete: exit 2.
    if (msg.method === "Target.targetCrashed" && p.targetId === targetId) unobservable(`renderer crashed (${url})`);
    if (msg.method === "Target.detachedFromTarget" && p.sessionId === sessionId) unobservable(`target detached (${url})`);
    if (msg.sessionId !== sessionId) return;
    switch (msg.method) {
      case "Inspector.targetCrashed":
        unobservable(`renderer crashed (${url})`);
        break;
      case "Inspector.detached":
        unobservable(`inspector detached: ${p.reason} (${url})`);
        break;
      case "Page.lifecycleEvent":
        // Only the main frame's own load counts; a page target's main frame
        // id is its target id.
        if (p.name === "load" && p.frameId === targetId) {
          loadedLoaders.add(p.loaderId);
          if (navLoaderId && p.loaderId === navLoaderId) resolveLoad();
        }
        break;
      case "Runtime.executionContextCreated":
        contexts.set(p.context.id, p.context.auxData ?? {});
        break;
      case "Debugger.scriptParsed": {
        const aux = contexts.get(p.executionContextId);
        const viewer = isXml && aux !== undefined && aux.type === "isolated" && aux.isDefault === false;
        if (!viewer) problems.push(`script parsed: ${p.url || "(inline)"} in context ${p.executionContextId}`);
        break;
      }
      case "Runtime.consoleAPICalled":
        problems.push(`console.${p.type}: ${(p.args ?? []).map((a) => a.value ?? a.description).join(" ")}`);
        break;
      case "Runtime.exceptionThrown":
        problems.push(`exception: ${p.exceptionDetails.text}`);
        break;
      case "Log.entryAdded":
        if (p.entry.url !== probe) problems.push(`log ${p.entry.level}: ${p.entry.text}`);
        break;
      case "Network.requestWillBeSent": {
        let reqOrigin = "";
        try {
          reqOrigin = new URL(p.request.url).origin;
        } catch {
          reqOrigin = "";
        }
        const viewerIcon = (isXml && XML_VIEWER_ICONS.has(p.request.url)) || (!isXml && isMediaControlsIcon(p.request.url));
        if (reqOrigin !== origin && !viewerIcon) {
          problems.push(`request to another origin: ${p.request.url.slice(0, 160)}`);
        }
        break;
      }
      case "Network.responseReceived":
        if (p.response.url.startsWith(origin) && p.response.status >= 400 && p.response.url !== probe) {
          problems.push(`HTTP ${p.response.status}: ${p.response.url}`);
        }
        break;
      case "Fetch.requestPaused": {
        if (FAULTS.has("hang") && p.request.url !== url) break; // never answered
        const allowed = p.request.url.startsWith(origin + "/");
        const method = allowed ? "Fetch.continueRequest" : "Fetch.failRequest";
        const params = allowed ? { requestId: p.requestId } : { requestId: p.requestId, errorReason: "BlockedByClient" };
        // A request that was already cancelled cannot be continued; that is fine.
        cdp.send(method, params, sessionId).catch(() => {});
        break;
      }
      case "Page.frameNavigated":
        if (!p.frame.parentId) {
          if (loaded) problems.push(`navigated away to ${p.frame.url}`);
          committedLoaders.add(p.frame.loaderId);
        }
        break;
      case "Page.frameRequestedNavigation":
      case "Page.frameScheduledNavigation":
        if (loaded) problems.push(`navigation requested to ${p.url}`);
        break;
      default:
        break;
    }
  };
  cdp.on(onEvent);
  let loadTimer = null;
  try {
    for (const domain of ["Inspector", "Page", "Runtime", "Debugger", "Network", "Log"]) {
      await cdp.send(`${domain}.enable`, {}, sessionId);
    }
    await cdp.send("Page.setLifecycleEventsEnabled", { enabled: true }, sessionId);
    await cdp.send("Fetch.enable", { patterns: [{ urlPattern: "*" }] }, sessionId);
    const nav = await cdp.send("Page.navigate", { url }, sessionId);
    if (nav.errorText) problems.push(`navigation failed: ${nav.errorText}`);
    if (!nav.loaderId) throw new Unobservable(`navigation started no document (${url})`);
    navLoaderId = nav.loaderId;
    if (loadedLoaders.has(navLoaderId)) resolveLoad();
    await new Promise((ok, fail) => {
      loadTimer = setTimeout(
        () => fail(new Unobservable(`load event did not fire within ${LOAD_TIMEOUT_MS} ms (${url})`)),
        LOAD_TIMEOUT_MS,
      );
      loadFired.then(ok);
    });
    loaded = true;
    if (FAULTS.has("renderer")) await cdp.send("Page.crash", {}, sessionId).catch(() => {});
    if (FAULTS.has("browser")) chrome.proc.kill("SIGKILL");
    await new Promise((ok) => setTimeout(ok, SETTLE_MS));
    if (!committedLoaders.has(navLoaderId)) throw new Unobservable(`document never committed (${url})`);
  } finally {
    clearTimeout(loadTimer);
    cdp.off(onEvent);
  }
  await cdp.send("Target.closeTarget", { targetId });
  await cdp.send("Target.disposeBrowserContext", { browserContextId });
  return problems;
}

async function main() {
  const [chromePath, ...roots] = process.argv.slice(2);
  if (!chromePath || roots.length === 0) {
    console.error("usage: site-observe.mjs <chrome-path> <site-root>...");
    process.exit(64);
  }
  if (typeof WebSocket !== "function") throw new Unobservable("this Node has no global WebSocket (needs the pinned Node 24)");
  const wsUrl = await launchChrome(chromePath);
  const cdp = connect(wsUrl);
  await cdp.opened;
  // Browser-level target events (crash, detach) arrive on the root session.
  await cdp.send("Target.setDiscoverTargets", { discover: true });
  let failed = 0;
  let observed = 0;
  for (const rootArg of roots) {
    const root = resolve(rootArg);
    const server = await serve(root);
    const origin = `http://127.0.0.1:${server.address().port}`;
    for (const file of (await walk(root)).sort()) {
      if (!DOC_EXTS.has(extname(file).toLowerCase())) continue;
      const rel = relative(root, file).split(sep).map(encodeURIComponent).join("/");
      const isXml = extname(file).toLowerCase() === ".xml";
      const problems = await observe(cdp, origin, `${origin}/${rel}`, isXml);
      observed += 1;
      for (const p of problems) console.error(`site-observe: ${rootArg}/${relative(root, file)}: ${p}`);
      if (problems.length > 0) failed += 1;
    }
    servers.delete(server);
    server.closeAllConnections?.();
    server.close();
  }
  clearTimeout(runTimer);
  if (observed === 0) throw new Unobservable("no documents found");
  console.log(`site-observe: ${observed} documents fully observed in Chrome, ${failed} with findings`);
  finish(failed > 0 ? 1 : 0);
}

main().catch((err) => {
  if (err instanceof Unobservable) unobservable(err.message);
  else internalError(err);
});
