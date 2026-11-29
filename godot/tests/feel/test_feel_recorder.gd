extends GdUnitTestSuite
## The feel collector's recorder and bands (#140), driven from scripted
## stand-in frames with known answers: a camera looking at the play plane, and
## hostiles placed on screen or off it by hand.

const STEP: float = 1.0 / 60.0
const EPSILON: float = 1e-6
## On the play plane in front of the stand-in camera.
const ON_SCREEN: Vector3 = Vector3(2.0, 1.0, 0.0)
## Off to the side, behind the camera and far below: outside its frustum.
const OFF_SCREEN: Array[Vector3] = [
	Vector3(500.0, 0.0, 0.0), Vector3(0.0, 0.0, 100.0), Vector3(0.0, -500.0, 0.0)
]

var _bus: EventBus
var _camera: Camera3D


func before_test() -> void:
	_bus = EventBus.new()
	_camera = Camera3D.new()
	_camera.position = Vector3(0.0, 0.0, 30.0)
	add_child(_camera)


func after_test() -> void:
	_camera.free()
	_bus.free()


func _recorder(level: int = 1, roster: Array[StringName] = []) -> FeelRecorder:
	return FeelRecorder.new(_bus, _camera, level, roster)


## Level `level`'s Intro, then its Skirmish.
func _start_skirmish(level: int = 1) -> void:
	_bus.run.announce_level_intro_started(level, "Level", "Objective", 2.5)
	_bus.flow.announce_game_state_changed(GameState.Phase.LEVEL_INTRO, GameState.Phase.SKIRMISH)


func _state(to: GameState.Phase) -> void:
	_bus.flow.announce_game_state_changed(GameState.Phase.SKIRMISH, to)


## `frames` ticks of `delta` with `enemies` Fighters on screen.
func _sample_enemies(
	recorder: FeelRecorder, frames: int, enemies: int, delta: float = STEP
) -> void:
	for _i: int in frames:
		var frame: FeelFrame = FeelFrame.new()
		for n: int in enemies:
			var _e: FeelFrame.Hostile = frame.add_enemy(
				n + 1, EnemyKind.Kind.FIGHTER, ON_SCREEN, 9.0
			)
		recorder.sample(delta, frame)


## One tick of `delta` with each hostile in `shots` and `bodies` (id -> gap), all on screen.
func _sample_gaps(
	recorder: FeelRecorder,
	delta: float,
	shots: Dictionary[int, float],
	bodies: Dictionary[int, float]
) -> void:
	var frame: FeelFrame = FeelFrame.new()
	for id: int in shots:
		var _s: FeelFrame.Hostile = frame.add_shot(id, ON_SCREEN, shots[id])
	for id: int in bodies:
		var _b: FeelFrame.Hostile = frame.add_enemy(
			id, EnemyKind.Kind.FIGHTER, ON_SCREEN, bodies[id]
		)
	recorder.sample(delta, frame)


func test_feel_recorder_measures_dead_air() -> void:
	var recorder: FeelRecorder = _recorder()
	_start_skirmish()
	_sample_enemies(recorder, 30, 0)
	_sample_enemies(recorder, 120, 3)
	_sample_enemies(recorder, 60, 0)
	_sample_enemies(recorder, 60, 1)
	_state(GameState.Phase.BOSS_WARNING)
	var m: FeelMetrics = recorder.metrics()
	# 0.5 s empty, 2 s with 3 on screen, 1 s empty, 1 s with 1: 1.5 s of 4.5 s is dead air.
	var _longest: GdUnitAssert = assert_float(m.value(&"dead_air_longest_s")).is_equal_approx(
		1.0, EPSILON
	)
	var _share: GdUnitAssert = assert_float(m.value(&"dead_air_share")).is_equal_approx(
		1.0 / 3.0, EPSILON
	)
	var _first: GdUnitAssert = assert_float(m.value(&"first_contact_s")).is_equal_approx(
		0.5, EPSILON
	)
	var _skirmish: GdUnitAssert = assert_float(m.value(&"skirmish_s")).is_equal_approx(4.5, EPSILON)
	# Per tick: 30 + 60 empty, 60 with 1, 120 with 3 (of 270): the median is 1.
	var _median: GdUnitAssert = assert_float(m.value(&"enemies_on_screen_p50")).is_equal_approx(
		1.0, EPSILON
	)


