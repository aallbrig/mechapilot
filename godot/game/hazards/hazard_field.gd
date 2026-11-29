class_name HazardField
extends Node3D
## The mid-Level event's hazards in play (#146): lightning bolts and drifting
## debris. The rules decide when each strip is warned and when it strikes
## (core/mid_level_event.gd); this field shows it and resolves what it hits.
##
##   warned   the strip is fixed where the order puts it, relative to the
##            player at that moment, and flashes faster and brighter until it
##            strikes, so it is read at least its telegraph ahead
##   struck   LIGHTNING: the bolt hits the whole vertical strip at once and
##            shows for BOLT_TIME; DEBRIS: a chunk drifts along the horizontal
##            lane for the order's sweep_time, hitting whatever it touches
##
## Hits land through the CombatTarget (source HAZARD, at most once per
## strip) and on enemies through EnemyField.destroy_in() (cause HAZARD).
## Everything is cleared when the event ends, a Level starts or play stops.
##
## Listens: flow.game_state_changed, run.level_intro_started,
## mid_event.hazard_warned, mid_event.hazard_struck and mid_event.mid_event_ended.

## A strike began at `position` (camera and flash juice hook).
signal strike_started(kind: MidEvent.Kind, position: Vector3)

## The strips run this far across the sky, centred where they were warned.
const SPAN: float = 70.0
## Strips sit just behind the play plane, so fighters and shots draw over them.
const STRIP_DEPTH: float = -0.6
## How long a bolt shows after it strikes.
const BOLT_TIME: float = 0.2
## The bolt's core is this share of its strip's width.
const BOLT_SHARE: float = 0.55
## The warning's opacity as it starts and just before the strike, and its
## flashes per second as it starts and at the end.
const WARN_ALPHA_START: float = 0.18
const WARN_ALPHA_END: float = 0.6
const WARN_RATE_START: float = 4.0
const WARN_RATE_END: float = 14.0
## Debris spins this fast (rad/s).
const DEBRIS_SPIN: float = 2.5
const WARN_COLOR: Color = Color(1.0, 0.78, 0.25)
const BOLT_COLOR: Color = Color(3.0, 3.2, 4.0)
const DEBRIS_COLOR: Color = Color(0.55, 0.5, 0.48)


## One hazard on show, from its warning to the end of its strike.
class Strip:
	extends RefCounted

	var order: HazardOrder
	## A point on the strip's line (the player's place offset by the order).
	var centre: Vector3 = Vector3.ZERO
	var warning: MeshInstance3D
	var strike: MeshInstance3D = null
	var age: float = 0.0
	var striking: bool = false
	var strike_age: float = 0.0
	var hit_player: bool = false


static var _warn_material: StandardMaterial3D
static var _bolt_material: StandardMaterial3D
static var _debris_material: StandardMaterial3D

var _events: EventBus
var _field: EnemyField
var _target: CombatTarget
var _strips: Dictionary[int, Strip] = {}


## Wire the field: the bus, the enemy field it strikes and the player.
func setup(events: EventBus, field: EnemyField, target: CombatTarget) -> void:
	_events = events
	_field = field
	_target = target
	var subscribed: Array[int] = [
		_events.flow.game_state_changed.connect(_on_game_state_changed),
		_events.run.level_intro_started.connect(_on_level_intro_started),
		_events.mid_event.hazard_warned.connect(_on_hazard_warned),
		_events.mid_event.hazard_struck.connect(_on_hazard_struck),
		_events.mid_event.mid_event_ended.connect(_on_mid_event_ended),
	]
	if subscribed.count(OK) != subscribed.size():
		push_error("HazardField: could not subscribe to the bus")


## Advance every warning and strike `delta` seconds.
func step(delta: float) -> void:
	if delta <= 0.0:
		return
	for hazard_id: int in _strips.keys():
		var strip: Strip = _strips[hazard_id]
		if strip.striking:
			_step_strike(strip, delta)
			if strip.strike_age >= _strike_length(strip):
				_remove(hazard_id)
		else:
			strip.age += delta
			_show_warning(strip)


