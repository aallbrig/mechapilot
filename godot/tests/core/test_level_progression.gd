extends GdUnitTestSuite
## Level progression (#73): Level Intro, Skirmish, the Boss Gauge, Boss Warning,
## Boss Fight, Level Clear, the next Level, Victory and Game Over.

var _h: RunHarness


func before_test() -> void:
	_h = RunHarness.new()


func after_test() -> void:
	_h.dispose()


func test_progression_runs_level_intro_then_skirmish() -> void:
	_h.start_run()
	var intro: GameState.Phase = _h.machine.state()
	_h.advance(_h.levels[0].intro_duration - 0.1)
	var still_intro: GameState.Phase = _h.machine.state()
	_h.advance(0.1 + RunHarness.STEP)
	var _intro: GdUnitAssert = assert_int(intro).is_equal(GameState.Phase.LEVEL_INTRO)
	var _duration: GdUnitAssert = assert_float(_h.levels[0].intro_duration).is_equal(2.5)
	var _holds: GdUnitAssert = assert_int(still_intro).is_equal(GameState.Phase.LEVEL_INTRO)
	var _skirmish: GdUnitAssert = assert_int(_h.machine.state()).is_equal(GameState.Phase.SKIRMISH)


func test_boss_gauge_fills_from_level_points_and_summons_boss() -> void:
	_h.kills_only()
	_h.reach_skirmish()
	var threshold: int = _h.levels[0].boss.threshold
	var kills_needed: int = ceili(float(threshold) / RunRules.KILL_POINTS[EnemyKind.Kind.FIGHTER])
	for i: int in kills_needed - 1:
		var _points: int = _h.kill(EnemyKind.Kind.FIGHTER)
		_h.advance(RunRules.COMBO_WINDOW + RunHarness.STEP)
	var before_threshold: GameState.Phase = _h.machine.state()
	var gauge: int = _h.progression.gauge()
	var _last: int = _h.kill(EnemyKind.Kind.FIGHTER)
	var warning: GameState.Phase = _h.machine.state()
	_h.advance(2.9)
	var still_warning: GameState.Phase = _h.machine.state()
	_h.advance(0.2)
	var _skirmish: GdUnitAssert = assert_int(before_threshold).is_equal(GameState.Phase.SKIRMISH)
	var _gauge: GdUnitAssert = assert_int(gauge).is_equal(threshold - 100)
	var _warning: GdUnitAssert = assert_int(warning).is_equal(GameState.Phase.BOSS_WARNING)
	var _three_seconds: GdUnitAssert = assert_int(still_warning).is_equal(
		GameState.Phase.BOSS_WARNING
	)
	var _fight: GdUnitAssert = assert_int(_h.machine.state()).is_equal(GameState.Phase.BOSS_FIGHT)
	var _summoned: GdUnitAssert = assert_array(_h.summoned).is_equal([&"albatross"])
	var _armed: GdUnitAssert = assert_int(_h.boss_health.health()).is_equal(
		_h.levels[0].boss.health
	)


func test_boss_gauge_counts_only_this_levels_skirmish_points() -> void:
	_h.reach_skirmish()
	_h.ledger.award_boss()
	var after_bonus: int = _h.progression.gauge()
	var _points: int = _h.kill(EnemyKind.Kind.HEAVY)
	var _no_bonus_points: GdUnitAssert = assert_int(after_bonus).is_equal(0)
	var _kill_points: GdUnitAssert = assert_int(_h.progression.gauge()).is_equal(300)


func test_boss_gauge_ignores_combo_multiplier() -> void:
	_h.reach_skirmish()
	# Eight Fighters back to back run the combo up to x8; the ninth is shot at
	# point blank (x1.5). The score pays both; the gauge counts base points.
	var kills: int = 9
	for i: int in kills:
		var enemy_id: int = 9000 + i
		if i == kills - 1:
			_h.bus.enemy.announce_kill_range_reported(enemy_id, 1.0)
		_h.bus.enemy.announce_enemy_destroyed(
			enemy_id, EnemyKind.Kind.FIGHTER, Vector3.ZERO, DestroyCause.Cause.SHOT
		)
	var base: int = kills * RunRules.KILL_POINTS[EnemyKind.Kind.FIGHTER]
	var _combo: GdUnitAssert = assert_int(_h.ledger.multiplier()).is_equal(
		RunRules.COMBO_MAX_MULTIPLIER
	)
	var _score_pays: GdUnitAssert = assert_int(_h.ledger.score()).is_greater(base * 4)
	var _gauge: GdUnitAssert = assert_int(_h.progression.gauge()).is_equal(base)


