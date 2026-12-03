class_name MechPilot
extends RefCounted
## A behaviour-tree pilot for a PlayerMech. Each frame decide() ticks its tree
## against a PilotBoard and returns a PilotIntent, the same thing the player's
## input gives the mech: so the pilot flies the real mech with its real flight
## model, Evade, recoil and animation, and anything that takes a PlayerInput's
## intents can take this pilot's instead (a bot for the Title now; for demos
## or tests of gameplay later).
##
## The tree, highest priority first:
##   dodge       a shot is about to pass close and the Evade is ready: Evade
##               across its line (the real Evade, barrel roll and all)
##   sidestep    a threat is coming but the Evade is recharging: steer
##               hard across its line instead
##   loop back   past the leash and flying outward: guns cold, swing round
##               on an arc until it heads home
##   regroup     just made a kill: guns cold, pull a climbing turn (the beat
##               that lets a kill read before the next run)
##   pull through  closer than PASS_DISTANCE to the target: keep going past
##               it, guns hot, for a near miss (now and then: on a cooldown)
##   attack run  lead the target and fly a strafing line just beside it
##   patrol      a lazy figure-eight around home, coasting now and then
## The stick never snaps: it swings toward what the pilot wants at
## MechMoves.TURN_RATE, so the mech flies arcs and the animator leans it
## into every turn.

## Dodge a shot whose closest pass is this close (s) and this near (units,
## edge to edge).
const EVADE_LEAD: float = 0.3
const EVADE_MARGIN: float = 0.9
## Sidestep a threat whose closest pass is this close (s) and near (units).
const SIDESTEP_LEAD: float = 0.7
const SIDESTEP_MARGIN: float = 1.2
## Loop back once past the leash and flying outward, curving by LOOP_ARC
## (rad), until it heads home again (its travel within acos(LOOP_DONE) of home).
const LOOP_DONE: float = 0.7
const LOOP_ARC: float = 0.6
## Closer than this to the target (units), fly through for PASS_SECONDS, then
## not again for PASS_COOLDOWN.
const PASS_DISTANCE: float = 4.5
const PASS_SECONDS: float = 0.6
const PASS_COOLDOWN: float = 2.0
## Attack runs aim to pass the target this far off its line (units), and
## turn onto that line inside RUN_IN (units).
const STRAFE_OFFSET: float = 2.4
const RUN_IN: float = 10.0
## After a kill, regroup for REGROUP seconds, turning by REGROUP_TURN (rad)
## off its travel and climbing (or diving, toward home's height) by
## REGROUP_CLIMB (share of the stick).
const REGROUP: float = 1.2
const REGROUP_TURN: float = 1.4
const REGROUP_CLIMB: float = 0.5
## Patrol: the figure-eight's size (share of the leash) and rates (rad/s), the
## cruise throttle, and how much of each COAST_PERIOD it coasts.
const PATROL_SIZE: Vector2 = Vector2(0.6, 0.6)
const PATROL_RATE: float = 0.45
const CRUISE: float = 0.7
const COAST_PERIOD: float = 5.0
const COAST_SHARE: float = 0.12
## Memory keys.
const LOOPING: StringName = &"looping"
const PASS_UNTIL: StringName = &"pass_until"

var _root: BtNode = (
	BtSelector
	. new(
		"mech",
		[
			BtSequence.new("dodge", [IncomingShot.new("shot incoming"), Dodge.new("dodge")]),
			BtSequence.new("sidestep", [ThreatNear.new("threat near"), Sidestep.new("sidestep")]),
			BtSequence.new("loop back", [Strayed.new("strayed"), LoopBack.new("loop back")]),
			BtSequence.new("regroup", [JustScored.new("just scored"), Regroup.new("regroup")]),
			BtCooldown.new("now and then", PullThrough.new("pull through"), PASS_COOLDOWN),
			BtSequence.new("attack", [HasTarget.new("has target"), AttackRun.new("attack run")]),
			Patrol.new("patrol"),
		]
	)
)


## Tick the tree `delta` seconds after the last decision and return what the
## pilot does this frame.
func decide(board: PilotBoard, delta: float) -> PilotIntent:
	board.begin_tick(delta)
	var _status: BtNode.Status = _root.tick(board)
	var intent: PilotIntent = PilotIntent.new()
	intent.move = board.move.limit_length(1.0)
	intent.aim = board.aim
	intent.firing = board.firing
	intent.evade = board.evade
	return intent


## The tree's root, for tests.
func root() -> BtNode:
	return _root


class IncomingShot:
	extends BtCondition

	func _holds(board: BtBlackboard) -> bool:
		var pilot: PilotBoard = board as PilotBoard
		return (
			pilot.can_evade and pilot.threat_eta <= EVADE_LEAD and pilot.threat_miss <= EVADE_MARGIN
		)


class Dodge:
	extends BtAction

	func _act(board: BtBlackboard) -> BtNode.Status:
		var pilot: PilotBoard = board as PilotBoard
		var across: Vector2 = MechMoves.clear_of_threat(pilot)
		pilot.remember(MechMoves.HEADING, across)
		pilot.move = across
		pilot.evade = true
		MechMoves.shoot(pilot, true)
		return BtNode.Status.SUCCESS


