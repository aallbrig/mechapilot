class_name PickupMagnet
extends RefCounted
## The pull every pickup (Repair Kits, power-ups #145) feels toward the mech:
## within RANGE it steers toward the mech, harder the closer it is, so a near
## miss still collects. Outside RANGE (or with no live mech) it does nothing.

## How near the mech must be before a pickup drifts toward it (units).
const RANGE: float = 4.0
## The pull's speed at the edge of RANGE and at the mech (units/s).
const EDGE_SPEED: float = 3.0 * Pace.GAME_SPEED
const CLOSE_SPEED: float = 14.0 * Pace.GAME_SPEED
## How fast the pickup turns onto the pull (per second).
const GRIP: float = 10.0


## The velocity of a pickup at `at` moving at `velocity`, pulled toward
## `collector` over `delta` seconds.
static func pull(at: Vector3, velocity: Vector3, collector: PlayerMech, delta: float) -> Vector3:
	if collector == null or not collector.is_alive():
		return velocity
	var gap: Vector3 = collector.position - at
	gap.z = 0.0
	var distance: float = gap.length()
	if distance > RANGE or distance < 1e-4:
		return velocity
	var closeness: float = 1.0 - distance / RANGE
	var want: Vector3 = gap / distance * lerpf(EDGE_SPEED, CLOSE_SPEED, closeness)
	return velocity.lerp(want, 1.0 - exp(-GRIP * delta))


## True when `collector` is within the pull of a pickup at `at`.
static func is_pulling(at: Vector3, collector: PlayerMech) -> bool:
	if collector == null or not collector.is_alive():
		return false
	var gap: Vector3 = collector.position - at
	gap.z = 0.0
	return gap.length() <= RANGE
