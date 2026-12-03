extends GdUnitTestSuite
## Contrails behind every craft (#108): the player's wingtips and thrusters,
## every enemy, the boss and every missile leave a short fading ribbon,
## coloured by kind, from a fixed pool drawn as one mesh.

const STEP: float = 1.0 / 60.0

var _h: FightHarness


func before_test() -> void:
	_h = FightHarness.new()
	add_child(_h.world)


func after_test() -> void:
	_h.dispose()


## A bare Contrails node (no fight).
func _trails() -> Contrails:
	var trails: Contrails = Contrails.new()
	add_child(trails)
	return trails


## Fly emitters 1 (fast) and 2 (slow) side by side along +x for `seconds`.
func _fly_pair(trails: Contrails, fast: float, slow: float, seconds: float) -> void:
	var x: Vector2 = Vector2.ZERO
	for _i: int in roundi(seconds / STEP):
		x += Vector2(fast, slow) * STEP
		trails.begin(STEP)
		var _a: bool = trails.feed(1, Vector3(x.x, 0.0, 0.0), Color.WHITE, 0.1)
		var _b: bool = trails.feed(2, Vector3(x.y, 5.0, 0.0), Color.WHITE, 0.1)
		trails.finish()


## Feed `key` moving along +x at `speed` for `seconds`, starting at `from`.
func _fly(trails: Contrails, key: int, from: Vector3, speed: float, seconds: float) -> Vector3:
	var at: Vector3 = from
	for _i: int in roundi(seconds / STEP):
		at += Vector3(speed * STEP, 0.0, 0.0)
		trails.begin(STEP)
		var _fed: bool = trails.feed(key, at, Color.WHITE, 0.1)
		trails.finish()
	return at


func test_every_craft_leaves_pooled_contrail() -> void:
	_h.reach_skirmish()
	var kinds: Array[EnemyKind.Kind] = []
	var ids: Array[int] = []
	var angle: float = 0.0
	for kind: int in EnemyKind.Kind.values():
		var enemy: Enemy = _h.order(kind as EnemyKind.Kind, angle, 9.0)
		var _ordered: GdUnitAssert = assert_object(enemy).is_not_null()
		kinds.append(kind as EnemyKind.Kind)
		ids.append(enemy.enemy_id)
		angle += TAU / float(EnemyKind.Kind.size())
	var contrails: Contrails = _h.director.contrails()
	_h.advance(0.6)
	var colors: Array[Color] = []
	for i: int in ids.size():
		var _has_trail: GdUnitAssert = (
			assert_bool(contrails.has_trail(ids[i]))
			. override_failure_message("kind %d has no contrail" % kinds[i])
			. is_true()
		)
		var color: Color = contrails.trail_color(ids[i])
		var _by_kind: GdUnitAssert = assert_that(color).is_equal(Contrails.KIND_COLOR[kinds[i]])
		if not colors.has(color):
			colors.append(color)
	var _distinct: GdUnitAssert = assert_int(colors.size()).is_equal(ids.size())
	var _drawn: GdUnitAssert = assert_int(contrails.drawn_points()).is_greater(0)
	var _one_mesh: GdUnitAssert = assert_bool(contrails.visible).is_true()
	# The boss trails too, in its own colour.
	_h.run.reach_boss_fight()
	_h.advance(2.0)
	var _boss: GdUnitAssert = assert_bool(contrails.has_trail(RunDirector.BOSS_TRAIL_KEY)).is_true()
	var _boss_color: GdUnitAssert = (
		assert_that(contrails.trail_color(RunDirector.BOSS_TRAIL_KEY))
		. is_equal(Contrails.BOSS_COLOR)
	)
	# Pooled: the slots were made once, and never grow.
	var _pooled: GdUnitAssert = assert_int(contrails.slot_count()).is_equal(Contrails.MAX_TRAILS)
	var _one_node: GdUnitAssert = assert_int(contrails.get_child_count()).is_equal(0)


