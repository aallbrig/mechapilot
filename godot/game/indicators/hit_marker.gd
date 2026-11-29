class_name HitMarker
extends Control
## Shows what hit the player (#152). On every `player_hit` it makes the
## attacker blink (Enemy.mark_attacker(), Boss.mark_attacker()) and draws a red
## arrow from the mech toward it, which follows the attacker while it flies and
## points at where it was once it has gone. A hit the mech survives shows the
## arrow for SHOW_TIME; the killing hit keeps it up until the respawn, and asks
## the camera to frame the killer (killer_framed, wired to CameraRig by main.gd).
##
## The Run ledger announces `player_destroyed` from inside its own `player_hit`
## handler, so this node hears the two in either order; it frames the killer
## once both have arrived.
##
## Its parent lays it over the whole screen; it ignores the mouse. It counts
## real time, so the death slow-mo never stretches it.
##
## Listens: player.player_hit, player.player_destroyed, player.player_respawned,
## run.run_started.

## The camera should frame `killer` with the wreck until the respawn.
signal killer_framed(killer: Attacker)

const COLOR: Color = Color(1.0, 0.22, 0.18)
const OUTLINE: Color = Color(0.1, 0.0, 0.0, 0.8)
## Real seconds the arrow shows after a hit the mech survives, the last
## FADE_TIME of them fading.
const SHOW_TIME: float = 1.4
const FADE_TIME: float = 0.35
## Pixels from the mech's centre to the arrow's tail, its longest and shortest
## length, the head's size and the shaft's width.
const GAP: float = 44.0
const MAX_LENGTH: float = 150.0
const MIN_LENGTH: float = 40.0
const HEAD: float = 22.0
const WIDTH: float = 7.0
## The arrow pulses (Hz and share of its length) so it reads at a glance.
const PULSE_RATE: float = 4.0
const PULSE_SIZE: float = 0.12
const MIN_TIME_SCALE: float = 0.01

var field: EnemyField
var arena: BossArena
var target: CombatTarget
var projector: ScreenProjector

var _attacker: Attacker = null
var _left: float = 0.0
var _down: bool = false
var _framed: bool = false
var _fresh_hit: bool = false
var _clock: float = 0.0
var _tail: Vector2 = Vector2.ZERO
var _tip: Vector2 = Vector2.ZERO
var _alpha: float = 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Wire the marker to the bus, the fight it marks attackers in, the mech it
## points from and the projector it draws through. Call once.
func setup(
	events: EventBus,
	enemy_field: EnemyField,
	boss_arena: BossArena,
	player: CombatTarget,
	screen: ScreenProjector
) -> void:
	field = enemy_field
	arena = boss_arena
	target = player
	projector = screen
	var subscribed: Array[int] = [
		events.player.player_hit.connect(_on_player_hit),
		events.player.player_destroyed.connect(_on_player_destroyed),
		events.player.player_respawned.connect(clear),
		events.run.run_started.connect(_on_run_started),
	]
	if subscribed.count(OK) != subscribed.size():
		push_error("HitMarker: could not subscribe to the bus")


func _process(delta: float) -> void:
	refresh(delta / maxf(Engine.time_scale, MIN_TIME_SCALE))
	_fresh_hit = false


## Count `real_delta` seconds and place the arrow for the attacker shown.
func refresh(real_delta: float) -> void:
	_clock += real_delta
	if _attacker == null or target == null or projector == null:
		_hide_arrow()
		return
	if not _down:
		_left = maxf(_left - real_delta, 0.0)
		if _left <= 0.0:
			clear()
			return
	var from: Vector2 = projector.to_screen(target.position(), size)
	var to: Vector2 = projector.to_screen(_attacker.position, size)
	var toward: Vector2 = to - from
	if projector.is_behind(_attacker.position):
		toward = -toward
	if toward.length() < FiringSolution.MIN_DISTANCE:
		_hide_arrow()
		return
	var dir: Vector2 = toward.normalized()
	var room: float = toward.length() - GAP * 2.0
	var length: float = clampf(room, MIN_LENGTH, MAX_LENGTH)
	length *= 1.0 + sin(_clock * TAU * PULSE_RATE) * PULSE_SIZE
	_tail = from + dir * GAP
	_tip = _tail + dir * length
	_alpha = 1.0 if _down else clampf(_left / FADE_TIME, 0.0, 1.0)
	queue_redraw()


## Stop showing the attacker (the respawn, a new Run).
func clear() -> void:
	_attacker = null
	_left = 0.0
	_down = false
	_framed = false
	_hide_arrow()


## The attacker shown, or null.
func shown_attacker() -> Attacker:
	return _attacker


## True while the arrow is drawn.
func arrow_shown() -> bool:
	return _alpha > 0.0


## The way the arrow points on screen (unit length), or zero when hidden.
func arrow_direction() -> Vector2:
	return (_tip - _tail).normalized() if arrow_shown() else Vector2.ZERO


## Where the arrow starts and ends on screen.
func arrow_tail() -> Vector2:
	return _tail


func arrow_tip() -> Vector2:
	return _tip


func _draw() -> void:
	if not arrow_shown():
		return
	var dir: Vector2 = (_tip - _tail).normalized()
	var side: Vector2 = dir.orthogonal() * HEAD * 0.6
	var neck: Vector2 = _tip - dir * HEAD
	var head: PackedVector2Array = [_tip, neck + side, neck - side]
	var color: Color = Color(COLOR, _alpha)
	var outline: Color = Color(OUTLINE, OUTLINE.a * _alpha)
	draw_line(_tail, neck, outline, WIDTH + 4.0)
	draw_line(_tail, neck, color, WIDTH)
	draw_colored_polygon(head, color)
	draw_polyline(PackedVector2Array([_tip, neck + side, neck - side, _tip]), outline, 2.0)


func _hide_arrow() -> void:
	_alpha = 0.0
	queue_redraw()


func _on_player_hit(
	_source: DamageSource.Source, _position: Vector3, _attack_damage: int, by: Attacker
) -> void:
	_attacker = by
	_left = SHOW_TIME
	_fresh_hit = true
	_mark(by)
	if _down and not _framed:
		_frame()
	refresh(0.0)


func _on_player_destroyed(_position: Vector3, _cause: DestroyCause.Cause) -> void:
	_down = true
	_framed = false
	if _fresh_hit and _attacker != null:
		_frame()


func _on_run_started(_level_number: int) -> void:
	clear()


func _frame() -> void:
	_framed = true
	killer_framed.emit(_attacker)


func _mark(by: Attacker) -> void:
	if by.role == Attacker.Role.BOSS:
		var boss: Boss = arena.boss() if arena != null else null
		if boss != null:
			boss.mark_attacker()
		return
	var enemy: Enemy = field.find_enemy(by.enemy_id) if field != null else null
	if enemy != null:
		enemy.mark_attacker()
