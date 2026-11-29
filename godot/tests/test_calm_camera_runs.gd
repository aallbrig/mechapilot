extends GdUnitTestSuite
## #174: in seeded Runs of every Level (tests/support/calm_camera_run.gd), the
## camera holds still while the player fights: camera_shake_view_share_p90 stays
## within its band (godot/tests/feel/bands.json) through each Skirmish.

const METRIC: StringName = &"camera_shake_view_share_p90"
## A Level's Skirmish must sample at least this long to count as measured.
const MIN_SKIRMISH_S: float = 4.0


func test_camera_shake_within_band() -> void:
	var bands: FeelBands = FeelBands.committed()
	var feels: Array[CalmCameraRun.LevelFeel] = await CalmCameraRun.every_level(
		self, CalmCameraRun.Until.WARNING
	)
	var outside: Array[String] = []
	var measured: Array[int] = []
	for feel: CalmCameraRun.LevelFeel in feels:
		if feel.skirmish_s < MIN_SKIRMISH_S:
			outside.append("L%d: Skirmish sampled for only %.1f s" % [feel.level, feel.skirmish_s])
			continue
		measured.append(feel.level)
		if bands.judge(METRIC, feel.level, feel.shake_p90()) != FeelBands.IN:
			outside.append("%s (band %s)" % [feel.line(), bands.describe(METRIC, feel.level)])
	var _every_level: GdUnitAssert = assert_array(measured).is_equal([1, 2, 3, 4, 5, 6])
	var _in_band: GdUnitAssert = assert_array(outside).is_empty()
