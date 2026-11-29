extends GdUnitTestSuite
## Risk pays (#144): grazes and point-blank kills, from the field's reported
## facts through the RunLedger's score. The HUD's combo timer is in
## tests/ui/test_ui_screens.gd.

const STEP: float = 1.0 / 60.0
## A bullet's speed and contact radius for the test shots (units/s, units).
const SPEED: float = 20.0
const SHOT_RADIUS: float = 0.2

var _h: FieldHarness
var _ledger: RunLedger
var _grazes: Array[Vector3] = []
var _timer_refills: Array[float] = []
var _point_blanks: Array[int] = []


func before_test() -> void:
	_h = FieldHarness.new()
	add_child(_h.field)
	_ledger = RunLedger.new(_h.bus)
	_grazes.clear()
	_timer_refills.clear()
	_point_blanks.clear()
	var subscribed: Array[int] = [
		_h.bus.run.graze_scored.connect(_on_graze_scored),
		_h.bus.run.combo_timer_changed.connect(_on_combo_timer_changed),
		_h.bus.run.point_blank_scored.connect(_on_point_blank_scored),
	]
	var _ok: GdUnitAssert = assert_int(subscribed.count(OK)).is_equal(subscribed.size())
	_ledger.start_run()
	_h.enter_level(1)


func after_test() -> void:
	_h.dispose()


func _on_graze_scored(_points: int, position: Vector3) -> void:
	_grazes.append(position)


func _on_combo_timer_changed(seconds_left: float, window: float) -> void:
	if is_equal_approx(seconds_left, window):
		_timer_refills.append(seconds_left)


func _on_point_blank_scored(bonus: int, _position: Vector3) -> void:
	_point_blanks.append(bonus)


## Steps the field and the ledger together for `seconds`.
func _advance(seconds: float) -> void:
	var left: float = seconds
	while left > 1e-6:
		_h.field.step(minf(STEP, left))
		_ledger.tick(minf(STEP, left))
		left -= STEP


## Fires a bullet from 10 units to the left of the player, flying right, that
## passes `miss_by` units above the player's centre (0 flies straight at it).
func _fire_past(miss_by: float) -> void:
	var spec: ShotSpec = ShotSpec.new(
		ShotSpec.Style.BULLET, DamageSource.Source.ENEMY_BULLET, SPEED, 0.0, 2.0, SHOT_RADIUS
	)
	var origin: Vector3 = _h.target.at + Vector3(-10.0, miss_by, 0.0)
	var _shot: EnemyShot = _h.field.shots().fire(spec, origin, Vector3.RIGHT, 1.0, Vector3.ZERO)


## Shoots down a Fighter placed `distance` units from the player and returns
## the points it scored.
func _shoot_down_at(distance: float) -> int:
	var enemy: Enemy = _h.order(EnemyKind.Kind.FIGHTER, 0.0, distance)
	var prior: int = _ledger.score()
	var hit: bool = false
	while enemy.is_active():
		hit = _h.field.resolve_shot(enemy.position, SHOT_RADIUS, Vector3.RIGHT) or hit
	var _hit: GdUnitAssert = assert_bool(hit).is_true()
	return _ledger.score() - prior


func test_graze_scores_near_miss_not_hit() -> void:
	# Start a combo, let its timer drain halfway, then graze.
	var _first: int = _shoot_down_at(20.0)
	_advance(RunRules.COMBO_WINDOW * 0.5)
	_timer_refills.clear()
	var edge: float = _h.target.contact + SHOT_RADIUS
	var before_graze: int = _ledger.score()
	_fire_past(edge + RunRules.GRAZE_RADIUS * 0.5)
	_advance(1.0)
	var graze_points: int = _ledger.score() - before_graze
	var grazes: int = _grazes.size()
	var refills: int = _timer_refills.size()
	# The graze refilled the timer: a kill well past the original window still chains.
	_advance(RunRules.COMBO_WINDOW * 0.5)
	var chained: int = _ledger.multiplier()
	var _second: int = _shoot_down_at(20.0)
	var chained_after: int = _ledger.multiplier()
	# A shot that hits never grazes, even though it passed through the graze band.
	_advance(RunRules.COMBO_WINDOW + STEP)
	var before_hit: int = _ledger.score()
	_fire_past(0.0)
	_advance(1.0)
	var hit_points: int = _ledger.score() - before_hit
	# A shot that passes outside the graze band scores nothing.
	_advance(RunRules.HIT_INVULNERABILITY + STEP)
	var before_wide: int = _ledger.score()
	_fire_past(edge + RunRules.GRAZE_RADIUS + 0.5)
	_advance(1.0)
	var _scored: GdUnitAssert = assert_int(graze_points).is_equal(RunRules.GRAZE_POINTS)
	var _once: GdUnitAssert = assert_int(grazes).is_equal(1)
	var _refilled: GdUnitAssert = assert_int(refills).is_equal(1)
	var _still_running: GdUnitAssert = assert_int(chained).is_equal(1)
	var _chains: GdUnitAssert = assert_int(chained_after).is_equal(2)
	var _hit: GdUnitAssert = assert_array(_h.player_hits).is_equal(
		[DamageSource.Source.ENEMY_BULLET]
	)
	var _no_hit_graze: GdUnitAssert = assert_int(hit_points).is_equal(0)
	var _no_wide_graze: GdUnitAssert = assert_int(_ledger.score()).is_equal(before_wide)
	var _total: GdUnitAssert = assert_int(_grazes.size()).is_equal(1)


func test_point_blank_kill_bonus() -> void:
	var close: int = _shoot_down_at(RunRules.POINT_BLANK_RANGE - 1.0)
	_advance(RunRules.COMBO_WINDOW + STEP)
	var far: int = _shoot_down_at(RunRules.POINT_BLANK_RANGE + 6.0)
	var base: int = RunRules.kill_points(EnemyKind.Kind.FIGHTER)
	var _bonus: GdUnitAssert = assert_int(close).is_equal(
		roundi(base * RunRules.POINT_BLANK_FACTOR)
	)
	var _plain: GdUnitAssert = assert_int(far).is_equal(base)
	var _announced: GdUnitAssert = assert_array(_point_blanks).is_equal(
		[roundi(base * RunRules.POINT_BLANK_FACTOR) - base]
	)
	var _factor: GdUnitAssert = assert_float(RunRules.POINT_BLANK_FACTOR).is_equal(1.5)
	var _range: GdUnitAssert = assert_float(RunRules.POINT_BLANK_RANGE).is_equal(6.0)
