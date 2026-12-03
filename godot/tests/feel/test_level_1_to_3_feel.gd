extends GdUnitTestSuite
## Levels 1 to 3 at a person's pace (#142). The Autopilot plays each Level of
## the real game (a FeelRun) to its Boss Warning with several seeds at a human
## rate (FeelRun.human: aim error, a reaction delay, part-time fire), and the
## medians are judged against the committed feel bands
## (godot/tests/feel/bands.json): the sky fills at once and stays full, and
## the Boss Gauge, which counts each kill's base points plus a slow fill with
## time, brings the boss after a 60 to 120 s Skirmish. The pilot is checked to
## kill at a person's rate (kills_per_min) on Level 1, where its profile is
## calibrated: later Levels' enemies take longer to bring down, which the
## collector reports (`task game:feel:human`). Level 1 also shows a shooting
## enemy by halfway.
##
## Each Run is flown once (FeelRuns) and shared by the tests: the first test
## flies them all. GdUnit's per-test timeout runs on the engine's scaled
## clock, so under FeelRun.TIME_FACTOR its default 300 s lasts about 37 s of
## wall time. Each test here passes `_timeout`, in ms of that scaled clock:
## 2,000,000 is about 250 s of wall time, inside scripts/godot-test's 300 s
## per suite.

## The Levels judged.
const LEVELS: Array[int] = [1, 2, 3]
## The seeds each Level is flown with: the first three of the feel collector's.
const SEEDS: Array[int] = [8484, 1401, 2718]
## The metrics judged, as each Level's median across SEEDS.
const METRICS: Array[StringName] = [
	&"first_contact_s",
	&"dead_air_share",
	&"dead_air_longest_s",
	&"enemies_on_screen_p50",
	&"skirmish_s",
]
## An enemy kind that carries a gun (the Heavy's slow aimed shot).
const SHOOTER: StringName = &"heavy"

var _runs: FeelRuns


func before() -> void:
	_runs = FeelRuns.new(self)


func after() -> void:
	_runs.dispose()


## The median of each of `metrics` across SEEDS for each of `levels`, judged:
## "L<n> <metric> <verdict> (median <m> of <values>)".
func _verdicts(levels: Array[int], metrics: Array[StringName]) -> Array[String]:
	var bands: FeelBands = FeelBands.committed()
	var verdicts: Array[String] = []
	for level: int in levels:
		for metric: StringName in metrics:
			var values: Array[float] = []
			var roster: int = 0
			for seed_value: int in SEEDS:
				var measured: FeelMetrics = await _runs.metrics(level, seed_value, true)
				values.append(measured.value(metric))
				roster = measured.roster.size()
			var median: float = FeelReport.median(values)
			var verdict: String = bands.judge(metric, level, median, roster)
			verdicts.append(
				"L%d %s %s (median %s of %s)" % [level, metric, verdict, median, values]
			)
	return verdicts


## Each verdict without its measurement: "L<n> <metric> <verdict>".
static func _heads(verdicts: Array[String]) -> Array[String]:
	var heads: Array[String] = []
	for verdict: String in verdicts:
		heads.append(verdict.get_slice(" (", 0))
	return heads


## What _heads() would be if every verdict were IN.
static func _all_in(verdicts: Array[String]) -> Array[String]:
	var wanted: Array[String] = []
	for verdict: String in verdicts:
		var parts: PackedStringArray = verdict.split(" ")
		wanted.append("%s %s %s" % [parts[0], parts[1], FeelBands.IN])
	return wanted


func test_level_1_to_3_skirmish_within_band(_timeout: int = 2000000) -> void:
	var _sound: GdUnitAssert = assert_array(FeelBands.committed().errors).is_empty()
	var verdicts: Array[String] = await _verdicts([1], [&"kills_per_min"])
	verdicts.append_array(await _verdicts(LEVELS, [&"skirmish_s"]))
	# On failure the message lists every verdict with its medians.
	var _in: GdUnitAssert = (
		assert_array(_heads(verdicts))
		. override_failure_message("\n".join(verdicts))
		. is_equal(_all_in(verdicts))
	)


func test_level_1_to_3_feel_within_bands(_timeout: int = 2000000) -> void:
	var verdicts: Array[String] = await _verdicts(LEVELS, METRICS)
	var _in: GdUnitAssert = (
		assert_array(_heads(verdicts))
		. override_failure_message("\n".join(verdicts))
		. is_equal(_all_in(verdicts))
	)


func test_level_1_teaches_a_shooting_enemy(_timeout: int = 2000000) -> void:
	var seed_value: int = SEEDS[0]
	var metrics: FeelMetrics = await _runs.metrics(1, seed_value, true)
	var skirmish: float = metrics.value(&"skirmish_s")
	var first_shot: float = await _runs.first_telegraph_s(1, seed_value, true)
	var _measured: GdUnitAssert = assert_float(skirmish).is_greater(0.0)
	# The Level's roster has the Heavy, and every kind of it (the Heavy too)
	# was on screen by the halfway point of the Skirmish.
	var _roster: GdUnitAssert = assert_array(metrics.roster).contains([SHOOTER])
	var _seen: GdUnitAssert = assert_float(metrics.value(&"kinds_seen_by_half")).is_equal(
		float(metrics.roster.size())
	)
	# An enemy charged a shot at the player by then.
	var _telegraphed: GdUnitAssert = assert_float(first_shot).is_greater_equal(0.0)
	var _by_half: GdUnitAssert = assert_float(first_shot).is_less_equal(skirmish * 0.5)