func test_player_and_missiles_leave_contrails() -> void:
	_h.reach_skirmish()
	var intent: PilotIntent = PilotIntent.new()
	intent.move = Vector2(1.0, 0.5)
	_h.advance(0.8, intent)
	var contrails: Contrails = _h.director.contrails()
	var tips: int = _h.mech.model().wing_tips.size()
	var nozzles: int = _h.mech.model().main_nozzles.size()
	var keys: int = 0
	for n: int in tips + nozzles:
		if contrails.has_trail(RunDirector.PLAYER_TRAIL_KEY - n):
			keys += 1
	var spec: ShotSpec = ShotSpec.new(
		ShotSpec.Style.MISSILE, DamageSource.Source.MISSILE, 8.0, 0.0, 4.0, 0.3
	)
	var missile: EnemyShot = _h.director.field().shots().fire(
		spec, Vector3(12.0, 8.0, 0.0), Vector3.LEFT, 1.0, Vector3.ZERO
	)
	_h.advance(0.5, intent)
	var _wings_and_thrusters: GdUnitAssert = assert_int(keys).is_equal(tips + nozzles)
	var _at_least_four: GdUnitAssert = assert_int(tips + nozzles).is_greater_equal(4)
	var _player_color: GdUnitAssert = (
		assert_that(contrails.trail_color(RunDirector.PLAYER_TRAIL_KEY))
		. is_equal(Contrails.PLAYER_WING_COLOR)
	)
	var _missile: GdUnitAssert = (
		assert_bool(contrails.has_trail(missile.get_instance_id())).is_true()
	)
	var _missile_color: GdUnitAssert = (
		assert_that(contrails.trail_color(missile.get_instance_id()))
		. is_equal(Contrails.MISSILE_COLOR)
	)


func test_contrails_fade_by_age_and_speed() -> void:
	var trails: Contrails = _trails()
	_fly_pair(trails, Contrails.SPEED_FULL * 2.0, Contrails.SPEED_MIN * 0.5, 0.3)
	var fast: float = trails.trail_opacity(1)
	var slow: float = trails.trail_opacity(2)
	var span: Vector2 = trails.opacity_range()
	# The emitters stop: their trails fade out over LIFE and free their slots.
	for _i: int in roundi(Contrails.LIFE / STEP) + 2:
		trails.begin(STEP)
		trails.finish()
	var left: int = trails.trail_count()
	var drawn_after: bool = trails.visible
	trails.free()
	var _fast_bright: GdUnitAssert = assert_float(fast).is_greater(0.3)
	var _slow_invisible: GdUnitAssert = assert_float(slow).is_equal(0.0)
	var _age_fades: GdUnitAssert = assert_float(span.x).is_less(span.y * 0.5)
	var _gone: GdUnitAssert = assert_int(left).is_equal(0)
	var _no_draw: GdUnitAssert = assert_bool(drawn_after).is_false()


func test_contrails_cap_trails_and_points() -> void:
	var trails: Contrails = _trails()
	var refused: int = 0
	for frame: int in 30:
		trails.begin(STEP)
		for key: int in Contrails.MAX_TRAILS + 10:
			var at: Vector3 = Vector3(float(frame) * 0.3, float(key), 0.0)
			if not trails.feed(key + 1, at, Color.WHITE, 0.1):
				refused += 1
		trails.finish()
	var live: int = trails.live_count()
	var points: int = trails.drawn_points()
	var dropped: int = trails.dropped()
	# The live emitters stop; from the next frame, new ones take over the
	# fading trails' slots.
	for _frame: int in 2:
		trails.begin(STEP)
		for key: int in Contrails.MAX_TRAILS:
			var _fed: bool = trails.feed(
				1000 + key, Vector3(0.0, float(key), 0.0), Color.WHITE, 0.1
			)
		trails.finish()
	var reused: int = trails.live_count()
	var slots: int = trails.slot_count()
	trails.free()
	var _capped: GdUnitAssert = assert_int(live).is_equal(Contrails.MAX_TRAILS)
	var _refused: GdUnitAssert = assert_int(refused).is_equal(10 * 30)
	var _counted: GdUnitAssert = assert_int(dropped).is_equal(refused)
	var _points_capped: GdUnitAssert = assert_int(points).is_less_equal(
		Contrails.MAX_TRAILS * Contrails.POINTS
	)
	var _reuse: GdUnitAssert = assert_int(reused).is_equal(Contrails.MAX_TRAILS)
	var _no_growth: GdUnitAssert = assert_int(slots).is_equal(Contrails.MAX_TRAILS)


func test_contrail_breaks_on_a_jump() -> void:
	var trails: Contrails = _trails()
	var end: Vector3 = _fly(trails, 7, Vector3.ZERO, Contrails.SPEED_FULL, 0.5)
	var trail_before: int = trails.drawn_points()
	# A respawn or a pooled craft reused far away: no streak across the sky.
	trails.begin(STEP)
	var _fed: bool = trails.feed(7, end + Vector3(Contrails.JUMP * 2.0, 0.0, 0.0), Color.WHITE, 0.1)
	trails.finish()
	var trail_after: int = trails.drawn_points()
	trails.free()
	var _had_a_trail: GdUnitAssert = assert_int(trail_before).is_greater(2)
	var _broken: GdUnitAssert = assert_int(trail_after).is_equal(0)
