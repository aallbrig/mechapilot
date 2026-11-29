class_name FeelReport
extends RefCounted
## The feel report (#140): every Run as a row, then per Level the median and
## the spread (min and max) of each metric across its seeds, with the median's
## verdict against FeelBands. Its shape is schemas/feel-report.schema.json;
## scripts/game-feel validates it there before writing build/feel/report.json.

const FORMAT: String = "mechapilot-feel-report/1"
const BANDS_FILE: String = "godot/tests/feel/bands.json"
const CLOCK: String = "game seconds, 60 Hz physics step"


## The report of `runs`, judged against `bands`, as JSON-shaped data.
static func build(runs: Array[FeelMetrics], bands: FeelBands) -> Dictionary:
	var rows: Array = []
	var seeds: Array[int] = []
	var by_level: Dictionary[int, Array] = {}
	for run: FeelMetrics in runs:
		rows.append(run.to_row())
		if not seeds.has(run.rng_seed):
			seeds.append(run.rng_seed)
		if not by_level.has(run.level):
			by_level[run.level] = []
		by_level[run.level].append(run)
	seeds.sort()
	var levels: Array[int] = by_level.keys()
	levels.sort()
	var summaries: Array = []
	for level: int in levels:
		var level_runs: Array[FeelMetrics] = []
		level_runs.assign(by_level[level])
		summaries.append(_summary(level, level_runs, bands))
	return {
		"format": FORMAT,
		"bands_file": BANDS_FILE,
		"clock": CLOCK,
		"seeds": seeds,
		"runs": rows,
		"levels": summaries,
	}


## The median of `values` (the mean of the middle two for an even count); NAN when empty.
static func median(values: Array[float]) -> float:
	if values.is_empty():
		return NAN
	var sorted: Array[float] = values.duplicate()
	sorted.sort()
	var middle: int = sorted.size() >> 1
	if sorted.size() % 2 == 1:
		return sorted[middle]
	return (sorted[middle - 1] + sorted[middle]) * 0.5


static func _summary(level: int, runs: Array[FeelMetrics], bands: FeelBands) -> Dictionary:
	var roster: Array[StringName] = runs[0].roster
	var cleared: int = 0
	for run: FeelMetrics in runs:
		if run.outcome == FeelMetrics.OUTCOME_CLEARED:
			cleared += 1
	var metrics: Dictionary = {}
	for id: StringName in bands.metrics():
		var values: Array[float] = []
		for run: FeelMetrics in runs:
			if run.has(id):
				values.append(run.value(id))
		var middle: float = median(values)
		metrics[String(id)] = {
			"median": _json_number(middle),
			"min": _json_number(_extreme(values, false)),
			"max": _json_number(_extreme(values, true)),
			"measured": values.size(),
			"band": bands.describe(id, level, roster.size()),
			"verdict": bands.judge(id, level, middle, roster.size()),
		}
	var kinds: Array[String] = []
	for kind: StringName in roster:
		kinds.append(String(kind))
	return {
		"level": level,
		"runs": runs.size(),
		"cleared": cleared,
		"roster": kinds,
		"metrics": metrics,
	}


## A number for JSON, or null for NAN (not measured).
static func _json_number(value: float) -> Variant:
	if is_nan(value):
		return null
	return value


## The largest (or smallest) of `values`; NAN when empty.
static func _extreme(values: Array[float], largest: bool) -> float:
	var out: float = NAN
	for value: float in values:
		if is_nan(out) or (value > out if largest else value < out):
			out = value
	return out
