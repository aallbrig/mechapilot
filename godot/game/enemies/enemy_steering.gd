class_name EnemySteering
extends RefCounted
## Pure flight rules per behaviour (EnemyProfile.Behaviour) on the XY play
## plane: the velocity an enemy wants this tick, and how it eases toward it.
## They turn with a lag (exponential ease at the profile's turn rate), which is
## what makes a Fighter overshoot and swoop back (the LAN prototype's feel).

## STANDOFF: how strongly an Interceptor circles while it holds its distance.
const ORBIT_SHARE: float = 0.6
## STANDOFF and STRAFE: within this many units of its spot it slows to a hover.
const ARRIVE_RADIUS: float = 4.0
## STANDOFF: how far past its spot the circling pull carries an Interceptor
## before the arrive pull balances it (ARRIVE_RADIUS * ORBIT_SHARE, units).
const ORBIT_REACH: float = ARRIVE_RADIUS * ORBIT_SHARE
## CROSS: the least time (s) a crosser takes over the part of the view where
## it may attack.
const CROSS_DWELL: float = 3.0


## The velocity after easing `current` toward the behaviour's wish over `delta`.
## `speed` is this enemy's cruise speed; `age` its seconds alive (for sweeps);
## `side` is +1 or -1 (which side of the player it works from). The spots that
## STANDOFF and STRAFE hold are kept inside `view`'s safe frame (#151), so on a
## narrow screen they close in and fight on screen instead of idling off it.
static func steer(
	profile: EnemyProfile,
	current: Vector3,
	at: Vector3,
	target: Vector3,
	speed: float,
	age: float,
	side: float,
	delta: float,
	view: PlayView
) -> Vector3:
	var to_target: Vector3 = Vector3(target.x - at.x, target.y - at.y, 0.0)
	var want: Vector3 = Vector3.ZERO
	match profile.behaviour:
		EnemyProfile.Behaviour.CHASE:
			want = FiringSolution.aimed(at, target) * speed
		EnemyProfile.Behaviour.HOMING:
			# A missile: it turns on its turn rate but its speed only builds,
			# by its acceleration, up to its top speed.
			var pace: float = clampf(
				current.length() + profile.acceleration * delta, profile.speed_min, speed
			)
			var turned: Vector3 = current.lerp(
				FiringSolution.aimed(at, target) * maxf(current.length(), profile.speed_min),
				1.0 - exp(-profile.turn * delta)
			)
			if turned.length() < FiringSolution.MIN_DISTANCE:
				turned = FiringSolution.aimed(at, target)
			return turned.normalized() * pace
		EnemyProfile.Behaviour.STANDOFF:
			var away: Vector3 = -FiringSolution.aimed(at, target)
			# Its circling carries it about ORBIT_REACH past the spot, so the
			# spot leaves that much more room: it settles inside the view.
			var spot: Vector3 = view.keep_inside(
				target + away * profile.standoff, profile.radius + ORBIT_REACH
			)
			var orbit: Vector3 = away.rotated(Vector3.BACK, PI / 2.0 * side) * ORBIT_SHARE
			want = _arrive(at, spot, speed) + orbit * speed
			want = want.limit_length(speed)
		EnemyProfile.Behaviour.STRAFE:
			var spot: Vector3 = view.keep_inside(
				Vector3(
					target.x + side * profile.standoff,
					target.y + sin(age * profile.sweep_rate) * profile.sweep,
					0.0
				),
				profile.radius
			)
			want = _arrive(at, spot, speed)
		EnemyProfile.Behaviour.CROSS:
			var climb: float = (target.y + profile.altitude - at.y) * profile.turn
			var pace: float = minf(speed, _crossing_speed(view, profile.radius))
			want = Vector3(signf(current.x) * pace, clampf(climb, -speed, speed), 0.0)
			if current.x == 0.0:
				want.x = signf(to_target.x) * speed
	return current.lerp(want, 1.0 - exp(-profile.turn * delta))


## CROSS: the fastest a crosser may fly so that crossing the part of `view`
## where it may attack (its body inside the view's inset) takes CROSS_DWELL
## seconds. On a phone's narrow view a Bomber slows down, so it has time to
## telegraph and drop on screen (#151); a wide view never slows it.
static func _crossing_speed(view: PlayView, reach: float) -> float:
	var span: float = 2.0 * (view.half.x - PlayView.MARGIN - reach)
	return maxf(span, 0.0) / CROSS_DWELL


## Toward `spot` at `speed`, slowing inside ARRIVE_RADIUS.
static func _arrive(at: Vector3, spot: Vector3, speed: float) -> Vector3:
	var gap: Vector3 = Vector3(spot.x - at.x, spot.y - at.y, 0.0)
	var distance: float = gap.length()
	if distance < FiringSolution.MIN_DISTANCE:
		return Vector3.ZERO
	return gap / distance * speed * minf(distance / ARRIVE_RADIUS, 1.0)
