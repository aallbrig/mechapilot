class_name MechMoves
extends RefCounted
## The stick and gun moves MechPilot's tree leaves share: each writes a
## PilotBoard's outputs. A script of its own so the leaves (MechPilot's inner
## classes) can call them without naming MechPilot, which would make the
## script hold a reference to itself and leak at exit.

## How fast the stick swings toward the wanted direction (rad/s).
const TURN_RATE: float = 3.0
## Guns: fire only inside FIRE_RANGE (units), in bursts of BURST_ON seconds
## with BURST_OFF seconds between.
const FIRE_RANGE: float = 14.0
## Gun runs fire only at a lead within this angle (rad) of the travel,
## until HUNGRY seconds pass without a kill: then it fires at any angle.
const FIRE_CONE: float = 0.6
const HUNGRY: float = 4.0
const BURST_ON: float = 0.35
const BURST_OFF: float = 0.55
## Memory key: the stick's heading.
const HEADING: StringName = &"heading"


## Swing the stick toward `want` (any length) at TURN_RATE and push it to
## `throttle` (0 coasts).
static func steer(board: PilotBoard, want: Vector2, throttle: float) -> void:
	var heading: Vector2 = board.recall_vector2(HEADING, travel(board))
	if want.length_squared() > 1e-6:
		var turn: float = heading.angle_to(want)
		var step: float = TURN_RATE * board.delta
		heading = heading.rotated(clampf(turn, -step, step))
	board.remember(HEADING, heading)
	board.move = heading * clampf(throttle, 0.0, 1.0)


## Aim at the target's lead point and fire in bursts while it is in range
## and, unless `any_angle` (or it has gone HUNGRY), within FIRE_CONE of the
## way the mech flies (a gun run, not a turret).
static func shoot(board: PilotBoard, any_angle: bool = false) -> void:
	if not board.has_target:
		return
	var lead: Vector3 = board.lead_point() - board.position
	board.aim = Vector2(lead.x, lead.y).normalized()
	var in_range: bool = board.to_target().length() <= FIRE_RANGE
	var hungry: bool = board.since_kill > HUNGRY
	var ahead: bool = any_angle or hungry or absf(travel(board).angle_to(board.aim)) <= FIRE_CONE
	var burst: bool = fmod(board.clock, BURST_ON + BURST_OFF) < BURST_ON
	board.firing = in_range and ahead and burst


## Across the nearest threat's line, away from where it will pass (head-on,
## the side the pilot already flies toward).
static func clear_of_threat(board: PilotBoard) -> Vector2:
	var line: Vector2 = Vector2(board.threat_velocity.x, board.threat_velocity.y)
	var across: Vector2 = line.orthogonal().normalized()
	var passing: Vector2 = Vector2(board.threat_offset.x, board.threat_offset.y)
	var away: Vector2 = -passing if passing.length() > 0.1 else travel(board)
	if across.dot(away) < 0.0:
		across = -across
	return across


## The direction the pilot flies now (its velocity, or its facing at rest).
static func travel(board: PilotBoard) -> Vector2:
	var v: Vector2 = Vector2(board.velocity.x, board.velocity.y)
	if v.length_squared() < 1e-4:
		return Vector2(board.facing, 0.0)
	return v.normalized()


## Which way (+1 left, -1 right) the pilot is already turning toward `want`,
## so a new turn continues the current one.
static func turn_side(board: PilotBoard, want: Vector2) -> float:
	var side: float = signf(travel(board).cross(want))
	return side if side != 0.0 else 1.0
