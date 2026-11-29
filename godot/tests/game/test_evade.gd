extends GdUnitTestSuite
## Evade (#107): the player's second verb. An invulnerable burst along the stick
## (or the facing) with a cooldown; an Evade that refuses a hit which would have
## landed is a Perfect Evade (double fire rate and one Combo step). Bound on
## keyboard, mouse, gamepad and touch, and explained by the How to Play guide.

const TICK: float = 1.0 / 60.0
## Up on the play plane (x right, y up), unlike Vector2.UP's screen y.
const STICK_UP: Vector2 = Vector2(0.0, 1.0)

var _bus: EventBus
var _mech: PlayerMech
var _input: PlayerInput
var _link: PlayerBusLink
var _target: PlayerTarget
var _ledger: RunLedger
var _hits: int = 0
var _evades: Array[Vector3] = []
var _dodges: int = 0
var _perfect: Array[float] = []
var _shots: int = 0
var _grazes: int = 0
var _timer_full: int = 0


func before_test() -> void:
	_hits = 0
	_evades.clear()
	_dodges = 0
	_perfect.clear()
	_shots = 0
	_grazes = 0
	_timer_full = 0
	_bus = EventBus.new()
	_mech = PlayerMech.new()
	_mech.tuning.shot_spread = 0.0
	add_child(_mech)
	_input = PlayerInput.new()
	add_child(_input)
	_link = PlayerBusLink.new()
	add_child(_link)
	_link.link(_bus, _mech, _input)
	_target = PlayerTarget.new(_bus, _mech)
	_ledger = RunLedger.new(_bus)
	(
		Subscriptions
		. require_ok(
			"test_evade",
			[
				_bus.player.player_hit.connect(_on_hit),
				_bus.player.evade_started.connect(_on_evade),
				_bus.player.hit_evaded.connect(_on_dodge),
				_bus.player.perfect_evade.connect(_on_perfect),
				_mech.fired.connect(_on_fired),
				_bus.run.graze_scored.connect(_on_graze_scored),
				_bus.run.combo_timer_changed.connect(_on_combo_timer_changed),
			]
		)
	)
	_bus.flow.announce_game_state_changed(GameState.Phase.TITLE, GameState.Phase.SKIRMISH)
	_ledger.start_run()


func after_test() -> void:
	_link.free()
	_input.free()
	_mech.free()
	_bus.free()


func _on_hit(_source: DamageSource.Source, _position: Vector3, _attack_damage: int) -> void:
	_hits += 1


func _on_evade(_position: Vector3, direction: Vector3) -> void:
	_evades.append(direction)


func _on_dodge(_source: DamageSource.Source, _position: Vector3) -> void:
	_dodges += 1


func _on_perfect(_position: Vector3, overdrive: float) -> void:
	_perfect.append(overdrive)


func _on_fired(_origin: Vector3, _direction: Vector3) -> void:
	_shots += 1


func _on_graze_scored(_points: int, _position: Vector3) -> void:
	_grazes += 1


## Counts the combo timer refilled to its full window (the HUD bar fills).
func _on_combo_timer_changed(seconds_left: float, window: float) -> void:
	if is_equal_approx(seconds_left, window):
		_timer_full += 1


func _intent(move: Vector2, evade: bool, firing: bool = false) -> PilotIntent:
	var intent: PilotIntent = PilotIntent.new()
	intent.move = move
	intent.evade = evade
	if firing:
		intent.aim = Vector2.RIGHT
		intent.firing = true
	return intent


## Fly `seconds` under `move` (no new Evade), ticking the ledger as main.gd does.
func _fly(seconds: float, move: Vector2 = Vector2.ZERO, firing: bool = false) -> void:
	var left: float = seconds
	while left > 1e-6:
		_ledger.tick(TICK)
		_mech.tick(TICK, _intent(move, false, firing))
		left -= TICK


func _strike(source: DamageSource.Source = DamageSource.Source.ENEMY_BULLET) -> bool:
	return _target.strike(source, 0, Vector3.LEFT)


## A shot kill, as the enemy field reports one: it starts (or extends) the Combo.
func _kill() -> void:
	_bus.enemy.announce_enemy_destroyed(
		1, EnemyKind.Kind.FIGHTER, Vector3.ZERO, DestroyCause.Cause.SHOT
	)


