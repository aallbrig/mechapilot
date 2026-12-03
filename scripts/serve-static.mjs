// A minimal static file server for build/ (the web export and, later, the sites).
// It sets the MIME types Godot's web export needs (application/wasm enables
// streaming compilation) and never serves a path outside its root.
//
// Usage: node scripts/serve-static.mjs <dir> [port]   (port 0 picks a free one)
import { createServer } from "node:http";
import { readFile, stat } from "node:fs/promises";
import { extname, join, resolve, sep } from "node:path";
import { pathToFileURL } from "node:url";

const TYPES = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".mjs": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json",
  ".wasm": "application/wasm",
  ".pck": "application/octet-stream",
  ".png": "image/png",
  ".svg": "image/svg+xml",
  ".ico": "image/x-icon",
  ".txt": "text/plain; charset=utf-8",
  ".xml": "application/xml; charset=utf-8",
  ".webp": "image/webp",
  ".avif": "image/avif",
  ".webm": "video/webm",
  ".mp4": "video/mp4",
  ".webmanifest": "application/manifest+json",
};

/**
 * Start serving `dir` on 127.0.0.1:`port`; resolves to { server, url }.
 * `headers` are added to every response (the smoke test sends the Game Site's CSP).
 * `mount` is the URL path `dir` is served at (default "/"); anything outside
 * it is a 404, so a Pages build can be served at /mechapilot/ as on QA.
 */
export function serveStatic(dir, port = 0, headers = {}, mount = "/") {
  const root = resolve(dir);
  const segments = mount.split("/").slice(1, -1);
  if (!/^\/([A-Za-z0-9._-]+\/)*$/.test(mount) || segments.some((seg) => seg === "." || seg === "..")) {
    throw new Error(`mount must look like /a/b/ (no . or .. segments), not ${mount}`);
  }
  const server = createServer(async (req, res) => {
    try {
      const pathname = new URL(req.url ?? "/", "http://x").pathname;
      // The mount without its trailing slash redirects, as Pages does.
      if (mount !== "/" && pathname === mount.slice(0, -1)) {
        res.writeHead(301, { Location: mount }).end();
        return;
      }
      if (!pathname.startsWith(mount)) {
        res.writeHead(404).end("not found");
        return;
      }
      const path = decodeURIComponent(pathname.slice(mount.length - 1));
      let file = resolve(join(root, path));
      if (file !== root && !file.startsWith(root + sep)) {
        res.writeHead(403).end("forbidden");
        return;
      }
      const info = await stat(file).catch(() => null);
      if (info?.isDirectory()) {
        // As GitHub Pages and S3 do: a directory URL needs its trailing slash.
        if (!pathname.endsWith("/")) {
          // One leading slash: "//host/dir" must not become an off-site redirect.
          res.writeHead(301, { Location: `${pathname.replace(/^\/+/, "/")}/` }).end();
          return;
        }
        file = join(file, "index.html");
      }
      const body = await readFile(file);
      res.writeHead(200, {
        "Content-Type": TYPES[extname(file).toLowerCase()] ?? "application/octet-stream",
        "Cache-Control": "no-store",
        ...headers,
      });
      res.end(body);
    } catch {
      res.writeHead(404).end("not found");
    }
  });
  return new Promise((done, fail) => {
    server.once("error", fail);
    server.listen(port, "127.0.0.1", () => {
      const address = server.address();
      done({ server, url: `http://127.0.0.1:${address.port}${mount}` });
    });
  });
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  const [dir = "build", port = "8060"] = process.argv.slice(2);
  const { url } = await serveStatic(dir, Number(port));
  console.log(`serving ${resolve(dir)} at ${url} (Ctrl-C to stop)`);
}