func test_boss_gauge_ignores_grazes_and_squadron_bonus() -> void:
	_h.kills_only()
	_h.reach_skirmish()
	# A graze pays score only.
	var before_graze: int = _h.ledger.score()
	_h.bus.player.announce_graze_reported(Vector3.ZERO)
	var grazed: int = _h.ledger.score() - before_graze
	var after_graze: int = _h.progression.gauge()
	# A whole Squadron shot down: its members' base points reach the gauge, the
	# clear bonus does not.
	var fighter: EnemyKind.Kind = EnemyKind.Kind.FIGHTER
	var cleared: Array[int] = []
	var noted: int = _h.bus.run.squadron_cleared.connect(
		func(_id: int, bonus: int, _at: Vector3) -> void: cleared.append(bonus)
	)
	for slot: int in 3:
		_h.bus.enemy.announce_enemy_spawned(7000 + slot, fighter, Vector3.ZERO)
		_h.bus.enemy.announce_squadron_member_spawned(7000 + slot, 70, 3, slot == 0)
	for slot: int in 3:
		_h.bus.enemy.announce_enemy_destroyed(
			7000 + slot, fighter, Vector3.ZERO, DestroyCause.Cause.SHOT
		)
	var _heard: GdUnitAssert = assert_int(noted).is_equal(OK)
	var _graze_paid: GdUnitAssert = assert_int(grazed).is_greater(0)
	var _graze_no_gauge: GdUnitAssert = assert_int(after_graze).is_equal(0)
	var _bonus_paid: GdUnitAssert = assert_array(cleared).has_size(1)
	var _bonus_positive: GdUnitAssert = (
		assert_int(cleared[0] if cleared.size() == 1 else 0).is_greater(0)
	)
	var _base_only: GdUnitAssert = assert_int(_h.progression.gauge()).is_equal(
		3 * RunRules.kill_points(fighter)
	)


func test_boss_gauge_holds_back_a_rush() -> void:
	# A pilot who kills far faster than anyone can (#142): the gauge still
	# takes at least the boss's fastest_seconds, less the burst it starts
	# with, and every kill still pays its score.
	_h.reach_skirmish()
	var boss: BossDefinition = _h.levels[0].boss
	var full_rate: float = float(boss.threshold) / boss.fastest_seconds
	var burst: float = (
		(full_rate - float(boss.threshold) / boss.fill_seconds) * (LevelProgression.INTAKE_BURST_S)
	)
	var elapsed: float = 0.0
	var paid: int = 0
	while _h.machine.state() == GameState.Phase.SKIRMISH and elapsed < boss.fill_seconds:
		for _i: int in 3:
			paid += _h.kill(EnemyKind.Kind.FIGHTER)
		_h.advance(RunHarness.STEP)
		elapsed += RunHarness.STEP
	var earliest: float = (float(boss.threshold) - burst) / full_rate
	var _warned: GdUnitAssert = assert_int(_h.machine.state()).is_equal(
		GameState.Phase.BOSS_WARNING
	)
	var _held: GdUnitAssert = assert_float(elapsed).is_greater_equal(earliest - 0.5)
	var _not_slower: GdUnitAssert = assert_float(elapsed).is_less_equal(boss.fastest_seconds)
	var _score_paid: GdUnitAssert = assert_int(paid).is_greater(boss.threshold)


func test_boss_gauge_fills_with_time_alone() -> void:
	# A player who never kills (#142): time alone fills the gauge in the
	# boss's fill_seconds, so the boss still arrives.
	_h.reach_skirmish()
	var boss: BossDefinition = _h.levels[0].boss
	_h.advance(boss.fill_seconds * 0.5)
	var half: int = _h.progression.gauge()
	_h.advance(boss.fill_seconds * 0.5 - 1.0)
	var almost: GameState.Phase = _h.machine.state()
	_h.advance(1.0 + LevelProgression.TIME_STEP_S)
	var _half: GdUnitAssert = assert_float(float(half) / boss.threshold).is_equal_approx(0.5, 0.01)
	var _not_yet: GdUnitAssert = assert_int(almost).is_equal(GameState.Phase.SKIRMISH)
	var _warning: GdUnitAssert = assert_int(_h.machine.state()).is_equal(
		GameState.Phase.BOSS_WARNING
	)


