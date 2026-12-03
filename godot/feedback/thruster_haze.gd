class_name ThrusterHaze
extends MeshInstance3D
## Heat haze behind the mech's main thrusters: the sky behind each nozzle
## shimmers (thruster_haze.gdshader reads the screen through scrolling noise).
## It grows with thrust and swells during an Evade, so a boost and a dodge
## read as raw power.
##
## Cheap on purpose (WebGL2): every nozzle's quad is in ONE ImmediateMesh with
## ONE shared screen-reading material, so all the haze is one draw and one
## screen copy, and when no quad shows the mesh hides, so there is no draw and
## no copy at all. It draws before the flames (render priority), so the copy
## taken before transparents never paints over a flame. Off with reduced motion,
## like every other distortion.
##
## MechFeedback mounts it on the nozzles and drives it from the mech's motion.

const HAZE_SHADER: Shader = preload("res://feedback/thruster_haze.gdshader")
## Strength from thrust (0..1) at full thrust, and its peak in an Evade.
const THRUST_STRENGTH: float = 0.6
const EVADE_STRENGTH: float = 1.0
## Seconds the Evade swell lasts (it eases back to the thrust level).
const EVADE_SECONDS: float = 0.45
## Strength rises and falls at these rates (1/s).
const RISE_RATE: float = 8.0
const FALL_RATE: float = 3.0
## Below this strength nothing is drawn.
const VISIBLE_FROM: float = 0.02
## A quad's size at full strength (units, before the mech's scale): its width,
## its length along the exhaust, and how far behind the nozzle it starts.
const WIDTH: float = 0.9
const LENGTH: float = 2.6
const OFFSET: float = 0.15
## A quad keeps this share of its length at no strength.
const MIN_LENGTH: float = 0.5
## The camera looks down -z at the play plane, so a quad faces +z.
const TOWARD_CAMERA: Vector3 = Vector3.BACK
## Drawn before the flames and the other transparents.
const RENDER_PRIORITY: int = -2

var _nozzles: Array[Node3D] = []
var _strength: float = 0.0
var _evade_left: float = 0.0
var _enabled: bool = true
var _scale: float = 1.0
var _quads: ImmediateMesh = ImmediateMesh.new()
var _material: ShaderMaterial = ShaderMaterial.new()


func _init() -> void:
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh = _quads
	_material.shader = HAZE_SHADER
	_material.render_priority = RENDER_PRIORITY
	material_override = _material
	visible = false


## Haze behind each of `nozzles` (exhaust along each one's +Y).
func attach(nozzles: Array[Node3D]) -> void:
	_nozzles.assign(nozzles)


## The mech evaded: swell for EVADE_SECONDS.
func on_evaded() -> void:
	_evade_left = EVADE_SECONDS


## One frame of the mech's motion: ease the strength and redraw the quads.
func on_motion(sample: MechMotionSample) -> void:
	var delta: float = maxf(sample.delta, 0.0)
	_scale = sample.scale
	_evade_left = maxf(_evade_left - delta, 0.0)
	var target: float = 0.0
	if _enabled:
		target = clampf(sample.thrust, 0.0, 1.0) * THRUST_STRENGTH
		if _evade_left > 0.0:
			target = maxf(target, EVADE_STRENGTH)
	var rate: float = RISE_RATE if target > _strength else FALL_RATE
	_strength = move_toward(_strength, target, delta * rate)
	_redraw()


## Reduced motion turns the haze off (JuiceSettings.flashes).
func set_enabled(on: bool) -> void:
	_enabled = on
	if not on:
		_strength = 0.0
		_evade_left = 0.0
		_redraw()


## Stop at once (the mech broke apart).
func clear() -> void:
	_strength = 0.0
	_evade_left = 0.0
	_redraw()


func strength() -> float:
	return _strength


func is_enabled() -> bool:
	return _enabled


## The one material every quad shares.
func haze_material() -> ShaderMaterial:
	return _material


## Quads in the mesh now (one per nozzle while it shows).
func quad_count() -> int:
	return _nozzles.size() if visible else 0


func _redraw() -> void:
	_quads.clear_surfaces()
	visible = _strength > VISIBLE_FROM and not _nozzles.is_empty()
	if not visible:
		return
	var length: float = LENGTH * _scale * lerpf(MIN_LENGTH, 1.0, _strength)
	var width: float = WIDTH * _scale * (0.6 + 0.4 * _strength)
	var tint: Color = Color(1.0, 1.0, 1.0, _strength)
	_quads.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for nozzle: Node3D in _nozzles:
		var origin: Vector3 = nozzle.global_position
		var along: Vector3 = nozzle.global_basis.y.normalized()
		var side: Vector3 = along.cross(TOWARD_CAMERA)
		if side.length_squared() < 1e-6:
			side = Vector3.RIGHT
		side = side.normalized() * width * 0.5
		var start: Vector3 = origin + along * OFFSET * _scale
		var end: Vector3 = start + along * length
		_corner(tint, Vector2(0.0, 0.0), start - side)
		_corner(tint, Vector2(1.0, 0.0), start + side)
		_corner(tint, Vector2(1.0, 1.0), end + side)
		_corner(tint, Vector2(0.0, 0.0), start - side)
		_corner(tint, Vector2(1.0, 1.0), end + side)
		_corner(tint, Vector2(0.0, 1.0), end - side)
	_quads.surface_end()


func _corner(tint: Color, uv: Vector2, at: Vector3) -> void:
	_quads.surface_set_color(tint)
	_quads.surface_set_uv(uv)
	_quads.surface_add_vertex(at)
