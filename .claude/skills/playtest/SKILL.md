---
name: playtest
description: Play the real Web build of Mecha Fighter in headless Chromium with scripted input and capture what a player sees, as a labelled contact sheet of frames, a video and the console log. Use when asked to watch, look at, screenshot or playtest the game, or to see a visual or gameplay change in the shipped build rather than in unit tests.
---

# Playtest

You cannot judge a game you have not seen. A **playtest** runs the exported Web build, the same bytes the QA site serves, in headless Chromium through Playwright. It drives a **scenario** with real key and pointer input and keeps evidence: frames at named moments, a video and the console.

## Steps

1. **Export.** Run `task godot:export:web`, which builds `build/web`. Skip it only when `build/web` was exported from the commit under test.
2. **Play.** Run `task game:playtest -- <scenario>`, which writes everything to `build/playtest/<scenario>/`:
   - `sheet.png`, a contact sheet of every captured frame labelled with its moment and time;
   - `video.webm`;
   - `console.log`;
   - `moments.json`, with each frame's name, time and the game's markers.

   If the task does not exist yet, build it first; see [Tooling](#tooling).
3. **Look.** Open `sheet.png` with the Read tool and go through it frame by frame. Name what a first-time player would see, read, miss or misread in each one: the threats, the player's own position, the HUD, the prompts. Name everything that looks unfinished, such as a placeholder, a clipped label, a pop or an empty sky. Done when every frame has an observation. The scenario passing is not the result.
4. **Report.** Send `sheet.png` to the user. Put each observation next to the frame it comes from. Feed sustained problems to the `game-design` skill, and pacing questions to `game-feel`. Done when the sheet is sent and every observation is either reported or handed on.

## Scenarios

They are defined in `tests/e2e/playtest/scenarios.mjs`. Each one is a list of steps (press, hold, wait for a marker, capture).

| Scenario | What it covers |
| --- | --- |
| `first-minute` | Boot, Title, the first 60 s of Level 1 in play, one capture every 5 s |
| `every-level` | Turns on Developer mode, then for each Level: the Skirmish, the Boss Warning and the boss fight |
| `game-over` | A Run that loses every life, then the Game Over and initials entry, and the Scoreboard |
| `touch` | `first-minute` on a phone portrait viewport with touch input |

To capture a new question, add a scenario. Don't tune an existing one, because each scenario is a fixed reference you can compare across commits.

## Tooling

`task game:playtest` builds on the web smoke test (`tests/e2e/web-smoke.mjs`), with the same server, pinned Playwright and failure rules:

- **Video:** Playwright's `recordVideo`.
- **Frames:** `page.screenshot` of the canvas at each capture step.
- **Contact sheet:** Chromium itself renders it. The script writes a local HTML grid of the frames with their labels and screenshots it, so no image tools are added.
- **Level jumps:** the `every-level` scenario uses the Developer console's own commands (#116). It has no test-only hooks in the game.
- **CI:** the task runs locally only, and refuses when `CI` or `GITHUB_ACTIONS` is set, as `scripts/infra` does.