func test_life_lost_respawns_after_delay() -> void:
	_h.reach_skirmish()
	_h.lose_life()
	var down: bool = _h.ledger.is_down()
	_h.advance(RunRules.RESPAWN_DELAY + RunHarness.STEP)
	var _down: GdUnitAssert = assert_bool(down).is_true()
	var _respawned: GdUnitAssert = assert_int(_h.respawns).is_equal(1)
	var _up: GdUnitAssert = assert_bool(_h.ledger.is_down()).is_false()
	var _armor: GdUnitAssert = assert_int(_h.ledger.armor()).is_equal(RunRules.MAX_ARMOR)
	var _lives: GdUnitAssert = assert_int(_h.ledger.lives()).is_equal(RunRules.START_LIVES - 1)


func test_life_lost_keeps_gauge_and_boss_health() -> void:
	_h.kills_only()
	_h.reach_skirmish()
	for i: int in 5:
		var _points: int = _h.kill(EnemyKind.Kind.FIGHTER)
		_h.advance(RunRules.COMBO_WINDOW + RunHarness.STEP)
	var gauge: int = _h.progression.gauge()
	_h.lose_life()
	_h.advance(RunRules.RESPAWN_DELAY + RunHarness.STEP)
	var gauge_after_death: int = _h.progression.gauge()
	_h.reach_boss_fight()
	_h.bus.boss.announce_boss_hit(40, Vector3.ZERO)
	var boss_health: int = _h.boss_health.health()
	_h.lose_life()
	_h.advance(RunRules.RESPAWN_DELAY + RunHarness.STEP)
	var _gauge_kept: GdUnitAssert = assert_int(gauge_after_death).is_equal(gauge)
	var _boss_kept: GdUnitAssert = assert_int(_h.boss_health.health()).is_equal(boss_health)
	var _still_fighting: GdUnitAssert = assert_int(_h.machine.state()).is_equal(
		GameState.Phase.BOSS_FIGHT
	)
	var _summoned_once: GdUnitAssert = assert_array(_h.summoned).has_size(1)
	var _respawned_twice: GdUnitAssert = assert_int(_h.respawns).is_equal(2)


func test_last_life_lost_ends_in_game_over_after_delay() -> void:
	_h.reach_skirmish()
	var _points: int = _h.kill(EnemyKind.Kind.FIGHTER)
	for i: int in RunRules.START_LIVES - 1:
		_h.lose_life()
		_h.advance(RunRules.RESPAWN_DELAY + RunHarness.STEP)
	_h.lose_life()
	var pending: GameState.Phase = _h.machine.state()
	_h.advance(_h.levels[0].game_over_delay)
	var _waits: GdUnitAssert = assert_int(pending).is_equal(GameState.Phase.SKIRMISH)
	var _over: GdUnitAssert = assert_int(_h.machine.state()).is_equal(GameState.Phase.GAME_OVER)
	var _one_summary: GdUnitAssert = assert_array(_h.run_summaries).has_size(1)
	var summary: RunSummary = _h.run_summaries[0]
	var _score: GdUnitAssert = assert_int(summary.score).is_equal(100)
	var _not_won: GdUnitAssert = assert_bool(summary.victory).is_false()
	var _level: GdUnitAssert = assert_int(summary.level_reached).is_equal(1)


func test_boss_defeat_clears_level_and_continue_starts_next() -> void:
	_h.reach_skirmish()
	_h.reach_boss_fight()
	var prior: int = _h.ledger.score()
	_h.defeat_boss()
	var cleared: GameState.Phase = _h.machine.state()
	var gained: int = _h.ledger.score() - prior
	_h.bus.flow.announce_continue_requested()
	var _clear: GdUnitAssert = assert_int(cleared).is_equal(GameState.Phase.LEVEL_CLEAR)
	var _tally: GdUnitAssert = assert_array(_h.tallies).has_size(1)
	var _boss_and_bonus: GdUnitAssert = assert_int(gained).is_equal(
		5000 + RunRules.MAX_ARMOR * 50 + 10000
	)
	var _next_intro: GdUnitAssert = assert_int(_h.machine.state()).is_equal(
		GameState.Phase.LEVEL_INTRO
	)
	var _level_two: GdUnitAssert = assert_int(_h.progression.level_number()).is_equal(2)
	var _gauge_reset: GdUnitAssert = assert_int(_h.progression.gauge()).is_equal(0)


