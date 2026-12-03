class_name EnergyShield
extends MeshInstance3D
## The player mech's energy shield bubble (#196): it shows the respawn window
## (the mech cannot be hurt) and breaks with a flare when the window closes.
## Its life is a ShieldState; this node draws it as an additive sphere with a
## fresnel edge, a scrolling hex lattice, a ripple where a hit glanced off and
## a break that flares every cell and drops it as the bubble swells.
## (A boss wears its shield over its own hull instead: BossLook.)
##
## One shared material and sphere mesh for every bubble (its state is per
## instance), so it is one draw while it shows and none while down.

const PLAYER_COLOR: Color = Color(0.35, 0.85, 1.0)

const UP_PARAM: StringName = &"shield_up"
const BREAK_PARAM: StringName = &"shield_break"
const COLOR_PARAM: StringName = &"shield_color"
const RIPPLE_AT_PARAM: StringName = &"ripple_at"
const RIPPLE_AGE_PARAM: StringName = &"ripple_age"

static var _sphere: SphereMesh

var _life: ShieldState = ShieldState.new()


func _init() -> void:
	if _sphere == null:
		_sphere = SphereMesh.new()
		_sphere.radius = 1.0
		_sphere.height = 2.0
		_sphere.radial_segments = 24
		_sphere.rings = 12
	mesh = _sphere
	material_override = MaterialFx.SHIELD_MATERIAL
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_instance_shader_parameter(COLOR_PARAM, PLAYER_COLOR)
	_show()


## The bubble's radius (world units, before its parents' scale).
func set_radius(radius: float) -> void:
	scale = Vector3.ONE * maxf(radius, 0.01)


## Its life: up, breaking or down, and its ripple.
func life() -> ShieldState:
	return _life


## Bring the bubble up (fading in), unless it already is.
func raise() -> void:
	_life.raise()
	_show()


## Break it: the flare, then down.
func break_now() -> void:
	_life.break_now()
	_show()


## Hide it at once, with no break.
func drop() -> void:
	_life.drop()
	_show()


## A hit glanced off at `at` (world space): a ring runs out from there.
func ripple(at: Vector3) -> void:
	if not _life.ripple(at):
		return
	var centre: Vector3 = global_position if is_inside_tree() else position
	var from_centre: Vector3 = at - centre
	if from_centre.length_squared() < 1e-6:
		from_centre = Vector3.BACK
	set_instance_shader_parameter(RIPPLE_AT_PARAM, from_centre.normalized())
	_show()


## Move it on by `delta` seconds.
func advance(delta: float) -> void:
	if not _life.is_shown():
		return
	_life.advance(delta)
	_show()


func is_up() -> bool:
	return _life.is_up()


func is_breaking() -> bool:
	return _life.is_breaking()


func _show() -> void:
	visible = _life.is_shown()
	set_instance_shader_parameter(UP_PARAM, _life.strength())
	set_instance_shader_parameter(BREAK_PARAM, _life.break_progress())
	set_instance_shader_parameter(RIPPLE_AGE_PARAM, _life.ripple_age())