func test_feel_recorder_counts_only_on_screen() -> void:
	var recorder: FeelRecorder = _recorder(1, [&"fighter", &"heavy", &"interceptor"])
	_start_skirmish()
	for _i: int in 60:
		var frame: FeelFrame = FeelFrame.new()
		var _a: FeelFrame.Hostile = frame.add_enemy(1, EnemyKind.Kind.FIGHTER, ON_SCREEN, 9.0)
		var _b: FeelFrame.Hostile = frame.add_enemy(
			2, EnemyKind.Kind.HEAVY, ON_SCREEN + Vector3(-6.0, 3.0, 0.0), 9.0
		)
		for n: int in OFF_SCREEN.size():
			var _off: FeelFrame.Hostile = frame.add_enemy(
				10 + n, EnemyKind.Kind.INTERCEPTOR, OFF_SCREEN[n], 9.0
			)
		var _shot: FeelFrame.Hostile = frame.add_shot(100, ON_SCREEN + Vector3.UP, 5.0)
		var _far_shot: FeelFrame.Hostile = frame.add_shot(101, OFF_SCREEN[0], 5.0)
		var _behind_shot: FeelFrame.Hostile = frame.add_shot(102, OFF_SCREEN[1], 5.0)
		recorder.sample(STEP, frame)
	_state(GameState.Phase.BOSS_WARNING)
	var m: FeelMetrics = recorder.metrics()
	var _enemies: GdUnitAssert = assert_float(m.value(&"enemies_on_screen_p50")).is_equal_approx(
		2.0, EPSILON
	)
	var _shots: GdUnitAssert = (
		assert_float(m.value(&"hostile_shots_on_screen_p50")).is_equal_approx(1.0, EPSILON)
	)
	# The Interceptors were never on screen: two kinds seen, not three.
	var _kinds: GdUnitAssert = assert_float(m.value(&"kinds_seen_by_half")).is_equal(2.0)
	var _never_empty: GdUnitAssert = assert_float(m.value(&"dead_air_share")).is_equal(0.0)


func test_feel_recorder_counts_close_calls() -> void:
	var recorder: FeelRecorder = _recorder()
	_start_skirmish()
	var empty: Dictionary[int, float] = {}
	# Shot 1 passes at 0.4: one close call once it is back out past 2.0.
	for gap: float in [5.0, 3.0, 1.2, 0.4, 1.0, 3.0, 5.0]:
		_sample_gaps(recorder, 0.5, {1: gap}, empty)
	# Shot 2 comes no closer than 1.8: not a close call.
	for gap: float in [4.0, 1.8, 4.0]:
		_sample_gaps(recorder, 0.5, {2: gap}, empty)
	# Shot 3 closes to 0.5 and hits: never a close call, though it was near.
	for gap: float in [4.0, 2.0, 0.5]:
		_sample_gaps(recorder, 0.5, {3: gap}, empty)
	_bus.player.announce_player_hit(DamageSource.Source.ENEMY_BULLET, Vector3.ZERO, 0)
	_sample_gaps(recorder, 0.5, empty, empty)
	# Enemy body 7 passes at 1.0 and leaves play while near: one close call.
	for gap: float in [6.0, 2.5, 1.0]:
		_sample_gaps(recorder, 0.5, empty, {7: gap})
	_sample_gaps(recorder, 0.5, empty, empty)
	# Shot 4 wavers across the edge (1.4, 1.6, 1.4, 1.6) before it leaves: one pass.
	for gap: float in [3.0, 1.4, 1.6, 1.4, 1.6, 3.0]:
		_sample_gaps(recorder, 0.5, {4: gap}, empty)
	# Pad the fight to exactly 60 s (24 ticks so far).
	for _i: int in 96:
		_sample_gaps(recorder, 0.5, empty, empty)
	var m: FeelMetrics = recorder.metrics()
	var _calls: GdUnitAssert = assert_float(m.value(&"close_calls_per_min")).is_equal_approx(
		3.0, EPSILON
	)
	var _hits: GdUnitAssert = assert_float(m.value(&"damage_events_per_min")).is_equal_approx(
		1.0, EPSILON
	)
	# Shot 3 had been on screen for 1.5 s: the hit was telegraphed.
	var _warned: GdUnitAssert = assert_float(m.value(&"untelegraphed_hits")).is_equal(0.0)


