extends GdUnitTestSuite
## The Run ledger (#73), part 1: the scoring table, combo, boss score, Level
## Clear bonus and Run time. Armor, lives and the bonus life: test_run_ledger_armor.gd.

const STEP: float = 1.0 / 60.0

var _bus: EventBus
var _ledger: RunLedger
var _lives_lost: Array[int] = []
var _destroyed: Array[DestroyCause.Cause] = []
var _bonus_lives: Array[int] = []
var _armor_deltas: Array[int] = []
var _next_id: int = 1
var _combo_timer: Array[float] = []


func before_test() -> void:
	_bus = EventBus.new()
	_ledger = RunLedger.new(_bus)
	_lives_lost.clear()
	_combo_timer.clear()
	_destroyed.clear()
	_bonus_lives.clear()
	_armor_deltas.clear()
	var subscribed: Array[int] = [
		_bus.player.life_lost.connect(_on_life_lost),
		_bus.player.player_destroyed.connect(_on_destroyed),
		_bus.player.bonus_life_awarded.connect(_on_bonus),
		_bus.player.armor_changed.connect(_on_armor),
	]
	var _ok: GdUnitAssert = assert_int(subscribed.count(OK)).is_equal(subscribed.size())
	_ledger.start_run()
	_armor_deltas.clear()
	_enter(GameState.Phase.SKIRMISH)


func after_test() -> void:
	_bus.free()


func _on_life_lost(lives_left: int) -> void:
	_lives_lost.append(lives_left)


func _on_destroyed(_position: Vector3, cause: DestroyCause.Cause) -> void:
	_destroyed.append(cause)


func _on_bonus(lives: int) -> void:
	_bonus_lives.append(lives)


func _on_armor(_armor: int, _max_armor: int, delta: int) -> void:
	_armor_deltas.append(delta)


func _enter(phase: GameState.Phase) -> void:
	_bus.flow.announce_game_state_changed(phase, phase)


func _advance(seconds: float) -> void:
	var left: float = seconds
	while left > 1e-6:
		_ledger.tick(minf(STEP, left))
		left -= STEP


## Reports a kill and returns the points it scored.
func _kill(kind: EnemyKind.Kind, cause: DestroyCause.Cause = DestroyCause.Cause.SHOT) -> int:
	var prior: int = _ledger.score()
	_bus.enemy.announce_enemy_destroyed(_next_id, kind, Vector3.ZERO, cause)
	_next_id += 1
	return _ledger.score() - prior


func _hit(source: DamageSource.Source, attack_damage: int = 0) -> int:
	var prior: int = _ledger.armor()
	_bus.player.announce_player_hit(source, Vector3.ZERO, attack_damage)
	return prior - _ledger.armor()


func test_ledger_shot_kill_scores_100() -> void:
	var points: int = _kill(EnemyKind.Kind.FIGHTER)
	var _scored: GdUnitAssert = assert_int(points).is_equal(100)
	var _total: GdUnitAssert = assert_int(_ledger.score()).is_equal(100)


func test_ledger_collision_kill_scores_zero() -> void:
	var points: int = _kill(EnemyKind.Kind.ENEMY_MECH, DestroyCause.Cause.COLLISION)
	var _nothing: GdUnitAssert = assert_int(points).is_equal(0)
	var _no_combo: GdUnitAssert = assert_int(_ledger.multiplier()).is_equal(1)


func test_ledger_scores_every_enemy_kind_per_table() -> void:
	var expected: Dictionary[EnemyKind.Kind, int] = {
		EnemyKind.Kind.FIGHTER: 100,
		EnemyKind.Kind.HEAVY: 300,
		EnemyKind.Kind.INTERCEPTOR: 200,
		EnemyKind.Kind.DRONE: 150,
		EnemyKind.Kind.BOMBER: 400,
		EnemyKind.Kind.ENEMY_MECH: 500,
	}
	var scored: Dictionary[EnemyKind.Kind, int] = {}
	for kind: EnemyKind.Kind in EnemyKind.Kind.values():
		scored[kind] = _kill(kind)
		_advance(RunRules.COMBO_WINDOW + STEP)
	var _table: GdUnitAssert = assert_dict(scored).is_equal(expected)