func test_evade_is_invulnerable_and_moves() -> void:
	# With the stick up: the burst goes up, far faster than flying there.
	_mech.position = Vector3.ZERO
	_mech.velocity = Vector3.ZERO
	_mech.tick(TICK, _intent(STICK_UP, true))
	var started: bool = _mech.is_evading()
	var refused: bool = not _strike()
	var armor_kept: int = _ledger.armor()
	_fly(RunRules.EVADE_WINDOW * 0.5, STICK_UP)
	var still_refused: bool = not _strike()
	_fly(RunRules.EVADE_WINDOW)
	var climbed: float = _mech.position.y
	var sideways: float = absf(_mech.position.x)
	var ended: bool = not _mech.is_evading()
	# A plain flight up for the same time covers much less.
	var plain: PlayerMech = PlayerMech.new()
	plain.velocity = Vector3.ZERO
	for _i: int in roundi(RunRules.EVADE_WINDOW * 1.5 / TICK) + 1:
		plain.tick(TICK, _intent(STICK_UP, false))
	var plain_climb: float = plain.position.y
	plain.free()
	# With no stick: along the facing (left here).
	_fly(RunRules.EVADE_COOLDOWN)
	_mech.facing = -1.0
	_mech.velocity = Vector3.ZERO
	var from_x: float = _mech.position.x
	_mech.tick(TICK, _intent(Vector2.ZERO, true))
	_fly(RunRules.EVADE_WINDOW)
	var went_left: float = from_x - _mech.position.x
	# Once the window is over, hits land again through the one hit path.
	_fly(RunRules.EVADE_COOLDOWN)
	var landed: bool = _strike()
	var _started: GdUnitAssert = assert_bool(started).is_true()
	var _refused: GdUnitAssert = assert_bool(refused and still_refused).is_true()
	var _no_damage: GdUnitAssert = assert_int(armor_kept).is_equal(RunRules.MAX_ARMOR)
	var _up: GdUnitAssert = assert_float(climbed).is_greater(plain_climb * 1.25)
	var _straight: GdUnitAssert = assert_float(sideways).is_less(0.01)
	var _ended: GdUnitAssert = assert_bool(ended).is_true()
	var _facing: GdUnitAssert = assert_float(went_left).is_greater(2.0)
	var _directions: GdUnitAssert = assert_array(_evades).is_equal([Vector3.UP, Vector3.LEFT])
	var _lands_after: GdUnitAssert = assert_bool(landed).is_true()
	var _one_hit_reported: GdUnitAssert = assert_int(_hits).is_equal(1)


func test_evade_respects_cooldown() -> void:
	_mech.tick(TICK, _intent(Vector2.RIGHT, true))
	var full: float = _mech.evade_cooldown_ratio()
	_fly(RunRules.EVADE_WINDOW + TICK)
	_mech.tick(TICK, _intent(Vector2.RIGHT, true))
	var refused_early: bool = not _mech.is_evading()
	_fly(RunRules.EVADE_COOLDOWN * 0.5)
	var half: float = _mech.evade_cooldown_ratio()
	_fly(RunRules.EVADE_COOLDOWN)
	var recharged: float = _mech.evade_cooldown_ratio()
	_mech.tick(TICK, _intent(Vector2.RIGHT, true))
	var again: bool = _mech.is_evading()
	var _counted: GdUnitAssert = assert_int(_evades.size()).is_equal(2)
	var _blocked: GdUnitAssert = assert_bool(refused_early).is_true()
	var _full: GdUnitAssert = assert_float(full).is_equal_approx(1.0, 0.02)
	var _draining: GdUnitAssert = assert_float(half).is_between(0.05, 0.6)
	var _ready: GdUnitAssert = assert_float(recharged).is_equal(0.0)
	var _again: GdUnitAssert = assert_bool(again).is_true()


