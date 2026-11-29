class_name LeaderMarks
extends MultiMeshInstance3D
## The accent of every Squadron leader in play (#143): a bright ring around the
## lead craft that pulses, so the point of a formation reads at a glance and
## stays marked after the break. Drawn as one MultiMesh, one draw call however
## many leaders fly (#84's draw-call budget), in a colour no other effect uses.

const COLOR: Color = Color(0.3, 1.0, 0.95)
## HDR brightness, so the Environment's glow blooms it.
const ENERGY: float = 2.5
## The ring's radius, in units of the leader's model length.
const RING_SHARE: float = 0.55
const RING_THICKNESS: float = 0.12
## The pulse: how much the ring grows and how fast (cycles per second).
const PULSE: float = 0.12
const PULSE_RATE: float = 1.5
const GROW_CHUNK: int = 8

static var _mesh: TorusMesh
static var _material: StandardMaterial3D

var _clock: float = 0.0


func _init() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = _ring()
	material_override = _ring_material()
	multimesh.visible_instance_count = 0


## Ring every leader among `looks`, and nothing else; `delta` advances the pulse.
func show_marks(looks: Array[EnemyLook], delta: float) -> void:
	_clock = fmod(_clock + maxf(delta, 0.0), 1.0 / PULSE_RATE)
	var leaders: Array[EnemyLook] = []
	for look: EnemyLook in looks:
		if look.is_leader() and look.is_inside_tree():
			leaders.append(look)
	if leaders.size() > multimesh.instance_count:
		# Resizing clears the buffer; every shown instance is rewritten below.
		multimesh.instance_count = ceili(leaders.size() / float(GROW_CHUNK)) * GROW_CHUNK
	var into_field: Transform3D = global_transform.affine_inverse()
	var pulse: float = 1.0 + PULSE * sin(_clock * PULSE_RATE * TAU)
	# The torus lies in XZ; turn it to face the camera (the play plane is XY).
	var facing: Basis = Basis(Vector3.RIGHT, PI / 2.0)
	for i: int in leaders.size():
		var look: EnemyLook = leaders[i]
		var reach: float = EnemyLook.MODEL_LENGTH * look.global_basis.get_scale().x * RING_SHARE
		var at: Transform3D = Transform3D(
			facing.scaled(Vector3.ONE * reach * pulse), look.global_position
		)
		multimesh.set_instance_transform(i, into_field * at)
		var shine: Color = COLOR * ENERGY
		shine.a = 1.0
		multimesh.set_instance_color(i, shine)
	multimesh.visible_instance_count = leaders.size()


## How many leaders are ringed now.
func shown() -> int:
	return multimesh.visible_instance_count


static func _ring() -> TorusMesh:
	if _mesh == null:
		_mesh = TorusMesh.new()
		_mesh.inner_radius = 1.0 - RING_THICKNESS
		_mesh.outer_radius = 1.0
		_mesh.rings = 24
		_mesh.ring_segments = 6
	return _mesh


static func _ring_material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_material.vertex_color_use_as_albedo = true
	return _material