func test_level_6_boss_defeat_is_victory() -> void:
	_h.start_run()
	var cleared_levels: int = 0
	for level: int in RunRules.LEVEL_COUNT:
		_h.advance(_h.levels[level].intro_duration + RunHarness.STEP)
		_h.reach_boss_fight()
		_h.defeat_boss()
		if _h.machine.state() == GameState.Phase.LEVEL_CLEAR:
			cleared_levels += 1
			_h.bus.flow.announce_continue_requested()
	var _five_clears: GdUnitAssert = assert_int(cleared_levels).is_equal(RunRules.LEVEL_COUNT - 1)
	var _victory: GdUnitAssert = assert_int(_h.machine.state()).is_equal(GameState.Phase.VICTORY)
	var _six_tallies: GdUnitAssert = assert_array(_h.tallies).has_size(RunRules.LEVEL_COUNT)
	var _one_summary: GdUnitAssert = assert_array(_h.run_summaries).has_size(1)
	var summary: RunSummary = _h.run_summaries[0]
	var _won: GdUnitAssert = assert_bool(summary.victory).is_true()
	var _reached: GdUnitAssert = assert_int(summary.level_reached).is_equal(RunRules.LEVEL_COUNT)
	var _bosses: GdUnitAssert = assert_array(_h.summoned).is_equal(
		[&"albatross", &"thunderhead", &"hornet", &"leviathan", &"crimson_lancer", &"ascendant"]
	)


func test_quit_to_title_abandons_run() -> void:
	_h.reach_skirmish()
	_h.bus.flow.announce_pause_requested()
	_h.advance(10.0)
	var paused: GameState.Phase = _h.machine.state()
	_h.bus.flow.announce_quit_to_title_requested()
	_h.advance(10.0)
	var _paused: GdUnitAssert = assert_int(paused).is_equal(GameState.Phase.PAUSED)
	var _title: GdUnitAssert = assert_int(_h.machine.state()).is_equal(GameState.Phase.TITLE)
	var _abandoned: GdUnitAssert = assert_bool(_h.progression.is_run_active()).is_false()
	var _no_summary: GdUnitAssert = assert_array(_h.run_summaries).is_empty()


func test_pause_freezes_level_timers() -> void:
	_h.start_run()
	_h.bus.flow.announce_pause_requested()
	_h.advance(_h.levels[0].intro_duration * 4)
	_h.bus.flow.announce_resume_requested()
	var resumed: GameState.Phase = _h.machine.state()
	_h.advance(_h.levels[0].intro_duration + RunHarness.STEP)
	var _still_intro: GdUnitAssert = assert_int(resumed).is_equal(GameState.Phase.LEVEL_INTRO)
	var _then_skirmish: GdUnitAssert = assert_int(_h.machine.state()).is_equal(
		GameState.Phase.SKIRMISH
	)


func test_progression_starts_each_run_at_the_start_level() -> void:
	var started: Array[int] = []
	var intros: Array[int] = []
	var subscribed: Array[int] = [
		_h.bus.run.run_started.connect(func(level: int) -> void: started.append(level)),
		_h.bus.run.level_intro_started.connect(
			func(level: int, _n: String, _o: String, _d: float) -> void: intros.append(level)
		),
	]
	var _heard: GdUnitAssert = assert_int(subscribed.count(OK)).is_equal(subscribed.size())
	var accepted: bool = _h.progression.set_start_level(3)
	_h.start_run()
	var gauge_threshold: int = _h.progression.current_level().boss.threshold
	_h.advance(_h.levels[2].intro_duration + RunHarness.STEP)
	_h.reach_boss_fight()
	_h.defeat_boss()
	_h.bus.flow.announce_continue_requested()
	var _accepted: GdUnitAssert = assert_bool(accepted).is_true()
	var _reported: GdUnitAssert = assert_int(_h.progression.start_level()).is_equal(3)
	var _run_at_three: GdUnitAssert = assert_array(started).is_equal([3])
	var _then_four: GdUnitAssert = assert_array(intros).is_equal([3, 4])
	var _threes_gauge: GdUnitAssert = assert_int(gauge_threshold).is_equal(
		_h.levels[2].boss.threshold
	)
	var _threes_boss: GdUnitAssert = assert_array(_h.summoned).is_equal([&"hornet"])
	var _fresh: GdUnitAssert = assert_int(_h.ledger.lives()).is_equal(RunRules.START_LIVES)


func test_progression_refuses_a_start_level_outside_the_levels() -> void:
	var refused: Array[bool] = [
		_h.progression.set_start_level(0),
		_h.progression.set_start_level(RunRules.LEVEL_COUNT + 1),
		_h.progression.set_start_level(-2),
	]
	_h.start_run()
	var _refused: GdUnitAssert = assert_array(refused).is_equal([false, false, false])
	var _still_one: GdUnitAssert = assert_int(_h.progression.start_level()).is_equal(1)
	var _level_one: GdUnitAssert = assert_int(_h.progression.level_number()).is_equal(1)
