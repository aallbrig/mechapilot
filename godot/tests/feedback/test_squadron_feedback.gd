extends GdUnitTestSuite
## The Squadron feedback (#143): a clear pops a big "SQUADRON +N" at the last
## kill with its own fanfare, a shake and a rumble; a formation breaking apart
## plays its own whoosh.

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


func _on_trauma(amount: float, _roll: bool) -> void:
	_trauma.append(amount)


func _on_rumbled(_weak: float, _strong: float, _seconds: float) -> void:
	_rumbles += 1


func test_squadron_clear_feedback_plays() -> void:
	_bus.run.announce_squadron_cleared(3, 500, Vector3(2.0, 1.0, 0.0))
	var shown: Array[String] = _rig.popups.showing()
	var played: Array[SfxBank.Cue] = _rig.sfx.take_played()
	var _popup: GdUnitAssert = assert_array(shown).contains_exactly(["SQUADRON\n+500"])
	var _text: GdUnitAssert = assert_str(ScorePopups.squadron_text(500)).is_equal("SQUADRON\n+500")
	var _cue: GdUnitAssert = assert_array(played).contains_exactly([SfxBank.Cue.SQUADRON_CLEAR])
	var _shake: GdUnitAssert = assert_array(_trauma).contains_exactly([CameraJuice.SQUADRON_TRAUMA])
	var _rumble: GdUnitAssert = assert_int(_rumbles).is_equal(1)


func test_squadron_break_plays_its_whoosh() -> void:
	_rig.sfx.play_squadron_break(Vector3.ZERO, 4)
	var _whoosh: GdUnitAssert = assert_array(_rig.sfx.take_played()).contains_exactly(
		[SfxBank.Cue.SQUADRON_BREAK]
	)
