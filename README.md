## Mecha Pilot

Time pilot + Daigaiku + UN squadron

### Play the Game
#### [Play the game in QA environment](https://aallbrig.github.io/mechapilot/game/)
![QR code for QA environment](./media/qa-env-qr.png)

## (alpha) [Play the game in production (https://mechafighter.com)](https://mechafighter.com)
![QR code for production website  environment](./media/prod-website.png)

## Development

Run `task setup` once, then `task --list` for every target. `task ci` is the full gate (see `AGENTS.md`), and `task dev` starts the tmux dev session.

### LAN Preview

`task lan:up` serves the sites over HTTPS to phones and other devices on your local network. nginx runs in Docker Compose (`compose.yaml`, image pinned by digest), so you need Docker: Docker Desktop on macOS, or Docker Engine with the compose plugin on Linux. Without Docker, the tasks stop and say why.

| Path | What it serves |
| --- | --- |
| `/` | An index that links the two sites; its footer names the commit the preview was built from (also at `/commit.txt`) |
| `/current/` | The legacy site, as it is in production today (the 2022 Unity WebGL build on the `github-pages` branch, read straight from git) |
| `/new/` | The Marketing Site, built with `baseURL` `/new/` |
| `/new/game/` | The Godot web export (`lan:build` runs `task godot:export:web`), or a placeholder where that task is missing |

- `task lan:up` assembles `build/lan/www/` (`task lan:build`), creates or reuses the self-signed certificate in `build/lan-tls/` (`scripts/dev/lan-cert`), starts nginx and prints the URLs.
- `task lan:url` prints the URLs again, and `task lan:down` stops nginx.
- The certificate names `localhost` and your current LAN IP. It is regenerated when the IP changes or when it has fewer than 30 days left. Each device asks you to accept it once. HTTPS gives the game the secure context it needs.
- nginx listens on port 8471 on `127.0.0.1` and on your LAN IP only. Set `MECHAFIGHTER_LAN_PORT` to use another port. If the default route is a VPN, set `MECHAFIGHTER_LAN_IP` to your LAN address.
- In `task dev`, the `serve` window's `lan` pane runs `task lan:follow`, which serves `origin/main` and follows it. While Docker is unavailable, the pane says why and waits.
- `task lan:follow` fetches `origin/main` with git every 2 minutes (`MECHAFIGHTER_LAN_FOLLOW_SECONDS`, never less than 120), never through the GitHub API. When `main` moves, it builds that commit in its own worktree beside your checkout (`<checkout>.lan-follow`, or `MECHAFIGHTER_LAN_WORKTREE`), so your checkout is never touched. nginx runs that worktree's `compose.yaml` and `docker/lan/nginx.conf`, so config changes on `main` reach the preview; when they change, nginx restarts once (a brief outage). The new tree replaces the old one with two directory renames, and nginx serves the previous tree for the instant between them, so the phone never sees an error. A failed build is logged and the last good build keeps serving. That commit is not retried until `main` moves again. The pane's log, and its tmux title, name the commit being served.
