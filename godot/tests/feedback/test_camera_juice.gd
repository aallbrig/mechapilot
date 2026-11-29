extends GdUnitTestSuite
## The camera's share of the juice (#26): a still camera while firing (#174),
## a small fixed kill shake whatever the Combo, big shakes with roll for hits,
## deaths and bosses, and the settings that turn camera motion and hit-stop off.

var _bus: EventBus
var _camera: CameraJuice
var _time: TimeScaleDirector
var _trauma: Array[float] = []
var _rolls: Array[bool] = []
var _punches: Array[float] = []


func before_test() -> void:
	_trauma.clear()
	_rolls.clear()
	_punches.clear()
	_bus = EventBus.new()
	_camera = CameraJuice.new()
	add_child(_camera)
	_camera.bind(_bus)
	_time = TimeScaleDirector.new()
	add_child(_time)
	_time.bind(_bus)
	var _a: int = _camera.trauma_requested.connect(_on_trauma)
	var _c: int = _camera.fov_punch_requested.connect(_on_punch)


func after_test() -> void:
	_time.free()
	_camera.free()
	_bus.free()


func _on_trauma(amount: float, roll: bool) -> void:
	_trauma.append(amount)
	_rolls.append(roll)


func _on_punch(degrees: float) -> void:
	_punches.append(degrees)


func _settings(shake: bool, reduced_motion: bool) -> GameSettings:
	var settings: GameSettings = GameSettings.new()
	settings.screen_shake = shake
	settings.reduced_motion = reduced_motion
	return settings


## The shake requests of one kill at Combo `multiplier`, as "amount roll".
func _kill_at(multiplier: int) -> String:
	_trauma.clear()
	_rolls.clear()
	_bus.run.announce_kill_scored(100 * multiplier, multiplier, Vector3.ZERO)
	var seen: PackedStringArray = PackedStringArray()
	for i: int in _trauma.size():
		var _added: bool = seen.append("%.3f %s" % [_trauma[i], _rolls[i]])
	return " ".join(seen)


## #174: a kill's shake is small and fixed. The Combo no longer grows it, so a
## long chain stays readable, and it never rolls the camera.
func test_kill_shake_ignores_combo() -> void:
	var single: String = _kill_at(1)
	var shakes: Array[String] = []
	for multiplier: int in range(1, RunRules.COMBO_MAX_MULTIPLIER + 1):
		shakes.append(_kill_at(multiplier))
	var expected: Array[String] = []
	for _m: int in RunRules.COMBO_MAX_MULTIPLIER:
		expected.append("%.3f false" % CameraJuice.KILL_TRAUMA)
	var _same: GdUnitAssert = assert_array(shakes).is_equal(expected)
	var _shakes: GdUnitAssert = assert_str(single).is_not_empty()
	var _small: GdUnitAssert = assert_float(CameraJuice.KILL_TRAUMA).is_less(
		CameraJuice.HIT_TRAUMA * 0.5
	)


func test_reduced_motion_disables_shake_and_hitstop() -> void:
	_bus.profile.announce_settings_changed(_settings(true, true))
	_bus.player.announce_player_fired(Vector3.ZERO, Vector3.RIGHT)
	_bus.enemy.announce_enemy_destroyed(
		1, EnemyKind.Kind.FIGHTER, Vector3.ZERO, DestroyCause.Cause.SHOT
	)
	_bus.run.announce_kill_scored(800, 8, Vector3.ZERO)
	_bus.player.announce_armor_changed(70, 100, -30)
	_bus.player.announce_player_destroyed(Vector3.ZERO, DestroyCause.Cause.SHOT)
	_bus.boss.announce_boss_defeated(&"albatross", Vector3.ZERO)
	var _no_shake: GdUnitAssert = assert_array(_trauma).is_empty()
	var _no_punch: GdUnitAssert = assert_array(_punches).is_empty()
	var _no_hitstop: GdUnitAssert = assert_float(_time.time_scale()).is_not_equal(
		TimeScaleDirector.HITSTOP_SCALE
	)


func test_reduced_motion_cancels_a_running_hitstop() -> void:
	_bus.enemy.announce_enemy_destroyed(
		1, EnemyKind.Kind.FIGHTER, Vector3.ZERO, DestroyCause.Cause.SHOT
	)
	var frozen: float = _time.time_scale()
	_bus.profile.announce_settings_changed(_settings(true, true))
	var _frozen: GdUnitAssert = assert_float(frozen).is_equal(TimeScaleDirector.HITSTOP_SCALE)
	var _released: GdUnitAssert = assert_float(_time.time_scale()).is_equal(1.0)


