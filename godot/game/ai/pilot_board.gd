class_name PilotBoard
extends BtBlackboard
## A pilot's blackboard: what it sees this frame and what it wants to do. The
## host (the attract dogfight now; the enemy field later) writes the
## perception before each tick, the pilot's tree writes the outputs, and the
## host turns them into motion: a PilotIntent for a mech (MechPilot), a
## velocity for a craft (EnemyPilot). Positions are on the XY play plane.

# --- Perception: written by the host before each tick ---

## This pilot's place, velocity, facing (+1 right, -1 left) and top speed.
var position: Vector3 = Vector3.ZERO
var velocity: Vector3 = Vector3.ZERO
var facing: float = 1.0
var top_speed: float = 1.0
## Its own contact radius (units).
var radius: float = 1.0
## Where the fight is centred, and how far from it the pilot may stray: the
## half extents (units) of an ellipse round home.
var home: Vector3 = Vector3.ZERO
var leash: Vector2 = Vector2.INF
## The pilot's current target (another craft, or the player mech).
var has_target: bool = false
var target_position: Vector3 = Vector3.ZERO
var target_velocity: Vector3 = Vector3.ZERO
var target_radius: float = 1.0
## The nearest incoming shot: seconds until its closest pass, how close that
## pass comes (units, edge to edge) and its velocity. INF when none.
var threat_eta: float = INF
var threat_miss: float = INF
var threat_velocity: Vector3 = Vector3.ZERO
## Where the threat will be at its closest pass, relative to the pilot.
var threat_offset: Vector3 = Vector3.ZERO
## The pilot's own projectile: launch speed, fall (units/s^2) and the share
## of the pilot's velocity it inherits, for leading.
var shot_speed: float = 1.0
var shot_gravity: float = 0.0
var shot_inherit: float = 0.0
## Seconds since this pilot last shot something down (INF before the first).
var since_kill: float = INF
## Whether the pilot's dodge (the mech's Evade) is ready now.
var can_evade: bool = false
## Seeded randomness for the pilot's choices (the host's own generator).
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

# --- Outputs: written by the tree each tick ---

## Stick direction (length at most 1), aim direction and fire held.
var move: Vector2 = Vector2.ZERO
var aim: Vector2 = Vector2.ZERO
var firing: bool = false
## Press the dodge this frame.
var evade: bool = false


## Start a tick: advance the clock and clear the outputs that last one frame.
func begin_tick(step: float) -> void:
	super(step)
	firing = false
	evade = false


## How far out on its leash the pilot is: 0 at home, 1 on the ellipse.
func leash_reach() -> float:
	var out: Vector3 = position - home
	return Vector2(out.x / maxf(leash.x, 1e-3), out.y / maxf(leash.y, 1e-3)).length()


## The gap from this pilot to its target on the play plane.
func to_target() -> Vector3:
	var gap: Vector3 = target_position - position
	gap.z = 0.0
	return gap


## The point to aim at so a shot launched now meets a target flying straight
## on: the target's place after the shot's flight time, less the drift the
## shot inherits from this pilot, raised by the shot's fall over that time.
func lead_point() -> Vector3:
	var distance: float = to_target().length()
	var flight: float = distance / maxf(shot_speed, 0.01)
	var ahead: Vector3 = target_position + (target_velocity - velocity * shot_inherit) * flight
	ahead.y += 0.5 * shot_gravity * flight * flight
	ahead.z = 0.0
	return ahead
