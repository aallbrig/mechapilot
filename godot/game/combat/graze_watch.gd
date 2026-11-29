class_name GrazeWatch
extends RefCounted
## Spots grazes (#144): an enemy projectile or body that comes within
## RunRules.GRAZE_RADIUS of the player's contact edge and then leaves that band
## without touching. Each shot and enemy keeps one State; the field steps it
## with the edge gap every tick and reports the graze when step() says so.
##
## A touch never grazes: the field resolves the touch first (the shot is spent,
## the enemy crashes) and the object is never stepped as a near miss. After a
## graze the object must back off to twice the radius before it can graze again,
## so one sitting on the band's edge scores once, not every tick.

enum State { CLEAR, NEAR, SPENT }


## The edge gap between a thing of `own_radius` at `at` and `target`: the
## distance between their contact circles on the play plane.
static func gap(at: Vector3, own_radius: float, target: CombatTarget) -> float:
	var to: Vector3 = target.position()
	return Vector2(at.x - to.x, at.y - to.y).length() - own_radius - target.radius()


## The next State from `state` at edge gap `edge_gap`.
static func step(state: State, edge_gap: float) -> State:
	match state:
		State.CLEAR:
			return State.NEAR if edge_gap <= RunRules.GRAZE_RADIUS else State.CLEAR
		State.NEAR:
			return State.NEAR if edge_gap <= RunRules.GRAZE_RADIUS else State.SPENT
		State.SPENT:
			return State.CLEAR if edge_gap > RunRules.GRAZE_RADIUS * 2.0 else State.SPENT
	return state


## True when the move from `before` to `after` is a graze (it left the band).
static func grazed(before: State, after: State) -> bool:
	return before == State.NEAR and after == State.SPENT