func test_feel_recorder_skips_passes_while_invulnerable() -> void:
	var recorder: FeelRecorder = _recorder()
	_start_skirmish()
	var empty: Dictionary[int, float] = {}
	# While the mech blinks, shot 1 flies through it: no hit is announced, and
	# it is no close call. Shot 2 passes once the window has closed: it is one.
	_bus.player.announce_invulnerability_started(2.0)
	for gap: float in [4.0, 0.0, 4.0]:
		_sample_gaps(recorder, 0.5, {1: gap}, empty)
	_bus.player.announce_invulnerability_ended()
	for gap: float in [4.0, 1.0, 4.0]:
		_sample_gaps(recorder, 0.5, {2: gap}, empty)
	for _i: int in 114:
		_sample_gaps(recorder, 0.5, empty, empty)
	var m: FeelMetrics = recorder.metrics()
	var _one: GdUnitAssert = assert_float(m.value(&"close_calls_per_min")).is_equal_approx(
		1.0, EPSILON
	)


func test_feel_recorder_times_level_phases() -> void:
	var recorder: FeelRecorder = _recorder(2)
	# Level 1 is skipped from its Intro: none of it counts.
	_start_skirmish(1)
	_sample_enemies(recorder, 20, 1, 0.5)
	_state(GameState.Phase.BOSS_WARNING)
	_state(GameState.Phase.BOSS_FIGHT)
	_state(GameState.Phase.LEVEL_CLEAR)
	var _waiting: GdUnitAssert = assert_bool(recorder.has_started()).is_false()
	_start_skirmish(2)
	_bus.run.announce_boss_gauge_changed(0, 1000)
	# The gauge rises at 5 s, 20 s and 28 s, and fills at 30 s: the longest flat is 15 s.
	var rises: Dictionary[int, int] = {10: 100, 40: 400, 56: 700, 60: 1000}
	for tick: int in 61:
		if rises.has(tick):
			_bus.run.announce_boss_gauge_changed(rises[tick], 1000)
		if tick == 60:
			break
		_sample_enemies(recorder, 1, 2, 0.5)
	_state(GameState.Phase.BOSS_WARNING)
	_sample_enemies(recorder, 6, 0, 0.5)
	_state(GameState.Phase.BOSS_FIGHT)
	_sample_enemies(recorder, 80, 0, 0.5)
	var _running: GdUnitAssert = assert_bool(recorder.is_finished()).is_false()
	# As in the game: LevelProgression hears the defeat first and closes the Level.
	_state(GameState.Phase.LEVEL_CLEAR)
	_bus.boss.announce_boss_defeated(&"boss", Vector3.ZERO)
	var m: FeelMetrics = recorder.metrics()
	var _done: GdUnitAssert = assert_bool(recorder.is_finished()).is_true()
	var _cleared: GdUnitAssert = assert_str(m.outcome).is_equal(FeelMetrics.OUTCOME_CLEARED)
	var _skirmish: GdUnitAssert = assert_float(m.value(&"skirmish_s")).is_equal_approx(
		30.0, EPSILON
	)
	var _boss: GdUnitAssert = assert_float(m.value(&"boss_fight_s")).is_equal_approx(43.0, EPSILON)
	var _flat: GdUnitAssert = assert_float(m.value(&"gauge_flat_longest_s")).is_equal_approx(
		15.0, EPSILON
	)


