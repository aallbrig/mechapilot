# Feel bands

The target bands live in [`godot/tests/feel/bands.json`](../../../godot/tests/feel/bands.json), the single source: `FeelBands` judges every report and every pacing test against it, and `schemas/feel-bands.schema.json` validates it in `task lint`. Each band names a metric, its definition and any of `min`, `max`, `min_by_level` (one minimum per Level) and `min_roster_share`.

Read the file for the values; do not copy them here. `kills_per_min`, `skirmish_s` and each Level's Boss Gauge threshold are coupled: retuning one moves the others, so retune them together.

Bands only tighten. Loosening one (removing a band or a bound, lowering a minimum, raising a maximum) fails `task lint` (`scripts/checks/feel-bands`, compared against `origin/main`) unless a commit on the branch carries `band-loosen: <metric> <reason>`. Reviewers judge the reason, and the owner's feedback is the only accepted one.
