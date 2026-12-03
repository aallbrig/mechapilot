class_name FeelMetrics
extends RefCounted
## What one feel Run (#140) measured: one Level, one seed. Every metric is in
## game seconds (the physics clock), and a metric the Run could not measure
## (no Boss Warning, no shot kill, ...) is absent rather than zero.
## godot/tests/feel/bands.json holds the band for each id in IDS.

## Every metric the recorder measures, in report order.
const IDS: Array[StringName] = [
	&"dead_air_share",
	&"dead_air_longest_s",
	&"first_contact_s",
	&"enemies_on_screen_p50",
	&"hostile_shots_on_screen_p50",
	&"kills_per_min",
	&"shots_per_kill",
	&"close_calls_per_min",
	&"damage_events_per_min",
	&"skirmish_s",
	&"boss_fight_s",
	&"gauge_flat_longest_s",
	&"kinds_seen_by_half",
	&"untelegraphed_hits",
	# The calm camera and the boss in view (#174). The feel Runs leave these
	# unmeasured; tests/support/calm_camera_run.gd measures them.
	&"camera_shake_view_share_p90",
	&"boss_under_hud_share",
]
## How the Run ended, as the report spells it.
const OUTCOME_CLEARED: String = "cleared"
const OUTCOME_GAME_OVER: String = "game_over"
const OUTCOME_SKIPPED: String = "skipped"
const OUTCOME_TIMEOUT: String = "timeout"
const OUTCOME_PLAYING: String = "playing"
## The largest seed a report row may carry.
const MAX_SEED: int = 2147483647

var level: int = 0
var rng_seed: int = -1
var outcome: String = OUTCOME_PLAYING
## The Level's roster (enemy kind ids), for kinds_seen_by_half.
var roster: Array[StringName] = []
var _values: Dictionary[StringName, float] = {}


## True when the Run measured `id`.
func has(id: StringName) -> bool:
	return _values.has(id)


## The value of `id`, or NAN when the Run did not measure it.
func value(id: StringName) -> float:
	return _values[id] if _values.has(id) else NAN


## Sets `id` (one of IDS) to `amount`.
func put(id: StringName, amount: float) -> void:
	if not IDS.has(id):
		push_error("FeelMetrics: unknown metric %s" % id)
		return
	_values[id] = amount


## The Run as one report row (JSON-shaped): unmeasured metrics are null.
func to_row() -> Dictionary:
	var metrics: Dictionary = {}
	for id: StringName in IDS:
		metrics[String(id)] = null
		if _values.has(id):
			metrics[String(id)] = _values[id]
	var kinds: Array[String] = []
	for kind: StringName in roster:
		kinds.append(String(kind))
	return {
		"level": level,
		"seed": rng_seed,
		"outcome": outcome,
		"roster": kinds,
		"metrics": metrics,
	}


## A row read back from to_row()'s shape (report fixtures). Null when malformed.
static func from_row(row: Dictionary) -> FeelMetrics:
	var reader: DataReader = DataReader.new()
	var run: FeelMetrics = FeelMetrics.new()
	run.level = reader.integer(row, "level", "row", 1, 99)
	run.rng_seed = reader.integer(row, "seed", "row", -1, MAX_SEED)
	run.outcome = reader.text(row, "outcome", "row")
	var kinds: Array = reader.list(row, "roster", "row")
	for i: int in kinds.size():
		run.roster.append(StringName(reader.text({"v": kinds[i]}, "v", "row.roster")))
	var metrics: Dictionary = reader.object(row, "metrics", "row")
	for id: StringName in IDS:
		var key: String = String(id)
		if metrics.has(key) and metrics[key] != null:
			run.put(id, reader.number(metrics, key, "row.metrics", -INF, INF))
	if not reader.is_ok():
		return null
	return run
