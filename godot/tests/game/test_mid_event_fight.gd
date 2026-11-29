extends GdUnitTestSuite
## The mid-Level event in the fight (#146): hazard strips strike only when the
## rules say, where they were warned, hitting the player and enemies alike;
## debris hits once per chunk; the Ace flies in, telegraphs before it fires,
## takes shots and leaves; wing members are placed and reported.

## The Ace duel's length in these tests (Level 3's event lasts this long).
const DUEL_TIME: float = 30.0
## A human pilot's reaction time to an attack, in these tests.
const REACTION: float = 0.25

var _h: FightHarness
var _ace_hits: Array[int] = []
var _members: Array[int] = []


func before_test() -> void:
	_h = FightHarness.new()
	add_child(_h.world)
	_ace_hits.clear()
	_members.clear()
	var subscribed: Array[int] = [
		_h.bus.mid_event.ace_hit.connect(_on_ace_hit),
		_h.bus.mid_event.wing_member_spawned.connect(_on_member),
	]
	Subscriptions.require_ok("test_mid_event_fight", subscribed)


func after_test() -> void:
	_h.dispose()


func test_lightning_strikes_its_strip_only_when_struck() -> void:
	_h.reach_skirmish()
	var hazards: HazardField = _h.director.hazards()
	var player: Vector3 = _h.mech.position
	_h.bus.mid_event.announce_hazard_warned(
		HazardOrder.new(1, MidEvent.Kind.LIGHTNING, 0.0, 1.6, 0.9, 0.0, 1.0)
	)
	_h.bus.mid_event.announce_hazard_warned(
		HazardOrder.new(2, MidEvent.Kind.LIGHTNING, 12.0, 1.6, 0.9, 0.0, 1.0)
	)
	var strip: Rect2 = hazards.strip_rect(1)
	_h.advance(0.8)
	var hits_while_warned: int = _h.player_hits.size()
	var warning: bool = hazards.is_warning(1)
	var victim: Enemy = _h.order(EnemyKind.Kind.HEAVY, PI * 0.5, 4.0)
	var bystander: Enemy = _h.order(EnemyKind.Kind.HEAVY, 0.0, 6.0)
	_h.bus.mid_event.announce_hazard_struck(1, MidEvent.Kind.LIGHTNING)
	_h.bus.mid_event.announce_hazard_struck(2, MidEvent.Kind.LIGHTNING)
	var _centred: GdUnitAssert = assert_float(strip.get_center().x).is_equal_approx(player.x, 1e-3)
	var _no_hit_early: GdUnitAssert = assert_int(hits_while_warned).is_equal(0)
	var _flashing: GdUnitAssert = assert_bool(warning).is_true()
	var _struck_player: GdUnitAssert = assert_array(_h.player_hits).is_equal(
		[DamageSource.Source.HAZARD]
	)
	var victim_cause: int = (
		_h.destroyed[victim.enemy_id] if _h.destroyed.has(victim.enemy_id) else -1
	)
	var _struck_enemy: GdUnitAssert = assert_int(victim_cause).is_equal(DestroyCause.Cause.HAZARD)
	var _spared: GdUnitAssert = assert_bool(_h.destroyed.has(bystander.enemy_id)).is_false()
	var _armor: GdUnitAssert = assert_int(_h.run.ledger.armor()).is_equal(
		RunRules.MAX_ARMOR - RunRules.HAZARD_DAMAGE
	)
	# The bolt's kill pays base points only: no Boss Gauge.
	var _base_only: GdUnitAssert = assert_int(_h.run.ledger.score()).is_equal(
		RunRules.kill_points(EnemyKind.Kind.HEAVY)
	)
	var _no_gauge: GdUnitAssert = assert_int(_h.run.progression.gauge()).is_equal(0)
	_h.advance(HazardField.BOLT_TIME + FightHarness.STEP)
	var _cleared: GdUnitAssert = assert_int(hazards.shown()).is_equal(0)


func test_debris_drifts_along_its_lane_and_hits_once() -> void:
	_h.reach_skirmish()
	var hazards: HazardField = _h.director.hazards()
	_h.bus.mid_event.announce_hazard_warned(
		HazardOrder.new(7, MidEvent.Kind.DEBRIS, 0.0, 3.0, 0.4, 0.8, 1.0)
	)
	_h.advance(0.4)
	_h.bus.mid_event.announce_hazard_struck(7, MidEvent.Kind.DEBRIS)
	var start: Vector3 = hazards.chunk_position(7)
	_h.advance(0.2)
	var later: Vector3 = hazards.chunk_position(7)
	_h.advance(0.6 + FightHarness.STEP)
	var _rightward: GdUnitAssert = assert_float(later.x).is_greater(start.x)
	var _in_lane: GdUnitAssert = assert_float(later.y).is_equal_approx(start.y, 1e-3)
	var _hit_once: GdUnitAssert = assert_array(_h.player_hits).is_equal(
		[DamageSource.Source.HAZARD]
	)
	var _gone: GdUnitAssert = assert_int(hazards.shown()).is_equal(0)