## How many hazards are on show (warned or striking).
func shown() -> int:
	return _strips.size()


## True while hazard `hazard_id` is warned and has not struck yet.
func is_warning(hazard_id: int) -> bool:
	return _strips.has(hazard_id) and not _strips[hazard_id].striking


## True while hazard `hazard_id` is striking.
func is_striking(hazard_id: int) -> bool:
	return _strips.has(hazard_id) and _strips[hazard_id].striking


## The strip of hazard `hazard_id` in the play plane (empty when not on show).
func strip_rect(hazard_id: int) -> Rect2:
	return _rect(_strips[hazard_id]) if _strips.has(hazard_id) else Rect2()


## Where hazard `hazard_id`'s debris chunk is now (its centre when none).
func chunk_position(hazard_id: int) -> Vector3:
	if not _strips.has(hazard_id):
		return Vector3.ZERO
	var strip: Strip = _strips[hazard_id]
	return strip.strike.position if strip.strike != null else strip.centre


## Remove every hazard on show.
func clear() -> void:
	for hazard_id: int in _strips.keys():
		_remove(hazard_id)


func _rect(strip: Strip) -> Rect2:
	var half: float = strip.order.half_width
	if strip.order.kind == MidEvent.Kind.LIGHTNING:
		return Rect2(strip.centre.x - half, strip.centre.y - SPAN * 0.5, half * 2.0, SPAN)
	return Rect2(strip.centre.x - SPAN * 0.5, strip.centre.y - half, SPAN, half * 2.0)


func _strike_length(strip: Strip) -> float:
	return BOLT_TIME if strip.order.kind == MidEvent.Kind.LIGHTNING else strip.order.sweep_time


func _show_warning(strip: Strip) -> void:
	var t: float = clampf(strip.age / maxf(strip.order.telegraph, RunRules.MIN_TELEGRAPH), 0.0, 1.0)
	var rate: float = lerpf(WARN_RATE_START, WARN_RATE_END, t)
	var pulse: float = 0.5 + 0.5 * cos(strip.age * rate * TAU)
	var alpha: float = lerpf(WARN_ALPHA_START, WARN_ALPHA_END, t) * (0.55 + 0.45 * pulse)
	strip.warning.transparency = 1.0 - alpha


func _step_strike(strip: Strip, delta: float) -> void:
	strip.strike_age += delta
	if strip.order.kind == MidEvent.Kind.LIGHTNING:
		strip.strike.transparency = clampf(strip.strike_age / BOLT_TIME, 0.0, 1.0)
		return
	var t: float = clampf(strip.strike_age / maxf(strip.order.sweep_time, 0.01), 0.0, 1.0)
	var across: float = (t - 0.5) * SPAN * strip.order.direction
	strip.strike.position = Vector3(strip.centre.x + across, strip.centre.y, 0.0)
	strip.strike.rotate_z(-DEBRIS_SPIN * strip.order.direction * delta)
	_resolve_chunk(strip)


## The chunk's hits this tick: the player once, and every enemy it touches.
func _resolve_chunk(strip: Strip) -> void:
	var at: Vector3 = strip.strike.position
	var radius: float = strip.order.half_width
	if not strip.hit_player and _target.is_alive():
		var gap: Vector2 = Vector2(_target.position().x - at.x, _target.position().y - at.y)
		if gap.length() <= radius + _target.radius():
			strip.hit_player = _target.strike(
				DamageSource.Source.HAZARD, 0, Vector3(strip.order.direction, 0.0, 0.0)
			)
	var box: Rect2 = Rect2(at.x - radius, at.y - radius, radius * 2.0, radius * 2.0)
	var _smashed: int = _field.destroy_in(box)


