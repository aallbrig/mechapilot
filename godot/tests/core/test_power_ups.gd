extends GdUnitTestSuite
## The power-up drop rules (#145): each Squadron drops exactly one power-up
## from a seeded table (where its leader falls, or at the clear if the leader
## did not drop one), other shot kills only now and then; a pickup collected
## during Level Clear is granted and its clock waits for the next play.

const SEED: int = 145
const STEP: float = RunHarness.STEP
## Kills of loose enemies used to measure the chance drop.
const LOOSE_KILLS: int = 2000

var _h: RunHarness
var _rules: PowerUps
var _drops: Array[PowerUp.Kind] = []
var _drop_positions: Array[Vector3] = []
var _next_id: int = 1


func before_test() -> void:
	_h = RunHarness.new()
	_rules = PowerUps.new(_h.bus, _seeded(SEED))
	_drops.clear()
	_drop_positions.clear()
	_next_id = 1
	var ok: bool = _h.bus.player.power_up_dropped.connect(_on_dropped) == OK
	var _heard: GdUnitAssert = assert_bool(ok).is_true()


func after_test() -> void:
	_h.dispose()


func _seeded(value: int) -> RandomNumberGenerator:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = value
	return rng


func _on_dropped(kind: PowerUp.Kind, position: Vector3) -> void:
	_drops.append(kind)
	_drop_positions.append(position)


## Reports a Squadron of `size` Fighters, the leader first; returns their ids.
func _squadron(squadron_id: int, size: int) -> Array[int]:
	var ids: Array[int] = []
	for slot: int in size:
		var enemy_id: int = _next_id
		_next_id += 1
		_h.bus.enemy.announce_enemy_spawned(enemy_id, EnemyKind.Kind.FIGHTER, Vector3.ZERO)
		_h.bus.enemy.announce_squadron_member_spawned(enemy_id, squadron_id, size, slot == 0)
		ids.append(enemy_id)
	return ids


func _shoot_down(enemy_id: int, at: Vector3) -> void:
	_h.bus.enemy.announce_enemy_destroyed(
		enemy_id, EnemyKind.Kind.FIGHTER, at, DestroyCause.Cause.SHOT
	)
	_rules.tick(STEP)


## Flies the drop scenario on the current harness: returns the drop counts
## after each step (a leader, a member, the clear, a leader as the last kill,
## a crashed leader, then a clear of that leader's Squadron).
func _fly_scenario() -> Array[int]:
	var counts: Array[int] = []
	_h.reach_skirmish()
	# A leader shot down drops one where it fell; clearing the rest drops one
	# at the last kill.
	var first: Array[int] = _squadron(1, 3)
	_shoot_down(first[0], Vector3(1.0, 2.0, 0.0))
	counts.append(_drops.size())
	_shoot_down(first[1], Vector3(3.0, 0.0, 0.0))
	counts.append(_drops.size())
	_shoot_down(first[2], Vector3(5.0, -1.0, 0.0))
	counts.append(_drops.size())
	# The leader as the last kill: the clear's drop stands for both.
	var second: Array[int] = _squadron(2, 3)
	_shoot_down(second[1], Vector3.ZERO)
	_shoot_down(second[2], Vector3.ZERO)
	_shoot_down(second[0], Vector3(7.0, 7.0, 0.0))
	counts.append(_drops.size())
	# A leader that crashes drops nothing (and spoils the clear).
	var third: Array[int] = _squadron(3, 3)
	_h.bus.enemy.announce_enemy_destroyed(
		third[0], EnemyKind.Kind.FIGHTER, Vector3.ZERO, DestroyCause.Cause.COLLISION
	)
	_rules.tick(STEP)
	counts.append(_drops.size())
	# The leader dropped nothing, so the clear does (announced here directly:
	# the ledger spoils a Squadron whose leader crashed or escaped).
	_h.bus.run.announce_squadron_cleared(3, 0, Vector3(9.0, 0.0, 0.0))
	counts.append(_drops.size())
	return counts


