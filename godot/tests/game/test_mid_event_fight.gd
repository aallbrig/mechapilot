extends GdUnitTestSuite
## The mid-Level event in the fight (#146): hazard strips strike only when the
## rules say, where they were warned, hitting the player and enemies alike;
## debris hits once per chunk; the Ace flies in, telegraphs before it fires,
## takes shots and leaves; wing members are placed and reported.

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
	var _no_score: GdUnitAssert = assert_int(_h.run.ledger.score()).is_equal(0)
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


func test_wing_members_are_placed_and_reported() -> void:
	_h.reach_skirmish()
	var order: SpawnOrder = SpawnOrder.new(EnemyKind.Kind.BOMBER, PI, 25.0, 0.3, 0.7, 1.0, false)
	_h.bus.mid_event.announce_wing_member_ordered(order)
	var _one: GdUnitAssert = assert_int(_members.size()).is_equal(1)
	var _also_spawned: GdUnitAssert = assert_array(_h.spawn_ids).is_equal(_members)
	var member: Enemy = _h.director.field().find_enemy(_members[0])
	var _bomber: GdUnitAssert = assert_int(member.kind).is_equal(EnemyKind.Kind.BOMBER)
	var _left_side: GdUnitAssert = assert_float(member.position.x).is_less(_h.mech.position.x)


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
