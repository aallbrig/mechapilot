extends GdUnitTestSuite
## Power-ups in the assembled fight (#145): the real rules (PowerUps) on the
## fight's bus, the real mech linked to it, and its shots run past the enemy
## field by the ShotReferee. A pickup the mech flies through is reported,
## activated by the rules and worn by the mech until it expires.

const STEP: float = FightHarness.STEP
const SEED: int = 145
## Long enough for the mech's cooldown to rest between probes (s).
const REST: float = 0.3
## Where the probe enemies are ordered, either side of the mech (units).
const PROBE_DISTANCE: float = 12.0
## How close two launch angles must agree (radians).
const ANGLE_TOLERANCE: float = 1e-4

var _h: FightHarness
var _rules: PowerUps
var _volleys: int = 0
var _absorbed: Array[Vector3] = []
var _ended: Array[PowerUp.Kind] = []


func before_test() -> void:
	_h = FightHarness.new()
	add_child(_h.world)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = SEED
	_rules = PowerUps.new(_h.bus, rng)
	# Shots that inherit no mech velocity launch exactly along the fan.
	_h.mech.tuning.shot_inherit = 0.0
	_volleys = 0
	_absorbed.clear()
	_ended.clear()
	var subscribed: Array[int] = [
		_h.bus.player.player_fired.connect(_on_fired),
		_h.bus.player.shield_absorbed.connect(_on_absorbed),
		_h.bus.player.power_up_ended.connect(_on_ended),
	]
	var _ok: GdUnitAssert = assert_int(subscribed.count(OK)).is_equal(subscribed.size())


func after_test() -> void:
	_h.dispose()


func _on_fired(_origin: Vector3, _direction: Vector3) -> void:
	_volleys += 1


func _on_absorbed(position: Vector3) -> void:
	_absorbed.append(position)


func _on_ended(kind: PowerUp.Kind) -> void:
	_ended.append(kind)


func _firing_right() -> PilotIntent:
	var intent: PilotIntent = PilotIntent.new()
	intent.aim = Vector2.RIGHT
	intent.firing = true
	return intent


## Ticks the fight and the power-up rules together, as main.gd does.
func _advance(seconds: float, intent: PilotIntent = PilotIntent.new()) -> void:
	var left: float = seconds
	while left > 1e-6:
		var step: float = minf(STEP, left)
		_h.advance(step, intent)
		_rules.tick(step)
		left -= step


## The shots one trigger pull launches (the pool cleared first).
func _volley() -> Array[PlayerShot]:
	_advance(REST)
	_h.shots.clear()
	_h.mech.tick(STEP, _firing_right())
	return _h.shots.live_shots()


## Trigger pulls in one second of held fire.
func _rate() -> int:
	_advance(REST)
	var fired_before: int = _volleys
	_advance(1.0, _firing_right())
	return _volleys - fired_before


## The launch angles of `shots`, smallest first, as offsets from the fan's
## middle arc expected at `SPREAD_ANGLE` steps; true when they match.
func _fanned(shots: Array[PlayerShot]) -> bool:
	var angles: Array[float] = []
	for shot: PlayerShot in shots:
		angles.append(Vector2(shot.velocity.x, shot.velocity.y).angle())
	angles.sort()
	if angles.size() != PowerUp.SPREAD_ARCS:
		return false
	for arc: int in angles.size():
		var want: float = (float(arc) - float(angles.size() - 1) * 0.5) * PowerUp.SPREAD_ANGLE
		if absf(angles[arc] - want) > ANGLE_TOLERANCE:
			return false
	return true


## Fires one shot dressed as `look` and runs it through two enemies in a row;
## returns how many of the two it hit.
func _through_two(look: int) -> int:
	var first: Enemy = _h.order(EnemyKind.Kind.HEAVY, 0.0, PROBE_DISTANCE)
	var second: Enemy = _h.order(EnemyKind.Kind.HEAVY, PI, PROBE_DISTANCE)
	_h.shots.clear()
	var shot: PlayerShot = _h.shots.fire(first.position, Vector3.RIGHT, 1.0, 0.0)
	shot.dress(look)
	var hits: int = ShotReferee.resolve(_h.shots, _h.director.arena(), _h.director.field())
	shot.position = second.position
	hits += ShotReferee.resolve(_h.shots, _h.director.arena(), _h.director.field())
	_h.shots.clear()
	# The probes leave, so nothing attacks the mech afterwards.
	_h.bus.dev.announce_enemies_purge_ordered()
	return hits


## Collects `kind` through the mech, as flying through its pickup does.
func _collect(kind: PowerUp.Kind) -> void:
	_h.mech.collect_power_up(kind)


