# Building the feel collector

Read this only when `task game:feel` does not exist yet. The collector is ordinary repo code under the gates: GdUnit4 or a headless script, ShellCheck, JSON Schema, the merge gate.

## Shape

- **The recorder** is a `FeelRecorder` (RefCounted) in `godot/tests/feel/`. It only listens to the Events bus and samples the scene once per physics tick. It never announces events and never calls the rules (the same contract as `godot/ui/dev/dev_telemetry.gd`).
- **Where its data comes from:**
  - The on-screen counts come from the gameplay camera's frustum: `Camera3D.is_position_in_frustum`.
  - Close calls come from each enemy projectile's and body's closest approach to the mech.
  - Telegraph timing comes from the telegraph events already on the bus.
- **The driver** is a headless runner. It loads `main.tscn` with in-memory stores, seeds the rng, and drives the existing `Autopilot` in FIGHT mode through each Level and its boss. It reuses `godot/tests/test_playthrough.gd`'s setup: `TIME_FACTOR`, the 60 Hz fixed step and the memory stores. The Level comes from `DevCommands` level selection, so every Level is played from a fresh start.
- **What it writes:** `build/feel/report.json`, validated against `schemas/feel-report.schema.json`. It holds one row per Level per seed, the aggregate (median and spread across seeds), and a verdict per metric against [BANDS.md](BANDS.md). The bands move into a schema-validated `godot/tests/feel/bands.json`; make that file the single source and change BANDS.md to a pointer to it.
- **Seeds:** use at least 5 per Level and record them in the report.

## Gates

- **A test per metric.** It drives the recorder from a scripted stand-in scene with known answers, for example: 3 enemies on screen for 2 s, then none for 1 s, gives a `dead_air_longest_s` of 1.0. Without this, every number in the report is unproven.
- **`task game:feel`** runs locally and refuses CI, as the readability capture does. CI runs only the recorder's unit tests, because a full feel run is minutes long and not part of the merge gate.
- **No tuning in this PR.** The collector lands measuring the current game, unchanged. The first report goes in the PR body as the baseline.
