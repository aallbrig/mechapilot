extends GdUnitTestSuite
## Every Level's pacing at both ends of skill (#142). Levels 4 to 6 at a
## person's pace: the Autopilot plays each Level of the real game (a FeelRun)
## to its Boss Warning at a human rate (FeelRun.human), and the Run is judged
## against the committed feel bands (godot/tests/feel/bands.json), as
## test_level_1_to_3_feel judges Levels 1 to 3 (kills_per_min is judged on
## Level 1 only, where the pilot is calibrated). And the expert (the Autopilot
## at full skill) bounds the other side: kills fill the Boss Gauge with base
## points only, so however well a Level is played its Skirmish lasts at least
## EXPERT_FLOOR_S.
##
## Each Run is flown once (FeelRuns). GdUnit's per-test timeout runs on the
## engine's scaled clock, so under FeelRun.TIME_FACTOR its default 300 s lasts
## about 37 s of wall time. Each test here passes `_timeout`, in ms of that
## scaled clock: 2,000,000 is about 250 s of wall time, inside
## scripts/godot-test's 300 s per suite.

## The seed every Level is flown with.
const SEED: int = 8484
## The Levels judged at a person's pace here (1 to 3: test_level_1_to_3_feel).
const LEVELS: Array[int] = [4, 5, 6]
## The metrics judged for each of LEVELS.
const METRICS: Array[StringName] = [
	&"first_contact_s",
	&"dead_air_share",
	&"dead_air_longest_s",
	&"enemies_on_screen_p50",
	&"skirmish_s",
]
## The shortest Skirmish the expert may fly, in seconds: skill pays score, and
## never makes a Level a blur.
const EXPERT_FLOOR_S: float = 40.0

var _runs: FeelRuns


func before() -> void:
	_runs = FeelRuns.new(self)


func after() -> void:
	_runs.dispose()


## Each verdict without its measurement: "L<n> <metric> <verdict>".
static func _heads(verdicts: Array[String]) -> Array[String]:
	var heads: Array[String] = []
	for verdict: String in verdicts:
		heads.append(verdict.get_slice(" (", 0))
	return heads


## What _heads() would be if every verdict were `pass_word`.
static func _all(verdicts: Array[String], pass_word: String) -> Array[String]:
	var wanted: Array[String] = []
	for head: String in _heads(verdicts):
		wanted.append("%s %s" % [head.substr(0, head.rfind(" ")), pass_word])
	return wanted


func test_level_4_to_6_feel_within_bands(_timeout: int = 2000000) -> void:
	var bands: FeelBands = FeelBands.committed()
	var _sound: GdUnitAssert = assert_array(bands.errors).is_empty()
	var verdicts: Array[String] = []
	for level: int in LEVELS:
		var metrics: FeelMetrics = await _runs.metrics(level, SEED, true)
		for metric: StringName in METRICS:
			var value: float = metrics.value(metric)
			var verdict: String = bands.judge(metric, level, value, metrics.roster.size())
			verdicts.append("L%d %s %s (%s)" % [level, metric, verdict, value])
	# On failure the message lists every verdict with its measurement.
	var _in: GdUnitAssert = (
		assert_array(_heads(verdicts))
		. override_failure_message("\n".join(verdicts))
		. is_equal(_all(verdicts, FeelBands.IN))
	)


func test_expert_skirmish_never_shorter_than_floor(_timeout: int = 2000000) -> void:
	var verdicts: Array[String] = []
	for level: int in range(1, LevelLibrary.all_levels().size() + 1):
		var metrics: FeelMetrics = await _runs.metrics(level, SEED, false)
		var skirmish: float = metrics.value(&"skirmish_s")
		var held: String = "held" if skirmish >= EXPERT_FLOOR_S else "short"
		verdicts.append("L%d expert_skirmish_s %s (%s)" % [level, held, skirmish])
	var _held: GdUnitAssert = (
		assert_array(_heads(verdicts))
		. override_failure_message("\n".join(verdicts))
		. is_equal(_all(verdicts, "held"))
	)
