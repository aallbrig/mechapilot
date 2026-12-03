extends GdUnitTestSuite
## The behaviour-tree layer (game/ai) and the two pilots built on it: node
## semantics (reactive Selector and Sequence, halting, the Cooldown
## decorator, the blackboard), then each pilot's key decisions from a board.

const STEP: float = 1.0 / 60.0


## A leaf that answers a fixed status and counts its ticks and halts.
class Scripted:
	extends BtAction

	var answer: BtNode.Status = BtNode.Status.SUCCESS
	var ticks: int = 0
	var halts: int = 0

	func _init(node_label: String, status: BtNode.Status) -> void:
		super(node_label)
		answer = status

	func _act(_board: BtBlackboard) -> BtNode.Status:
		ticks += 1
		return answer

	func _halt(_board: BtBlackboard) -> void:
		halts += 1


## A condition that holds while `holds` is true.
class Flag:
	extends BtCondition

	var holds: bool = true

	func _holds(_board: BtBlackboard) -> bool:
		return holds


static func _ok(node_label: String) -> Scripted:
	return Scripted.new(node_label, BtNode.Status.SUCCESS)


static func _fail(node_label: String) -> Scripted:
	return Scripted.new(node_label, BtNode.Status.FAILURE)


static func _run(node_label: String) -> Scripted:
	return Scripted.new(node_label, BtNode.Status.RUNNING)


func test_bt_selector_answers_with_the_first_child_that_does_not_fail() -> void:
	var first: Scripted = _fail("first")
	var second: Scripted = _run("second")
	var third: Scripted = _ok("third")
	var board: BtBlackboard = BtBlackboard.new()
	var status: BtNode.Status = BtSelector.new("pick", [first, second, third]).tick(board)
	var _running: GdUnitAssert = assert_int(status).is_equal(BtNode.Status.RUNNING)
	var _tried: GdUnitAssert = assert_int(first.ticks).is_equal(1)
	var _chosen: GdUnitAssert = assert_int(second.ticks).is_equal(1)
	var _skipped: GdUnitAssert = assert_int(third.ticks).is_equal(0)
	var _trail: GdUnitAssert = assert_array(board.trail()).is_equal(["second"])


func test_bt_selector_fails_only_when_every_child_fails() -> void:
	var board: BtBlackboard = BtBlackboard.new()
	var none: BtNode.Status = BtSelector.new("pick", [_fail("a"), _fail("b")]).tick(board)
	var empty: BtNode.Status = BtSelector.new("pick", []).tick(board)
	var _none: GdUnitAssert = assert_int(none).is_equal(BtNode.Status.FAILURE)
	var _empty: GdUnitAssert = assert_int(empty).is_equal(BtNode.Status.FAILURE)


func test_bt_sequence_succeeds_only_when_every_child_succeeds() -> void:
	var board: BtBlackboard = BtBlackboard.new()
	var all: BtNode.Status = BtSequence.new("all", [_ok("a"), _ok("b")]).tick(board)
	var last: Scripted = _ok("last")
	var broken: BtNode.Status = BtSequence.new("all", [_ok("a"), _fail("b"), last]).tick(board)
	var waiting: BtNode.Status = BtSequence.new("all", [_ok("a"), _run("b")]).tick(board)
	var _all: GdUnitAssert = assert_int(all).is_equal(BtNode.Status.SUCCESS)
	var _broken: GdUnitAssert = assert_int(broken).is_equal(BtNode.Status.FAILURE)
	var _stops: GdUnitAssert = assert_int(last.ticks).is_equal(0)
	var _waiting: GdUnitAssert = assert_int(waiting).is_equal(BtNode.Status.RUNNING)


func test_bt_selector_preempts_and_halts_a_running_lower_branch() -> void:
	# A higher-priority branch (an incoming shot) takes over at once from a
	# running one (a patrol), which is halted so it can drop its state.
	var urgent: Flag = Flag.new("urgent")
	urgent.holds = false
	var dodge: Scripted = _ok("dodge")
	var patrol: Scripted = _run("patrol")
	var root: BtSelector = BtSelector.new(
		"pilot", [BtSequence.new("dodge", [urgent, dodge]), patrol]
	)
	var board: BtBlackboard = BtBlackboard.new()
	board.begin_tick(STEP)
	var _first: BtNode.Status = root.tick(board)
	var patrolling: bool = patrol.is_running()
	urgent.holds = true
	board.begin_tick(STEP)
	var second: BtNode.Status = root.tick(board)
	var _patrolling: GdUnitAssert = assert_bool(patrolling).is_true()
	var _dodged: GdUnitAssert = assert_int(second).is_equal(BtNode.Status.SUCCESS)
	var _halted: GdUnitAssert = assert_int(patrol.halts).is_equal(1)
	var _stopped: GdUnitAssert = assert_bool(patrol.is_running()).is_false()
	var _trail: GdUnitAssert = assert_array(board.trail()).is_equal(["dodge"])