class ThreatNear:
	extends BtCondition

	func _holds(board: BtBlackboard) -> bool:
		var pilot: PilotBoard = board as PilotBoard
		return pilot.threat_eta <= SIDESTEP_LEAD and pilot.threat_miss <= SIDESTEP_MARGIN


class Sidestep:
	extends BtAction

	func _act(board: BtBlackboard) -> BtNode.Status:
		var pilot: PilotBoard = board as PilotBoard
		var across: Vector2 = MechMoves.clear_of_threat(pilot)
		pilot.remember(MechMoves.HEADING, across)
		pilot.move = across
		MechMoves.shoot(pilot)
		return BtNode.Status.RUNNING


class Strayed:
	extends BtCondition

	func _holds(board: BtBlackboard) -> bool:
		var pilot: PilotBoard = board as PilotBoard
		var out: Vector3 = pilot.position - pilot.home
		var outward: bool = pilot.velocity.dot(out) > 0.0
		if pilot.leash_reach() > 1.0 and outward:
			pilot.remember(LOOPING, true)
		elif MechMoves.travel(pilot).dot(-Vector2(out.x, out.y).normalized()) > LOOP_DONE:
			# Turned round: heading home again, the loop is done.
			pilot.forget(LOOPING)
		return pilot.knows(LOOPING)


class LoopBack:
	extends BtAction

	func _act(board: BtBlackboard) -> BtNode.Status:
		var pilot: PilotBoard = board as PilotBoard
		var gap: Vector3 = pilot.home - pilot.position
		var back: Vector2 = Vector2(gap.x, gap.y).normalized()
		var side: float = MechMoves.turn_side(pilot, back)
		MechMoves.steer(pilot, back.rotated(-side * LOOP_ARC), 1.0)
		return BtNode.Status.RUNNING


class JustScored:
	extends BtCondition

	func _holds(board: BtBlackboard) -> bool:
		return (board as PilotBoard).since_kill < REGROUP


class Regroup:
	extends BtAction

	func _act(board: BtBlackboard) -> BtNode.Status:
		var pilot: PilotBoard = board as PilotBoard
		var travel: Vector2 = MechMoves.travel(pilot)
		# Swoop back toward home's height: climb when low, dive when high.
		var climb: float = -signf(pilot.position.y - pilot.home.y)
		var side: float = signf(travel.x) if travel.x != 0.0 else 1.0
		var want: Vector2 = travel.rotated(REGROUP_TURN * side * climb)
		want.y += REGROUP_CLIMB * climb
		MechMoves.steer(pilot, want, 1.0)
		return BtNode.Status.RUNNING


class HasTarget:
	extends BtCondition

	func _holds(board: BtBlackboard) -> bool:
		return (board as PilotBoard).has_target


class PullThrough:
	extends BtAction

	func _act(board: BtBlackboard) -> BtNode.Status:
		var pilot: PilotBoard = board as PilotBoard
		var until: float = pilot.recall_float(PASS_UNTIL, -INF)
		if until < pilot.clock:
			if not pilot.has_target or pilot.to_target().length() > PASS_DISTANCE:
				return BtNode.Status.FAILURE
			until = pilot.clock + PASS_SECONDS
			pilot.remember(PASS_UNTIL, until)
		MechMoves.steer(pilot, MechMoves.travel(pilot), 1.0)
		MechMoves.shoot(pilot, true)
		if pilot.clock >= until:
			pilot.forget(PASS_UNTIL)
			return BtNode.Status.SUCCESS
		return BtNode.Status.RUNNING

	func _halt(board: BtBlackboard) -> void:
		board.forget(PASS_UNTIL)


class AttackRun:
	extends BtAction

	func _act(board: BtBlackboard) -> BtNode.Status:
		var pilot: PilotBoard = board as PilotBoard
		var gap: Vector3 = pilot.lead_point() - pilot.position
		var line: Vector2 = Vector2(gap.x, gap.y)
		var want: Vector2 = line
		if line.length() < RUN_IN:
			# Run in on a line just beside the target, so the pass is a strafe
			# and a near miss rather than a ram.
			var side: float = MechMoves.turn_side(pilot, line)
			want = line + line.orthogonal().normalized() * STRAFE_OFFSET * side
		MechMoves.steer(pilot, want, 1.0)
		MechMoves.shoot(pilot)
		return BtNode.Status.RUNNING


class Patrol:
	extends BtAction

	func _act(board: BtBlackboard) -> BtNode.Status:
		var pilot: PilotBoard = board as PilotBoard
		var t: float = pilot.clock * PATROL_RATE
		var size: Vector2 = PATROL_SIZE * pilot.leash.min(Vector2(1e4, 1e4))
		var spot: Vector3 = pilot.home + Vector3(cos(t) * size.x, sin(t * 2.0) * size.y, 0.0)
		var gap: Vector3 = spot - pilot.position
		var coasting: bool = fmod(pilot.clock, COAST_PERIOD) > COAST_PERIOD * (1.0 - COAST_SHARE)
		MechMoves.steer(pilot, Vector2(gap.x, gap.y), 0.0 if coasting else CRUISE)
		return BtNode.Status.RUNNING
