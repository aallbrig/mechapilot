class_name EvadeAfterimage
extends MultiMeshInstance3D
## The Evade's afterimage (#107): while the burst runs, a translucent cyan
## ghost of the mech is left behind every GHOST_SPACING seconds, and each one
## shrinks and fades over GHOST_LIFE. One MultiMesh with a shared additive
## material, so the whole trail is a single draw call, and it hides itself
## (no draw at all) once the last ghost fades.
##
## It only reacts: MechFeedback calls start() when the mech evades and feeds
## it every motion sample. It lives in world space, so the ghosts stay where
## the mech was.

## Seconds the trail keeps dropping ghosts (the Evade window), and between them.
const TRAIL_SECONDS: float = 0.35
const GHOST_SPACING: float = 0.035
## Seconds a ghost takes to fade, and how many can show at once.
const GHOST_LIFE: float = 0.3
const MAX_GHOSTS: int = 12
## A ghost's size (units, at mech scale 1): about the mech's body.
const GHOST_RADIUS: float = 0.55
const GHOST_HEIGHT: float = 1.5
## A ghost starts at this alpha and size, ending at END_SCALE of it.
const START_ALPHA: float = 0.55
const END_SCALE: float = 0.6
const COLOR: Color = Color(0.35, 0.85, 1.0)

var _ages: Array[float] = []
var _spots: Array[Vector3] = []
var _scales: Array[float] = []
var _trail_left: float = 0.0
var _since_ghost: float = 0.0


func _init() -> void:
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var shape: SphereMesh = SphereMesh.new()
	shape.radius = GHOST_RADIUS
	shape.height = GHOST_HEIGHT
	shape.radial_segments = 10
	shape.rings = 5
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.vertex_color_use_as_albedo = true
	material.disable_fog = true
	material.no_depth_test = false
	shape.material = material
	var ghosts: MultiMesh = MultiMesh.new()
	ghosts.transform_format = MultiMesh.TRANSFORM_3D
	ghosts.use_colors = true
	ghosts.mesh = shape
	ghosts.instance_count = MAX_GHOSTS
	ghosts.visible_instance_count = 0
	multimesh = ghosts
	visible = false


## The mech evaded: drop ghosts for TRAIL_SECONDS, the first one now.
func start() -> void:
	_trail_left = TRAIL_SECONDS
	_since_ghost = GHOST_SPACING


## One motion sample of the mech: age the ghosts and, while the trail runs,
## leave a new one where the mech is.
func on_motion(sample: MechMotionSample) -> void:
	var delta: float = maxf(sample.delta, 0.0)
	for i: int in range(_ages.size() - 1, -1, -1):
		_ages[i] += delta
		if _ages[i] >= GHOST_LIFE:
			_ages.remove_at(i)
			_spots.remove_at(i)
			_scales.remove_at(i)
	if _trail_left > 0.0:
		_since_ghost += delta
		if _since_ghost >= GHOST_SPACING:
			_since_ghost = 0.0
			_drop(sample.position, sample.scale)
		_trail_left -= delta
	_show()


## Stop the trail and clear every ghost (the mech broke apart).
func clear() -> void:
	_trail_left = 0.0
	_ages.clear()
	_spots.clear()
	_scales.clear()
	_show()


## How many ghosts are on show.
func showing() -> int:
	return _ages.size()


func _drop(at: Vector3, mech_scale: float) -> void:
	if _ages.size() >= MAX_GHOSTS:
		_ages.remove_at(0)
		_spots.remove_at(0)
		_scales.remove_at(0)
	_ages.append(0.0)
	_spots.append(at)
	_scales.append(mech_scale)


func _show() -> void:
	var count: int = _ages.size()
	multimesh.visible_instance_count = count
	visible = count > 0
	for i: int in count:
		var k: float = _ages[i] / GHOST_LIFE
		var grow: float = _scales[i] * lerpf(1.0, END_SCALE, k)
		multimesh.set_instance_transform(
			i, Transform3D(Basis.from_scale(Vector3.ONE * grow), _spots[i])
		)
		var tint: Color = COLOR
		tint.a = START_ALPHA * (1.0 - k) * (1.0 - k)
		multimesh.set_instance_color(i, tint)
