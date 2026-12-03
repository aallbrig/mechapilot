---
name: demo-capture
description: Record the Marketing Site's gameplay demo from the real Web build of Mecha Fighter (task site:demo) - the hero clip (WebM and MP4), its poster, the gallery stills and the social card - and commit them. Use when asked to record a demo, trailer, gameplay clip or video, or fresh screenshots for the site, or after any change a player can see (art, HUD, effects, Levels) so the site shows the game as it is.
---

# Demo capture

The site shows only what the game really looks like. Every clip and still on it comes from `task site:demo`, never from hand-made art or an editor screenshot.

## Steps

1. **Record.** Run `task site:demo` on a machine with a GPU (macOS uses ANGLE's Metal backend), `ffmpeg` and `cwebp` (`brew install ffmpeg webp`). It exports the Web build, plays it in headless Chromium, and writes:
   - `site/static/media/demo.webm`, `demo.mp4`, `demo-poster.webp` and `shot-<n>.webp`
   - `site/static/og-image.png`, the social card.
   - It refuses to run under CI, and it fails if the page drew under 30 fps or any file is over its byte budget.
   - Done when it prints `clip from <t> s` and every file's size is under its budget.
2. **Review.** Look at `build/site-demo/clip-sheet.png` (the clip, one frame a second), `poster.png` and `shot-*.png`.
   - Reject a take that shows a menu, a tutorial tip, a Developer-mode badge, an empty sky or a grey lost-life screen. Then rerun step 1, because each take meets different enemies.
   - If takes keep failing the same way, change the input in `scripts/site-demo/program.mjs` (`FLIGHT`, `CLIP_SECONDS`, `STILL_COUNT`), not the picker.
   - Done when the clip shows a fight and each still shows the mech in action.
3. **Check the alt text.** The gallery's `alt` text and the hero caption in `site/data/home.yaml` and `site/layouts/home.html` must still describe what the new frames show. Update them if the program now flies a different Level.
4. **Verify and ship.** Run `task site` (html-validate, Chrome observation, links and the Lighthouse budgets). Commit the media with the change that made it necessary, and put the poster or a still in the PR body as evidence.

## How it works

- `scripts/site-demo/record.mjs` plays like a returning player: it turns Tutorial hints off in Settings, reloads, clicks the canvas, presses Enter on Play, then holds the `FLIGHT` keys.
  - The browser's MediaRecorder records the canvas, so the clip is the game's own frames.
  - No Developer mode and no test hooks are used.
- `scripts/site-demo/pick` reads every frame's saturation and motion from ffmpeg. It chooses the liveliest `CLIP_SECONDS` stretch that contains no lost life (the game greys out when the player loses one), and the liveliest stills away from it. The clip's first frame is the poster.
- The web build takes no seed, so the input repeats exactly but the enemies do not. Compare takes by their contact sheets, not frame by frame.

## Rules

- Rerun it after any visible change to the game: art, HUD, effects, skies, Levels or the Title.
- Never commit media that did not come from `task site:demo`. Never raise a byte budget in `scripts/site-demo/capture` to make a take fit: shorten `CLIP_SECONDS` instead.
- The hero video is click-to-play with native controls. html-validate's `no-autoplay` rule (accessibility) forbids autoplay; keep it that way.
- New media files need a row in `CREDITS.md` with a blank License cell: the owner has not chosen a license for their own work, and only the owner may.
