---
name: game-feel
description: Measured pacing audit of Mecha Fighter. Seeded autopilot Runs report dead air, enemies on screen, kills per minute, close calls, damage taken, Level and boss durations and the Boss Gauge curve, scored against arcade target bands. Use when asked whether the game is fun, boring, too slow, too easy or too hard, or to prove a gameplay or tuning change moved the numbers.
---

# Game feel

Measure first, then judge. A **feel report** comes from seeded autopilot Runs of the real `main.tscn`, which play only through real input (`godot/tests/support/autopilot.gd`). Every number and verdict you write comes from the report, never from reading code or guessing.

## Steps

1. **Collect.** Run `task game:feel`. It plays every Level with several seeds and writes `build/feel/report.json`, which holds per-Level metrics and a verdict per band.
   - If the task does not exist yet, building it is the work: follow [COLLECTOR.md](COLLECTOR.md), deliver it through the merge gate, then come back.
   - Done when every Level has a report row for every metric in [BANDS.md](BANDS.md).
   - The autopilot never dodges, so later Levels can end in Game Over before their Boss Warning and leave `skirmish_s` and `boss_fight_s` missing. For pacing, also run `task game:feel:alive` (the mech never loses Armor; hits are still counted) into `build/feel/alive-report.json`, and say which report each number comes from. The Skirmish-length and kill-rate bands describe a person: judge them from `task game:feel:human` (`build/feel/human-report.json`, the Autopilot at a human rate); the full-skill Autopilot is only the expert bound.
2. **Compare.**
   - For a change under test, collect on `origin/main` and on the branch with the same seeds, and diff the two reports.
   - Otherwise, compare against the last report in the newest merged PR body that carries one.
   - Done when every metric has a before, an after and a delta.
3. **Judge.** For each metric outside its band, name the player-facing symptom it explains, for example "dead air 14% in Level 1: the sky is empty between waves." Then name the data or code that drives it, such as the Level JSON field, the spawner constant or the enemy behaviour. Rank the findings by how much play time each one affects.
4. **Report.** Give a table of Level × metric with the value, the band and a verdict (`in`, `low`, `high`), the worst first, followed by the ranked findings. Hand them to the `game-design` skill when the question is what to build, not only what is wrong.

## Rules

- The autopilot is a skill floor, not a player. Read its numbers as relative: compare runs, and avoid absolute claims like "players kill 30 per minute".
- Use the same seeds (`FeelCollect.SEEDS`) and the same driver (`task game:feel`, headless at `--fixed-fps 60`) for every run in a comparison. A seed replays exactly there, so the same seed gives the same numbers. Across seeds, a delta smaller than the spread (each metric's `min` and `max` in the report) is noise; say so.
- `godot/tests/feel/bands.json` is the single source of the target bands ([BANDS.md](BANDS.md) explains it). Tighten a band freely. Never loosen one (remove a band or a bound, lower a minimum, raise a maximum) unless the owner asked for it: `task lint` refuses a loosening unless a branch commit carries `band-loosen: <metric> <reason>`, and the reason must be the owner's feedback. Record every band change in the PR that makes it.
- Pacing tests assert against the bands with `FeelRun` (one Level, one seed) and `FeelBands.judge()`. `FeelRun.keep_alive` keeps the mech's Armor and `FeelRun.stop_at_warning` ends the Run at the Boss Warning, for tests that judge only the Skirmish.
