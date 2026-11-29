extends GdUnitTestSuite
## The power-up drop rules (#145): Squadron leaders' shot kills and Squadron
## clears drop a power-up from a seeded table, other shot kills only now and
## then, and a leader that is its Squadron's last kill drops one, not two.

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
## a crashed leader).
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

	var _drops_at_each_step: GdUnitAssert = assert_array(counts).is_equal([1, 1, 2, 3, 3])
	var _where: GdUnitAssert = assert_array(positions).is_equal(
		[Vector3(1.0, 2.0, 0.0), Vector3(5.0, -1.0, 0.0), Vector3(7.0, 7.0, 0.0)]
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