func test_ace_flies_in_telegraphs_takes_hits_and_leaves() -> void:
	_reach_level_skirmish(3)
	var ace_data: MidEventDefinition.Ace = _h.run.levels[2].mid_event.ace
	_h.bus.mid_event.announce_ace_summoned(ace_data.display_name, ace_data.health, 30.0)
	var duel: AceDuel = _h.director.duel()
	var ace: AceFighter = duel.ace()
	var telegraphed_at: Array[float] = []
	var fired_at: Array[float] = []
	var clock: Array[float] = [0.0]
	var _t: int = ace.telegraphed.connect(
		func(_a: AceFighter) -> void: telegraphed_at.append(clock[0])
	)
	var _f: int = ace.fired.connect(func(_a: AceFighter) -> void: fired_at.append(clock[0]))
	var entering: AceFighter.State = ace.state()
	var glanced: bool = duel.resolve_shot(ace.position, PlayerShot.RADIUS)
	var hits_while_entering: int = _ace_hits.size()
	for _i: int in roundi((AceFighter.ENTRY_TIME + 6.0) / FightHarness.STEP):
		_h.advance(FightHarness.STEP)
		clock[0] += FightHarness.STEP
	var dueling: AceFighter.State = ace.state()
	var struck: bool = duel.resolve_shot(ace.position, PlayerShot.RADIUS)
	var _entered: GdUnitAssert = assert_int(entering).is_equal(AceFighter.State.ENTERING)
	var _glances: GdUnitAssert = assert_bool(glanced).is_true()
	var _no_hit_entering: GdUnitAssert = assert_int(hits_while_entering).is_equal(0)
	var _duels: GdUnitAssert = assert_int(dueling).is_equal(AceFighter.State.DUELING)
	var _named: GdUnitAssert = assert_str(ace.tag_text()).is_equal("VESPER")
	var _hit: GdUnitAssert = assert_bool(struck).is_true()
	var _reported: GdUnitAssert = assert_array(_ace_hits).is_equal(
		[_h.run.levels[2].player.projectile_damage]
	)
	var _attacked: GdUnitAssert = assert_bool(fired_at.is_empty()).is_false()
	var _warned_first: GdUnitAssert = assert_bool(telegraphed_at.is_empty()).is_false()
	if not telegraphed_at.is_empty() and not fired_at.is_empty():
		var _lead: GdUnitAssert = assert_float(fired_at[0] - telegraphed_at[0]).is_greater_equal(
			RunRules.MIN_TELEGRAPH - 1e-4
		)
	# Its time is up: it climbs away and is gone.
	_h.bus.mid_event.announce_mid_event_ended(MidEvent.Kind.ACE, false, 0)
	var leaving: AceFighter.State = ace.state()
	var passes: bool = duel.resolve_shot(ace.position, PlayerShot.RADIUS)
	_h.advance(AceFighter.LEAVE_TIME + FightHarness.STEP)
	var _leaves: GdUnitAssert = assert_int(leaving).is_equal(AceFighter.State.LEAVING)
	var _shots_pass: GdUnitAssert = assert_bool(passes).is_false()
	var _gone: GdUnitAssert = assert_object(duel.ace()).is_null()


## Holding Up and Fire for the whole duel (no steering) gets the pilot hurt:
## the Ace leads its bursts and bends its dives.
func test_ace_hurts_a_pilot_who_flies_straight() -> void:
	var ace: AceFighter = _summon_vesper()
	var state: Array[int] = [1, 0, 0]
	var _t: int = ace.telegraphed.connect(func(_a: AceFighter) -> void: _arm(state))
	var course: PilotIntent = PilotIntent.new()
	course.move = Vector2(0.0, 1.0)
	course.firing = true
	var hits: int = 0
	var elapsed: float = 0.0
	while elapsed < DUEL_TIME:
		_h.advance(FightHarness.STEP, course)
		elapsed += FightHarness.STEP
	var rams: int = 0
	for source: DamageSource.Source in _h.player_hits:
		if source == DamageSource.Source.ENEMY_BULLET:
			hits += 1
		elif source == DamageSource.Source.ENEMY_COLLISION:
			rams += 1
	var attacks: int = state[2]
	var bursts: int = attacks - floori(float(attacks) / AceFighter.DIVE_EVERY)
	# At least every other burst lands (a hit grants HIT_INVULNERABILITY, so a
	# burst counts once), and a dive rams home.
	var _shot: GdUnitAssert = assert_int(hits * 2).is_greater_equal(bursts)
	var _rammed: GdUnitAssert = assert_int(rams).is_greater(0)
	var _still_dueling: GdUnitAssert = assert_int(ace.state()).is_equal(AceFighter.State.DUELING)