func test_perfect_evade_rewards_fire_rate_and_combo() -> void:
	var interval: float = _mech.fire_interval()
	# A kill starts the Combo; then Evade, and two bullets and a ram inside the
	# window: all refused, one Perfect Evade, one Combo step.
	_kill()
	_mech.tick(TICK, _intent(Vector2.RIGHT, true))
	var dodged: bool = not _strike()
	var dodged_again: bool = not _strike()
	var rammed: bool = not _strike(DamageSource.Source.ENEMY_COLLISION)
	var multiplier: int = _ledger.multiplier()
	var fast: float = _mech.fire_interval()
	# Fire for half a second under the overdrive, then half a second without it.
	_fly(0.5, Vector2.ZERO, true)
	var overdriven_shots: int = _shots
	_fly(RunRules.PERFECT_EVADE_OVERDRIVE)
	var back: float = _mech.fire_interval()
	_shots = 0
	_fly(0.5, Vector2.ZERO, true)
	var normal_shots: int = _shots
	# An Evade with nothing to dodge earns nothing.
	_fly(RunRules.COMBO_WINDOW + RunRules.EVADE_COOLDOWN)
	_mech.tick(TICK, _intent(Vector2.RIGHT, true))
	_fly(RunRules.EVADE_WINDOW + TICK)
	# One report per source: the bullet and the ram.
	var _per_source: GdUnitAssert = assert_int(_dodges).is_equal(2)
	var _dodged: GdUnitAssert = assert_bool(dodged and dodged_again and rammed).is_true()
	var _perfect_once: GdUnitAssert = assert_array(_perfect).is_equal(
		[RunRules.PERFECT_EVADE_OVERDRIVE]
	)
	var _combo: GdUnitAssert = assert_int(multiplier).is_equal(
		1 + RunRules.PERFECT_EVADE_COMBO_STEPS
	)
	var _double: GdUnitAssert = assert_float(fast).is_equal_approx(
		interval / RunRules.OVERDRIVE_FIRE_RATE, 1e-6
	)
	var _restored: GdUnitAssert = assert_float(back).is_equal_approx(interval, 1e-6)
	var _faster: GdUnitAssert = assert_int(overdriven_shots).is_greater_equal(normal_shots + 4)
	var _no_hit: GdUnitAssert = assert_int(_hits).is_equal(0)
	var _no_damage: GdUnitAssert = assert_int(_ledger.armor()).is_equal(RunRules.MAX_ARMOR)


