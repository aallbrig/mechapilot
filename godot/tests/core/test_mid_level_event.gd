extends GdUnitTestSuite
## The mid-Level event (#146): every Level stages its event once, when the
## Boss Gauge crosses half; hazards are telegraphed; the Ace duel pays a bonus
## or the Ace leaves; wings succeed or fail; the boss waits for the event.

const SEED: int = 146
## The kinds in Level order: Dawn, Storm, Sunset, Night, Stratosphere, Orbit.
const KINDS: Array[MidEvent.Kind] = [
	MidEvent.Kind.CONVOY,
	MidEvent.Kind.LIGHTNING,
	MidEvent.Kind.ACE,
	MidEvent.Kind.SEARCHLIGHTS,
	MidEvent.Kind.SQUADRON_RUSH,
	MidEvent.Kind.DEBRIS,
]

var _h: RunHarness
var _event: MidLevelEvent
var _clock: float = 0.0
## [kind, name, objective, duration] per mid_event_started.
var _started: Array[Array] = []
## [kind, succeeded, bonus] per mid_event_ended.
var _ended: Array[Array] = []
var _warned: Dictionary[int, float] = {}
var _warn_orders: Array[HazardOrder] = []
## [hazard_id, seconds since its warning] per strike.
var _struck: Array[Array] = []
var _orders: Array[SpawnOrder] = []
var _ace_summons: Array[Array] = []
var _ace_downs: int = 0
var _warnings: int = 0


func before_test() -> void:
	_h = RunHarness.new()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = SEED
	_event = MidLevelEvent.new(_h.bus, rng, _h.levels)
	_clock = 0.0
	_started.clear()
	_ended.clear()
	_warned.clear()
	_warn_orders.clear()
	_struck.clear()
	_orders.clear()
	_ace_summons.clear()
	_ace_downs = 0
	_warnings = 0
	var subscribed: Array[int] = [
		_h.bus.mid_event.mid_event_started.connect(_on_started),
		_h.bus.mid_event.mid_event_ended.connect(_on_ended),
		_h.bus.mid_event.hazard_warned.connect(_on_warned),
		_h.bus.mid_event.hazard_struck.connect(_on_struck),
		_h.bus.mid_event.wing_member_ordered.connect(_on_ordered),
		_h.bus.mid_event.ace_summoned.connect(_on_ace_summoned),
		_h.bus.mid_event.ace_downed.connect(_on_ace_downed),
		_h.bus.boss.boss_warning_started.connect(_on_boss_warning),
	]
	Subscriptions.require_ok("test_mid_level_event", subscribed)


func after_test() -> void:
	_h.dispose()


func test_mid_level_event_fires_once_at_half_gauge() -> void:
	var problems: Array[String] = []
	_h.start_run()
	for index: int in _h.levels.size():
		var level: LevelDefinition = _h.levels[index]
		_advance(level.intro_duration + RunHarness.STEP)
		# Half the gauge, pinned here rather than read from the rule under test.
		var half: float = level.boss.threshold / 2.0
		var staged_before: int = _started.size()
		while float(_h.progression.gauge() + 100) < half:
			_spaced_kill()
		if _started.size() != staged_before:
			problems.append(
				"L%d: staged below half (gauge %d)" % [level.number, _h.progression.gauge()]
			)
		_spaced_kill()
		if _started.size() != staged_before + 1:
			problems.append("L%d: not staged as the gauge crossed half" % level.number)
		else:
			var shown: Array = _started[staged_before]
			if shown[0] != KINDS[index] or shown[0] != level.mid_event.kind:
				problems.append("L%d: staged kind %s" % [level.number, shown[0]])
			var title: String = shown[1]
			var goal: String = shown[2]
			var seconds: float = shown[3]
			if title.is_empty() or goal.is_empty() or seconds <= 0.0:
				problems.append("L%d: announced without a banner" % level.number)
		# The rest of the gauge, through the event and on to the boss: never again.
		_fill_gauge()
		if _started.size() != staged_before + 1:
			problems.append(
				"L%d: staged %d times" % [level.number, _started.size() - staged_before]
			)
		_advance(RunRules.BOSS_WARNING_DURATION + RunHarness.STEP)
		_h.defeat_boss()
		_h.bus.flow.announce_continue_requested()
	var _none: GdUnitAssert = assert_array(problems).is_empty()
	var _six: GdUnitAssert = assert_int(_started.size()).is_equal(KINDS.size())
	var _all_ended: GdUnitAssert = assert_int(_ended.size()).is_equal(KINDS.size())


