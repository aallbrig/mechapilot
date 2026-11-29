extends GdUnitTestSuite
## The power-up feedback (#145): a pickup slams its call-out ("SPREAD!") in
## its colour, plays its own pitch of the power-up sound, flashes the screen in
## its colour and rumbles lightly; the Shield popping bursts in the Shield's
## colour with its own crack, a knock of shake and a firmer rumble.

const STAND_IN_FRAMES: int = 2205

var _bus: EventBus
var _rig: FeedbackRig
var _trauma: Array[float] = []
var _rumbles: Array[float] = []


func before_test() -> void:
	_trauma.clear()
	_rumbles.clear()
	_bus = EventBus.new()
	_rig = FeedbackRig.new()
	add_child(_rig)
	_rig.bind(_bus)
	for value: int in SongBook.Track.values():
		var samples: PackedFloat32Array = PackedFloat32Array()
		var _sized: int = samples.resize(STAND_IN_FRAMES)
		samples.fill(0.25)
		_rig.library.provide(value as SongBook.Track, Pcm.to_wav(samples, true))
	var subscribed: Array[int] = [
		_rig.camera.trauma_requested.connect(_on_trauma),
		_rig.rumble.rumbled.connect(_on_rumbled),
	]
	var _ok: GdUnitAssert = assert_int(subscribed.count(OK)).is_equal(subscribed.size())
	_bus.flow.announce_start_requested()
	_bus.flow.announce_game_state_changed(GameState.Phase.LEVEL_INTRO, GameState.Phase.SKIRMISH)
	var _cleared: Array[SfxBank.Cue] = _rig.sfx.take_played()


func after_test() -> void:
	_rig.free()
	_bus.free()


func _on_trauma(amount: float) -> void:
	_trauma.append(amount)


func _on_rumbled(weak: float, _strong: float, _seconds: float) -> void:
	_rumbles.append(weak)


func test_power_up_pickup_feedback_plays() -> void:
	_bus.player.announce_power_up_collected(PowerUp.Kind.SPREAD, Vector3(2.0, 1.0, 0.0))
	var shown: Array[String] = _rig.popups.showing()
	var played: Array[SfxBank.Cue] = _rig.sfx.take_played()
	var flash: float = _rig.overlay.flash()
	_rig.overlay.advance(1.0)
	var faded: float = _rig.overlay.flash()
	var _popup: GdUnitAssert = assert_array(shown).contains_exactly(["SPREAD!"])
	var _cue: GdUnitAssert = assert_array(played).contains_exactly([SfxBank.Cue.POWER_UP])
	var _flashes: GdUnitAssert = assert_float(flash).is_equal(ScreenOverlay.FLASH_PEAK)
	var _fades: GdUnitAssert = assert_float(faded).is_equal(0.0)
	var _rumble: GdUnitAssert = assert_array(_rumbles).is_equal([RumbleDirector.POWER_UP_WEAK])
	var _no_shake: GdUnitAssert = assert_array(_trauma).is_empty()


func test_shield_pop_feedback_plays() -> void:
	var blasts_before: int = _rig.explosions.active_count()
	_bus.player.announce_shield_absorbed(Vector3.ZERO)
	var played: Array[SfxBank.Cue] = _rig.sfx.take_played()
	var _burst: GdUnitAssert = assert_int(_rig.explosions.active_count()).is_equal(
		blasts_before + 1
	)
	var _crack: GdUnitAssert = assert_bool(played.has(SfxBank.Cue.SHIELD_POP)).is_true()
	var _shake: GdUnitAssert = assert_array(_trauma).is_equal([CameraJuice.SHIELD_POP_TRAUMA])
	var _rumble: GdUnitAssert = assert_array(_rumbles).is_equal([RumbleDirector.SHIELD_POP_WEAK])


func test_each_power_up_sounds_its_own_pitch() -> void:
	var pitches: Dictionary[float, bool] = {}
	for pitch: float in SfxDirector.POWER_UP_PITCHES:
		pitches[pitch] = true
	var _one_each: GdUnitAssert = assert_int(SfxDirector.POWER_UP_PITCHES.size()).is_equal(
		PowerUp.Kind.size()
	)
	var _distinct: GdUnitAssert = assert_int(pitches.size()).is_equal(PowerUp.Kind.size())