func test_shake_toggle_turns_off_camera_motion_but_keeps_hitstop() -> void:
	_bus.profile.announce_settings_changed(_settings(false, false))
	_bus.player.announce_player_fired(Vector3.ZERO, Vector3.RIGHT)
	_bus.run.announce_kill_scored(100, 1, Vector3.ZERO)
	_bus.enemy.announce_enemy_destroyed(
		1, EnemyKind.Kind.FIGHTER, Vector3.ZERO, DestroyCause.Cause.SHOT
	)
	var _no_shake: GdUnitAssert = assert_array(_trauma).is_empty()
	var _no_punch: GdUnitAssert = assert_array(_punches).is_empty()
	var _hitstop: GdUnitAssert = assert_float(_time.time_scale()).is_equal(
		TimeScaleDirector.HITSTOP_SCALE
	)


## #174: firing never moves the camera. The shot's punch is the muzzle flash,
## the shot sound and the mech's arm and limb kick, so a held trigger (ten
## shots a second) leaves the view still. There is no kick signal at all.
func test_shot_requests_no_camera_motion() -> void:
	for _i: int in 10:
		_bus.player.announce_player_fired(Vector3.ZERO, Vector3.RIGHT)
		_bus.player.announce_player_fired(Vector3.ZERO, Vector3.DOWN)
	var _no_shake: GdUnitAssert = assert_array(_trauma).is_empty()
	var _no_punch: GdUnitAssert = assert_array(_punches).is_empty()
	var _no_kick: GdUnitAssert = assert_bool(_camera.has_signal(&"kick_requested")).is_false()


func test_hits_deaths_and_boss_kills_shake_and_punch() -> void:
	_bus.player.announce_armor_changed(100, 100, 30)
	var healed: int = _trauma.size()
	_bus.player.announce_armor_changed(70, 100, -30)
	_bus.player.announce_player_destroyed(Vector3.ZERO, DestroyCause.Cause.SHOT)
	_bus.boss.announce_boss_defeated(&"albatross", Vector3.ZERO)
	var _repair_is_calm: GdUnitAssert = assert_int(healed).is_equal(0)
	var _three: GdUnitAssert = assert_array(_trauma).contains_exactly(
		[CameraJuice.HIT_TRAUMA, CameraJuice.DEATH_TRAUMA, CameraJuice.BOSS_DEFEAT_TRAUMA]
	)
	var _punched: GdUnitAssert = assert_array(_punches).has_size(3)
	# Only the big moments roll the camera (#174).
	var _rolled: GdUnitAssert = assert_array(_rolls).is_equal([true, true, true])


## The shake and FOV punch the last event asked for, as [trauma, punch], then
## forget them for the next event.
func _take_juice() -> Array[float]:
	var trauma: float = _trauma[0] if _trauma.size() == 1 else -1.0
	var punch: float = _punches[0] if _punches.size() == 1 else 0.0
	_trauma.clear()
	_punches.clear()
	return [trauma, punch]


## #174: a boss phase change is a big moment: a clearly bigger beat than a hit
## (more shake and a bigger FOV punch) and no bigger than the player's death.
func test_phase_change_lands_between_hit_and_death() -> void:
	_bus.player.announce_armor_changed(70, 100, -30)
	var hit: Array[float] = _take_juice()
	_bus.boss.announce_boss_phase_changed(1, 3)
	var phase: Array[float] = _take_juice()
	_bus.player.announce_player_destroyed(Vector3.ZERO, DestroyCause.Cause.SHOT)
	var death: Array[float] = _take_juice()
	var _shake_over_hit: GdUnitAssert = assert_float(phase[0]).is_greater(hit[0])
	var _punch_over_hit: GdUnitAssert = assert_float(phase[1]).is_greater(hit[1])
	var _shake_to_death: GdUnitAssert = assert_float(death[0]).is_greater_equal(phase[0])
	var _punch_to_death: GdUnitAssert = assert_float(death[1]).is_greater_equal(phase[1])
	var _all_roll: GdUnitAssert = assert_array(_rolls).is_equal([true, true, true])