func test_power_up_drops_from_leaders_and_clears() -> void:
	var counts: Array[int] = _fly_scenario()
	var positions: Array[Vector3] = _drop_positions.duplicate()
	var kinds: Array[PowerUp.Kind] = _drops.duplicate()

	# Loose kills drop now and then, at about KILL_DROP_CHANCE.
	var before_loose: int = _drops.size()
	for _i: int in LOOSE_KILLS:
		_shoot_down(_next_id, Vector3.ZERO)
		_next_id += 1
	var loose_share: float = float(_drops.size() - before_loose) / LOOSE_KILLS

	# The table is seeded: the same seed and the same kills give the same kinds.
	_h.dispose()
	before_test()
	var _again: Array[int] = _fly_scenario()
	var replayed: Array[PowerUp.Kind] = _drops.duplicate()
	var table_bus: EventBus = EventBus.new()
	var table: PowerUps = PowerUps.new(table_bus, _seeded(SEED + 1))
	var kinds_seen: Dictionary[int, bool] = {}
	for _i: int in 200:
		kinds_seen[table.roll_kind()] = true
	table_bus.free()

	# Exactly one drop per Squadron.
	var _one_per_squadron: GdUnitAssert = assert_array(counts).is_equal([1, 1, 1, 2, 2, 3])
	var _where: GdUnitAssert = assert_array(positions).is_equal(
		[Vector3(1.0, 2.0, 0.0), Vector3(7.0, 7.0, 0.0), Vector3(9.0, 0.0, 0.0)]
	)
	var _seeded_table: GdUnitAssert = assert_array(replayed).is_equal(kinds)
	var _every_kind: GdUnitAssert = assert_int(kinds_seen.size()).is_equal(PowerUp.Kind.size())
	var _chance: GdUnitAssert = assert_float(loose_share).is_between(
		PowerUps.KILL_DROP_CHANCE * 0.5, PowerUps.KILL_DROP_CHANCE * 1.5
	)


## Nothing drops outside the timed phases or while the player is down.
func test_no_power_up_drops_while_down_or_outside_play() -> void:
	_h.start_run()
	var during_intro: Array[int] = _squadron(1, 3)
	_shoot_down(during_intro[0], Vector3.ZERO)
	_h.advance(_h.levels[0].intro_duration + STEP)
	_h.bus.player.announce_player_destroyed(Vector3.ZERO, DestroyCause.Cause.COLLISION)
	var while_down: Array[int] = _squadron(2, 3)
	_shoot_down(while_down[0], Vector3.ZERO)
	var _none: GdUnitAssert = assert_array(_drops).is_empty()


## A pickup flown through during Level Clear is granted (the player earned
## it), and its clock waits for the next Level's play.
func test_pickup_collected_in_level_clear_is_granted() -> void:
	var started: Array[PowerUp.Kind] = []
	var ok: bool = _h.bus.player.power_up_started.connect(started.append.unbind(1)) == OK
	_h.reach_skirmish()
	_h.bus.flow.announce_game_state_changed(GameState.Phase.BOSS_FIGHT, GameState.Phase.LEVEL_CLEAR)
	_h.bus.player.announce_power_up_collected(PowerUp.Kind.PIERCE, Vector3.ZERO)
	_rules.tick(5.0)
	var held: float = _rules.time_left()
	_h.bus.flow.announce_game_state_changed(
		GameState.Phase.LEVEL_CLEAR, GameState.Phase.LEVEL_INTRO
	)
	_rules.tick(2.0)
	var through_intro: float = _rules.time_left()
	_h.bus.flow.announce_game_state_changed(GameState.Phase.LEVEL_INTRO, GameState.Phase.SKIRMISH)
	_rules.tick(1.0)
	var _heard: GdUnitAssert = assert_bool(ok).is_true()
	var _granted: GdUnitAssert = assert_array(started).is_equal([PowerUp.Kind.PIERCE])
	var _active: GdUnitAssert = assert_int(_rules.active()).is_equal(PowerUp.Kind.PIERCE)
	var _holds: GdUnitAssert = assert_float(held).is_equal(PowerUp.DURATION)
	var _holds_intro: GdUnitAssert = assert_float(through_intro).is_equal(PowerUp.DURATION)
	var _runs_in_play: GdUnitAssert = assert_float(_rules.time_left()).is_equal_approx(
		PowerUp.DURATION - 1.0, 1e-4
	)


## The rules' clock is reported each whole second, for the HUD ring to follow.
func test_power_up_clock_is_reported_each_second() -> void:
	var reported: Array[int] = []
	var ok: bool = (
		_h.bus.player.power_up_clock_changed.connect(
			func(_kind: PowerUp.Kind, left: float) -> void: reported.append(ceili(left))
		)
		== OK
	)
	_h.reach_skirmish()
	_h.bus.player.announce_power_up_collected(PowerUp.Kind.RAPID, Vector3.ZERO)
	var ticks: int = roundi(PowerUp.DURATION / STEP) + 2
	for _i: int in ticks:
		_rules.tick(STEP)
	var _heard: GdUnitAssert = assert_bool(ok).is_true()
	var _each_second: GdUnitAssert = assert_array(reported).is_equal([9, 8, 7, 6, 5, 4, 3, 2, 1])
	var _ended: GdUnitAssert = assert_int(_rules.active()).is_equal(PowerUps.NONE)
