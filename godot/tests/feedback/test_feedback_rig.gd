extends GdUnitTestSuite
## The whole feedback rig on one bus (#26): the boss defeat sequence and the
## player's death, each a set of effects that only react to Game Events.

const STEP: float = 1.0 / 60.0
const STAND_IN_FRAMES: int = 2205

var _bus: EventBus
var _rig: FeedbackRig
var _trauma: Array[float] = []
var _rumbles: int = 0


func before_test() -> void:
	_trauma.clear()
	_rumbles = 0
	_bus = EventBus.new()
	_rig = FeedbackRig.new()
	add_child(_rig)
	_rig.bind(_bus)
	for value: int in SongBook.Track.values():
		var samples: PackedFloat32Array = PackedFloat32Array()
		var _sized: int = samples.resize(STAND_IN_FRAMES)
		samples.fill(0.25)
		_rig.library.provide(value as SongBook.Track, Pcm.to_wav(samples, true))
	var _a: int = _rig.camera.trauma_requested.connect(_on_trauma)
	var _b: int = _rig.rumble.rumbled.connect(_on_rumbled)
	_bus.flow.announce_start_requested()


func after_test() -> void:
	_rig.free()
	_bus.free()


func _on_trauma(amount: float) -> void:
	_trauma.append(amount)


func _on_rumbled(_weak: float, _strong: float, _seconds: float) -> void:
	_rumbles += 1


func _advance(seconds: float) -> void:
	var left: float = seconds
	while left > 0.0:
		_rig.time.advance(STEP)
		_rig.explosions.advance(STEP)
		_rig.overlay.advance(STEP)
		_rig.sfx.advance(STEP)
		_rig.music.advance(STEP)
		left -= STEP


func test_boss_defeat_sequence_chains_blasts_slows_time_and_plays_the_sting() -> void:
	_bus.flow.announce_game_state_changed(GameState.Phase.BOSS_WARNING, GameState.Phase.BOSS_FIGHT)
	_advance(MusicDirector.CROSSFADE_SECONDS)
	var _cleared: Array[SfxBank.Cue] = _rig.sfx.take_played()
	_bus.boss.announce_boss_defeated(&"albatross", Vector3(4.0, 3.0, 0.0))
	_bus.run.announce_level_cleared(LevelTally.new(1, 10, 40, 20, 5000, 10000))
	_bus.flow.announce_game_state_changed(GameState.Phase.BOSS_FIGHT, GameState.Phase.LEVEL_CLEAR)
	var slowed: float = _rig.time.time_scale()
	_advance(ExplosionPool.CHAIN_SECONDS + STEP * 2.0)
	var booms: Array[SfxBank.Cue] = _rig.sfx.take_played()
	var sting: AudioStream = _rig.library.track_stream(SongBook.Track.LEVEL_CLEAR)
	var _slow_mo: GdUnitAssert = assert_float(slowed).is_less(1.0)
	var _big_shake: GdUnitAssert = assert_array(_trauma).contains([CameraJuice.BOSS_DEFEAT_TRAUMA])
	var _rumble: GdUnitAssert = assert_int(_rumbles).is_equal(1)
	var _chain: GdUnitAssert = assert_int(booms.size()).is_equal(ExplosionPool.CHAIN_COUNT + 1)
	var _biggest_last: GdUnitAssert = assert_int(booms.back()).is_equal(SfxBank.Cue.BIG_EXPLOSION)
	var _sting: GdUnitAssert = assert_bool(_rig.music.players()[2].playing).is_true()
	var _sting_stream: GdUnitAssert = assert_object(_rig.music.players()[2].stream).is_same(sting)
	_advance(TimeScaleDirector.BOSS_SLOWMO_SECONDS)
	var _time_back: GdUnitAssert = assert_float(_rig.time.time_scale()).is_equal(1.0)


func test_player_destroyed_slows_time_shakes_hard_and_desaturates() -> void:
	_bus.flow.announce_game_state_changed(GameState.Phase.LEVEL_INTRO, GameState.Phase.SKIRMISH)
	_bus.player.announce_player_destroyed(Vector3.ZERO, DestroyCause.Cause.SHOT)
	var slowed: float = _rig.time.time_scale()
	_advance(TimeScaleDirector.DEATH_SLOWMO_SECONDS + STEP)
	var _slow_mo: GdUnitAssert = assert_float(slowed).is_less(1.0)
	var _big_shake: GdUnitAssert = assert_array(_trauma).contains([CameraJuice.DEATH_TRAUMA])
	var _grey: GdUnitAssert = assert_float(_rig.overlay.desaturation()).is_equal(1.0)
	var _restored: GdUnitAssert = assert_float(_rig.time.time_scale()).is_equal(1.0)
	var _blast: GdUnitAssert = assert_int(_rig.explosions.active_count()).is_equal(1)


