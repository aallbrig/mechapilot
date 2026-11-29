class_name AceFighter
extends Node3D
## The Ace of a mid-Level Ace duel (#146): a named elite fighter with a short,
## readable pattern. Its health is the rules' (core/mid_level_event.gd): it
## only reports shot hits as `ace_hit`, and plays its sequences.
##
##   Entering  it swoops in from off screen; shots glance off.
##   Dueling   it circles the player, then stops and flashes its guns (its
##             AttackCycle telegraph, at least RunRules.MIN_TELEGRAPH), then
##             fires a burst of rounds, every one arced onto where the player
##             will be (it leads a pilot who flies straight); every
##             DIVE_EVERY-th attack is a dive instead, which bends toward the
##             player at DIVE_TURN. A pilot who changes course once the guns
##             fire slips the burst; one who turns hard slips the dive.
##   Leaving   its time is up: it climbs away and is gone.
##   Downed    shot down: it falls, spinning and flashing, and is gone.
##
## Touching it hurts as an enemy collision, the dive included.

## An attack's telegraph started (juice and SFX hook).
signal telegraphed(ace: AceFighter)
## It fired a round or began a dive.
signal fired(ace: AceFighter)
## Its leave or fall sequence ended.
signal gone(ace: AceFighter)

enum State { ENTERING, DUELING, LEAVING, DOWNED, GONE }

## Contact radius and the model's size.
const RADIUS: float = 1.4
const LOOK_SCALE: float = 1.6
const LOOK_KIND: EnemyKind.Kind = EnemyKind.Kind.INTERCEPTOR
## It circles the player at this distance and angular speed (rad/s), easing
## toward its spot at FOLLOW (1/s); it circles at HOLD_SHARE of that speed
## while its guns flash.
const ORBIT_RADIUS: float = 11.0
const ORBIT_SPEED: float = 0.9
const FOLLOW: float = 3.0
const HOLD_SHARE: float = 0.25
## The entry: from this far out, over this many seconds.
const ENTRY_DISTANCE: float = 30.0
const ENTRY_TIME: float = 1.4
## Seconds before its first telegraph once the duel begins.
const FIRST_ATTACK_DELAY: float = 1.0
## Rounds of a burst leave this many seconds apart.
const BURST_GAP: float = 0.12
## Every third attack is a dive at this speed, for this long.
const DIVE_EVERY: int = 3
const DIVE_SPEED: float = 26.0 * Pace.GAME_SPEED
const DIVE_TIME: float = 0.8
## How fast the dive bends toward the player (rad/s): it tracks a straight
## flyer but not a hard turn.
const DIVE_TURN: float = 1.6
## Leaving: it climbs away at this speed for this long.
const LEAVE_SPEED: float = 30.0 * Pace.GAME_SPEED
const LEAVE_TIME: float = 1.6
## Downed: it falls for this long, spinning at DOWN_SPIN (rad/s).
const DOWN_TIME: float = 1.2
const DOWN_FALL: float = 14.0 * Pace.GAME_SPEED * Pace.GAME_SPEED
const DOWN_SPIN: float = 9.0
## Seconds the white hit flash shows, and the flicker period while falling.
const FLASH_TIME: float = 0.06
const DOWN_FLICKER: float = 0.12
## The name tag floats this far above it.
const TAG_HEIGHT: float = 2.6
const TAG_FONT_SIZE: int = 40
const TAG_COLOR: Color = Color(1.0, 0.82, 0.3)

var definition: MidEventDefinition.Ace
var velocity: Vector3 = Vector3.ZERO

var _events: EventBus
var _look: EnemyLook
var _tag: Label3D = Label3D.new()
var _cycle: AttackCycle
var _spec: ShotSpec = EnemyProfile.of(EnemyKind.Kind.ENEMY_MECH).shot
var _state: State = State.ENTERING
var _shot_damage: int = 0
var _angle: float = 0.0
var _entry_left: float = 0.0
var _entry_from: Vector3 = Vector3.ZERO
var _attacks: int = 0
var _diving: bool = false
var _dive_left: float = 0.0
var _burst_left: int = 0
var _burst_wait: float = 0.0
var _burst_at: Vector3 = Vector3.ZERO
var _sequence_left: float = 0.0
var _flash_left: float = 0.0


