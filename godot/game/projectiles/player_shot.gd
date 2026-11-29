class_name PlayerShot
extends Area3D
## One gravity shot from the player's arm cannon: a glowing bolt that arcs under
## gravity and points along its velocity. ShotPool owns and recycles it, and
## calls step() from its own physics tick so motion is deterministic in tests.
## Enemies (#23) detect it on the PLAYER_SHOTS layer.

## The shot's life ran out; the pool parks it for reuse.
signal expired(shot: PlayerShot)
## The shot's life ran out without hitting anything, at `position`.
signal missed(position: Vector3)

const RADIUS: float = 0.3
const BOLT_SIZE: Vector3 = Vector3(0.4, 0.4, 1.6)
const BOLT_COLOR: Color = Color(1.0, 0.96, 0.3)
const BOLT_GLOW: float = 5.0
## Hit points a shot takes from an enemy.
const DAMAGE: int = 1
## The plain bolt's look (no power-up).
const PLAIN: int = -1
## Power-up bolts (#145) glow harder in their PowerUp colour, Pierce hardest;
## each look stretches the bolt by its scale (Spread's tracers run long).
const POWERED_GLOW: float = 7.0
const PIERCE_GLOW: float = 14.0
const LOOK_SCALES: Array[Vector3] = [
	Vector3(0.9, 0.9, 1.7),
	Vector3(0.8, 0.8, 1.2),
	Vector3(1.5, 1.5, 1.4),
	Vector3.ONE,
]

static var _bolt_mesh: BoxMesh
static var _bolt_material: StandardMaterial3D
static var _powered_materials: Dictionary[int, StandardMaterial3D] = {}

var velocity: Vector3 = Vector3.ZERO
var fall_rate: float = 0.0
var life_left: float = 0.0
## Pierce (#145): the shot passes through enemies instead of being spent.
var pierce: bool = false
## The ids of the enemies a piercing shot already went through.
var pierced: Array[int] = []

var _bolt: MeshInstance3D = MeshInstance3D.new()
var _look: int = PLAIN


func _init() -> void:
	var shape: CollisionShape3D = CollisionShape3D.new()
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = RADIUS
	shape.shape = sphere
	add_child(shape)
	_bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bolt.mesh = _shared_mesh()
	_bolt.material_override = _shared_material()
	add_child(_bolt)
	monitoring = false
	park()


## Start flying from `origin` at `launch_velocity` for `life` seconds.
func launch(origin: Vector3, launch_velocity: Vector3, life: float, fall_gravity: float) -> void:
	position = origin
	velocity = launch_velocity
	life_left = life
	fall_rate = fall_gravity
	collision_layer = PhysicsLayers.PLAYER_SHOTS
	collision_mask = PhysicsLayers.ENEMIES
	visible = true
	dress(PLAIN)
	_orient()


## Wear the look of power-up `kind` (a PowerUp.Kind, or PLAIN); Pierce also
## makes the shot pass through enemies. ShotPool.fire() leaves a shot PLAIN.
func dress(kind: int) -> void:
	_look = kind
	pierce = kind == PowerUp.Kind.PIERCE
	pierced.clear()
	if kind == PLAIN or kind == PowerUp.Kind.SHIELD:
		_bolt.material_override = _shared_material()
		_bolt.scale = Vector3.ONE
		return
	_bolt.material_override = _powered_material(kind)
	_bolt.scale = LOOK_SCALES[kind]


## The look the shot wears: a PowerUp.Kind, or PLAIN.
func look() -> int:
	return _look


## Take the shot out of play: hidden and on no collision layer.
func park() -> void:
	life_left = 0.0
	velocity = Vector3.ZERO
	collision_layer = 0
	collision_mask = 0
	visible = false


func is_live() -> bool:
	return life_left > 0.0


## Spend the shot (it hit something); the pool recycles it.
func spend() -> void:
	if is_live():
		life_left = 0.0
		expired.emit(self)


func step(delta: float) -> void:
	if not is_live():
		return
	velocity = Ballistics.fall(velocity, fall_rate, delta)
	position += velocity * delta
	_orient()
	life_left -= delta
	if life_left <= 1e-6:
		life_left = 0.0
		missed.emit(position)
		expired.emit(self)


func _orient() -> void:
	if velocity.length_squared() > 1e-6:
		basis = Basis.looking_at(velocity.normalized(), Vector3.BACK)


static func _shared_mesh() -> BoxMesh:
	if _bolt_mesh == null:
		_bolt_mesh = BoxMesh.new()
		_bolt_mesh.size = BOLT_SIZE
	return _bolt_mesh


static func _powered_material(kind: int) -> StandardMaterial3D:
	if not _powered_materials.has(kind):
		var color: Color = PowerUp.color_of(kind as PowerUp.Kind)
		var made: StandardMaterial3D = StandardMaterial3D.new()
		made.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		made.albedo_color = color.lightened(0.35)
		made.emission_enabled = true
		made.emission = color
		made.emission_energy_multiplier = (
			PIERCE_GLOW if kind == PowerUp.Kind.PIERCE else POWERED_GLOW
		)
		_powered_materials[kind] = made
	return _powered_materials[kind]


static func _shared_material() -> StandardMaterial3D:
	if _bolt_material == null:
		_bolt_material = StandardMaterial3D.new()
		_bolt_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_bolt_material.albedo_color = BOLT_COLOR
		_bolt_material.emission_enabled = true
		_bolt_material.emission = BOLT_COLOR
		_bolt_material.emission_energy_multiplier = BOLT_GLOW
	return _bolt_material