## A pilot who reads the attacks can slip every one with a human reaction
## time: circle the Ace, and reverse the circle REACTION after its guns fire
## or its dive starts.
func test_ace_attacks_can_all_be_dodged() -> void:
	var ace: AceFighter = _summon_vesper()
	var attacks: int = _dodge_duel(ace, REACTION)
	var _many: GdUnitAssert = assert_int(attacks).is_greater_equal(AceFighter.DIVE_EVERY * 2)
	var _untouched: GdUnitAssert = assert_array(_h.player_hits).is_empty()


## The dive commits to its line: it rams a pilot who flies straight, but not
## one who turns REACTION after it starts (a tracking dive rams both).
func test_ace_dive_commits_to_its_line() -> void:
	var ace: AceFighter = _summon_vesper()
	var course: PilotIntent = PilotIntent.new()
	course.move = Vector2(0.0, 1.0)
	var elapsed: float = 0.0
	var dive_steps: int = 0
	while elapsed < DUEL_TIME:
		_h.advance(FightHarness.STEP, course)
		elapsed += FightHarness.STEP
		dive_steps += int(ace.is_diving())
	var _dived: GdUnitAssert = assert_int(dive_steps).is_greater(0)
	var straight_rams: int = _h.player_hits.count(DamageSource.Source.ENEMY_COLLISION)
	_h.dispose()
	before_test()
	var _attacks: int = _dodge_duel(_summon_vesper(), REACTION)
	var late_rams: int = _h.player_hits.count(DamageSource.Source.ENEMY_COLLISION)
	var _rams_straight: GdUnitAssert = assert_int(straight_rams).is_greater(0)
	var _slipped: GdUnitAssert = assert_int(late_rams).is_equal(0)


func test_wing_members_are_placed_and_reported() -> void:
	_h.reach_skirmish()
	var order: SpawnOrder = SpawnOrder.new(EnemyKind.Kind.BOMBER, PI, 25.0, 0.3, 0.7, 1.0, false)
	_h.bus.mid_event.announce_wing_member_ordered(order)
	var _one: GdUnitAssert = assert_int(_members.size()).is_equal(1)
	var _also_spawned: GdUnitAssert = assert_array(_h.spawn_ids).is_equal(_members)
	var member: Enemy = _h.director.field().find_enemy(_members[0])
	var _bomber: GdUnitAssert = assert_int(member.kind).is_equal(EnemyKind.Kind.BOMBER)
	var _left_side: GdUnitAssert = assert_float(member.position.x).is_less(_h.mech.position.x)


## Level 3's Ace in its duel, entered and ready.
func _summon_vesper() -> AceFighter:
	_reach_level_skirmish(3)
	var ace_data: MidEventDefinition.Ace = _h.run.levels[2].mid_event.ace
	_h.bus.mid_event.announce_ace_summoned(ace_data.display_name, ace_data.health, DUEL_TIME)
	return _h.director.duel().ace()


## A telegraph arms the dodger and counts an attack.
static func _arm(state: Array[int]) -> void:
	state[1] = 1
	state[2] += 1


## Flies the duel as a dodger: circle `ace`, and reverse the circle
## `reaction` seconds after each attack's first shot or dive. Returns the
## attacks seen.
func _dodge_duel(ace: AceFighter, reaction: float) -> int:
	# [circle direction, armed by a telegraph, attacks seen, reversal due in].
	var state: Array[float] = [1.0, 0.0, 0.0, 0.0]
	var _t: int = ace.telegraphed.connect(func(_a: AceFighter) -> void: _arm_dodger(state))
	var _f: int = ace.fired.connect(func(_a: AceFighter) -> void: _react(state, reaction))
	var dodge: PilotIntent = PilotIntent.new()
	var elapsed: float = 0.0
	while elapsed < DUEL_TIME:
		if state[3] > 0.0:
			state[3] -= FightHarness.STEP
			if state[3] <= 0.0:
				state[0] = -state[0]
		var away: Vector3 = _h.mech.position - ace.position
		dodge.move = Vector2(-away.y, away.x).normalized() * state[0]
		_h.advance(FightHarness.STEP, dodge)
		elapsed += FightHarness.STEP
	return roundi(state[2])


static func _arm_dodger(state: Array[float]) -> void:
	state[1] = 1.0
	state[2] += 1.0


## The first shot (or dive) after a telegraph: reverse `reaction` from now.
static func _react(state: Array[float], reaction: float) -> void:
	if state[1] > 0.0:
		state[1] = 0.0
		state[3] = reaction


## Starts the Run and skips to Level `number`'s Skirmish.
func _reach_level_skirmish(number: int) -> void:
	_h.run.start_run()
	for _i: int in number - 1:
		var _skipped: bool = _h.run.progression.skip_level()
		_h.bus.flow.announce_continue_requested()
	_h.advance(_h.run.levels[number - 1].intro_duration + FightHarness.STEP)


func _on_ace_hit(damage: int, _position: Vector3) -> void:
	_ace_hits.append(damage)


func _on_member(enemy_id: int) -> void:
	_members.append(enemy_id)