## Bring the Ace of `ace` in for a player at `player_at`. Each player shot
## that lands deals `shot_damage`.
func begin(
	events: EventBus, ace: MidEventDefinition.Ace, player_at: Vector3, shot_damage: int
) -> void:
	_events = events
	definition = ace
	_shot_damage = shot_damage
	_look = EnemyLook.new(LOOK_KIND, LOOK_SCALE)
	add_child(_look)
	_tag.text = ace.display_name.to_upper()
	_tag.font_size = TAG_FONT_SIZE
	_tag.modulate = TAG_COLOR
	_tag.outline_size = 8
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.no_depth_test = true
	_tag.position = Vector3(0.0, TAG_HEIGHT, 0.0)
	add_child(_tag)
	_cycle = AttackCycle.new(ace.interval, ace.telegraph, FIRST_ATTACK_DELAY)
	_state = State.ENTERING
	_entry_left = ENTRY_TIME
	_angle = PI * 0.25
	_entry_from = player_at + Vector3(ENTRY_DISTANCE, ENTRY_DISTANCE * 0.5, 0.0)
	position = _entry_from


func state() -> State:
	return _state


func look() -> EnemyLook:
	return _look


## The name tag shown above it.
func tag_text() -> String:
	return _tag.text


func is_telegraphing() -> bool:
	return _cycle != null and _cycle.is_telegraphing()


func is_diving() -> bool:
	return _diving


## Its time is up: it breaks off and climbs away.
func leave() -> void:
	if _state == State.ENTERING or _state == State.DUELING:
		_state = State.LEAVING
		_sequence_left = LEAVE_TIME
		_diving = false
		_burst_left = 0
		_look.set_charge(0.0)
		velocity = Vector3(signf(velocity.x) if velocity.x != 0.0 else 1.0, 1.4, 0.0).normalized()
		velocity *= LEAVE_SPEED


## Shot down (the rules announced it): it falls.
func down() -> void:
	if _state == State.DOWNED or _state == State.GONE:
		return
	_state = State.DOWNED
	_sequence_left = DOWN_TIME
	_diving = false
	_burst_left = 0
	_look.set_charge(0.0)
	_tag.visible = false


## A player shot of `shot_radius` at `at`. Returns true when it struck the Ace
## (the caller spends it): while dueling it reports `ace_hit`; while entering
## it glances off. Leaving or downed, shots pass.
func resolve_shot(at: Vector3, shot_radius: float) -> bool:
	if _state != State.ENTERING and _state != State.DUELING:
		return false
	if Vector2(at.x - position.x, at.y - position.y).length() > RADIUS + shot_radius:
		return false
	if _state == State.DUELING:
		_events.mid_event.announce_ace_hit(_shot_damage, Vector3(at.x, at.y, 0.0))
		_flash_left = FLASH_TIME
		_look.set_flash(true)
	return true


## Advance `delta` seconds against `target`, firing into `shots` at the
## Level's `bullet_scale`.
func step(delta: float, target: CombatTarget, shots: EnemyShotPool, bullet_scale: float) -> void:
	if delta <= 0.0 or _state == State.GONE:
		return
	if _flash_left > 0.0:
		_flash_left -= delta
		if _flash_left <= 0.0:
			_look.set_flash(false)
	match _state:
		State.ENTERING:
			_step_entry(delta, target)
		State.DUELING:
			_step_duel(delta, target, shots, bullet_scale)
		State.LEAVING:
			_step_away(delta, Vector3.ZERO)
		State.DOWNED:
			_step_away(delta, Vector3.DOWN * DOWN_FALL)
			_look.rotate_x(DOWN_SPIN * delta)
			_look.set_flash(fposmod(_sequence_left, DOWN_FLICKER) < DOWN_FLICKER * 0.5)
		State.GONE:
			pass
	_look.face(velocity, delta)


func _step_entry(delta: float, target: CombatTarget) -> void:
	_entry_left = maxf(_entry_left - delta, 0.0)
	var t: float = smoothstep(0.0, 1.0, 1.0 - _entry_left / ENTRY_TIME)
	var before: Vector3 = position
	position = _entry_from.lerp(_spot(target.position()), t)
	velocity = (position - before) / delta
	if _entry_left <= 0.0:
		_state = State.DUELING