func test_ledger_scores_nothing_outside_timed_play() -> void:
	_enter(GameState.Phase.LEVEL_INTRO)
	var in_intro: int = _kill(EnemyKind.Kind.FIGHTER)
	_enter(GameState.Phase.TITLE)
	var in_title: int = _kill(EnemyKind.Kind.FIGHTER)
	var _intro: GdUnitAssert = assert_int(in_intro).is_equal(0)
	var _attract: GdUnitAssert = assert_int(in_title).is_equal(0)


func test_ledger_combo_multiplies_kills_within_window() -> void:
	var points: Array[int] = []
	for i: int in 3:
		points.append(_kill(EnemyKind.Kind.FIGHTER))
		_advance(RunRules.COMBO_WINDOW - 0.05)
	var _rising: GdUnitAssert = assert_array(points).is_equal([100, 200, 300])
	var _multiplier: GdUnitAssert = assert_int(_ledger.multiplier()).is_equal(3)
	var _window: GdUnitAssert = assert_float(RunRules.COMBO_WINDOW).is_equal(2.5)


func test_ledger_combo_caps_at_8() -> void:
	var last: int = 0
	for i: int in 12:
		last = _kill(EnemyKind.Kind.FIGHTER)
	var _capped: GdUnitAssert = assert_int(_ledger.multiplier()).is_equal(8)
	var _points: GdUnitAssert = assert_int(last).is_equal(800)


func test_ledger_combo_resets_after_window() -> void:
	var _first: int = _kill(EnemyKind.Kind.FIGHTER)
	_advance(RunRules.COMBO_WINDOW - 0.05)
	var just_inside: int = _kill(EnemyKind.Kind.FIGHTER)
	_advance(RunRules.COMBO_WINDOW + 0.05)
	var reset_to: int = _ledger.multiplier()
	var just_outside: int = _kill(EnemyKind.Kind.FIGHTER)
	var _inside: GdUnitAssert = assert_int(just_inside).is_equal(200)
	var _reset: GdUnitAssert = assert_int(reset_to).is_equal(1)
	var _base_again: GdUnitAssert = assert_int(just_outside).is_equal(100)


func test_ledger_combo_resets_on_damage() -> void:
	var _first: int = _kill(EnemyKind.Kind.FIGHTER)
	var _second: int = _kill(EnemyKind.Kind.FIGHTER)
	var _damage: int = _hit(DamageSource.Source.ENEMY_BULLET)
	var later: int = _kill(EnemyKind.Kind.FIGHTER)
	var _base_again: GdUnitAssert = assert_int(later).is_equal(100)


func test_ledger_boss_score_is_5000_times_level() -> void:
	var scores: Array[int] = []
	for level: int in range(1, RunRules.LEVEL_COUNT + 1):
		_ledger.start_run()
		_ledger.start_level(level)
		_ledger.award_boss()
		scores.append(_ledger.score())
	var _table: GdUnitAssert = assert_array(scores).is_equal(
		[5000, 10000, 15000, 20000, 25000, 30000]
	)


func test_ledger_level_clear_bonus_armor_and_no_death() -> void:
	_ledger.start_level(3)
	var _damage: int = _hit(DamageSource.Source.ENEMY_COLLISION)
	_bus.player.announce_player_fired(Vector3.ZERO, Vector3.RIGHT)
	_bus.player.announce_player_fired(Vector3.ZERO, Vector3.RIGHT)
	_bus.enemy.announce_enemy_hit(1, Vector3.ZERO)
	var _points: int = _kill(EnemyKind.Kind.FIGHTER)
	var prior: int = _ledger.score()
	var tally: LevelTally = _ledger.close_level()
	var _armor: GdUnitAssert = assert_int(tally.armor_bonus).is_equal(75 * 50)
	var _no_death: GdUnitAssert = assert_int(tally.no_death_bonus).is_equal(10000)
	var _added: GdUnitAssert = assert_int(_ledger.score() - prior).is_equal(75 * 50 + 10000)
	var _accuracy: GdUnitAssert = assert_float(tally.accuracy()).is_equal_approx(0.5, 1e-6)
	var _kills: GdUnitAssert = assert_int(tally.kills).is_equal(1)
	var _level: GdUnitAssert = assert_int(tally.level_number).is_equal(3)