func test_mid_level_hazards_are_telegraphed() -> void:
	var problems: Array[String] = []
	var hazard_levels: int = 0
	for level: LevelDefinition in _h.levels:
		var event: MidEventDefinition = level.mid_event
		if event.hazards != null:
			hazard_levels += 1
			if event.hazards.telegraph < RunRules.MIN_TELEGRAPH:
				problems.append(
					"L%d: hazard telegraph %s" % [level.number, event.hazards.telegraph]
				)
		if event.ace != null and event.ace.telegraph < RunRules.MIN_TELEGRAPH:
			problems.append("L%d: Ace telegraph %s" % [level.number, event.ace.telegraph])
	# Play every Level's event through and time each strike against its warning.
	_h.start_run()
	for level: LevelDefinition in _h.levels:
		_advance(level.intro_duration + RunHarness.STEP)
		_fill_gauge()
		_advance(RunRules.BOSS_WARNING_DURATION + RunHarness.STEP)
		_h.defeat_boss()
		_h.bus.flow.announce_continue_requested()
	for strike: Array in _struck:
		var waited: float = strike[1]
		if waited < RunRules.MIN_TELEGRAPH - 1e-4:
			problems.append("hazard %d struck after only %.3f s" % [strike[0], waited])
	for order: HazardOrder in _warn_orders:
		if order.telegraph < RunRules.MIN_TELEGRAPH:
			problems.append("hazard %d warned for %s s" % [order.hazard_id, order.telegraph])
	var expected: int = 0
	for level: LevelDefinition in _h.levels:
		if level.mid_event.hazards != null:
			expected += level.mid_event.hazards.count
	var _none: GdUnitAssert = assert_array(problems).is_empty()
	var _two_storms: GdUnitAssert = assert_int(hazard_levels).is_equal(2)
	var _every_strike: GdUnitAssert = assert_int(_struck.size()).is_equal(expected)
	var _every_warned: GdUnitAssert = assert_int(_warn_orders.size()).is_equal(expected)


func test_ace_duel_bonus_and_timeout() -> void:
	var ace: MidEventDefinition = _h.levels[2].mid_event
	_reach_event(3)
	var summoned: int = _ace_summons.size()
	var health: int = _event.ace_health()
	var score: int = _h.ledger.score()
	while _event.ace_health() > 0 and _event.is_running():
		_h.bus.mid_event.announce_ace_hit(3, Vector3.ZERO)
		_advance(0.1)
	var _summoned: GdUnitAssert = assert_int(summoned).is_equal(1)
	var ace_name: String = _ace_summons[0][0] if summoned > 0 else ""
	var _named: GdUnitAssert = assert_str(ace_name).is_equal("Vesper")
	var _health: GdUnitAssert = assert_int(health).is_equal(ace.ace.health)
	var _downed: GdUnitAssert = assert_int(_ace_downs).is_equal(1)
	var _won: GdUnitAssert = assert_array(_ended).is_equal([[MidEvent.Kind.ACE, true, ace.bonus]])
	var _bonus: GdUnitAssert = assert_int(_h.ledger.score() - score).is_equal(ace.bonus)
	# A second Run: the Ace is left alone and breaks off when its time is up.
	_h.dispose()
	before_test()
	_reach_event(3)
	var score_before: int = _h.ledger.score()
	_advance(ace.duration - _event.elapsed() - 0.5)
	var still_dueling: bool = _event.is_running()
	_advance(0.5 + RunHarness.STEP)
	var _stays: GdUnitAssert = assert_bool(still_dueling).is_true()
	var _left: GdUnitAssert = assert_array(_ended).is_equal([[MidEvent.Kind.ACE, false, 0]])
	var _no_bonus: GdUnitAssert = assert_int(_h.ledger.score()).is_equal(score_before)
	var _no_down: GdUnitAssert = assert_int(_ace_downs).is_equal(0)
	# Late hits on the departed Ace count for nothing.
	_h.bus.mid_event.announce_ace_hit(999, Vector3.ZERO)
	var _ignored: GdUnitAssert = assert_int(_ace_downs).is_equal(0)