func _strike_bolt(strip: Strip) -> void:
	var area: Rect2 = _rect(strip)
	var half: float = strip.order.half_width
	if (
		_target.is_alive()
		and absf(_target.position().x - strip.centre.x) <= half + _target.radius()
	):
		strip.hit_player = _target.strike(DamageSource.Source.HAZARD, 0, Vector3.DOWN)
	var _struck: int = _field.destroy_in(area)


func _remove(hazard_id: int) -> void:
	var strip: Strip = _strips[hazard_id]
	var _gone: bool = _strips.erase(hazard_id)
	strip.warning.queue_free()
	if strip.strike != null:
		strip.strike.queue_free()


func _on_hazard_warned(order: HazardOrder) -> void:
	if _target == null or _strips.has(order.hazard_id):
		return
	var strip: Strip = Strip.new()
	strip.order = order
	var player: Vector3 = _target.position()
	if order.kind == MidEvent.Kind.LIGHTNING:
		strip.centre = Vector3(player.x + order.offset, player.y, 0.0)
	else:
		strip.centre = Vector3(player.x, player.y + order.offset, 0.0)
	var area: Rect2 = _rect(strip)
	strip.warning = _box(Vector3(area.size.x, area.size.y, 0.05), _warn())
	strip.warning.position = Vector3(area.get_center().x, area.get_center().y, STRIP_DEPTH)
	_strips[order.hazard_id] = strip
	_show_warning(strip)


func _on_hazard_struck(hazard_id: int, _kind: MidEvent.Kind) -> void:
	if not _strips.has(hazard_id):
		return
	var strip: Strip = _strips[hazard_id]
	strip.striking = true
	strip.warning.visible = false
	if strip.order.kind == MidEvent.Kind.LIGHTNING:
		var width: float = strip.order.half_width * 2.0 * BOLT_SHARE
		strip.strike = _box(Vector3(width, SPAN, 0.2), _bolt())
		strip.strike.position = Vector3(strip.centre.x, strip.centre.y, STRIP_DEPTH * 0.5)
		_strike_bolt(strip)
	else:
		var rock: MeshInstance3D = MeshInstance3D.new()
		var mesh: SphereMesh = SphereMesh.new()
		mesh.radius = strip.order.half_width
		mesh.height = strip.order.half_width * 1.6
		mesh.radial_segments = 7
		mesh.rings = 4
		rock.mesh = mesh
		rock.material_override = _debris()
		add_child(rock)
		strip.strike = rock
		strip.strike.position = strip.centre - Vector3(SPAN * 0.5 * strip.order.direction, 0.0, 0.0)
	strike_started.emit(strip.order.kind, strip.strike.position)


func _on_mid_event_ended(_kind: MidEvent.Kind, _succeeded: bool, _bonus: int) -> void:
	clear()


func _on_level_intro_started(
	_level_number: int, _level_name: String, _objective: String, _duration: float
) -> void:
	clear()


func _on_game_state_changed(_from: GameState.Phase, to: GameState.Phase) -> void:
	if not GameState.is_play(to) and to != GameState.Phase.PAUSED:
		clear()


func _box(box_size: Vector3, material: StandardMaterial3D) -> MeshInstance3D:
	var made: MeshInstance3D = MeshInstance3D.new()
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = box_size
	made.mesh = mesh
	made.material_override = material
	made.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(made)
	return made


static func _warn() -> StandardMaterial3D:
	if _warn_material == null:
		_warn_material = _unshaded(WARN_COLOR)
	return _warn_material


static func _bolt() -> StandardMaterial3D:
	if _bolt_material == null:
		_bolt_material = _unshaded(BOLT_COLOR)
	return _bolt_material


static func _debris() -> StandardMaterial3D:
	if _debris_material == null:
		_debris_material = StandardMaterial3D.new()
		_debris_material.albedo_color = DEBRIS_COLOR
		_debris_material.roughness = 0.9
	return _debris_material


static func _unshaded(color: Color) -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = color
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material
