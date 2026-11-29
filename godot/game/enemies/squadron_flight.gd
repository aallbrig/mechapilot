class_name SquadronFlight
extends RefCounted
## One Squadron in the air (#143): its members fly one shared velocity, so the
## formation keeps its shape on a shared path, until it breaks. It breaks, all
## at once, when any member comes within BREAK_RANGE of the player, when a
## member is shot or lost, or after BREAK_TIME seconds. On the break every
## wingman peels away from the leader's line at PEEL_SPEED, then each flies by
## its own kind's steering. EnemyField owns the flights; it knows nothing of
## the bus.

## The player this close to any member breaks the formation (world units).
const BREAK_RANGE: float = 12.0
## The formation breaks after this many seconds at the latest.
const BREAK_TIME: float = 5.0
## The sideways shove each wingman gets as the formation breaks (units/s).
const PEEL_SPEED: float = 7.0 * Pace.GAME_SPEED

var squadron_id: int = 0
## The members in slot order (the leader first); parked ones stay listed.
var members: Array[Enemy] = []
## The shared velocity while in formation.
var velocity: Vector3 = Vector3.ZERO

var _age: float = 0.0
var _formed: bool = true


func _init(id: int) -> void:
	squadron_id = id


## Adds `enemy` in the next slot. The first member's heading at `speed` sets
## the shared velocity; every member then flies it.
func add(enemy: Enemy, heading: Vector3, speed: float) -> void:
	if members.is_empty():
		velocity = Vector3(heading.x, heading.y, 0.0).normalized() * speed
	members.append(enemy)
	enemy.hold_formation(velocity)


## True until the formation breaks.
func is_formed() -> bool:
	return _formed


## True while any member is in play.
func has_members() -> bool:
	for enemy: Enemy in members:
		if _is_member(enemy):
			return true
	return false


## Seconds since the squadron entered play.
func age() -> float:
	return _age


## Advances the flight `delta` seconds against the player at `target_at`.
## Returns true when the formation breaks this tick.
func advance(delta: float, target_at: Vector3) -> bool:
	if not _formed:
		return false
	_age += delta
	if _age >= BREAK_TIME:
		return true
	for enemy: Enemy in members:
		if not _is_member(enemy):
			return true
		var gap: Vector3 = enemy.position - target_at
		if Vector2(gap.x, gap.y).length() <= BREAK_RANGE:
			return true
	return false


## Breaks the formation: each wingman peels away from the leader's line, to
## the side it flew on. Returns the members still in play.
func break_apart() -> Array[Enemy]:
	_formed = false
	var flying: Array[Enemy] = []
	var leader_at: Vector3 = members[0].position if not members.is_empty() else Vector3.ZERO
	var forward: Vector3 = velocity.normalized()
	var left: Vector3 = Vector3(-forward.y, forward.x, 0.0)
	for enemy: Enemy in members:
		if not _is_member(enemy):
			continue
		var side: float = signf((enemy.position - leader_at).dot(left))
		enemy.leave_formation(left * side * PEEL_SPEED)
		flying.append(enemy)
	return flying


## The middle of the members in play.
func centre() -> Vector3:
	var sum: Vector3 = Vector3.ZERO
	var count: int = 0
	for enemy: Enemy in members:
		if _is_member(enemy):
			sum += enemy.position
			count += 1
	return sum / float(count) if count > 0 else sum


## True when `enemy` is still this squadron's (a parked enemy may be reused).
func _is_member(enemy: Enemy) -> bool:
	return enemy.is_active() and enemy.squadron_id == squadron_id