func test_feel_recorder_flags_untelegraphed_hits() -> void:
	var recorder: FeelRecorder = _recorder()
	_start_skirmish()
	var empty: Dictionary[int, float] = {}
	# Enemy 5 telegraphs on screen, then 0.5 s later fires shot 6, which hits 0.1 s after.
	var heavy: FeelFrame = FeelFrame.new()
	var _heavy: FeelFrame.Hostile = heavy.add_enemy(5, EnemyKind.Kind.HEAVY, ON_SCREEN, 6.0)
	recorder.sample(0.1, heavy)
	_bus.enemy.announce_enemy_telegraph_started(5, EnemyKind.Kind.HEAVY, ON_SCREEN)
	for _i: int in 5:
		recorder.sample(0.1, heavy)
	var fired: FeelFrame = FeelFrame.new()
	var _source: FeelFrame.Hostile = fired.add_enemy(5, EnemyKind.Kind.HEAVY, ON_SCREEN, 6.0)
	var _shot: FeelFrame.Hostile = fired.add_shot(6, ON_SCREEN + Vector3.RIGHT * 4.0, 0.2)
	recorder.sample(0.1, fired)
	_bus.player.announce_player_hit(DamageSource.Source.ENEMY_BULLET, Vector3.ZERO, 0)
	# Enemy 9 telegraphs off screen; its shot 10 appears beside the mech and hits at once.
	var hidden: FeelFrame = FeelFrame.new()
	var _far: FeelFrame.Hostile = hidden.add_enemy(9, EnemyKind.Kind.HEAVY, OFF_SCREEN[0], 60.0)
	recorder.sample(0.1, hidden)
	_bus.enemy.announce_enemy_telegraph_started(9, EnemyKind.Kind.HEAVY, OFF_SCREEN[0])
	recorder.sample(0.5, hidden)
	var ambush: FeelFrame = FeelFrame.new()
	var _far2: FeelFrame.Hostile = ambush.add_enemy(9, EnemyKind.Kind.HEAVY, OFF_SCREEN[0], 60.0)
	var _sniped: FeelFrame.Hostile = ambush.add_shot(10, ON_SCREEN, 0.1)
	recorder.sample(0.1, ambush)
	_bus.player.announce_player_hit(DamageSource.Source.ENEMY_BULLET, Vector3.ZERO, 0)
	# Body 8 enters the screen already touching the mech and rams it at once.
	_sample_gaps(recorder, 0.1, empty, {8: 0.0})
	_bus.player.announce_player_hit(DamageSource.Source.ENEMY_COLLISION, Vector3.ZERO, 0)
	var m: FeelMetrics = recorder.metrics()
	# Shot 6 came from a 0.6 s on-screen telegraph; the sniped shot and the ram had 0.1 s.
	var _two: GdUnitAssert = assert_float(m.value(&"untelegraphed_hits")).is_equal(2.0)


func test_feel_bands_cover_every_metric() -> void:
	var bands: FeelBands = FeelBands.committed()
	var _sound: GdUnitAssert = assert_array(bands.errors).is_empty()
	var _every: GdUnitAssert = assert_array(bands.metrics()).is_equal(FeelMetrics.IDS)
	var _in: GdUnitAssert = assert_str(bands.judge(&"kills_per_min", 1, 30.0)).is_equal(
		FeelBands.IN
	)
	var _low: GdUnitAssert = assert_str(bands.judge(&"kills_per_min", 1, 10.0)).is_equal(
		FeelBands.LOW
	)
	var _high: GdUnitAssert = assert_str(bands.judge(&"dead_air_share", 1, 0.2)).is_equal(
		FeelBands.HIGH
	)
	# Per Level: Level 6 wants 8 enemies on screen, Level 1 only 3.
	var _l1: GdUnitAssert = assert_str(bands.judge(&"enemies_on_screen_p50", 1, 4.0)).is_equal(
		FeelBands.IN
	)
	var _l6: GdUnitAssert = assert_str(bands.judge(&"enemies_on_screen_p50", 6, 4.0)).is_equal(
		FeelBands.LOW
	)
	# The whole roster by half time.
	var _roster: GdUnitAssert = assert_str(bands.judge(&"kinds_seen_by_half", 3, 2.0, 3)).is_equal(
		FeelBands.LOW
	)
	var _missing: GdUnitAssert = assert_str(bands.judge(&"boss_fight_s", 1, NAN)).is_equal(
		FeelBands.MISSING
	)


func test_feel_report_takes_the_median_across_seeds() -> void:
	var runs: Array[FeelMetrics] = []
	for kills: float in [10.0, 30.0, 25.0]:
		var run: FeelMetrics = FeelMetrics.new()
		run.level = 1
		run.rng_seed = int(kills)
		run.roster = [&"fighter"]
		run.put(&"kills_per_min", kills)
		runs.append(run)
	var report: Dictionary = FeelReport.build(runs, FeelBands.committed())
	var levels: Array = report["levels"]
	var level_one: Dictionary = levels[0]
	var metrics: Dictionary = level_one["metrics"]
	var kills_row: Dictionary = metrics["kills_per_min"]
	var middle: float = kills_row["median"]
	var lowest: float = kills_row["min"]
	var verdict: String = kills_row["verdict"]
	var seeds: Array = report["seeds"]
	var _median: GdUnitAssert = assert_float(middle).is_equal(25.0)
	var _spread: GdUnitAssert = assert_float(lowest).is_equal(10.0)
	var _verdict: GdUnitAssert = assert_str(verdict).is_equal(FeelBands.IN)
	var _seeds: GdUnitAssert = assert_array(seeds).is_equal([10, 25, 30])
