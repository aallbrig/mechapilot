class_name PowerUpGear
extends Node3D
## The power-up the player mech wears (#145), as a child of the mech. The rules
## decide which one is active; PlayerBusLink hands it here through equip() and
## unequip(), and the mech asks it how to fire and whether a hit lands:
##
##   Spread  arcs() shots per trigger pull, PowerUp.SPREAD_ANGLE apart
##   Rapid   fire_interval() scales the mech's interval by RAPID_INTERVAL_SCALE
##   Pierce  look() dresses every shot to pass through enemies
##   Shield  a pulsing bubble; absorb() refuses the next hit, pops it
##           (shield_broke) and then refuses hits for SHIELD_GRACE, so one
##           burst cannot land through the pop
##
## It holds nothing between Runs: the rules end the power-up on a lost life,
## a new Run and the Title, and unequip() takes it off.

## The Shield bubble absorbed a hit at `position` and popped.
signal shield_broke(position: Vector3)

## No power-up is worn.
const NONE: int = -1
## After the Shield pops, hits are refused this long (s), as after a hit.
const SHIELD_GRACE: float = RunRules.HIT_INVULNERABILITY
## The Shield bubble: its diameter against the contact radius, its look and pulse.
const SHIELD_SIZE: float = 2.6
const SHIELD_ALPHA: float = 0.28
const SHIELD_GLOW: float = 2.5
const SHIELD_PULSE_RATE: float = 6.0
const SHIELD_PULSE_SIZE: float = 0.06

var _worn: int = NONE
var _shield_up: bool = false
var _grace: float = 0.0
var _clock: float = 0.0
var _bubble: MeshInstance3D = MeshInstance3D.new()


## A gear whose Shield bubble fits a mech of `contact_radius`.
func _init(contact_radius: float = 0.5) -> void:
	name = "PowerUpGear"
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = contact_radius * SHIELD_SIZE * 0.5
	sphere.height = sphere.radius * 2.0
	sphere.radial_segments = 24
	sphere.rings = 12
	var color: Color = PowerUp.color_of(PowerUp.Kind.SHIELD)
	var skin: StandardMaterial3D = StandardMaterial3D.new()
	skin.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	skin.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	skin.cull_mode = BaseMaterial3D.CULL_DISABLED
	skin.albedo_color = Color(color.r, color.g, color.b, SHIELD_ALPHA)
	skin.emission_enabled = true
	skin.emission = color
	skin.emission_energy_multiplier = SHIELD_GLOW
	_bubble.mesh = sphere
	_bubble.material_override = skin
	_bubble.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bubble.name = "ShieldBubble"
	_bubble.visible = false
	add_child(_bubble)


## Advance the grace after a pop and the bubble's pulse by `delta` seconds.
func tick(delta: float) -> void:
	_grace = maxf(_grace - delta, 0.0)
	_clock += delta
	if _bubble.visible:
		_bubble.scale = Vector3.ONE * (1.0 + sin(_clock * SHIELD_PULSE_RATE) * SHIELD_PULSE_SIZE)


## Wear power-up `kind` (the rules made it active): it replaces any other.
func equip(kind: PowerUp.Kind) -> void:
	_worn = kind
	_set_shield(kind == PowerUp.Kind.SHIELD)


## Stop wearing power-up `kind`, if it is the one worn.
func unequip(kind: PowerUp.Kind) -> void:
	if _worn != kind:
		return
	_worn = NONE
	_set_shield(false)


## The PowerUp.Kind worn, or NONE.
func worn() -> int:
	return _worn


## True while the Shield bubble is up.
func is_shielded() -> bool:
	return _shield_up


## A hit arrives: true when the gear takes it instead of the mech (the Shield
## pops, or the grace after a pop is still running).
func absorb() -> bool:
	if _grace > 0.0:
		return true
	if not _shield_up:
		return false
	_set_shield(false)
	_grace = SHIELD_GRACE
	shield_broke.emit(global_position if is_inside_tree() else position)
	return true


## The seconds between shots for a mech whose own interval is `base`.
func fire_interval(base: float) -> float:
	return base * PowerUp.RAPID_INTERVAL_SCALE if _worn == PowerUp.Kind.RAPID else base


## Shots per trigger pull.
func arcs() -> int:
	return PowerUp.SPREAD_ARCS if _worn == PowerUp.Kind.SPREAD else 1


## The look every shot wears now (a PowerUp.Kind, or PlayerShot.PLAIN).
func look() -> int:
	return _worn


## Show or hide the bubble with the mech (hidden while it is destroyed).
func show_with_mech(alive: bool) -> void:
	_bubble.visible = _shield_up and alive


## Drop the grace after a pop (a respawn).
func reset_grace() -> void:
	_grace = 0.0


## The Shield bubble (shown while the Shield is up).
func bubble() -> MeshInstance3D:
	return _bubble


func _set_shield(up: bool) -> void:
	_shield_up = up
	_bubble.visible = up
	_clock = 0.0
	_bubble.scale = Vector3.ONE
