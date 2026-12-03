extends GdUnitTestSuite
## Hit-stop and slow-mo (#26): a kill freezes time for about 40 ms, a death or a
## boss kill slows it, and the time scale always comes back to exactly 1.

## What lands at once, for the hit-stop of a landed shot (#196).
enum Landed { ENEMY_HIT, BOSS_HIT, KILLING_HIT }

const STEP: float = 1.0 / 120.0

## Physics ticks run by the real main loop for the in-engine hit-stop test.
const LIVE_KILL_TICK: int = 10
const LIVE_TICKS: int = 40
## A physics tick counts as frozen when its delta is below half a 60 Hz step.
const FROZEN_DELTA: float = 0.5 / 60.0
const LIVE_WAIT_MS: int = 2000
## The frame rate of the fixed-FPS render (Movie Maker, --fixed-fps).
const FIXED_FPS: float = 60.0
const FRAME_LIMIT: int = 10000

var _bus: EventBus
var _time: TimeScaleDirector


## Announces a kill from _physics_process, as the enemy field does, and counts
## the physics ticks the hit-stop freezes after it.
class LiveKiller:
	extends Node
	var bus: EventBus
	var ticks: int = 0
	var frozen_after_kill: int = 0

	func _physics_process(delta: float) -> void:
		ticks += 1
		if ticks > LIVE_KILL_TICK and ticks <= LIVE_TICKS and delta < FROZEN_DELTA:
			frozen_after_kill += 1
		if ticks == LIVE_KILL_TICK:
			bus.enemy.announce_enemy_destroyed(
				1, EnemyKind.Kind.FIGHTER, Vector3.ZERO, DestroyCause.Cause.SHOT
			)


func before_test() -> void:
	_bus = EventBus.new()
	_time = TimeScaleDirector.new()
	add_child(_time)
	_time.bind(_bus)


func after_test() -> void:
	_time.release_engine()
	_time.free()
	_bus.free()


func _advance(seconds: float) -> void:
	var left: float = seconds
	while left > 0.0:
		_time.advance(minf(STEP, left))
		left -= STEP


func _kill() -> void:
	_bus.enemy.announce_enemy_destroyed(
		1, EnemyKind.Kind.FIGHTER, Vector3.ZERO, DestroyCause.Cause.SHOT
	)


func test_enemy_kill_triggers_hitstop_and_restores() -> void:
	var at_rest: float = _time.time_scale()
	_kill()
	var frozen: float = _time.time_scale()
	_advance(TimeScaleDirector.HITSTOP_SECONDS * 0.5)
	var still_frozen: float = _time.time_scale()
	_advance(TimeScaleDirector.HITSTOP_SECONDS)
	var resumed: float = _time.time_scale()
	var _before: GdUnitAssert = assert_float(at_rest).is_equal(1.0)
	var _frozen: GdUnitAssert = assert_float(frozen).is_equal(TimeScaleDirector.HITSTOP_SCALE)
	var _held: GdUnitAssert = assert_float(still_frozen).is_equal(TimeScaleDirector.HITSTOP_SCALE)
	var _restored: GdUnitAssert = assert_float(resumed).is_equal(1.0)
	var _about_40_ms: GdUnitAssert = assert_float(TimeScaleDirector.HITSTOP_SECONDS).is_between(
		0.03, 0.05
	)


func test_rapid_kills_never_stack_hitstop_past_its_cap() -> void:
	for _i: int in 20:
		_kill()
		_advance(STEP)
	_advance(TimeScaleDirector.MAX_HITSTOP)
	var _restored: GdUnitAssert = assert_float(_time.time_scale()).is_equal(1.0)


func test_player_destroyed_slows_time_then_restores() -> void:
	_bus.player.announce_player_destroyed(Vector3.ZERO, DestroyCause.Cause.SHOT)
	var slow: float = _time.time_scale()
	_advance(TimeScaleDirector.DEATH_SLOWMO_SECONDS * 0.5)
	var easing: float = _time.time_scale()
	_advance(TimeScaleDirector.DEATH_SLOWMO_SECONDS)
	var _slow: GdUnitAssert = assert_float(slow).is_equal_approx(
		TimeScaleDirector.DEATH_SLOWMO_SCALE, 0.001
	)
	var _easing: GdUnitAssert = assert_float(easing).is_between(slow, 1.0)
	var _restored: GdUnitAssert = assert_float(_time.time_scale()).is_equal(1.0)


func test_boss_defeat_slows_time_longer_than_a_death() -> void:
	_bus.boss.announce_boss_defeated(&"albatross", Vector3.ZERO)
	_advance(TimeScaleDirector.DEATH_SLOWMO_SECONDS)
	var still_slow: float = _time.time_scale()
	_advance(TimeScaleDirector.BOSS_SLOWMO_SECONDS)
	var _longer: GdUnitAssert = assert_float(still_slow).is_less(1.0)
	var _restored: GdUnitAssert = assert_float(_time.time_scale()).is_equal(1.0)


func test_leaving_play_restores_the_time_scale_at_once() -> void:
	_bus.player.announce_player_destroyed(Vector3.ZERO, DestroyCause.Cause.SHOT)
	_bus.flow.announce_game_state_changed(GameState.Phase.SKIRMISH, GameState.Phase.PAUSED)
	var paused: float = _time.time_scale()
	_bus.boss.announce_boss_defeated(&"albatross", Vector3.ZERO)
	_bus.flow.announce_game_state_changed(GameState.Phase.LEVEL_CLEAR, GameState.Phase.TITLE)
	var _paused: GdUnitAssert = assert_float(paused).is_equal(1.0)
	var _title: GdUnitAssert = assert_float(_time.time_scale()).is_equal(1.0)


