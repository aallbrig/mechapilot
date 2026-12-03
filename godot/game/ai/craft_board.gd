class_name CraftBoard
extends PilotBoard
## An enemy craft's blackboard (EnemyPilot): the PilotBoard's perception (its
## target is the player mech) plus what a Squadron member knows, and the
## velocity it wants as its output. The host flies the craft toward `wish` at
## the craft's own turn rate, the same easing as EnemySteering.

## How the craft works the mech once free of its formation.
enum Role { CHASE, FLANK }

## Hit points left as a share of its full health (1 is unhurt).
var health: float = 1.0
## Whether it can still take a hit and fly on (more than one hit point).
var can_flee: bool = false
## True once it has decided to quit the fight and fly off-screen.
var leaving: bool = false
## Where it flies to leave: a point off every screen.
var exit_point: Vector3 = Vector3.ZERO
## While flying its Squadron's formation: where its slot is now.
var in_formation: bool = false
var slot_point: Vector3 = Vector3.ZERO
var role: Role = Role.CHASE
## Which side of the mech it works from (+1 or -1).
var side: float = 1.0
## How far off the screen's centre an exit must be (the host's off-screen
## half extents), and the screen's centre now.
var off_screen: Vector2 = Vector2.ONE
var screen_centre: Vector3 = Vector3.ZERO

## Output: the velocity it wants (units/s).
var wish: Vector3 = Vector3.ZERO


## Start a tick: the wish is rewritten every tick.
func begin_tick(step: float) -> void:
	super(step)
	wish = velocity


## A point off every screen, straight away from `from` past the screen edge.
func exit_away_from(from: Vector3) -> Vector3:
	var away: Vector3 = position - from
	away.z = 0.0
	if away.length_squared() < 1e-6:
		away = Vector3(side, 0.0, 0.0)
	away = away.normalized()
	var reach: float = off_screen.length() * 1.5
	return screen_centre + away * reach
