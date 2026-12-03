class_name EnemyPilot
extends RefCounted
## A behaviour-tree pilot for an enemy craft. Each frame steer() ticks its tree
## against a CraftBoard and returns the velocity the craft wants, the same
## contract as EnemySteering.steer() (whose easing the host applies), plus
## board.firing when it wants to shoot (the host telegraphs it on the craft's
## AttackCycle). One pilot per craft: the tree keeps per-craft memory.
##
## Seam: the Title's attract mode flies its crafts with it now; EnemyField can
## fly gameplay enemies with it later by filling a CraftBoard from its
## CombatTarget and calling steer() instead of EnemySteering.steer().
##
## The tree, highest priority first:
##   leave       it decided to quit: fly off-screen (the host retires it there)
##   avoid       about to touch the mech: swerve across its line (never ram)
##   flee        hurt but still flying: turn tail, away from the mech
##   formation   still in its Squadron's formation: hold its slot
##   break off   too close to the mech: peel away hard, now and then
##   flank       flankers work round behind and beside the mech
##   pursue      close to a stand-off ring round the mech, circling it, and
##               shoot when it faces the mech in range

## Closer than this to the mech (units): break off for BREAK_SECONDS, at
## BREAK_BOOST times its speed, and not again for BREAK_COOLDOWN.
const BREAK_DISTANCE: float = 4.0
const BREAK_SECONDS: float = 0.9
const BREAK_BOOST: float = 1.3
const BREAK_COOLDOWN: float = 1.2
## Pursuers hold this far from the mech (units), circling by ORBIT_SHARE.
const STANDOFF: float = 7.0
const ORBIT_SHARE: float = 0.55
## Flankers aim for a spot this far behind the mech and this far beside it.
const FLANK_BEHIND: float = 5.0
const FLANK_BESIDE: float = 5.0
## Within this many units of its spot it slows to arrive.
const ARRIVE_RADIUS: float = 3.0
## Flee and leave at this share of its speed.
const FLEE_BOOST: float = 1.25
## It asks to shoot inside FIRE_RANGE (units) while facing within FIRE_CONE
## (radians) of the mech.
const FIRE_RANGE: float = 15.0
const FIRE_CONE: float = 1.5
## A pass closer than AVOID_GAP (units, edge to edge) within AVOID_LEAD
## seconds is a collision course.
const AVOID_GAP: float = 1.5
const AVOID_LEAD: float = 0.6
const BREAK_UNTIL: StringName = &"break_until"
const BREAK_AWAY: StringName = &"break_away"

var _root: BtNode = (
	BtSelector
	. new(
		"craft",
		[
			BtSequence.new("leave", [Leaving.new("leaving"), Leave.new("leave")]),
			BtSequence.new(
				"avoid", [OnCollisionCourse.new("collision course"), Swerve.new("swerve")]
			),
			BtSequence.new("flee", [Hurt.new("hurt"), Flee.new("flee")]),
			BtSequence.new("formation", [InFormation.new("in formation"), Hold.new("hold slot")]),
			BtCooldown.new("now and then", BreakOff.new("break off"), BREAK_COOLDOWN),
			BtSequence.new("flank", [Flanker.new("flanker"), Flank.new("flank")]),
			Pursue.new("pursue"),
		]
	)
)


## Tick the tree `delta` seconds after the last decision and return the
## velocity the craft wants.
func steer(board: CraftBoard, delta: float) -> Vector3:
	board.begin_tick(delta)
	var _status: BtNode.Status = _root.tick(board)
	board.wish.z = 0.0
	return board.wish


func root() -> BtNode:
	return _root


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


class Leaving:
	extends BtCondition

	func _holds(board: BtBlackboard) -> bool:
		return (board as CraftBoard).leaving


class Leave:
	extends BtAction

	func _act(board: BtBlackboard) -> BtNode.Status:
		var craft: CraftBoard = board as CraftBoard
		var gap: Vector3 = craft.exit_point - craft.position
		gap.z = 0.0
		craft.wish = gap.normalized() * craft.top_speed * EnemyPilot.FLEE_BOOST
		return BtNode.Status.RUNNING


class OnCollisionCourse:
	extends BtCondition

	func _holds(board: BtBlackboard) -> bool:
		var craft: CraftBoard = board as CraftBoard
		if not craft.has_target:
			return false
		var rel: Vector3 = craft.to_target()
		var rel_v: Vector3 = craft.target_velocity - craft.velocity
		var gap: float = rel.length() - craft.target_radius - craft.radius
		if gap <= EnemyPilot.AVOID_GAP:
			return true
		var closing: float = rel_v.length_squared()
		if closing < 1e-4:
			return false
		var eta: float = -rel.dot(rel_v) / closing
		var miss: float = (rel + rel_v * eta).length() - craft.target_radius - craft.radius
		return eta >= 0.0 and eta <= EnemyPilot.AVOID_LEAD and miss <= EnemyPilot.AVOID_GAP