func test_mid_level_event_holds_the_boss_until_it_ends() -> void:
	_reach_event(1)
	var event: MidEventDefinition = _h.levels[0].mid_event
	var _filled: bool = _h.progression.fill_boss_gauge()
	var held: GameState.Phase = _h.machine.state()
	_advance(event.duration + RunHarness.STEP)
	# The result banner gets its beat before the Boss Warning takes the screen.
	var beat: GameState.Phase = _h.machine.state()
	_advance(RunRules.MID_EVENT_RESULT_BEAT + RunHarness.STEP)
	var _held: GdUnitAssert = assert_int(held).is_equal(GameState.Phase.SKIRMISH)
	var _beat: GdUnitAssert = assert_int(beat).is_equal(GameState.Phase.SKIRMISH)
	var _gauge_full: GdUnitAssert = assert_int(_h.progression.gauge()).is_equal(
		_h.levels[0].boss.threshold
	)
	var _warned_after: GdUnitAssert = assert_int(_h.machine.state()).is_equal(
		GameState.Phase.BOSS_WARNING
	)
	var _once: GdUnitAssert = assert_int(_warnings).is_equal(1)


func test_convoy_pays_when_every_member_is_downed_and_fails_on_an_escape() -> void:
	var convoy: MidEventDefinition = _h.levels[0].mid_event
	_reach_event(1)
	_advance(RunRules.MID_EVENT_LEAD + convoy.wing.stagger * convoy.wing.count)
	var ordered: int = _orders.size()
	var sides: Array[float] = []
	for order: SpawnOrder in _orders:
		sides.append(order.angle)
		_h.bus.mid_event.announce_wing_member_spawned(1000 + sides.size())
	var score: int = _h.ledger.score()
	for i: int in convoy.wing.count:
		var cause: DestroyCause.Cause = (
			DestroyCause.Cause.COLLISION if i == 0 else DestroyCause.Cause.SHOT
		)
		_h.bus.enemy.announce_enemy_destroyed(1001 + i, EnemyKind.Kind.BOMBER, Vector3.ZERO, cause)
		_advance(RunRules.COMBO_WINDOW + RunHarness.STEP)
	var _all_ordered: GdUnitAssert = assert_int(ordered).is_equal(convoy.wing.count)
	var _one_side: GdUnitAssert = (
		assert_bool(sides.all(func(a: float) -> bool: return is_equal_approx(a, sides[0])))
		. is_true()
	)
	var _horizontal: GdUnitAssert = assert_bool(is_zero_approx(sin(sides[0]))).is_true()
	var _won: GdUnitAssert = assert_array(_ended).is_equal(
		[[MidEvent.Kind.CONVOY, true, convoy.bonus]]
	)
	var _paid: GdUnitAssert = assert_int(_h.ledger.score() - score).is_greater_equal(convoy.bonus)
	# A second Run: one transport escapes, and the convoy fails at once.
	_h.dispose()
	before_test()
	_reach_event(1)
	_advance(RunRules.MID_EVENT_LEAD + RunHarness.STEP)
	_h.bus.mid_event.announce_wing_member_spawned(77)
	_h.bus.enemy.announce_enemy_left_play_sphere(77)
	var _lost: GdUnitAssert = assert_array(_ended).is_equal([[MidEvent.Kind.CONVOY, false, 0]])


func test_hazard_events_pay_only_when_untouched() -> void:
	var storm: MidEventDefinition = _h.levels[1].mid_event
	_reach_event(2)
	_advance(storm.duration + RunHarness.STEP)
	var _clean: GdUnitAssert = assert_array(_ended).is_equal(
		[[MidEvent.Kind.LIGHTNING, true, storm.bonus]]
	)
	_h.dispose()
	before_test()
	_reach_event(2)
	_h.bus.player.announce_player_hit(DamageSource.Source.HAZARD, Vector3.ZERO, 0)
	_advance(storm.duration + RunHarness.STEP)
	var _scorched: GdUnitAssert = assert_array(_ended).is_equal(
		[[MidEvent.Kind.LIGHTNING, false, 0]]
	)
	var _cost: GdUnitAssert = assert_int(_h.ledger.armor()).is_equal(
		RunRules.MAX_ARMOR - RunRules.HAZARD_DAMAGE
	)


func test_hazard_kills_pay_base_points_without_combo_or_gauge() -> void:
	_reach_event(2)
	var score: int = _h.ledger.score()
	var gauge: int = _h.progression.gauge()
	var combo: int = _h.ledger.multiplier()
	var kind: EnemyKind.Kind = EnemyKind.Kind.FIGHTER
	for index: int in 2:
		_h.bus.enemy.announce_enemy_destroyed(
			900 + index, kind, Vector3.ZERO, DestroyCause.Cause.HAZARD
		)
	var _paid: GdUnitAssert = assert_int(_h.ledger.score() - score).is_equal(
		2 * RunRules.kill_points(kind)
	)
	var _no_gauge: GdUnitAssert = assert_int(_h.progression.gauge()).is_equal(gauge)
	var _no_combo: GdUnitAssert = assert_int(_h.ledger.multiplier()).is_equal(combo)