func test_evade_bound_on_every_device() -> void:
	var shift: InputEventKey = InputEventKey.new()
	shift.physical_keycode = KEY_SHIFT
	shift.pressed = true
	var right_click: InputEventMouseButton = InputEventMouseButton.new()
	right_click.button_index = MOUSE_BUTTON_RIGHT
	right_click.pressed = true
	var pad_events: Array[InputEvent] = []
	for button: JoyButton in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
		var pad: InputEventJoypadButton = InputEventJoypadButton.new()
		pad.button_index = button
		pad.pressed = true
		pad.device = 2
		pad_events.append(pad)
	var unbound: Array[String] = []
	var not_evaded: Array[String] = []
	for ev: InputEvent in [shift, right_click, pad_events[0], pad_events[1]]:
		if not InputMap.event_is_action(ev, InputBindings.EVADE, true):
			unbound.append(ev.as_text())
		_input.handle_event(ev, 0.0)
		if not _input.read_intent().evade:
			not_evaded.append(ev.as_text())
	# A press is read once: holding never repeats it.
	_input.handle_event(shift, 0.0)
	var first: bool = _input.read_intent().evade
	var repeated: bool = _input.read_intent().evade
	# A press before a change of Game State (a Pause) never dodges after it.
	_input.handle_event(shift, 0.0)
	_bus.flow.announce_game_state_changed(GameState.Phase.SKIRMISH, GameState.Phase.PAUSED)
	var after_pause: bool = _input.read_intent().evade
	# Touch: a press on the Evade button dodges at once, on the press.
	var touch: TouchHarness = TouchHarness.new()
	add_child(touch.holder)
	touch.settle()
	touch.start()
	touch.controls.watch_evade(touch.mech)
	var button: Rect2 = touch.controls.evade_button_rect()
	var shown: bool = touch.controls.is_evade_button_shown()
	touch.press(0, button.get_center())
	touch.fly(TouchHarness.TICK)
	var touch_evaded: bool = touch.mech.is_evading()
	touch.drag(0, button.get_center() + Vector2(-200.0, 0.0))
	touch.release(0, button.get_center() + Vector2(-200.0, 0.0))
	var no_shot: bool = touch.shots.is_empty()
	var clear_of_pause: bool = not button.intersects(
		touch.controls.pause_button_rect().grow(TouchControls.PAUSE_GUARD)
	)
	var clear_of_thumbs: bool = not button.intersects(touch.controls.aim_zone_rect())
	var on_screen: bool = Rect2(Vector2.ZERO, touch.controls.size).encloses(button)
	touch.dispose()
	# The guide: a page that explains Evade and the Perfect Evade, and every
	# device's controls list it.
	var page: GuidePages.Topic = GuidePages.Topic.EVADING
	var body: String = GuidePages.BODIES[page]
	var glyphs: Array[String] = []
	for device: InputDevice.Kind in [
		InputDevice.Kind.KEYBOARD,
		InputDevice.Kind.KEYBOARD_MOUSE,
		InputDevice.Kind.GAMEPAD,
		InputDevice.Kind.TOUCH,
	]:
		for segment: InputGlyphs.Segment in InputGlyphs.every_control(device):
			if segment.words == "evade":
				glyphs.append(segment.glyph)
	var _bound: GdUnitAssert = assert_array(unbound).is_empty()
	var _read: GdUnitAssert = assert_array(not_evaded).is_empty()
	var _once: GdUnitAssert = assert_bool(first and not repeated).is_true()
	var _dropped: GdUnitAssert = assert_bool(after_pause).is_false()
	var _button: GdUnitAssert = assert_bool(shown and touch_evaded and no_shot).is_true()
	var _placed: GdUnitAssert = (
		assert_bool(clear_of_pause and clear_of_thumbs and on_screen).is_true()
	)
	var _titled: GdUnitAssert = assert_str(GuidePages.TITLES[page]).contains("EVADE")
	var _cooldown: GdUnitAssert = assert_str(body).contains(
		"%d second" % int(RunRules.EVADE_COOLDOWN)
	)
	var _perfect_rule: GdUnitAssert = assert_str(body).contains("Perfect Evade")
	var _overdrive: GdUnitAssert = assert_str(body).contains(
		"fire rate for %d second" % int(RunRules.PERFECT_EVADE_OVERDRIVE)
	)
	var _combo_step: GdUnitAssert = assert_str(body).contains(
		"+%d to a live Combo" % RunRules.PERFECT_EVADE_COMBO_STEPS
	)
	var _every_device: GdUnitAssert = assert_array(glyphs).is_equal(
		["Shift", "Right click", "LB/RB", "EVADE"]
	)


func test_evade_press_just_before_ready_is_kept() -> void:
	_mech.tick(TICK, _intent(Vector2.RIGHT, true))
	_fly(RunRules.EVADE_COOLDOWN - _mech.tuning.evade_buffer * 0.5)
	_mech.tick(TICK, _intent(Vector2.RIGHT, true))
	var early: bool = _mech.is_evading()
	_fly(_mech.tuning.evade_buffer)
	var _not_yet: GdUnitAssert = assert_bool(early).is_false()
	var _kept: GdUnitAssert = assert_int(_evades.size()).is_equal(2)


## The ram loop of PR #156's review: Evade into an enemy (or a boss hull) once
## a second. Every ram is refused, but none is a Perfect Evade: no Combo, no
## overdrive.
func test_ram_loop_earns_no_perfect_evade() -> void:
	var max_overdrive: float = 0.0
	var landed: int = 0
	for _i: int in 10:
		_mech.tick(TICK, _intent(Vector2.RIGHT, true))
		if _strike(DamageSource.Source.ENEMY_COLLISION):
			landed += 1
		# Read at once: a Perfect Evade's overdrive would be running now.
		max_overdrive = maxf(max_overdrive, _mech.overdrive_ratio())
		_fly(RunRules.EVADE_COOLDOWN)
	var _all_refused: GdUnitAssert = assert_int(landed).is_equal(0)
	var _ten: GdUnitAssert = assert_int(_evades.size()).is_equal(10)
	var _rams_reported: GdUnitAssert = assert_int(_dodges).is_equal(10)
	var _no_perfect: GdUnitAssert = assert_array(_perfect).is_empty()
	var _no_combo: GdUnitAssert = assert_int(_ledger.multiplier()).is_equal(1)
	var _no_overdrive: GdUnitAssert = assert_float(max_overdrive).is_equal(0.0)
	var _no_hit: GdUnitAssert = assert_int(_hits).is_equal(0)
	var _no_damage: GdUnitAssert = assert_int(_ledger.armor()).is_equal(RunRules.MAX_ARMOR)


