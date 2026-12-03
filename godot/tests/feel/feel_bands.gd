class_name FeelBands
extends RefCounted
## The feel target bands (#140), read from godot/tests/feel/bands.json, the
## single source of the bands (schemas/feel-bands.schema.json validates it in
## `task lint`). Each band bounds one FeelMetrics id with any of: `min`, `max`,
## `min_by_level` (one minimum per Level, Level 1 first) and `min_roster_share`
## (at least this share of the Level's roster).
##
## judge() gives a value's verdict: "in", "low", "high", or "missing" when the
## Run did not measure it. Tests assert against it, for example:
##   assert_str(bands.judge(&"first_contact_s", 1, run.value(&"first_contact_s"))).is_equal("in")

const PATH: String = "res://tests/feel/bands.json"
const IN: String = "in"
const LOW: String = "low"
const HIGH: String = "high"
const MISSING: String = "missing"


## One metric's band.
class Band:
	extends RefCounted

	var metric: StringName = &""
	var definition: String = ""
	var low: float = -INF
	var high: float = INF
	var low_by_level: Array[float] = []
	var roster_share: float = -1.0


## Problems found while reading the bands file (empty when it is sound).
var errors: Array[String] = []
var _bands: Dictionary[StringName, Band] = {}


## The committed bands file.
static func committed() -> FeelBands:
	var bands: FeelBands = FeelBands.new()
	var file: FileAccess = FileAccess.open("res://tests/feel/bands.json", FileAccess.READ)
	if file == null:
		bands.errors.append("cannot read %s" % PATH)
		return bands
	bands.parse(file.get_as_text())
	return bands


## Reads bands from JSON text; problems go to `errors`.
func parse(text: String) -> void:
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary:
		errors.append("bands: not a JSON object")
		return
	var root: Dictionary = data
	var reader: DataReader = DataReader.new()
	var list: Array = reader.list(root, "bands", "bands")
	for i: int in list.size():
		var band: Band = _band(reader, reader.element(list, i, "bands"), "bands[%d]" % i)
		if band != null:
			_bands[band.metric] = band
	errors.append_array(reader.errors())
	for id: StringName in FeelMetrics.IDS:
		if not _bands.has(id):
			errors.append("bands: no band for %s" % id)


## The metric ids that have a band.
func metrics() -> Array[StringName]:
	var ids: Array[StringName] = []
	for id: StringName in FeelMetrics.IDS:
		if _bands.has(id):
			ids.append(id)
	return ids


## The verdict for `value` of `metric` in Level `level` (NAN: not measured).
## `roster_size` is the Level's roster, for a roster-share band.
func judge(metric: StringName, level: int, value: float, roster_size: int = 0) -> String:
	if not _bands.has(metric) or is_nan(value):
		return MISSING
	var band: Band = _bands[metric]
	var low: float = _low(band, level, roster_size)
	if value < low:
		return LOW
	if value > band.high:
		return HIGH
	return IN


## The band as text, for example "<= 2" or "20 to 45".
func describe(metric: StringName, level: int, roster_size: int = 0) -> String:
	if not _bands.has(metric):
		return "none"
	var band: Band = _bands[metric]
	var low: float = _low(band, level, roster_size)
	if is_inf(low) and is_inf(band.high):
		return "any"
	if is_inf(low):
		return "<= %s" % _number(band.high)
	if is_inf(band.high):
		return ">= %s" % _number(low)
	return "%s to %s" % [_number(low), _number(band.high)]


static func _low(band: Band, level: int, roster_size: int) -> float:
	var low: float = band.low
	if not band.low_by_level.is_empty():
		var index: int = clampi(level - 1, 0, band.low_by_level.size() - 1)
		low = maxf(low, band.low_by_level[index])
	if band.roster_share >= 0.0:
		low = maxf(low, ceilf(band.roster_share * roster_size))
	return low


static func _number(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(int(roundf(value)))
	return str(snappedf(value, 0.0001))


func _band(reader: DataReader, entry: Dictionary, path: String) -> Band:
	var metric: StringName = StringName(reader.text(entry, "metric", path))
	if not FeelMetrics.IDS.has(metric):
		reader.fail(path, "names no known metric")
		return null
	var band: Band = Band.new()
	band.metric = metric
	band.definition = reader.text(entry, "definition", path)
	if entry.has("min"):
		band.low = reader.number(entry, "min", path, -INF, INF)
	if entry.has("max"):
		band.high = reader.number(entry, "max", path, -INF, INF)
	if entry.has("min_roster_share"):
		band.roster_share = reader.number(entry, "min_roster_share", path, 0.0, 1.0)
	if entry.has("min_by_level"):
		var lows: Array = reader.list(entry, "min_by_level", path)
		for i: int in lows.size():
			var at: String = "%s.min_by_level[%d]" % [path, i]
			band.low_by_level.append(reader.number({"v": lows[i]}, "v", at, -INF, INF))
	return band