func test_hitstop_outlasts_the_frame_it_starts_in() -> void:
	_time.drive_engine()
	var killer: LiveKiller = LiveKiller.new()
	killer.bus = _bus
	add_child(killer)
	await await_millis(LIVE_WAIT_MS)
	var ticks: int = killer.ticks
	var frozen: int = killer.frozen_after_kill
	_time.release_engine()
	killer.free()
	var _ran: GdUnitAssert = assert_int(ticks).is_greater(LIVE_TICKS)
	var _held: GdUnitAssert = assert_int(frozen).is_greater_equal(2)
	var _restored: GdUnitAssert = assert_float(_time.time_scale()).is_equal(1.0)


func test_hitstop_frame_length_correct_under_fixed_fps() -> void:
	# Under a fixed-FPS render every frame is 1/FIXED_FPS of the video, however
	# long it took to draw, so a kill's hit-stop must cover HITSTOP_SECONDS of
	# frames. Emulates the engine: a frame's delta is 1/FIXED_FPS at the time
	# scale in force when the frame began, and the kill lands mid-frame (from
	# _physics_process), after that delta was fixed.
	_time.fixed_frames = true
	var frozen_frames: int = 0
	var frames: int = 0
	while frames < FRAME_LIMIT:
		var scale_at_start: float = _time.time_scale()
		if frames > 0 and scale_at_start >= 1.0:
			break
		if scale_at_start < 1.0:
			frozen_frames += 1
		if frames == 0:
			_kill()
		_time.frame(scale_at_start / FIXED_FPS)
		frames += 1
	var hitstop_frames: float = TimeScaleDirector.HITSTOP_SECONDS * FIXED_FPS
	var _at_least: GdUnitAssert = assert_int(frozen_frames).is_greater_equal(floori(hitstop_frames))
	var _at_most: GdUnitAssert = assert_int(frozen_frames).is_less_equal(ceili(hitstop_frames))
	var _restored: GdUnitAssert = assert_float(_time.time_scale()).is_equal(1.0)


## Hit flash's hit-stop (#196): a shot that lands freezes two to three frames.


func _hit() -> void:
	_bus.enemy.announce_enemy_hit(1, Vector3.ZERO)


func _land(what: Landed) -> void:
	match what:
		Landed.ENEMY_HIT:
			_hit()
		Landed.BOSS_HIT:
			_bus.boss.announce_boss_hit(1, Vector3.ZERO)
		Landed.KILLING_HIT:
			# A killing shot is enemy_hit, then enemy_destroyed.
			_hit()
			_kill()


## Frames frozen under a fixed-FPS render after `what` lands at frame 0.
func _frozen_frames_after(what: Landed) -> int:
	_time.fixed_frames = true
	var frozen_frames: int = 0
	var frames: int = 0
	while frames < FRAME_LIMIT:
		var scale_at_start: float = _time.time_scale()
		if frames > 0 and scale_at_start >= 1.0:
			break
		if scale_at_start < 1.0:
			frozen_frames += 1
		if frames == 0:
			_land(what)
		_time.frame(scale_at_start / FIXED_FPS)
		frames += 1
	return frozen_frames


func test_hit_hitstop_lasts_two_to_three_frames() -> void:
	var frozen: int = _frozen_frames_after(Landed.ENEMY_HIT)
	var _two: GdUnitAssert = assert_int(frozen).is_between(2, 3)
	var _shorter: GdUnitAssert = assert_float(TimeScaleDirector.HIT_HITSTOP_SECONDS).is_less(
		TimeScaleDirector.HITSTOP_SECONDS
	)
	var _restored: GdUnitAssert = assert_float(_time.time_scale()).is_equal(1.0)


func test_boss_hit_freezes_like_an_enemy_hit() -> void:
	var frozen: int = _frozen_frames_after(Landed.BOSS_HIT)
	var _two: GdUnitAssert = assert_int(frozen).is_between(2, 3)


func test_killing_hit_does_not_stack_hitstop() -> void:
	# One freeze, the kill's: never the hit's and then the kill's.
	var frozen: int = _frozen_frames_after(Landed.KILLING_HIT)
	var kill_frames: float = TimeScaleDirector.HITSTOP_SECONDS * FIXED_FPS
	var _kill_only: GdUnitAssert = assert_int(frozen).is_less_equal(ceili(kill_frames))
	var _at_least: GdUnitAssert = assert_int(frozen).is_greater_equal(floori(kill_frames))


func test_rapid_hits_hitstop_at_most_once_per_gap() -> void:
	# A hit every tick for one second: freezes start at most once per gap.
	var starts: int = 0
	var was_frozen: bool = false
	var elapsed: float = 0.0
	while elapsed < 1.0:
		_hit()
		var frozen: bool = _time.time_scale() < 1.0
		if frozen and not was_frozen:
			starts += 1
		was_frozen = frozen
		_time.advance(STEP)
		elapsed += STEP
	var most: int = ceili(1.0 / TimeScaleDirector.HIT_HITSTOP_GAP)
	var _capped: GdUnitAssert = assert_int(starts).is_between(1, most)
	var _restored: GdUnitAssert = assert_float(_settle()).is_equal(1.0)


func test_reduced_motion_turns_hit_hitstop_off() -> void:
	var settings: GameSettings = GameSettings.new()
	settings.reduced_motion = true
	_bus.profile.announce_settings_changed(settings)
	_hit()
	var _running: GdUnitAssert = assert_float(_time.time_scale()).is_equal(1.0)


func _settle() -> float:
	_advance(TimeScaleDirector.MAX_HITSTOP + TimeScaleDirector.HIT_HITSTOP_GAP)
	return _time.time_scale()
