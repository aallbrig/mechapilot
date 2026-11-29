extends GdUnitTestSuite
## The mid-Level event's feedback (#146): a sting on the banner, a whine on
## every hazard warning, thunder or a grind on each strike, a clear or fail
## sound at the end; the camera shakes and the pad rumbles on a bolt and on
## the Ace's shoot-down, which also sets off a chain of blasts.

var _bus: EventBus
var _rig: FeedbackRig
var _traumas: Array[float] = []
var _rumbles: Array[float] = []


func before_test() -> void:
	_bus = EventBus.new()
	_rig = FeedbackRig.new()
	add_child(_rig)
	_rig.bind(_bus)
	_rig.sfx.unlock()
	_traumas.clear()
	_rumbles.clear()
	var subscribed: Array[int] = [
		_rig.camera.trauma_requested.connect(_on_trauma),
		_rig.rumble.rumbled.connect(_on_rumbled),
	]
	BusLinks.require_ok("test_mid_event_feedback", subscribed)
	_bus.flow.announce_game_state_changed(GameState.Phase.SKIRMISH, GameState.Phase.SKIRMISH)


func after_test() -> void:
	_rig.free()
	_bus.free()


func test_mid_level_event_sounds_from_sting_to_result() -> void:
	_bus.mid_event.announce_mid_event_started(MidEvent.Kind.LIGHTNING, "Storm", "Dodge.", 22.0)
	_bus.mid_event.announce_hazard_warned(
		HazardOrder.new(1, MidEvent.Kind.LIGHTNING, 0.0, 1.0, 0.9, 0.0, 1.0)
	)
	_bus.mid_event.announce_hazard_struck(1, MidEvent.Kind.LIGHTNING)
	_bus.mid_event.announce_hazard_struck(2, MidEvent.Kind.DEBRIS)
	_bus.mid_event.announce_ace_hit(3, Vector3.ZERO)
	_bus.mid_event.announce_mid_event_ended(MidEvent.Kind.LIGHTNING, true, 4000)
	_bus.mid_event.announce_mid_event_ended(MidEvent.Kind.LIGHTNING, false, 0)
	var _cues: GdUnitAssert = (
		assert_array(_rig.sfx.take_played())
		. is_equal(
			[
				SfxBank.Cue.EVENT_STING,
				SfxBank.Cue.CHARGE,
				SfxBank.Cue.THUNDER,
				SfxBank.Cue.DEBRIS,
				SfxBank.Cue.BOSS_HIT,
				SfxBank.Cue.EVENT_CLEAR,
				SfxBank.Cue.EVENT_FAIL,
			]
		)
	)


func test_bolts_and_the_ace_shake_and_rumble() -> void:
	_bus.mid_event.announce_hazard_struck(1, MidEvent.Kind.LIGHTNING)
	_bus.mid_event.announce_hazard_struck(2, MidEvent.Kind.DEBRIS)
	var blasts_before: int = _rig.explosions.active_count() + _rig.explosions.pending_count()
	_bus.mid_event.announce_ace_downed(Vector3(2.0, 3.0, 0.0))
	var _shakes: GdUnitAssert = assert_array(_traumas).is_equal(
		[CameraJuice.LIGHTNING_TRAUMA, CameraJuice.DEBRIS_TRAUMA, CameraJuice.ACE_DOWN_TRAUMA]
	)
	var _rumbles_once_each: GdUnitAssert = assert_array(_rumbles).is_equal(
		[RumbleDirector.THUNDER_STRONG, RumbleDirector.ACE_STRONG]
	)
	var _blasts: GdUnitAssert = (
		assert_int(_rig.explosions.active_count() + _rig.explosions.pending_count())
		. is_greater(blasts_before)
	)


func _on_trauma(amount: float) -> void:
	_traumas.append(amount)


func _on_rumbled(_weak: float, strong: float, _seconds: float) -> void:
	_rumbles.append(strong)