func test_bt_sequence_rechecks_its_guard_and_halts_its_running_step() -> void:
	var guard: Flag = Flag.new("guard")
	var step: Scripted = _run("step")
	var chain: BtSequence = BtSequence.new("guarded", [guard, step])
	var board: BtBlackboard = BtBlackboard.new()
	var _first: BtNode.Status = chain.tick(board)
	guard.holds = false
	var second: BtNode.Status = chain.tick(board)
	var _failed: GdUnitAssert = assert_int(second).is_equal(BtNode.Status.FAILURE)
	var _once: GdUnitAssert = assert_int(step.ticks).is_equal(1)
	var _halted: GdUnitAssert = assert_int(step.halts).is_equal(1)


func test_bt_cooldown_rations_its_child_on_the_board_clock() -> void:
	var child: Scripted = _ok("move")
	var rationed: BtCooldown = BtCooldown.new("now and then", child, 1.0)
	var board: BtBlackboard = BtBlackboard.new()
	var answers: Array[BtNode.Status] = []
	for _tick: int in 3:
		board.begin_tick(0.4)
		answers.append(rationed.tick(board))
	board.begin_tick(0.7)
	answers.append(rationed.tick(board))
	var ok: BtNode.Status = BtNode.Status.SUCCESS
	var no: BtNode.Status = BtNode.Status.FAILURE
	var _rationed: GdUnitAssert = assert_array(answers).is_equal([ok, no, no, ok])
	var _ticks: GdUnitAssert = assert_int(child.ticks).is_equal(2)


func test_bt_blackboard_keeps_its_clock_memory_and_trail() -> void:
	var board: BtBlackboard = BtBlackboard.new()
	board.begin_tick(0.25)
	board.begin_tick(0.25)
	board.remember(&"heading", Vector2.UP)
	board.remember(&"until", 2.5)
	board.note("patrol")
	var heading: Vector2 = board.recall_vector2(&"heading", Vector2.ZERO)
	var until: float = board.recall_float(&"until", -1.0)
	var wrong_type: float = board.recall_float(&"heading", -1.0)
	board.forget(&"until")
	var _clock: GdUnitAssert = assert_float(board.clock).is_equal_approx(0.5, 1e-6)
	var _heading: GdUnitAssert = assert_vector(heading).is_equal(Vector2.UP)
	var _until: GdUnitAssert = assert_float(until).is_equal(2.5)
	var _fallback: GdUnitAssert = assert_float(wrong_type).is_equal(-1.0)
	var _forgot: GdUnitAssert = assert_bool(board.knows(&"until")).is_false()
	var _trail: GdUnitAssert = assert_array(board.trail()).is_equal(["patrol"])
	board.begin_tick(0.1)
	var _cleared: GdUnitAssert = assert_array(board.trail()).is_empty()


func test_mech_pilot_evades_across_an_incoming_shot() -> void:
	var board: PilotBoard = _mech_board()
	board.can_evade = true
	board.threat_eta = MechPilot.EVADE_LEAD * 0.5
	board.threat_miss = 0.0
	board.threat_velocity = Vector3(-20.0, 0.0, 0.0)
	board.threat_offset = Vector3(0.0, 0.3, 0.0)
	var intent: PilotIntent = MechPilot.new().decide(board, STEP)
	var _evades: GdUnitAssert = assert_bool(intent.evade).is_true()
	# Across the shot's line, away from where it passes (it passes above).
	var _across: GdUnitAssert = assert_float(absf(intent.move.x)).is_less(1e-3)
	var _away: GdUnitAssert = assert_float(intent.move.y).is_less(-0.9)
	var _trail: GdUnitAssert = assert_array(board.trail()).is_equal(["dodge"])


func test_mech_pilot_holds_the_evade_while_it_recharges() -> void:
	var board: PilotBoard = _mech_board()
	board.can_evade = false
	board.threat_eta = 0.1
	board.threat_miss = 0.0
	board.threat_velocity = Vector3(-20.0, 0.0, 0.0)
	var intent: PilotIntent = MechPilot.new().decide(board, STEP)
	var _no_evade: GdUnitAssert = assert_bool(intent.evade).is_false()


