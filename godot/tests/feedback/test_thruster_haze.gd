extends GdUnitTestSuite
## The heat haze behind the main thrusters: it grows with thrust, swells on an
## Evade, costs one draw (one shared screen-reading material) and nothing at all
## when idle or with reduced motion, and draws under the flames.

const TICK: float = 1.0 / 60.0

var _feedback: MechFeedback
var _mounts: Node3D


func before_test() -> void:
	_mounts = Node3D.new()
	add_child(_mounts)
	_feedback = MechFeedback.new()
	add_child(_feedback)
	var nozzles: Array[Node3D] = []
	for x: float in [-0.4, 0.4]:
		var nozzle: Node3D = Node3D.new()
		nozzle.position = Vector3(x, 0.0, 0.0)
		nozzle.rotation.z = PI
		_mounts.add_child(nozzle)
		nozzles.append(nozzle)
	var none: Array[Node3D] = []
	_feedback.attach(nozzles, 1.0, none, 0.5, none)


func after_test() -> void:
	_feedback.free()
	_mounts.free()


func _drive(thrust: float, seconds: float) -> void:
	var s: MechMotionSample = MechMotionSample.new()
	s.velocity = Vector3(8.0, 0.0, 0.0)
	s.thrust = thrust
	s.delta = TICK
	for _i: int in roundi(seconds / TICK):
		_feedback.on_motion(s)


func test_haze_grows_with_thrust_and_peaks_on_evade() -> void:
	var haze: ThrusterHaze = _feedback.haze()
	_drive(0.4, 1.0)
	var part: float = haze.strength()
	_drive(1.0, 1.0)
	var full: float = haze.strength()
	_feedback.on_evaded()
	_drive(1.0, 0.2)
	var evading: float = haze.strength()
	_drive(1.0, ThrusterHaze.EVADE_SECONDS + 1.0)
	var settled: float = haze.strength()
	var _grows: GdUnitAssert = assert_float(full).is_greater(part)
	var _thrust_level: GdUnitAssert = assert_float(full).is_equal_approx(
		ThrusterHaze.THRUST_STRENGTH, 0.01
	)
	var _peaks: GdUnitAssert = assert_float(evading).is_greater(full)
	var _eases_back: GdUnitAssert = assert_float(settled).is_equal_approx(full, 0.01)
	# All of it is one mesh with one shared material: one quad per nozzle.
	var _one_quad_each: GdUnitAssert = assert_int(haze.quad_count()).is_equal(2)
	var _shared: GdUnitAssert = assert_object(haze.material_override).is_same(haze.haze_material())
	var _reads_screen: GdUnitAssert = assert_str(haze.haze_material().shader.code).contains(
		"hint_screen_texture"
	)


func test_haze_draws_nothing_idle_or_with_reduced_motion() -> void:
	var haze: ThrusterHaze = _feedback.haze()
	_drive(0.0, 1.0)
	var idle_drawn: bool = haze.visible
	_drive(1.0, 1.0)
	var thrust_drawn: bool = haze.visible
	var settings: GameSettings = GameSettings.new()
	settings.reduced_motion = true
	_feedback.on_settings_changed(settings)
	var off_now: bool = haze.visible
	_feedback.on_evaded()
	_drive(1.0, 0.3)
	var reduced_drawn: bool = haze.visible
	var reduced_strength: float = haze.strength()
	settings.reduced_motion = false
	_feedback.on_settings_changed(settings)
	_drive(1.0, 1.0)
	var back_on: bool = haze.visible
	var _idle: GdUnitAssert = assert_bool(idle_drawn).is_false()
	var _thrust: GdUnitAssert = assert_bool(thrust_drawn).is_true()
	var _off_at_once: GdUnitAssert = assert_bool(off_now).is_false()
	var _reduced: GdUnitAssert = assert_bool(reduced_drawn).is_false()
	var _zero: GdUnitAssert = assert_float(reduced_strength).is_equal(0.0)
	var _restored: GdUnitAssert = assert_bool(back_on).is_true()


func test_haze_draws_under_the_flames() -> void:
	var haze: ThrusterHaze = _feedback.haze()
	var lowest_flame: int = 1 << 20
	for flame: ThrusterFlame in _feedback.flames():
		for mesh: MeshInstance3D in flame.find_children("*", "MeshInstance3D", true, false):
			var material: Material = mesh.material_override
			lowest_flame = mini(lowest_flame, material.render_priority)
	var _has_flames: GdUnitAssert = assert_int(_feedback.flames().size()).is_equal(2)
	var _under: GdUnitAssert = assert_int(haze.haze_material().render_priority).is_less(
		lowest_flame
	)
	_drive(1.0, 1.0)
	_feedback.on_destroyed()
	var _gone_with_the_mech: GdUnitAssert = assert_bool(haze.visible).is_false()