## A dodged bullet is still a Perfect Evade. With no Combo running it starts one
## at x1, as a kill would (no Combo from nothing), so the next kill is x2.
func test_dodged_bullet_earns_perfect_evade() -> void:
	_mech.tick(TICK, _intent(Vector2.RIGHT, true))
	var refills_before: int = _timer_full
	var refused: bool = not _strike(DamageSource.Source.ENEMY_BULLET)
	var refilled: int = _timer_full - refills_before
	var after_dodge: int = _ledger.multiplier()
	var overdriven: bool = _mech.overdrive_ratio() > 0.0
	_kill()
	var after_kill: int = _ledger.multiplier()
	var _refused: GdUnitAssert = assert_bool(refused).is_true()
	var _earned: GdUnitAssert = assert_array(_perfect).is_equal([RunRules.PERFECT_EVADE_OVERDRIVE])
	var _starts_at_one: GdUnitAssert = assert_int(after_dodge).is_equal(1)
	# Through _refill_combo(): the HUD's combo timer bar fills at once.
	var _bar_refilled: GdUnitAssert = assert_int(refilled).is_equal(1)
	var _overdrive: GdUnitAssert = assert_bool(overdriven).is_true()
	var _chains: GdUnitAssert = assert_int(after_kill).is_equal(2)
	var _no_hit: GdUnitAssert = assert_int(_hits).is_equal(0)


## One Evade earns at most one Perfect Evade, however many attacks it dodges:
## a bullet and a missile inside the same window pay once.
func test_one_perfect_evade_per_evade() -> void:
	_kill()
	_mech.tick(TICK, _intent(Vector2.RIGHT, true))
	var bullet_refused: bool = not _strike(DamageSource.Source.ENEMY_BULLET)
	var missile_refused: bool = not _strike(DamageSource.Source.MISSILE)
	var multiplier: int = _ledger.multiplier()
	var _both_refused: GdUnitAssert = assert_bool(bullet_refused and missile_refused).is_true()
	var _both_reported: GdUnitAssert = assert_int(_dodges).is_equal(2)
	var _once: GdUnitAssert = assert_array(_perfect).is_equal([RunRules.PERFECT_EVADE_OVERDRIVE])
	var _one_step: GdUnitAssert = assert_int(multiplier).is_equal(
		1 + RunRules.PERFECT_EVADE_COMBO_STEPS
	)


## The double fire never outlasts the Evade cooldown, so a Perfect Evade can't
## chain off its own overdrive: it has ended by the time the next Evade is ready.
func test_overdrive_ends_before_the_next_evade() -> void:
	_mech.tick(TICK, _intent(Vector2.RIGHT, true))
	var _dodged: bool = _strike(DamageSource.Source.ENEMY_BULLET)
	var started: float = _mech.overdrive_ratio()
	while _mech.evade_cooldown_ratio() > 0.0:
		_fly(TICK)
	var at_ready: float = _mech.overdrive_ratio()
	var _pinned: GdUnitAssert = assert_float(RunRules.PERFECT_EVADE_OVERDRIVE).is_less_equal(
		RunRules.EVADE_COOLDOWN
	)
	var _started: GdUnitAssert = assert_float(started).is_greater(0.0)
	var _ended: GdUnitAssert = assert_float(at_ready).is_equal(0.0)