func _step_duel(
	delta: float, target: CombatTarget, shots: EnemyShotPool, bullet_scale: float
) -> void:
	var before: Vector3 = position
	if _diving:
		_dive_left -= delta
		velocity = _steer(velocity, target.position() - position, DIVE_TURN * delta)
		position += velocity * delta
		_diving = _dive_left > 0.0
		if not _diving:
			# Pick up the circle from wherever the dive ended.
			var from_player: Vector3 = position - target.position()
			_angle = atan2(from_player.y, from_player.x)
	else:
		var holding: bool = is_telegraphing()
		_angle = wrapf(_angle + ORBIT_SPEED * delta * (HOLD_SHARE if holding else 1.0), 0.0, TAU)
		position = position.lerp(_spot(target.position()), 1.0 - exp(-FOLLOW * delta))
		velocity = (position - before) / delta
	position.z = 0.0
	var alive: bool = target.is_alive()
	if alive and _touches(target):
		var _rammed: bool = target.strike(
			DamageSource.Source.ENEMY_COLLISION,
			0,
			FiringSolution.aimed(position, target.position())
		)
	if _burst_left > 0:
		_burst_wait -= delta
		if _burst_wait <= 0.0:
			_burst_wait += BURST_GAP
			_burst_left -= 1
			_fire_round(shots, bullet_scale)
	match _cycle.tick(delta, alive and not _diving and _burst_left == 0):
		AttackCycle.Step.TELEGRAPH:
			_attacks += 1
			telegraphed.emit(self)
		AttackCycle.Step.FIRE:
			if _attacks % DIVE_EVERY == 0:
				_diving = true
				_dive_left = DIVE_TIME
				velocity = (FiringSolution.aimed(position, _lead(target, DIVE_SPEED)) * DIVE_SPEED)
			else:
				_burst_left = definition.burst
				_burst_wait = 0.0
				# The burst's aim is set as the guns fire: the lead on the pilot's
				# course right now, so a turn after this slips every round.
				_burst_at = _lead(target, _spec.speed * bullet_scale)
			fired.emit(self)
		_:
			pass
	_look.set_charge(_cycle.charge())


func _step_away(delta: float, pull: Vector3) -> void:
	_sequence_left -= delta
	velocity += pull * delta
	position += velocity * delta
	position.z = 0.0
	if _sequence_left <= 0.0:
		_state = State.GONE
		visible = false
		gone.emit(self)


func _fire_round(shots: EnemyShotPool, bullet_scale: float) -> void:
	var muzzle: Vector3 = position + FiringSolution.aimed(position, _burst_at) * RADIUS * 1.1
	var speed: float = _spec.speed * bullet_scale
	var dir: Vector3 = FiringSolution.arc(muzzle, _burst_at, speed, _spec.gravity)
	var _round: EnemyShot = shots.fire(_spec, muzzle, dir, bullet_scale, Vector3.ZERO)
	fired.emit(self)


## Where the player will be when something of `speed` from here reaches them.
func _lead(target: CombatTarget, speed: float) -> Vector3:
	return FiringSolution.lead(position, target.position(), target.velocity(), speed)


## `heading` turned toward `toward` by at most `max_turn` radians, same speed.
static func _steer(heading: Vector3, toward: Vector3, max_turn: float) -> Vector3:
	var from_angle: float = atan2(heading.y, heading.x)
	var turn: float = clampf(
		angle_difference(from_angle, atan2(toward.y, toward.x)), -max_turn, max_turn
	)
	var angle: float = from_angle + turn
	return Vector3(cos(angle), sin(angle), 0.0) * heading.length()


func _touches(target: CombatTarget) -> bool:
	var gap: Vector2 = Vector2(target.position().x - position.x, target.position().y - position.y)
	return gap.length() <= RADIUS + target.radius()


## Its spot on the circle around the player.
func _spot(player_at: Vector3) -> Vector3:
	return (
		Vector3(player_at.x, player_at.y, 0.0)
		+ Vector3(cos(_angle), sin(_angle), 0.0) * ORBIT_RADIUS
	)