func test_ledger_time_excludes_intro() -> void:
	_enter(GameState.Phase.LEVEL_INTRO)
	_advance(2.5)
	_enter(GameState.Phase.SKIRMISH)
	_advance(60.0)
	_enter(GameState.Phase.PAUSED)
	_advance(30.0)
	_enter(GameState.Phase.BOSS_FIGHT)
	_advance(5.5)
	var summary: RunSummary = _ledger.summary(false)
	var _seconds: GdUnitAssert = assert_float(summary.time_seconds).is_equal_approx(65.5, 0.05)
	var _format: GdUnitAssert = assert_str(summary.formatted_time()).is_equal("01:05")
	var _long: GdUnitAssert = assert_str(RunSummary.format_mm_ss(3599.9)).is_equal("59:59")


func _graze() -> int:
	var prior: int = _ledger.score()
	_bus.player.announce_graze_reported(Vector3.ZERO)
	return _ledger.score() - prior


func _on_combo_timer(seconds_left: float, _window: float) -> void:
	_combo_timer.append(seconds_left)


func test_ledger_graze_scores_only_in_timed_play_and_at_risk() -> void:
	var in_play: int = _graze()
	_enter(GameState.Phase.LEVEL_INTRO)
	var in_intro: int = _graze()
	_enter(GameState.Phase.SKIRMISH)
	var _hurt: int = _hit(DamageSource.Source.ENEMY_BULLET)
	var while_invulnerable: int = _graze()
	_advance(RunRules.HIT_INVULNERABILITY + STEP)
	for i: int in 10:
		var _more: int = _hit(DamageSource.Source.ENEMY_COLLISION)
		_advance(RunRules.HIT_INVULNERABILITY + STEP)
	var while_down: int = _graze()
	var _points: GdUnitAssert = assert_int(in_play).is_equal(RunRules.GRAZE_POINTS)
	var _intro: GdUnitAssert = assert_int(in_intro).is_equal(0)
	var _shielded: GdUnitAssert = assert_int(while_invulnerable).is_equal(0)
	var _down: GdUnitAssert = assert_bool(_ledger.is_down()).is_true()
	var _no_down_graze: GdUnitAssert = assert_int(while_down).is_equal(0)
	var _radius: GdUnitAssert = assert_float(RunRules.GRAZE_RADIUS).is_equal(1.5)


func test_ledger_combo_timer_announces_refill_drain_and_reset() -> void:
	var connected: int = _bus.run.combo_timer_changed.connect(_on_combo_timer)
	var _first: int = _kill(EnemyKind.Kind.FIGHTER)
	var refill: float = _combo_timer[-1]
	_advance(1.0)
	var drained: float = _combo_timer[-1]
	var _graze_points: int = _graze()
	var grazed: float = _combo_timer[-1]
	var _hurt: int = _hit(DamageSource.Source.ENEMY_BULLET)
	var _ok: GdUnitAssert = assert_int(connected).is_equal(OK)
	var _full: GdUnitAssert = assert_float(refill).is_equal(RunRules.COMBO_WINDOW)
	var _drains: GdUnitAssert = assert_float(drained).is_equal_approx(
		RunRules.COMBO_WINDOW - 1.0, 0.02
	)
	var _graze_refills: GdUnitAssert = assert_float(grazed).is_equal(RunRules.COMBO_WINDOW)
	var _damage_resets: GdUnitAssert = assert_float(_combo_timer[-1]).is_equal(0.0)


func test_ledger_point_blank_needs_the_kills_own_range() -> void:
	_bus.enemy.announce_kill_range_reported(_next_id + 1, 1.0)
	var other_range: int = _kill(EnemyKind.Kind.FIGHTER)
	_advance(RunRules.COMBO_WINDOW + STEP)
	var no_range: int = _kill(EnemyKind.Kind.FIGHTER)
	_advance(RunRules.COMBO_WINDOW + STEP)
	_bus.enemy.announce_kill_range_reported(_next_id, RunRules.POINT_BLANK_RANGE)
	var at_range: int = _kill(EnemyKind.Kind.HEAVY)
	_advance(RunRules.COMBO_WINDOW + STEP)
	_bus.enemy.announce_kill_range_reported(_next_id, 2.0)
	var crash: int = _kill(EnemyKind.Kind.FIGHTER, DestroyCause.Cause.COLLISION)
	var _other: GdUnitAssert = assert_int(other_range).is_equal(100)
	var _none: GdUnitAssert = assert_int(no_range).is_equal(100)
	var _edge: GdUnitAssert = assert_int(at_range).is_equal(450)
	var _crash: GdUnitAssert = assert_int(crash).is_equal(0)