func test_graze_and_point_blank_spark_pop_sound_and_rumble() -> void:
	var _cleared: Array[SfxBank.Cue] = _rig.sfx.take_played()
	_bus.run.announce_graze_scored(RunRules.GRAZE_POINTS, Vector3(1.0, 2.0, 0.0))
	var graze_sparks: int = _rig.sparks.showing()
	var graze_rumbles: int = _rumbles
	var graze_cues: Array[SfxBank.Cue] = _rig.sfx.take_played()
	_bus.run.announce_kill_scored(150, 1, Vector3.ZERO)
	_bus.run.announce_point_blank_scored(50, Vector3.ZERO)
	var blank_cues: Array[SfxBank.Cue] = _rig.sfx.take_played()
	var _spark: GdUnitAssert = assert_int(graze_sparks).is_equal(1)
	var _both_sparks: GdUnitAssert = assert_int(_rig.sparks.showing()).is_equal(2)
	var _graze_rumble: GdUnitAssert = assert_int(graze_rumbles).is_equal(1)
	var _blank_rumble: GdUnitAssert = assert_int(_rumbles).is_equal(2)
	var _tick: GdUnitAssert = assert_array(graze_cues).is_equal([SfxBank.Cue.GRAZE])
	var _punch: GdUnitAssert = assert_array(blank_cues).contains([SfxBank.Cue.POINT_BLANK])
	var _popups: GdUnitAssert = assert_array(_rig.popups.showing()).contains(
		[ScorePopups.GRAZE_TEXT % RunRules.GRAZE_POINTS, ScorePopups.POINT_BLANK_TEXT]
	)


func test_evade_whooshes_and_perfect_evade_slows_flashes_pops_and_rumbles() -> void:
	_bus.flow.announce_game_state_changed(GameState.Phase.LEVEL_INTRO, GameState.Phase.SKIRMISH)
	var _cleared: Array[SfxBank.Cue] = _rig.sfx.take_played()
	_bus.player.announce_evade_started(Vector3.ZERO, Vector3.RIGHT)
	var whoosh: Array[SfxBank.Cue] = _rig.sfx.take_played()
	var calm: float = _rig.time.time_scale()
	_bus.player.announce_perfect_evade(Vector3(2.0, 1.0, 0.0), RunRules.PERFECT_EVADE_OVERDRIVE)
	var chime: Array[SfxBank.Cue] = _rig.sfx.take_played()
	var slowed: float = _rig.time.time_scale()
	var flash: float = _rig.overlay.evade_flash()
	var popped: Array[String] = _rig.popups.showing()
	_advance(TimeScaleDirector.PERFECT_EVADE_SLOWMO_SECONDS + STEP)
	var _whoosh: GdUnitAssert = assert_array(whoosh).is_equal([SfxBank.Cue.EVADE])
	var _no_slow_for_plain: GdUnitAssert = assert_float(calm).is_equal(1.0)
	var _chime: GdUnitAssert = assert_array(chime).is_equal([SfxBank.Cue.PERFECT_EVADE])
	var _slow: GdUnitAssert = assert_float(slowed).is_less(1.0)
	var _flash: GdUnitAssert = assert_float(flash).is_greater(0.5)
	var _popup: GdUnitAssert = assert_array(popped).contains([ScorePopups.PERFECT_EVADE_TEXT])
	var _rumble: GdUnitAssert = assert_int(_rumbles).is_equal(1)
	var _time_back: GdUnitAssert = assert_float(_rig.time.time_scale()).is_equal(1.0)
	var _flash_gone: GdUnitAssert = assert_float(_rig.overlay.evade_flash()).is_equal(0.0)


func test_perfect_evade_flash_is_off_with_reduced_motion() -> void:
	var settings: GameSettings = GameSettings.new()
	settings.reduced_motion = true
	_bus.profile.announce_settings_changed(settings)
	_bus.player.announce_perfect_evade(Vector3.ZERO, RunRules.PERFECT_EVADE_OVERDRIVE)
	var _no_flash: GdUnitAssert = assert_float(_rig.overlay.evade_flash()).is_equal(0.0)
	var _still_slows: GdUnitAssert = assert_float(_rig.time.time_scale()).is_less(1.0)


func test_rig_binds_the_screen_post_pass() -> void:
	_bus.player.announce_evade_started(Vector3.ZERO, Vector3.RIGHT)
	var _lines: GdUnitAssert = assert_float(_rig.post.speed_lines()).is_greater(0.0)