func test_power_ups_apply_and_expire() -> void:
	_h.reach_skirmish()
	var plain_volley: int = _volley().size()
	var plain_rate: int = _rate()
	var plain_through: int = _through_two(_h.mech.gear().worn())

	_collect(PowerUp.Kind.SPREAD)
	var spread: Array[PlayerShot] = _volley()
	var spread_fan: bool = _fanned(spread)
	var spread_look: int = spread[0].look() if not spread.is_empty() else -2
	_advance(PowerUp.DURATION)
	var spread_after: int = _volley().size()

	_collect(PowerUp.Kind.RAPID)
	var rapid_rate: int = _rate()
	_advance(PowerUp.DURATION)
	var rapid_after: int = _rate()

	_collect(PowerUp.Kind.PIERCE)
	var pierce_shots: Array[PlayerShot] = _volley()
	var pierce_flag: bool = not pierce_shots.is_empty() and pierce_shots[0].pierce
	var pierce_through: int = _through_two(_h.mech.gear().worn())
	_advance(PowerUp.DURATION)
	var pierce_after: bool = _volley()[0].pierce

	_collect(PowerUp.Kind.SHIELD)
	var bubble_up: bool = _h.mech.gear().bubble().visible
	var target: CombatTarget = _h.director.target()
	var absorbed: bool = target.strike(DamageSource.Source.ENEMY_BULLET, 0, Vector3.RIGHT)
	var popped: bool = _h.mech.gear().is_shielded()
	_advance(PowerUpGear.SHIELD_GRACE + STEP)
	var lands_after: bool = target.strike(DamageSource.Source.ENEMY_BULLET, 0, Vector3.RIGHT)

	_collect(PowerUp.Kind.SHIELD)
	_advance(PowerUp.DURATION - 0.5)
	var shield_late: bool = _h.mech.gear().is_shielded()
	_advance(0.5 + STEP)
	var shield_expired: bool = _h.mech.gear().is_shielded()

	var _one: GdUnitAssert = assert_int(plain_volley).is_equal(1)
	var _ten: GdUnitAssert = assert_int(plain_rate).is_equal(10)
	var _plain_stops: GdUnitAssert = assert_int(plain_through).is_equal(1)
	var _three: GdUnitAssert = assert_int(spread.size()).is_equal(PowerUp.SPREAD_ARCS)
	var _fan: GdUnitAssert = assert_bool(spread_fan).is_true()
	var _tracers: GdUnitAssert = assert_int(spread_look).is_equal(PowerUp.Kind.SPREAD)
	var _spread_ends: GdUnitAssert = assert_int(spread_after).is_equal(1)
	var _twenty: GdUnitAssert = assert_int(rapid_rate).is_equal(20)
	var _rapid_ends: GdUnitAssert = assert_int(rapid_after).is_equal(10)
	var _pierces: GdUnitAssert = assert_bool(pierce_flag).is_true()
	var _through: GdUnitAssert = assert_int(pierce_through).is_equal(2)
	var _pierce_ends: GdUnitAssert = assert_bool(pierce_after).is_false()
	var _bubble: GdUnitAssert = assert_bool(bubble_up).is_true()
	var _absorbs: GdUnitAssert = assert_bool(absorbed).is_false()
	var _pops: GdUnitAssert = assert_bool(popped).is_false()
	var _reported: GdUnitAssert = assert_int(_absorbed.size()).is_equal(1)
	var _armor: GdUnitAssert = assert_int(_h.run.ledger.armor()).is_equal(
		RunRules.MAX_ARMOR - RunRules.BULLET_DAMAGE
	)
	var _then_hits: GdUnitAssert = assert_bool(lands_after).is_true()
	var _lasts: GdUnitAssert = assert_bool(shield_late).is_true()
	var _expires: GdUnitAssert = assert_bool(shield_expired).is_false()
	var _each_ended: GdUnitAssert = (
		assert_array(_ended)
		. is_equal(
			[
				PowerUp.Kind.SPREAD,
				PowerUp.Kind.RAPID,
				PowerUp.Kind.PIERCE,
				PowerUp.Kind.SHIELD,
				PowerUp.Kind.SHIELD,
			]
		)
	)


## Picking up the same power-up refreshes its clock; a different one replaces it.
func test_same_power_up_refreshes_and_another_replaces_it() -> void:
	_h.reach_skirmish()
	_collect(PowerUp.Kind.RAPID)
	_advance(PowerUp.DURATION - 1.0)
	_collect(PowerUp.Kind.RAPID)
	var refreshed: float = _rules.time_left()
	_advance(2.0)
	var still_rapid: int = _h.mech.gear().worn()
	_collect(PowerUp.Kind.PIERCE)
	var _refreshes: GdUnitAssert = assert_float(refreshed).is_equal(PowerUp.DURATION)
	var _kept: GdUnitAssert = assert_int(still_rapid).is_equal(PowerUp.Kind.RAPID)
	var _replaced: GdUnitAssert = assert_int(_h.mech.gear().worn()).is_equal(PowerUp.Kind.PIERCE)
	var _rapid_ended: GdUnitAssert = assert_array(_ended).is_equal([PowerUp.Kind.RAPID])
	var base: float = _h.mech.tuning.fire_interval
	var _rate_back: GdUnitAssert = assert_float(_h.mech.gear().fire_interval(base)).is_equal(base)


## Losing a life loses the power-up.
func test_lost_life_loses_the_power_up() -> void:
	_h.reach_skirmish()
	_collect(PowerUp.Kind.SPREAD)
	_h.run.lose_life()
	var _lost: GdUnitAssert = assert_int(_h.mech.gear().worn()).is_equal(PowerUpGear.NONE)
	var _none: GdUnitAssert = assert_int(_rules.active()).is_equal(PowerUps.NONE)
