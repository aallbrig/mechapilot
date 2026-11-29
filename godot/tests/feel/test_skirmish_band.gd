extends GdUnitTestSuite
## Levels 1 to 3 reach their boss after a 60 to 120 s Skirmish (#142). The
## Boss Gauge counts each kill's base points, never the combo, so the Skirmish
## is the Level's kill count over the kill rate. The Autopilot plays each
## Level of the real game (a FeelRun) to its Boss Warning with several seeds,
## and the median Skirmish is judged against the committed `skirmish_s` band
## (godot/tests/feel/bands.json).
##
## The mech never loses Armor here (FeelRun.keep_alive): the Autopilot never
## dodges, and a Game Over before the Boss Warning would leave the Skirmish
## unmeasured. GdUnit frames follow the wall clock, so this judges the band,
## never exact values.
##
## GdUnit's per-test timeout runs on the engine's scaled clock, so under
## FeelRun.TIME_FACTOR its default 300 s lasts about 37 s of wall time. Each
## test here passes `_timeout`, in ms of that scaled clock: 2,000,000 is about
## 250 s of wall time, inside scripts/godot-test's 300 s per suite.

## The Levels judged.
const LEVELS: Array[int] = [1, 2, 3]
## The seeds each Level is flown with: the first three of the feel collector's.
const SEEDS: Array[int] = [8484, 1401, 2718]

## The view the current Run plays in; the scene runner does not free a node it
## was handed, so the test frees each one, and after_test any left over.
var _view: SubViewportContainer


func after_test() -> void:
	if _view != null:
		_view.free()
	_view = null


func test_level_1_to_3_skirmish_within_band(_timeout: int = 2000000) -> void:
	var bands: FeelBands = FeelBands.committed()
	var _sound: GdUnitAssert = assert_array(bands.errors).is_empty()
	var verdicts: Array[String] = []
	var expected: Array[String] = []
	for level: int in LEVELS:
		var lengths: Array[float] = []
		for seed_value: int in SEEDS:
			var run: FeelRun = FeelRun.new(level, seed_value, FeelRun.LIMIT_S, true, true)
			run.time_factor = FeelRun.TIME_FACTOR
			_view = run.build()
			var runner: GdUnitSceneRunner = scene_runner(_view)
			var _fast: GdUnitSceneRunner = runner.set_time_factor(FeelRun.TIME_FACTOR)
			var metrics: FeelMetrics = await run.play()
			_view.free()
			_view = null
			lengths.append(metrics.value(&"skirmish_s"))
		var median: float = FeelReport.median(lengths)
		var verdict: String = bands.judge(&"skirmish_s", level, median)
		verdicts.append("L%d skirmish_s %s (median %s of %s)" % [level, verdict, median, lengths])
		expected.append("L%d skirmish_s %s" % [level, FeelBands.IN])
	var judged: Array[String] = []
	for verdict: String in verdicts:
		judged.append(verdict.get_slice(" (", 0))
	# On failure the message lists every Level's median and its Runs.
	var _all_in: GdUnitAssert = (
		assert_array(judged).override_failure_message("\n".join(verdicts)).is_equal(expected)
	)
