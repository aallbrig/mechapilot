extends GdUnitTestSuite
## #174: in seeded Runs of every Level (tests/support/calm_camera_run.gd), the
## boss is never under the HUD for long: boss_under_hud_share stays within its
## band (.claude/skills/game-feel/BANDS.md) for every boss. The boss Runs make
## the mech invulnerable (the Developer console), so the Autopilot reaches all six.

const BOSS_UNDER_HUD_BAND: float = 0.05
## A boss counts as reached once this many seconds of its fight are sampled.
const MIN_BOSS_S: float = 3.0


func test_boss_clear_of_hud_within_band() -> void:
	var feels: Array[CalmCameraRun.LevelFeel] = await CalmCameraRun.every_level(
		self, CalmCameraRun.Until.BOSS
	)
	var outside: Array[String] = []
	var reached: int = 0
	for feel: CalmCameraRun.LevelFeel in feels:
		if feel.boss_s < MIN_BOSS_S:
			continue
		reached += 1
		if feel.boss_under_hud_share() > BOSS_UNDER_HUD_BAND:
			outside.append(feel.line())
	var _every_boss: GdUnitAssert = assert_int(reached).is_equal(CalmCameraRun.LEVELS)
	var _in_band: GdUnitAssert = assert_array(outside).is_empty()
