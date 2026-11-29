extends GdUnitTestSuite
## Every Level's opening and Skirmish length are in band (#142): the Autopilot
## plays each Level of the real game (a FeelRun) to its Boss Warning, and its
## first contact, dead air and Skirmish length are judged against the
## committed feel bands (godot/tests/feel/bands.json).
##
## The mech never loses Armor here (FeelRun.keep_alive): the Autopilot never
## dodges, so without it the later Levels end in Game Over before their Boss
## Warning, and the Skirmish length would go unmeasured. The Boss Gauge counts
## kills (#142), not survival, so this measures the Level's pacing. GdUnit
## frames follow the wall clock, so this judges bands, never exact values.
##
## GdUnit's per-test timeout runs on the engine's scaled clock, so under
## FeelRun.TIME_FACTOR its default 300 s lasts about 37 s of wall time. Each
## test here passes `_timeout`, in ms of that scaled clock: 2,000,000 is about
## 250 s of wall time, inside scripts/godot-test's 300 s per suite.

## The seed every Level is flown with.
const SEED: int = 8484
## The metrics judged for every Level.
const METRICS: Array[StringName] = [
	&"first_contact_s",
	&"dead_air_share",
	&"dead_air_longest_s",
	&"skirmish_s",
]

## The view the current Run plays in; the scene runner does not free a node it
## was handed, so the test frees each one, and after_test any left over.
var _view: SubViewportContainer


func after_test() -> void:
	if _view != null:
		_view.free()
	_view = null


func test_every_level_opening_feel_within_bands(_timeout: int = 2000000) -> void:
	var bands: FeelBands = FeelBands.committed()
	var _sound: GdUnitAssert = assert_array(bands.errors).is_empty()
	var verdicts: Array[String] = []
	var expected: Array[String] = []
	for level: int in range(1, LevelLibrary.all_levels().size() + 1):
		var run: FeelRun = FeelRun.new(level, SEED, FeelRun.LIMIT_S, true, true)
		run.time_factor = FeelRun.TIME_FACTOR
		_view = run.build()
		var runner: GdUnitSceneRunner = scene_runner(_view)
		var _fast: GdUnitSceneRunner = runner.set_time_factor(FeelRun.TIME_FACTOR)
		var metrics: FeelMetrics = await run.play()
		_view.free()
		_view = null
		for metric: StringName in METRICS:
			var value: float = metrics.value(metric)
			verdicts.append(
				"L%d %s %s (%s)" % [level, metric, bands.judge(metric, level, value), value]
			)
			expected.append("L%d %s %s" % [level, metric, FeelBands.IN])
	var judged: Array[String] = []
	for verdict: String in verdicts:
		judged.append(verdict.get_slice(" (", 0))
	# On failure the message lists every verdict with its measured value.
	var _all_in: GdUnitAssert = (
		assert_array(judged).override_failure_message("\n".join(verdicts)).is_equal(expected)
	)
