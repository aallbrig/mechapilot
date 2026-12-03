class_name CraftMoves
extends RefCounted
## The moves EnemyPilot's tree leaves share: each works on a CraftBoard. A
## script of its own so the leaves (EnemyPilot's inner classes) can call them
## without naming EnemyPilot, which would make the script hold a reference to
## itself and leak at exit.

## Within this many units of its spot it slows to arrive.
const ARRIVE_RADIUS: float = 3.0
## It asks to shoot inside FIRE_RANGE (units) while facing within FIRE_CONE
## (radians) of the mech.
const FIRE_RANGE: float = 15.0
const FIRE_CONE: float = 1.5


## Toward `spot` at `speed`, slowing inside ARRIVE_RADIUS.
static func arrive(board: CraftBoard, spot: Vector3, speed: float) -> Vector3:
	var gap: Vector3 = spot - board.position
	gap.z = 0.0
	var distance: float = gap.length()
	if distance < 1e-3:
		return Vector3.ZERO
	return gap / distance * speed * minf(distance / ARRIVE_RADIUS, 1.0)


## Ask to shoot when the mech is in range and ahead.
static func shoot_if_lined_up(board: CraftBoard) -> void:
	var gap: Vector3 = board.to_target()
	if not board.has_target or gap.length() > FIRE_RANGE:
		return
	var heading: Vector3 = board.velocity if board.velocity.length() > 0.1 else gap
	board.firing = absf(heading.angle_to(gap)) <= FIRE_CONE
