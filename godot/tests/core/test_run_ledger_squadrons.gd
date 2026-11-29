extends GdUnitTestSuite
## The Run ledger's Squadron accounts (#143): wiping out a whole squadron with
## shots pays the members' base points again, once; a partial clear (a member
## that escapes, crashes, or dies while the player is down) pays nothing extra.

var _bus: EventBus
var _ledger: RunLedger
var _cleared: Array[Array] = []
var _next_id: int = 1


func before_test() -> void:
	_bus = EventBus.new()
	_ledger = RunLedger.new(_bus)
	_cleared.clear()
	_next_id = 1
	var subscribed: Array[int] = [
		_bus.run.squadron_cleared.connect(_on_cleared),
	]
	var _ok: GdUnitAssert = assert_int(subscribed.count(OK)).is_equal(subscribed.size())
	_ledger.start_run()
	_bus.flow.announce_game_state_changed(GameState.Phase.SKIRMISH, GameState.Phase.SKIRMISH)


func after_test() -> void:
	_bus.free()


func _on_cleared(squadron_id: int, bonus: int, position: Vector3) -> void:
	_cleared.append([squadron_id, bonus, position])


## Reports a squadron of `kinds` (the first is the leader) as game/ would, and
## returns the members' enemy ids.
func _squadron(squadron_id: int, kinds: Array[EnemyKind.Kind]) -> Array[int]:
	var ids: Array[int] = []
	for slot: int in kinds.size():
		var id: int = _next_id
		_next_id += 1
		_bus.enemy.announce_enemy_spawned(id, kinds[slot], Vector3.ZERO)
		_bus.enemy.announce_squadron_member_spawned(id, squadron_id, kinds.size(), slot == 0)
		ids.append(id)
	return ids


func _shoot(id: int, kind: EnemyKind.Kind, at: Vector3 = Vector3.ZERO) -> void:
	_bus.enemy.announce_enemy_destroyed(id, kind, at, DestroyCause.Cause.SHOT)


func test_squadron_clear_pays_bonus_once() -> void:
	var fighter: EnemyKind.Kind = EnemyKind.Kind.FIGHTER
	var heavy: EnemyKind.Kind = EnemyKind.Kind.HEAVY
	# A Heavy leading two Fighters: the bonus is their base points again.
	var wing: Array[int] = _squadron(7, [heavy, fighter, fighter])
	_shoot(wing[0], heavy)
	_shoot(wing[1], fighter)
	var before_last: int = _ledger.score()
	var last_at: Vector3 = Vector3(3.0, 4.0, 0.0)
	_shoot(wing[2], fighter, last_at)
	var last_kill: int = RunRules.kill_points(fighter) * _ledger.multiplier()
	var paid: int = _ledger.score() - before_last
	var expected_bonus: int = RunRules.squadron_bonus(
		RunRules.kill_points(heavy) + 2 * RunRules.kill_points(fighter)
	)
	# The same report again pays no second bonus.
	_shoot(wing[2], fighter, last_at)
	var _bonus_rule: GdUnitAssert = assert_int(expected_bonus).is_equal(500)
	var _paid: GdUnitAssert = assert_int(paid).is_equal(last_kill + expected_bonus)
	var _once: GdUnitAssert = assert_array(_cleared).is_equal([[7, expected_bonus, last_at]])

	# Partial clears: one escapes, one crashes, one is never finished.
	_cleared.clear()
	var escaped: Array[int] = _squadron(8, [fighter, fighter, fighter])
	_shoot(escaped[0], fighter)
	_bus.enemy.announce_enemy_left_play_sphere(escaped[1])
	_shoot(escaped[2], fighter)
	var crashed: Array[int] = _squadron(9, [fighter, fighter, fighter])
	_shoot(crashed[0], fighter)
	_bus.enemy.announce_enemy_destroyed(
		crashed[1], fighter, Vector3.ZERO, DestroyCause.Cause.COLLISION
	)
	_shoot(crashed[2], fighter)
	var unfinished: Array[int] = _squadron(10, [fighter, fighter, fighter])
	_shoot(unfinished[0], fighter)
	_shoot(unfinished[1], fighter)
	var _partial_pays_nothing: GdUnitAssert = assert_array(_cleared).is_empty()

	# A new Level forgets the squadrons still in the air.
	_ledger.start_level(2)
	_shoot(unfinished[2], fighter)
	var _forgotten: GdUnitAssert = assert_array(_cleared).is_empty()

	# A kill made while the player is down spoils its squadron.
	var spoiled: Array[int] = _squadron(11, [fighter, fighter, fighter])
	_shoot(spoiled[0], fighter)
	for _i: int in 4:
		_bus.player.announce_player_hit(
			DamageSource.Source.ENEMY_COLLISION, Vector3.ZERO, 0, Attacker.new()
		)
		_ledger.tick(RunRules.HIT_INVULNERABILITY + 0.01)
	var down: bool = _ledger.is_down()
	_shoot(spoiled[1], fighter)
	_ledger.respawn()
	_ledger.tick(RunRules.RESPAWN_INVULNERABILITY + 0.01)
	_shoot(spoiled[2], fighter)
	var _was_down: GdUnitAssert = assert_bool(down).is_true()
	var _spoiled: GdUnitAssert = assert_array(_cleared).is_empty()
