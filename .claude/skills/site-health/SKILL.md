---
name: site-health
description: Crawl the Marketing Site from a base URL (local hugo server, a local build, the QA Environment or Production) in headless Chromium and list every console error, failed or 4xx/5xx request, broken link or anchor, and a Play link whose game does not boot. Use when asked to check the site for errors, broken links or failed requests, or whether the Play link works.
---

# Site health

One crawler, `scripts/site-health` (rules in `tests/e2e/site-health.mjs`), run through `task site:health`. It answers "is anything on the site broken?". For scores (Lighthouse, accessibility, headers, TLS) use the `website-evaluation` skill instead.

## Steps

1. **Pick the target.**

   | Target | Command |
   | --- | --- |
   | Dev server (`task site:serve` or the dev session) | `task site:health -- http://localhost:1313/` |
   | Local builds, offline (what `task ci` runs) | `task pages:build`, then `task site:health:build` |
   | QA Environment | `task site:health -- --external https://aallbrig.github.io/mechapilot/` |
   | Production | `task site:health -- --external https://mechafighter.com/` |

   `--external` also checks links to other origins. Leave it off when the question is only about the site itself.

2. **Run it.** Exit 0 is healthy. Exit 1 prints each page followed by its problems. Exit 2 means the crawl could not run (the target is unreachable or the browser failed), so say that and stop. Exit 3 means you are under `CI`, where only loopback targets without `--external` run.

3. **Fix or file.**
   - Local: fix the source in `site/`. Never exempt a link.
   - QA or Production: look for an open issue first (`gh issue list --state open --search "<url> in:body"`). Otherwise file one labelled `ready-for-agent`. Quote the page, the problem line and the command, and end each acceptance criterion with a check reference.

   External links that timed out twice are listed apart. They are not failures, so re-run before filing.

## Gotchas

- The game is the target of the home page's schema.org `PlayAction`. It must not be a page of the site itself, the home page must link to it visibly, and every visible "Play ..." link must go to it. On `hugo server` the game is `build/web`, served at `/game/` by `site/config/development/hugo.toml` (output in `build/site-dev/`, which `task site:build` leaves alone). "no game here" means you need `task godot:export:web` and then a restart of the server.
- URLs under the page's canonical URL are checked against the target. A local build therefore checks its own absolute links (sitemap, `og:image`) without the network.
- Production's game lives on another origin, so it is booted only with `--external`.
