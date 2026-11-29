extends GdUnitTestSuite
## The arcade rule (#151): nothing attacks from off screen. An enemy or the boss
## may start a telegraph or fire only while its body is inside the camera's
## view (PlayView, inset by its MARGIN), and the craft that hold a spot near the
## player hold it inside the safe frame, so on a narrow phone they fight on
## screen instead of idling beside it. Every enemy kind is ordered in from
## several sides, and every boss fights, against a still player at the centre
## of a real CameraRig's view, at 1280x720 and on an upright 390x844 phone.

const STEP: float = FieldHarness.STEP
const SCREENS: Array[Vector2] = [Vector2(1280.0, 720.0), Vector2(390.0, 844.0)]
## Where each enemy is ordered in from (radians from +X), and how far.
const ANGLES: Array[float] = [0.0, PI * 0.5, PI, PI * 1.5, PI * 0.25, PI * 1.25]
const ORDER_DISTANCE: float = 35.0
const AGGRESSION: float = 0.5
const ENEMY_SECONDS: float = 15.0
const BOSS_SECONDS: float = 40.0
## The least share of its landscape volleys an attacker fires on the phone.
const PHONE_RATE: float = 0.5
## Attackers whose phone rate is tuned in #142, not here: a Bomber's release
## window (bombs land ahead of it) barely overlaps a phone's narrow strip, so
## it crosses without the time to telegraph. Their landscape volleys and the
## off-screen rule are still checked.
const PHONE_RATE_IN_142: Array[String] = ["BOMBER"]
## The Level each kind first appears in (its bullet speed and roster).
const LEVEL_OF: Dictionary[EnemyKind.Kind, int] = {
	EnemyKind.Kind.FIGHTER: 1,
	EnemyKind.Kind.HEAVY: 2,
	EnemyKind.Kind.INTERCEPTOR: 3,
	EnemyKind.Kind.DRONE: 4,
	EnemyKind.Kind.BOMBER: 4,
	EnemyKind.Kind.ENEMY_MECH: 5,
}

var _h: FieldHarness
var _rig: CameraRig
var _off_screen: Array[String] = []
var _volleys: int = 0
var _boss_volleys: int = 0


func before_test() -> void:
	_off_screen.clear()
	_volleys = 0
	_boss_volleys = 0


func test_enemies_never_fire_from_off_screen() -> void:
	# Volleys per attacker and screen: "<screen> <kind>" or "<screen> boss <n>".
	var volleys: Dictionary[String, int] = {}
	var attackers: Array[String] = []
	for kind: EnemyKind.Kind in EnemyKind.Kind.values():
		if EnemyProfile.of(kind).attack != EnemyProfile.Attack.NONE:
			attackers.append(str(EnemyKind.Kind.find_key(kind)))
	for level_number: int in range(1, 7):
		attackers.append("boss %d" % level_number)
	for screen: Vector2 in SCREENS:
		for kind: EnemyKind.Kind in EnemyKind.Kind.values():
			var key: String = "%s %s" % [screen, EnemyKind.Kind.find_key(kind)]
			volleys[key] = 0
			for angle: float in ANGLES:
				_volleys = 0
				_enemy_case(screen, kind, angle)
				volleys[key] += _volleys
		for level_number: int in range(1, 7):
			_boss_volleys = 0
			_boss_case(screen, level_number)
			volleys["%s boss %d" % [screen, level_number]] = _boss_volleys
	# Every attacker still attacks, on screen, on every screen: on the phone at
	# least PHONE_RATE of its landscape volleys, so no kind falls silent on a
	# narrow view while another screen's shots hide it.
	var short: Array[String] = []
	for attacker: String in attackers:
		var wide: int = volleys["%s %s" % [SCREENS[0], attacker]]
		var phone: int = volleys["%s %s" % [SCREENS[1], attacker]]
		var phone_floor: int = 0 if attacker in PHONE_RATE_IN_142 else ceili(wide * PHONE_RATE)
		if wide == 0 or phone < phone_floor:
			short.append("%s: %d landscape, %d phone" % [attacker, wide, phone])
	var _still_fight: GdUnitAssert = assert_array(short).is_empty()
	var _none_off_screen: GdUnitAssert = assert_array(_off_screen).is_empty()


