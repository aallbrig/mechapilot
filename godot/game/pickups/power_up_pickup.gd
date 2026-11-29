class_name PowerUpPickup
extends Node3D
## A power-up pickup (#145): a spinning gem in its PowerUp colour inside a
## white ring, with the kind's letter on it. It drifts down more gently than a
## Repair Kit, is pulled toward a nearby mech by the same PickupMagnet, blinks
## faster and faster over its last BLINK_FROM seconds and despawns after
## LIFETIME. The player collects it by flying through it, which reports
## through PlayerMech.collect_power_up() (the rules decide what it does).

## Collected by the mech.
signal collected(kind: PowerUp.Kind)

const LIFETIME: float = 8.0
const GRAVITY: float = 1.5 * Pace.GAME_SPEED * Pace.GAME_SPEED
const TERMINAL_FALL: float = 1.2 * Pace.GAME_SPEED
const RADIUS: float = 0.7
const BLINK_FROM: float = 2.5
## The blink speeds up from BLINK_RATE to BLINK_RATE_LAST as the pickup expires.
const BLINK_RATE: float = 5.0
const BLINK_RATE_LAST: float = 14.0
const BLINK_HIDDEN_SHARE: float = 0.4
const SPIN_RATE: float = 3.0
const PULSE_RATE: float = 6.0
const PULSE_SIZE: float = 0.15
const GEM_SIZE: Vector3 = Vector3(0.55, 0.55, 0.55)
const GEM_GLOW: float = 4.0
const RING_RADIUS: float = 0.62
const RING_WIDTH: float = 0.09
const LETTER_SIZE: int = 72
const LETTER_PIXEL: float = 0.01

static var _gem_mesh: BoxMesh
static var _ring_mesh: TorusMesh
static var _ring_material: StandardMaterial3D
static var _gem_materials: Dictionary[int, StandardMaterial3D] = {}

## The mech that can collect it; the spawner sets it.
var collector: PlayerMech
var velocity: Vector3 = Vector3.ZERO

var _kind: PowerUp.Kind = PowerUp.Kind.SPREAD
var _age: float = 0.0
var _spent: bool = false
var _look: Node3D = Node3D.new()
var _gem: MeshInstance3D = MeshInstance3D.new()
var _letter: Label3D = Label3D.new()


func _init(kind: PowerUp.Kind = PowerUp.Kind.SPREAD) -> void:
	_kind = kind
	add_child(_look)
	_gem.mesh = _shared_gem()
	_gem.material_override = _gem_material(kind)
	_gem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_gem.basis = Basis(Vector3(1.0, 0.0, 1.0).normalized(), PI / 4.0)
	_look.add_child(_gem)
	var ring: MeshInstance3D = MeshInstance3D.new()
	ring.mesh = _shared_ring()
	ring.material_override = _shared_ring_material()
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.basis = Basis(Vector3.RIGHT, PI / 2.0)
	add_child(ring)
	_letter.text = PowerUp.name_of(kind).left(1)
	_letter.font_size = LETTER_SIZE
	_letter.pixel_size = LETTER_PIXEL
	_letter.outline_size = 12
	_letter.modulate = Color.WHITE
	_letter.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_letter.no_depth_test = true
	_letter.position = Vector3(0.0, 0.0, 0.5)
	add_child(_letter)


func _physics_process(delta: float) -> void:
	step(delta)
	if _spent:
		queue_free()


func step(delta: float) -> void:
	if _spent:
		return
	_age += delta
	if _age >= LIFETIME - 1e-6:
		_spent = true
		visible = false
		return
	if PickupMagnet.is_pulling(position, collector):
		velocity = PickupMagnet.pull(position, velocity, collector, delta)
	else:
		velocity.y = maxf(velocity.y - GRAVITY * delta, -TERMINAL_FALL)
	position += velocity * delta
	position.z = 0.0
	_look.rotation.y += SPIN_RATE * delta
	_look.scale = Vector3.ONE * (1.0 + sin(_age * PULSE_RATE) * PULSE_SIZE)
	visible = blink_visible()
	if collector != null and collector.is_alive():
		var gap: Vector3 = collector.position - position
		gap.z = 0.0
		if gap.length() <= RADIUS + collector.contact_radius():
			_spent = true
			visible = false
			collector.collect_power_up(_kind)
			collected.emit(_kind)


## Whether the blink shows the pickup now: always, until its last BLINK_FROM
## seconds, then on and off, faster as it nears despawn.
func blink_visible() -> bool:
	var left: float = LIFETIME - _age
	if left > BLINK_FROM:
		return true
	var urgency: float = 1.0 - clampf(left / BLINK_FROM, 0.0, 1.0)
	var rate: float = lerpf(BLINK_RATE, BLINK_RATE_LAST, urgency)
	return fposmod((BLINK_FROM - left) * rate, 1.0) > BLINK_HIDDEN_SHARE


func power_up_kind() -> PowerUp.Kind:
	return _kind


## Collected or expired; it frees itself on the next physics tick.
func is_spent() -> bool:
	return _spent


static func _shared_gem() -> BoxMesh:
	if _gem_mesh == null:
		_gem_mesh = BoxMesh.new()
		_gem_mesh.size = GEM_SIZE
	return _gem_mesh


static func _shared_ring() -> TorusMesh:
	if _ring_mesh == null:
		_ring_mesh = TorusMesh.new()
		_ring_mesh.inner_radius = RING_RADIUS - RING_WIDTH
		_ring_mesh.outer_radius = RING_RADIUS
		_ring_mesh.rings = 24
		_ring_mesh.ring_segments = 6
	return _ring_mesh


static func _shared_ring_material() -> StandardMaterial3D:
	if _ring_material == null:
		_ring_material = StandardMaterial3D.new()
		_ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ring_material.albedo_color = Color.WHITE
		_ring_material.emission_enabled = true
		_ring_material.emission = Color.WHITE
		_ring_material.emission_energy_multiplier = 2.0
	return _ring_material


static func _gem_material(kind: PowerUp.Kind) -> StandardMaterial3D:
	if not _gem_materials.has(kind):
		var color: Color = PowerUp.color_of(kind)
		var made: StandardMaterial3D = StandardMaterial3D.new()
		made.albedo_color = color
		made.emission_enabled = true
		made.emission = color
		made.emission_energy_multiplier = GEM_GLOW
		_gem_materials[kind] = made
	return _gem_materials[kind]
