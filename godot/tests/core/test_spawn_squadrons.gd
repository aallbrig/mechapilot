extends GdUnitTestSuite
## The spawn director's Squadrons (#143): the first sweeps in at the Level's
## first_delay, then one every interval, each announced as one order per
## member (the leader first) at one shared angle and distance.

const STEP: float = 1.0 / 60.0
const SEED: int = 4141

var _bus: EventBus
var _levels: Array[LevelDefinition] = []
var _orders: Array[SpawnOrder] = []
var _next_id: int = 1


func before_test() -> void:
	_bus = EventBus.new()
	_levels = LevelLibrary.all_levels()
	_orders.clear()
	_next_id = 1
	var subscribed: Array[int] = [_bus.enemy.spawn_requested.connect(_on_spawn_requested)]
	var _ok: GdUnitAssert = assert_int(subscribed.count(OK)).is_equal(subscribed.size())


func after_test() -> void:
	_bus.free()


func _on_spawn_requested(order: SpawnOrder) -> void:
	if order.is_squadron():
		_orders.append(order)
	_bus.enemy.announce_enemy_spawned(_next_id, order.kind, Vector3.ZERO)
	_next_id += 1


func _director(level_number: int) -> SpawnDirector:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = SEED
	var director: SpawnDirector = SpawnDirector.new(_bus, rng, _levels)
	var level: LevelDefinition = _levels[level_number - 1]
	_bus.run.announce_level_intro_started(level_number, level.display_name, level.objective, 1.0)
	_bus.flow.announce_game_state_changed(GameState.Phase.LEVEL_INTRO, GameState.Phase.SKIRMISH)
	return director


func _advance(director: SpawnDirector, seconds: float) -> void:
	var left: float = seconds
	while left > 1e-6:
		director.tick(minf(STEP, left))
		left -= STEP


func test_squadrons_arrive_on_the_level_schedule_as_one_formation() -> void:
	var level: LevelDefinition = _levels[0]
	# Room for every Squadron: this times the schedule, not the cap (#142).
	level.spawn.limit_max = level.spawn.pool
	var director: SpawnDirector = _director(1)
	_advance(director, level.squadron_first_delay - 0.1)
	var before_first: int = _orders.size()
	_advance(director, 0.2)
	var first: Array[SpawnOrder] = _orders.duplicate()
	_advance(director, level.squadron_interval)
	var _none_early: GdUnitAssert = assert_int(before_first).is_equal(0)
	var _opening: GdUnitAssert = assert_int(first.size()).is_equal(3)
	var leaders: Array[int] = []
	for order: SpawnOrder in first:
		var _shared_angle: GdUnitAssert = assert_float(order.angle).is_equal_approx(
			first[0].angle, 1e-6
		)
		var _shared_distance: GdUnitAssert = assert_float(order.distance).is_equal(
			level.spawn.spawn_distance
		)
		var _same_squadron: GdUnitAssert = assert_int(order.squadron_id).is_equal(1)
		var _v: GdUnitAssert = assert_int(order.formation).is_equal(SquadronFormation.Shape.V)
		var _fighter: GdUnitAssert = assert_int(order.kind).is_equal(EnemyKind.Kind.FIGHTER)
		if order.leader:
			leaders.append(order.squadron_slot)
	var _leader_first: GdUnitAssert = assert_array(leaders).is_equal([0])
	var _second: GdUnitAssert = assert_int(_orders.size()).is_equal(6)
	var _new_id: GdUnitAssert = assert_int(_orders[-1].squadron_id).is_equal(2)
	var _last: GdUnitAssert = assert_int(director.last_squadron_id()).is_equal(2)


func test_squadrons_wait_during_the_boss_warning() -> void:
	var level: LevelDefinition = _levels[0]
	var director: SpawnDirector = _director(1)
	_bus.flow.announce_game_state_changed(GameState.Phase.SKIRMISH, GameState.Phase.BOSS_WARNING)
	_advance(director, level.squadron_first_delay + 0.5)
	var _none: GdUnitAssert = assert_int(_orders.size()).is_equal(0)
