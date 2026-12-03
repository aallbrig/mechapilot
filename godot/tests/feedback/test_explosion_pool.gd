extends GdUnitTestSuite
## Pooled explosions (#26, #9's fix): kills blast from a fixed pool and every
## blast goes back to it; a boss kill chains blasts before the biggest one.

const STEP: float = 1.0 / 60.0

var _bus: EventBus
var _pool: ExplosionPool
var _blasts: Array[float] = []


func before_test() -> void:
	_blasts.clear()
	_bus = EventBus.new()
	_pool = ExplosionPool.new()
	_pool.rng.seed = 26
	add_child(_pool)
	_pool.bind(_bus)
	var _a: int = _pool.detonated.connect(_on_detonated)


func after_test() -> void:
	_pool.free()
	_bus.free()


func _on_detonated(_at: Vector3, blast_size: float) -> void:
	_blasts.append(blast_size)


func _advance(seconds: float) -> void:
	var left: float = seconds
	while left > 0.0:
		_pool.advance(STEP)
		left -= STEP


func _kill(kind: EnemyKind.Kind) -> void:
	_bus.enemy.announce_enemy_destroyed(1, kind, Vector3(3.0, 2.0, 0.0), DestroyCause.Cause.SHOT)


func test_explosions_return_to_pool() -> void:
	var owned: Array[Explosion] = _pool.blasts()
	_kill(EnemyKind.Kind.FIGHTER)
	_kill(EnemyKind.Kind.HEAVY)
	_bus.player.announce_player_destroyed(Vector3.ZERO, DestroyCause.Cause.COLLISION)
	var busy: int = _pool.active_count()
	var idle_while_busy: int = _pool.idle_count()
	_advance(Explosion.LIFETIME + STEP * 2.0)
	var still_busy: int = _pool.active_count()
	var idle_after: int = _pool.idle_count()
	_kill(EnemyKind.Kind.DRONE)
	var reused: Array[Explosion] = _pool.blasts()
	var _three: GdUnitAssert = assert_int(busy).is_equal(3)
	var _taken: GdUnitAssert = assert_int(idle_while_busy).is_equal(ExplosionPool.CAPACITY - 3)
	var _none_left: GdUnitAssert = assert_int(still_busy).is_equal(0)
	var _all_back: GdUnitAssert = assert_int(idle_after).is_equal(ExplosionPool.CAPACITY)
	var _same_nodes: GdUnitAssert = assert_array(reused).contains_exactly_in_any_order(owned)
	var _no_growth: GdUnitAssert = assert_int(_pool.get_child_count()).is_equal(
		ExplosionPool.CAPACITY
	)


func test_a_spent_pool_reuses_its_oldest_blast() -> void:
	for _i: int in ExplosionPool.CAPACITY + 4:
		_kill(EnemyKind.Kind.FIGHTER)
	var _capped: GdUnitAssert = assert_int(_pool.active_count()).is_equal(ExplosionPool.CAPACITY)
	var _no_growth: GdUnitAssert = assert_int(_pool.get_child_count()).is_equal(
		ExplosionPool.CAPACITY
	)
	var _all_blasted: GdUnitAssert = assert_array(_blasts).has_size(ExplosionPool.CAPACITY + 4)


func test_bigger_enemies_blast_bigger() -> void:
	_kill(EnemyKind.Kind.DRONE)
	_kill(EnemyKind.Kind.BOMBER)
	var _bomber_bigger: GdUnitAssert = assert_float(_blasts[1]).is_greater(_blasts[0])


func test_boss_defeat_chains_explosions_before_the_biggest() -> void:
	_bus.boss.announce_boss_defeated(&"albatross", Vector3(5.0, 5.0, 0.0))
	var at_once: int = _blasts.size()
	_advance(ExplosionPool.CHAIN_SECONDS + STEP * 2.0)
	var biggest: float = _blasts.max()
	var _starts_now: GdUnitAssert = assert_int(at_once).is_equal(1)
	var _chain: GdUnitAssert = assert_array(_blasts).has_size(ExplosionPool.CHAIN_COUNT + 1)
	var _last_is_biggest: GdUnitAssert = assert_float(_blasts.back()).is_equal(biggest)
	var _final: GdUnitAssert = assert_float(biggest).is_equal(ExplosionPool.FINAL_SIZE)
	var _nothing_queued: GdUnitAssert = assert_int(_pool.pending_count()).is_equal(0)


