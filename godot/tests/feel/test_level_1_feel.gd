extends GdUnitTestSuite
## Level 1's opening fills the sky (#142): the Autopilot plays Level 1 of the
## real game (a FeelRun) to its Boss Warning, and the Skirmish it measured is
## judged against the committed feel bands (godot/tests/feel/bands.json).
## The mech never loses Armor (FeelRun.keep_alive): the Autopilot never
## dodges, and spawning pauses while the player is down, so a lost life would
## measure the Autopilot, not the Level. GdUnit frames follow the wall clock,
## so these judge bands, never exact values; `scripts/game-feel` replays seeds
## exactly.
##
## GdUnit's per-test timeout runs on the engine's scaled clock, so under
## FeelRun.TIME_FACTOR its default 300 s lasts about 37 s of wall time. Each
## test here passes `_timeout`, in ms of that scaled clock: 2,000,000 is about
## 250 s of wall time, inside scripts/godot-test's 300 s per suite.

## The seed both Runs fly.
const SEED: int = 8484
## An enemy kind that carries a gun (the Heavy's slow aimed shot).
const SHOOTER: StringName = &"heavy"

## The view the test plays in; the scene runner does not free a node it was
## handed, so after_test does.
var _view: SubViewportContainer
var _run: FeelRun
## Game seconds (the Autopilot's clock) of the Skirmish start and of the first
## enemy attack telegraph (a charge glow before a shot), or -1.
var _skirmish_at: float = -1.0
var _first_shot_at: float = -1.0


func before_test() -> void:
	_skirmish_at = -1.0
	_first_shot_at = -1.0


func after_test() -> void:
	if Events.run.level_intro_completed.is_connected(_on_intro_completed):
		Events.run.level_intro_completed.disconnect(_on_intro_completed)
	if Events.enemy.enemy_telegraph_started.is_connected(_on_telegraph):
		Events.enemy.enemy_telegraph_started.disconnect(_on_telegraph)
	if _view != null:
		_view.free()
	_view = null
	_run = null


func _skirmish() -> FeelMetrics:
	_run = FeelRun.new(1, SEED, FeelRun.LIMIT_S, true, true)
	_run.time_factor = FeelRun.TIME_FACTOR
	_view = _run.build()
	var runner: GdUnitSceneRunner = scene_runner(_view)
	var _fast: GdUnitSceneRunner = runner.set_time_factor(FeelRun.TIME_FACTOR)
	return await _run.play()


func _judge(bands: FeelBands, metrics: FeelMetrics, metric: StringName) -> String:
	var value: float = metrics.value(metric)
	return "%s %s=%s" % [bands.judge(metric, 1, value, metrics.roster.size()), metric, value]


func test_level_1_feel_within_bands(_timeout: int = 2000000) -> void:
	var metrics: FeelMetrics = await _skirmish()
	var bands: FeelBands = FeelBands.committed()
	var _sound: GdUnitAssert = assert_array(bands.errors).is_empty()
	for metric: StringName in [
		&"first_contact_s",
		&"dead_air_share",
		&"dead_air_longest_s",
		&"enemies_on_screen_p50",
		&"skirmish_s",
	]:
		# The message names the verdict and the measured value.
		var verdict: String = _judge(bands, metrics, metric)
		var _in: GdUnitAssert = assert_str(verdict).override_failure_message(verdict).starts_with(
			FeelBands.IN + " "
		)


func test_level_1_teaches_a_shooting_enemy(_timeout: int = 2000000) -> void:
	var subscribed: Array[int] = [
		Events.run.level_intro_completed.connect(_on_intro_completed),
		Events.enemy.enemy_telegraph_started.connect(_on_telegraph),
	]
	var _ok: GdUnitAssert = assert_int(subscribed.count(OK)).is_equal(subscribed.size())
	var metrics: FeelMetrics = await _skirmish()
	var skirmish: float = metrics.value(&"skirmish_s")
	var _measured: GdUnitAssert = assert_float(skirmish).is_greater(0.0)
	# The Level's roster has the Heavy, and every kind of it (the Heavy too)
	# was on screen by the halfway point of the Skirmish.
	var _roster: GdUnitAssert = assert_array(metrics.roster).contains([SHOOTER])
	var _seen: GdUnitAssert = assert_float(metrics.value(&"kinds_seen_by_half")).is_equal(
		float(metrics.roster.size())
	)
	# An enemy charged a shot at the player by then.
	var _telegraphed: GdUnitAssert = assert_float(_first_shot_at).is_greater_equal(0.0)
	var _by_half: GdUnitAssert = assert_float(_first_shot_at - _skirmish_at).is_less_equal(
		skirmish * 0.5
	)


func _on_intro_completed(_level_number: int) -> void:
	if _skirmish_at < 0.0 and _run != null and _run.pilot != null:
		_skirmish_at = _run.pilot.flown


func _on_telegraph(_enemy_id: int, _kind: EnemyKind.Kind, _position: Vector3) -> void:
	if _first_shot_at < 0.0 and _skirmish_at >= 0.0 and _run != null and _run.pilot != null:
		_first_shot_at = _run.pilot.flown