func test_mid_level_event_clock_stops_while_the_player_is_down() -> void:
	var ace: MidEventDefinition = _h.levels[2].mid_event
	_reach_event(3)
	_advance(1.0)
	_h.lose_life()
	var at_death: float = _event.elapsed()
	_advance(RunRules.RESPAWN_DELAY * 0.5)
	var _frozen: GdUnitAssert = assert_float(_event.elapsed()).is_equal_approx(at_death, 1e-4)
	var _running: GdUnitAssert = assert_bool(_event.is_running()).is_true()
	var _under: GdUnitAssert = assert_float(at_death).is_less(ace.duration)


func test_quitting_to_title_cuts_the_event_short_without_a_bonus() -> void:
	_reach_event(3)
	_h.bus.flow.announce_pause_requested()
	_h.bus.flow.announce_quit_to_title_requested()
	var _cut: GdUnitAssert = assert_array(_ended).is_equal([[MidEvent.Kind.ACE, false, 0]])
	var _stopped: GdUnitAssert = assert_bool(_event.is_running()).is_false()


## From a fresh harness: start the Run, reach Level `number`'s Skirmish and
## cross half the Boss Gauge, so its event has just started.
func _reach_event(number: int) -> void:
	_h.start_run()
	for index: int in number - 1:
		_advance(_h.levels[index].intro_duration + RunHarness.STEP)
		_fill_gauge()
		_advance(RunRules.BOSS_WARNING_DURATION + RunHarness.STEP)
		_h.defeat_boss()
		_h.bus.flow.announce_continue_requested()
	var level: LevelDefinition = _h.levels[number - 1]
	_advance(level.intro_duration + RunHarness.STEP)
	# Spaced kills, stopping the moment the event starts, so its clock is at 0.
	var guard: int = 0
	while not _event.is_running() and guard < 1000:
		var _points: int = _h.kill(EnemyKind.Kind.FIGHTER)
		var waited: float = 0.0
		while not _event.is_running() and waited < RunRules.COMBO_WINDOW + RunHarness.STEP:
			_advance(RunHarness.STEP)
			waited += RunHarness.STEP
		guard += 1
	_started.clear()
	_ended.clear()
	_struck.clear()
	_warned.clear()
	_warn_orders.clear()
	_orders.clear()
	_ace_downs = 0
	_warnings = 0


## Ticks every rule, this event included, for `seconds` in fixed steps.
func _advance(seconds: float) -> void:
	var left: float = seconds
	while left > 1e-6:
		var step: float = minf(RunHarness.STEP, left)
		_h.ledger.tick(step)
		_h.progression.tick(step)
		_event.tick(step)
		_clock += step
		left -= step


## One Fighter kill, then a pause so no combo runs.
func _spaced_kill() -> void:
	var _points: int = _h.kill(EnemyKind.Kind.FIGHTER)
	_advance(RunRules.COMBO_WINDOW + RunHarness.STEP)


## Kills until the Boss Warning starts (any event in the way plays out).
func _fill_gauge() -> void:
	var guard: int = 0
	while _h.machine.state() == GameState.Phase.SKIRMISH and guard < 1000:
		_spaced_kill()
		guard += 1


func _on_started(
	kind: MidEvent.Kind, event_name: String, objective: String, duration: float
) -> void:
	_started.append([kind, event_name, objective, duration])


func _on_ended(kind: MidEvent.Kind, succeeded: bool, bonus: int) -> void:
	_ended.append([kind, succeeded, bonus])


func _on_warned(order: HazardOrder) -> void:
	_warned[order.hazard_id] = _clock
	_warn_orders.append(order)


func _on_struck(hazard_id: int, _kind: MidEvent.Kind) -> void:
	var warned_at: float = _warned[hazard_id] if _warned.has(hazard_id) else INF
	_struck.append([hazard_id, _clock - warned_at])


func _on_ordered(order: SpawnOrder) -> void:
	_orders.append(order)


func _on_ace_summoned(ace_name: String, health: int, duration: float) -> void:
	_ace_summons.append([ace_name, health, duration])


func _on_ace_downed(_position: Vector3) -> void:
	_ace_downs += 1


func _on_boss_warning(_boss_name: String, _duration: float) -> void:
	_warnings += 1