func test_reduced_motion_drops_the_flash_but_keeps_the_blast() -> void:
	var settings: GameSettings = GameSettings.new()
	settings.reduced_motion = true
	_bus.profile.announce_settings_changed(settings)
	_kill(EnemyKind.Kind.FIGHTER)
	var blast: Explosion = null
	for candidate: Explosion in _pool.blasts():
		if candidate.is_active():
			blast = candidate
	var _blasted: GdUnitAssert = assert_object(blast).is_not_null()
	var _no_flash: GdUnitAssert = assert_bool(blast.flash_visible()).is_false()


func _active_blast() -> Explosion:
	for candidate: Explosion in _pool.blasts():
		if candidate.is_active():
			return candidate
	return null


func test_blast_size_rises_enemy_leader_boss() -> void:
	_bus.enemy.announce_squadron_member_spawned(7, 1, 3, true)
	_bus.enemy.announce_squadron_member_spawned(8, 1, 3, false)
	var known: int = _pool.leader_count()
	_bus.enemy.announce_enemy_destroyed(
		8, EnemyKind.Kind.FIGHTER, Vector3.ZERO, DestroyCause.Cause.SHOT
	)
	_bus.enemy.announce_enemy_destroyed(
		7, EnemyKind.Kind.FIGHTER, Vector3.ZERO, DestroyCause.Cause.SHOT
	)
	var forgotten: int = _pool.leader_count()
	_bus.boss.announce_boss_defeated(&"albatross", Vector3.ZERO)
	_advance(ExplosionPool.CHAIN_SECONDS + STEP * 2.0)
	var plain: float = _blasts[0]
	var leader: float = _blasts[1]
	var boss: float = _blasts.back()
	var biggest_leader: float = 0.0
	for kind: int in EnemyKind.Kind.values():
		biggest_leader = maxf(
			biggest_leader, ExplosionPool.enemy_size(kind as EnemyKind.Kind, true)
		)
	var _one_leader: GdUnitAssert = assert_int(known).is_equal(1)
	var _forgotten: GdUnitAssert = assert_int(forgotten).is_equal(0)
	var _leader_bigger: GdUnitAssert = assert_float(leader).is_greater(plain)
	var _boss_biggest: GdUnitAssert = assert_float(boss).is_greater(leader)
	var _any_leader_under_boss: GdUnitAssert = assert_float(biggest_leader).is_less(
		ExplosionPool.FINAL_SIZE
	)
	var _player_under_boss: GdUnitAssert = assert_float(ExplosionPool.PLAYER_SIZE).is_less(
		ExplosionPool.FINAL_SIZE
	)


func test_every_blast_has_a_blooming_core_and_embers() -> void:
	_kill(EnemyKind.Kind.FIGHTER)
	var blast: Explosion = _active_blast()
	var core: float = blast.core_brightness()
	var embers: CPUParticles3D = blast.embers()
	var emitting: bool = embers.emitting
	var small_size: float = embers.scale_amount_max
	_advance(Explosion.LIFETIME + STEP * 2.0)
	var core_after: float = blast.core_brightness()
	var embers_after: bool = embers.emitting
	_kill(EnemyKind.Kind.BOMBER)
	var big: Explosion = _active_blast()
	var big_size: float = big.embers().scale_amount_max
	# Glow blooms what is drawn above the Environments' glow_hdr_threshold (1.0).
	var _blooms: GdUnitAssert = assert_float(core).is_greater(1.0)
	var _embers: GdUnitAssert = assert_bool(emitting).is_true()
	var _chunky_short: GdUnitAssert = assert_float(Explosion.EMBER_LIFETIME).is_less(
		Explosion.LIFETIME
	)
	var _scaled: GdUnitAssert = assert_float(big_size).is_greater(small_size)
	var _core_gone: GdUnitAssert = assert_float(core_after).is_equal(0.0)
	var _embers_done: GdUnitAssert = assert_bool(embers_after).is_false()


func test_embers_stay_pooled_and_capped() -> void:
	var emitters_before: int = _pool.find_children("*", "CPUParticles3D", true, false).size()
	for _i: int in ExplosionPool.CAPACITY * 3:
		_kill(EnemyKind.Kind.HEAVY)
		_advance(STEP * 3.0)
	var emitters_after: int = _pool.find_children("*", "CPUParticles3D", true, false).size()
	var embers: int = 0
	for blast: Explosion in _pool.blasts():
		embers += blast.embers().amount
	var _no_growth: GdUnitAssert = assert_int(emitters_after).is_equal(emitters_before)
	var _three_per_blast: GdUnitAssert = assert_int(emitters_before).is_equal(
		ExplosionPool.CAPACITY * 3
	)
	var _ember_cap: GdUnitAssert = assert_int(embers).is_equal(
		ExplosionPool.CAPACITY * Explosion.EMBER_COUNT
	)