func test_mech_pilot_swings_the_stick_on_an_arc() -> void:
	# Flying right with a target straight behind: the stick turns toward it at
	# TURN_RATE, never snapping round, so the mech flies (and leans into) an arc.
	var board: PilotBoard = _mech_board()
	board.has_target = true
	board.target_position = Vector3(-30.0, 0.0, 0.0)
	var pilot: MechPilot = MechPilot.new()
	var first: PilotIntent = pilot.decide(board, STEP)
	var turned: float = absf(Vector2.RIGHT.angle_to(first.move))
	var _attacks: GdUnitAssert = assert_array(board.trail()).is_equal(["attack run"])
	var _arc: GdUnitAssert = assert_float(turned).is_less_equal(MechMoves.TURN_RATE * STEP + 1e-4)
	var _moving: GdUnitAssert = assert_float(first.move.length()).is_greater(0.9)


func test_mech_pilot_loops_back_when_past_its_leash() -> void:
	var board: PilotBoard = _mech_board()
	board.position = Vector3(20.0, 0.0, 0.0)
	board.velocity = Vector3(8.0, 0.0, 0.0)
	board.has_target = true
	board.target_position = Vector3(30.0, 0.0, 0.0)
	var intent: PilotIntent = MechPilot.new().decide(board, STEP)
	var _loops: GdUnitAssert = assert_array(board.trail()).is_equal(["loop back"])
	var _cold: GdUnitAssert = assert_bool(intent.firing).is_false()


func test_mech_pilot_regroups_with_guns_cold_after_a_kill() -> void:
	var board: PilotBoard = _mech_board()
	board.has_target = true
	board.target_position = Vector3(6.0, 0.0, 0.0)
	board.since_kill = 0.2
	var intent: PilotIntent = MechPilot.new().decide(board, STEP)
	var _regroups: GdUnitAssert = assert_array(board.trail()).is_equal(["regroup"])
	var _cold: GdUnitAssert = assert_bool(intent.firing).is_false()


func test_enemy_pilot_swerves_off_a_collision_course() -> void:
	var board: CraftBoard = _craft_board()
	board.position = Vector3(-3.0, 0.0, 0.0)
	board.velocity = Vector3(8.0, 0.0, 0.0)
	var wish: Vector3 = EnemyPilot.new().steer(board, STEP)
	var _swerves: GdUnitAssert = assert_array(board.trail()).is_equal(["swerve"])
	# Never on into the mech: the wish turns away from it.
	var _away: GdUnitAssert = assert_float(wish.dot(Vector3.RIGHT)).is_less(0.0)


func test_enemy_pilot_flees_off_screen_when_hurt() -> void:
	var board: CraftBoard = _craft_board()
	board.position = Vector3(-10.0, 0.0, 0.0)
	board.health = 0.5
	board.can_flee = true
	var wish: Vector3 = EnemyPilot.new().steer(board, STEP)
	var _flees: GdUnitAssert = assert_array(board.trail()).is_equal(["flee"])
	var _leaving: GdUnitAssert = assert_bool(board.leaving).is_true()
	var _away: GdUnitAssert = assert_float(wish.x).is_less(0.0)
	var _off_screen: GdUnitAssert = assert_float(board.exit_point.x).is_less(-board.off_screen.x)


func test_enemy_pilot_holds_its_slot_in_formation() -> void:
	var board: CraftBoard = _craft_board()
	board.position = Vector3(-20.0, 0.0, 0.0)
	board.in_formation = true
	board.slot_point = Vector3(-20.0, 5.0, 0.0)
	var wish: Vector3 = EnemyPilot.new().steer(board, STEP)
	var _holds: GdUnitAssert = assert_array(board.trail()).is_equal(["hold slot"])
	var _to_slot: GdUnitAssert = assert_float(wish.normalized().y).is_greater(0.99)


func test_enemy_pilot_pursues_round_a_standoff_ring() -> void:
	var board: CraftBoard = _craft_board()
	board.position = Vector3(-12.0, 0.0, 0.0)
	board.velocity = Vector3(5.0, 0.0, 0.0)
	var wish: Vector3 = EnemyPilot.new().steer(board, STEP)
	var _pursues: GdUnitAssert = assert_array(board.trail()).is_equal(["pursue"])
	var _closes: GdUnitAssert = assert_float(wish.x).is_greater(0.0)
	var _asks_to_fire: GdUnitAssert = assert_bool(board.firing).is_true()


static func _mech_board() -> PilotBoard:
	var board: PilotBoard = PilotBoard.new()
	board.velocity = Vector3(8.0, 0.0, 0.0)
	board.leash = Vector2(16.0, 8.0)
	board.shot_speed = 34.0
	board.radius = 0.4
	return board


## A free craft (no formation) working the mech, which sits at the origin.
static func _craft_board() -> CraftBoard:
	var board: CraftBoard = CraftBoard.new()
	board.has_target = true
	board.top_speed = 8.0
	board.radius = 1.0
	board.target_radius = 0.4
	board.off_screen = Vector2(24.0, 35.0)
	return board