func _enemy_case(screen: Vector2, kind: EnemyKind.Kind, angle: float) -> void:
	_setup(screen)
	_h.enter_level(LEVEL_OF[kind])
	var enemy: Enemy = _h.order(kind, angle, ORDER_DISTANCE, AGGRESSION)
	var label: String = "%s %s from %.2f rad" % [screen, EnemyKind.Kind.find_key(kind), angle]
	var subscribed: Array[int] = [
		enemy.telegraphed.connect(_on_enemy_attack.bind("telegraph", label)),
		enemy.fired.connect(_on_enemy_attack.bind("volley", label)),
	]
	var _ok: GdUnitAssert = assert_int(subscribed.count(OK)).is_equal(subscribed.size())
	var left: float = ENEMY_SECONDS
	while left > 1e-6 and enemy.is_active():
		_rig.advance(STEP, _h.target.at, Vector3.ZERO)
		_h.field.step(STEP)
		left -= STEP
	_teardown()


func _boss_case(screen: Vector2, level_number: int) -> void:
	_setup(screen)
	var arena: BossArena = BossArena.new()
	add_child(arena)
	arena.setup(_h.bus, _h.levels, _h.field)
	_h.enter_level(level_number)
	var health: BossHealth = BossHealth.new(_h.bus)
	var boss_data: BossDefinition = _h.levels[level_number - 1].boss
	_h.bus.flow.announce_game_state_changed(
		GameState.Phase.BOSS_WARNING, GameState.Phase.BOSS_FIGHT
	)
	health.arm(boss_data)
	_h.bus.boss.announce_boss_summoned(
		boss_data.id, boss_data.display_name, boss_data.health, boss_data.phases.size()
	)
	var boss: Boss = arena.boss()
	var label: String = "%s boss %s" % [screen, boss_data.id]
	var subscribed: Array[int] = [
		boss.telegraphed.connect(_on_boss_attack.bind(boss, "telegraph", label)),
		boss.fired.connect(_on_boss_attack.bind(boss, "volley", label)),
	]
	var _ok: GdUnitAssert = assert_int(subscribed.count(OK)).is_equal(subscribed.size())
	var left: float = BOSS_SECONDS
	while left > 1e-6:
		_rig.advance(STEP, _h.target.at, Vector3.ZERO)
		arena.step(STEP)
		_h.field.step(STEP)
		left -= STEP
	arena.free()
	_teardown()


func _setup(screen: Vector2) -> void:
	_h = FieldHarness.new()
	add_child(_h.field)
	_rig = CameraRig.new()
	_rig.set_process(false)
	add_child(_rig)
	_rig.set_view_aspect(screen.x / screen.y)
	_rig.snap_to(_h.target.at)
	_h.field.view = _rig.view()


func _teardown() -> void:
	_rig.free()
	_h.dispose()


## True when a body of `reach` at `at` is wholly on screen (no inset).
func _on_screen(at: Vector3, reach: float) -> bool:
	var view: PlayView = _rig.view()
	return (
		absf(at.x - view.centre.x) + reach <= view.half.x
		and absf(at.y - view.centre.y) + reach <= view.half.y
	)


func _on_enemy_attack(enemy: Enemy, what: String, label: String) -> void:
	if what == "volley":
		_volleys += 1
	if not _on_screen(enemy.position, enemy.radius()):
		_off_screen.append(
			"%s: %s at (%.1f, %.1f)" % [label, what, enemy.position.x, enemy.position.y]
		)


func _on_boss_attack(_attack_id: StringName, boss: Boss, what: String, label: String) -> void:
	if what == "volley":
		_boss_volleys += 1
	if not _on_screen(boss.position, boss.profile.size.y * 0.5):
		_off_screen.append(
			"%s: %s at (%.1f, %.1f)" % [label, what, boss.position.x, boss.position.y]
		)