class Swerve:
	extends BtAction

	func _act(board: BtBlackboard) -> BtNode.Status:
		var craft: CraftBoard = board as CraftBoard
		var away: Vector3 = -craft.to_target().normalized()
		var across: Vector3 = craft.velocity.normalized().rotated(Vector3.BACK, PI * 0.5)
		if across.dot(away) < 0.0:
			across = -across
		craft.wish = (across + away).normalized() * craft.top_speed * EnemyPilot.BREAK_BOOST
		return BtNode.Status.RUNNING


class Hurt:
	extends BtCondition

	func _holds(board: BtBlackboard) -> bool:
		var craft: CraftBoard = board as CraftBoard
		return craft.can_flee and craft.health < 1.0 and not craft.in_formation


class Flee:
	extends BtAction

	func _act(board: BtBlackboard) -> BtNode.Status:
		var craft: CraftBoard = board as CraftBoard
		craft.leaving = true
		craft.exit_point = craft.exit_away_from(craft.target_position)
		var gap: Vector3 = craft.exit_point - craft.position
		gap.z = 0.0
		craft.wish = gap.normalized() * craft.top_speed * EnemyPilot.FLEE_BOOST
		return BtNode.Status.RUNNING


class InFormation:
	extends BtCondition

	func _holds(board: BtBlackboard) -> bool:
		return (board as CraftBoard).in_formation


class Hold:
	extends BtAction

	func _act(board: BtBlackboard) -> BtNode.Status:
		var craft: CraftBoard = board as CraftBoard
		# Slots move with the leader: chase the slot a little faster than cruise,
		# so members close up and then hold it.
		craft.wish = EnemyPilot.arrive(craft, craft.slot_point, craft.top_speed * 1.15)
		return BtNode.Status.RUNNING


class BreakOff:
	extends BtAction

	func _act(board: BtBlackboard) -> BtNode.Status:
		var craft: CraftBoard = board as CraftBoard
		var until: float = craft.recall_float(EnemyPilot.BREAK_UNTIL, -INF)
		if until < craft.clock:
			if not craft.has_target or craft.to_target().length() > EnemyPilot.BREAK_DISTANCE:
				return BtNode.Status.FAILURE
			# Peel off across the mech's line, on the side it already flies.
			var gap: Vector3 = craft.to_target()
			var away: Vector3 = (-gap.normalized()).rotated(Vector3.BACK, 0.6 * craft.side)
			craft.remember(EnemyPilot.BREAK_AWAY, away)
			until = craft.clock + EnemyPilot.BREAK_SECONDS
			craft.remember(EnemyPilot.BREAK_UNTIL, until)
		var dir: Vector3 = craft.recall_vector3(EnemyPilot.BREAK_AWAY, Vector3.RIGHT)
		craft.wish = dir * craft.top_speed * EnemyPilot.BREAK_BOOST
		if craft.clock >= until:
			craft.forget(EnemyPilot.BREAK_UNTIL)
			return BtNode.Status.SUCCESS
		return BtNode.Status.RUNNING

	func _halt(board: BtBlackboard) -> void:
		board.forget(EnemyPilot.BREAK_UNTIL)


class Flanker:
	extends BtCondition

	func _holds(board: BtBlackboard) -> bool:
		var craft: CraftBoard = board as CraftBoard
		return craft.has_target and craft.role == CraftBoard.Role.FLANK


class Flank:
	extends BtAction

	func _act(board: BtBlackboard) -> BtNode.Status:
		var craft: CraftBoard = board as CraftBoard
		var travel: Vector3 = craft.target_velocity
		var back: Vector3 = -travel.normalized() if travel.length() > 0.5 else Vector3.LEFT
		var beside: Vector3 = back.rotated(Vector3.BACK, PI * 0.5) * craft.side
		var spot: Vector3 = (
			craft.target_position
			+ back * EnemyPilot.FLANK_BEHIND
			+ beside * EnemyPilot.FLANK_BESIDE
		)
		craft.wish = EnemyPilot.arrive(craft, spot, craft.top_speed)
		EnemyPilot.shoot_if_lined_up(craft)
		return BtNode.Status.RUNNING


class Pursue:
	extends BtAction

	func _act(board: BtBlackboard) -> BtNode.Status:
		var craft: CraftBoard = board as CraftBoard
		if not craft.has_target:
			craft.wish = craft.velocity
			return BtNode.Status.RUNNING
		var away: Vector3 = -craft.to_target().normalized()
		var spot: Vector3 = craft.target_position + away * EnemyPilot.STANDOFF
		var orbit: Vector3 = away.rotated(Vector3.BACK, PI * 0.5 * craft.side)
		var want: Vector3 = (
			EnemyPilot.arrive(craft, spot, craft.top_speed)
			+ orbit * craft.top_speed * EnemyPilot.ORBIT_SHARE
		)
		craft.wish = want.limit_length(craft.top_speed)
		EnemyPilot.shoot_if_lined_up(craft)
		return BtNode.Status.RUNNING
