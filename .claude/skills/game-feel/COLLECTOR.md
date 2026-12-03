# The feel collector

`task game:feel` exists (#140). Read this to change or extend it; it is ordinary repo code under the gates.

## Shape

- **The recorder** is `FeelRecorder` (`godot/tests/feel/feel_recorder.gd`, RefCounted). It only listens to the Events bus and takes one `FeelFrame` per physics tick, which `FeelProbe` builds from the scene: every enemy, the boss and every hostile projectile, with its gap to the mech. It never announces and never calls the rules (the contract of `godot/ui/dev/dev_telemetry.gd`).
- **Where its data comes from:**
  - On-screen counts: the gameplay camera's frustum (`Camera3D.is_position_in_frustum`), in the shipped 1280x720 landscape view (`FeelRun.VIEW_SIZE`), whatever the root window is.
  - Close calls: each hostile's gap to the mech, surface to surface, per tick.
  - Telegraphs: the bus (`enemy.enemy_telegraph_started`, `boss.boss_telegraph_started`), never the nodes.
- **One Run** is `FeelRun`: `main.tscn` with in-memory stores, a seed and `Main.start_level`, so every Level is played from a fresh Run that starts there. The `Autopilot` flies it in FIGHT mode through real input. It sets `Main.fixed_frames`, so hit-stop and slow-mo count frames instead of the wall clock. GdUnit tests use it under `FeelRun.TIME_FACTOR` (`scene_runner(run.build())`, then `await run.play()`). Their frames follow the wall clock, so a GdUnit pacing test judges bands, never exact values.
- **The driver** is `FeelCollect` (`feel_collect.tscn`), which plays every Level with every seed in `FeelCollect.SEEDS`. `scripts/game-feel` runs it headless at `--fixed-fps 60`, validates the report against `schemas/feel-report.schema.json`, writes `build/feel/report.json` and prints the table. The report holds one row per Level per seed and, per Level, each metric's median, min, max and verdict.
- **Determinism.** Under `scripts/game-feel` a seed replays exactly: `scripts/game-feel repeat` plays Level 3 with seed 8484 twice, and `test_feel_run_is_deterministic` requires both Runs to be identical.
- **Alive mode** (#142): `scripts/game-feel alive` (`task game:feel:alive`, `feel_alive.tscn`) plays the same collection with `Main.keep_alive`, the ledger's developer invulnerability: hits land and are counted but do no damage. The Autopilot never dodges, so this measures every Level's Skirmish and boss past its survival. Pacing tests use the same switch (`FeelRun.keep_alive`).
- **Human mode** (#142): `scripts/game-feel human` (`task game:feel:human`, `feel_human.tscn`) is alive mode with the Autopilot at a human rate (`FeelRun.human`, `Autopilot.human()`): it re-picks its target every `HUMAN_REACT_S`, aims without lead and off by a Gaussian `HUMAN_AIM_ERROR_DEG`, and fires `HUMAN_FIRE_DUTY` of the time, which lands `kills_per_min` in its band. The Skirmish-length bands judge this pilot; the full-skill Autopilot (collect and alive) is the expert bound. It writes `build/feel/human-report.json`.
- **The bands** are `godot/tests/feel/bands.json` (see [BANDS.md](BANDS.md)).

## Gates

- **A test per metric** in `godot/tests/feel/test_feel_recorder.gd`, driven by scripted frames with known answers. A new metric needs one, a band and a schema entry.
- **`task game:feel` is local only** and refuses CI. CI runs the recorder's unit tests and `tests/shell/test_game_feel`, which builds a report from `fixture_runs.json` through the real Godot and validates it.
- **Bands only tighten**: `scripts/checks/feel-bands` (see [BANDS.md](BANDS.md)).