## Grazes and Evade (#144 with #107, #159 item 4): grazes still score while
## evading, but one shot pays once. A bullet flown into the evading mech is a
## Perfect Evade and never also a graze; a bullet that skims past it during
## the same Evade is a graze. The shots fly through the real EnemyShotPool,
## whose near misses the enemy field reports as player.graze_reported.
func test_evade_shot_pays_once_and_grazes_still_score() -> void:
	var pool: EnemyShotPool = EnemyShotPool.new()
	add_child(pool)
	Subscriptions.require_ok(
		"test_evade grazes", [pool.shot_grazed.connect(_bus.player.announce_graze_reported)]
	)
	var radius: float = 0.2
	var spec: ShotSpec = ShotSpec.new(
		ShotSpec.Style.BULLET, DamageSource.Source.ENEMY_BULLET, 20.0, 0.0, 2.0, radius
	)
	_mech.tick(TICK, _intent(Vector2.ZERO, true))
	var at: Vector3 = _mech.position
	# Straight at the mech: refused by the Evade, a Perfect Evade, no graze.
	var _straight: EnemyShot = pool.fire(
		spec, at + Vector3(-6.0, 0.0, 0.0), Vector3.RIGHT, 1.0, Vector3.ZERO
	)
	for _i: int in 30:
		pool.step(TICK, _target)
	var perfect_after_hit: int = _perfect.size()
	var grazes_after_hit: int = _grazes
	# Skimming past inside the graze band, still in the same Evade: a graze.
	var skim: float = _mech.contact_radius() + radius + RunRules.GRAZE_RADIUS * 0.5
	var _past: EnemyShot = pool.fire(
		spec, at + Vector3(-6.0, skim, 0.0), Vector3.RIGHT, 1.0, Vector3.ZERO
	)
	for _i: int in 60:
		pool.step(TICK, _target)
	var still_evading: bool = _mech.is_evading()
	pool.free()
	var _evading: GdUnitAssert = assert_bool(still_evading).is_true()
	var _perfect_once: GdUnitAssert = assert_int(perfect_after_hit).is_equal(1)
	var _not_also_graze: GdUnitAssert = assert_int(grazes_after_hit).is_equal(0)
	var _graze_scores: GdUnitAssert = assert_int(_grazes).is_equal(1)
	var _one_perfect: GdUnitAssert = assert_int(_perfect.size()).is_equal(1)
	var _no_hit: GdUnitAssert = assert_int(_hits).is_equal(0)


## Evade's bindings never double as a menu, pause or console control (#160): an
## Evade press is not Confirm, Back or Pause on any screen (so a dodge mashed
## as the Run ends can't act on Game Over, which also drops held input), not a
## Developer console command key (1 to 9, the keypad's digits) and not the
## console's toggle (backquote, gamepad Back).
func test_evade_bindings_stay_clear_of_menus_and_console() -> void:
	var collisions: Array[String] = []
	for ev: InputEvent in InputMap.action_get_events(InputBindings.EVADE):
		var press: InputEvent = ev.duplicate() as InputEvent
		if press is InputEventKey:
			(press as InputEventKey).pressed = true
			var code: Key = (press as InputEventKey).physical_keycode
			if (
				DevConsole.COMMAND_KEYS.has(code)
				or DevConsole.KEYPAD_KEYS.has(code)
				or code == DevConsole.TOGGLE_KEY
			):
				collisions.append("console key %s" % press.as_text())
		elif press is InputEventMouseButton:
			(press as InputEventMouseButton).pressed = true
		elif press is InputEventJoypadButton:
			(press as InputEventJoypadButton).pressed = true
			if (press as InputEventJoypadButton).button_index == DevConsole.TOGGLE_PAD_BUTTON:
				collisions.append("console pad toggle %s" % press.as_text())
		if UiInput.is_accept(press) or UiInput.is_cancel(press) or UiInput.is_pause(press):
			collisions.append("menu control %s" % press.as_text())
		for action: StringName in [InputBindings.FIRE, InputBindings.PAUSE]:
			if InputMap.event_is_action(press, action, true):
				collisions.append("%s also %s" % [press.as_text(), action])
	var bindings: int = InputMap.action_get_events(InputBindings.EVADE).size()
	var _bound: GdUnitAssert = assert_int(bindings).is_equal(4)
	var _clear: GdUnitAssert = assert_array(collisions).is_empty()
