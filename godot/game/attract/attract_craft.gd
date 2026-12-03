class_name AttractCraft
extends Node3D
## One enemy craft in the Title's attract dogfight. It wears the real enemy
## look (EnemyLook: the kind's model, hit flash and attack charge glow) at the
## kind's real size, health and speed (EnemyProfile), and is flown by its own
## EnemyPilot behaviour tree: the dogfight fills its CraftBoard each frame and
## steps it. It turns toward the pilot's wish with the kind's own lag (the
## easing EnemySteering uses), so it overshoots and swoops like in play.
## It never reports anything: the dogfight decides what its hits and deaths
## mean (nothing, beyond the show).

## Turns this much quicker than in play (the Title has no player to be fair to).
const TURN_GAIN: float = 1.4
## Seconds the white hit flash shows (as in play).
const FLASH_TIME: float = Enemy.FLASH_TIME
## A hit shoves the craft along the shot (units/s), as in play.
const HIT_PUSH: float = Enemy.HIT_PUSH
## Seconds between its shots when its kind has no gun of its own.
const DEFAULT_FIRE_INTERVAL: float = 1.8

var kind: EnemyKind.Kind = EnemyKind.Kind.FIGHTER
var profile: EnemyProfile
var velocity: Vector3 = Vector3.ZERO
var hit_points: int = 1
## Its cruise speed (units/s).
var speed: float = 1.0
## The Squadron it entered with, and its slot in the formation.
var squadron_id: int = 0
var slot: int = 0
var board: CraftBoard = CraftBoard.new()

var _pilot: EnemyPilot = EnemyPilot.new()
var _look: EnemyLook
var _cycle: AttackCycle
var _flash_left: float = 0.0
var _age: float = 0.0


## A `craft_kind` craft at `at`, flying along `heading` at `cruise` units/s.
## `first_shot` is the delay before its first telegraph.
func _init(
	craft_kind: EnemyKind.Kind, at: Vector3, heading: Vector3, cruise: float, first_shot: float
) -> void:
	kind = craft_kind
	profile = EnemyProfile.of(craft_kind)
	hit_points = profile.hit_points
	speed = cruise
	position = Vector3(at.x, at.y, 0.0)
	velocity = Vector3(heading.x, heading.y, 0.0).normalized() * cruise
	_look = EnemyLook.new(craft_kind, profile.look_scale)
	add_child(_look)
	_look.face(velocity, 1.0)
	var interval: float = (
		profile.fire_interval if profile.fire_interval > 0.0 else DEFAULT_FIRE_INTERVAL
	)
	_cycle = AttackCycle.new(interval, RunRules.MIN_TELEGRAPH, first_shot)
	board.top_speed = cruise
	board.radius = profile.radius
	board.can_flee = profile.hit_points > 1


## Fly `delta` seconds under the pilot's decision. `may_fire` is the
## dogfight's leave to start (or keep) a telegraph. Returns the attack step
## this frame (FIRE when a shot should leave now).
func fly(delta: float, may_fire: bool) -> AttackCycle.Step:
	if delta <= 0.0:
		return AttackCycle.Step.NONE
	_age += delta
	board.position = position
	board.velocity = velocity
	board.health = float(hit_points) / float(maxi(profile.hit_points, 1))
	var wish: Vector3 = _pilot.steer(board, delta)
	velocity = velocity.lerp(wish, 1.0 - exp(-profile.turn * TURN_GAIN * delta))
	position += velocity * delta
	position.z = 0.0
	_look.face(velocity, delta)
	if _flash_left > 0.0:
		_flash_left -= delta
		if _flash_left <= 0.0:
			_look.set_flash(false)
	var may: bool = board.firing and may_fire and not board.leaving
	var step: AttackCycle.Step = _cycle.tick(delta, may)
	_look.set_charge(_cycle.charge())
	return step


## Take one hit from a shot travelling along `direction`. True when it was
## the last hit point.
func take_hit(direction: Vector3) -> bool:
	hit_points -= 1
	if hit_points <= 0:
		return true
	velocity += Vector3(direction.x, direction.y, 0.0).normalized() * HIT_PUSH
	_flash_left = FLASH_TIME
	_look.set_flash(true)
	return false


func is_telegraphing() -> bool:
	return _cycle.is_telegraphing()


## The shot its gun fires (its kind's own, or the Heavy's bullet when its kind
## has none in play).
func shot_spec() -> ShotSpec:
	if profile.shot != null and profile.attack != EnemyProfile.Attack.BOMB:
		return profile.shot
	return EnemyProfile.of(EnemyKind.Kind.HEAVY).shot


## Contact radius (units).
func radius() -> float:
	return profile.radius


## Seconds since it entered.
func age() -> float:
	return _age


func look() -> EnemyLook:
	return _look


## Which behaviours its pilot ran this frame.
func trail() -> Array[String]:
	return board.trail()
