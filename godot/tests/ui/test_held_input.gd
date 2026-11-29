extends GdUnitTestSuite
## #149: input held from flight never skips the end of a Run. Game Over (its
## tally), the initials and the Scoreboard ignore every key, button, stick and
## finger that was already down when they appeared, and any press in their
## first UiInput.HELD_INPUT_GUARD seconds; a fresh press after that acts.
## Every event goes through a real viewport (push_input: _input, the GUI and
## its focused button, then _unhandled_input), as the engine delivers it.


## A clock the suite moves on itself.
class ManualClock:
	extends UiClock
	var seconds: float = 100.0

	func now() -> float:
		return seconds


## Comfortably inside, and past, the guard time.
const EARLY: float = UiInput.HELD_INPUT_GUARD * 0.5
const LATE: float = UiInput.HELD_INPUT_GUARD + 0.1

var _h: UiHarness
var _viewport: SubViewport
var _clock: ManualClock
var _runs_started: int = 0


func before_test() -> void:
	InputBindings.install()
	# Full motion, so the Game Over tally counts up and can be skipped.
	_h = UiHarness.new(UiHarness.LANDSCAPE, false)
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(UiHarness.LANDSCAPE)
	_viewport.gui_disable_input = false
	_h.host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_viewport.add_child(_h.host)
	add_child(_viewport)
	_clock = ManualClock.new()
	for screen: UiScreen in _h.ui.screens():
		screen.input_guard().use_clock(_clock)
	_runs_started = 0
	var _ok: GdUnitAssert = assert_int(_h.bus.run.run_started.connect(_on_run_started)).is_equal(OK)


func after_test() -> void:
	_h.dispose()
	_viewport.free()


func _on_run_started(_level_number: int) -> void:
	_runs_started += 1


func _key(code: Key, pressed: bool = true, echo: bool = false) -> InputEventKey:
	var key: InputEventKey = InputEventKey.new()
	key.keycode = code
	key.physical_keycode = code
	key.pressed = pressed
	key.echo = echo
	return key


func _pad(button: JoyButton, pressed: bool = true) -> InputEventJoypadButton:
	var pad: InputEventJoypadButton = InputEventJoypadButton.new()
	pad.button_index = button
	pad.pressed = pressed
	return pad


func _stick(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var motion: InputEventJoypadMotion = InputEventJoypadMotion.new()
	motion.axis = axis
	motion.axis_value = value
	return motion


func _push(events: Array[InputEvent]) -> void:
	for event: InputEvent in events:
		_viewport.push_input(event)
	await await_idle_frame()


## A finger `finger` down or up at `at`, followed by the mouse event Godot
## emulates from it (emulate_mouse_from_touch, on by default).
func _finger(finger: int, at: Vector2, pressed: bool) -> Array[InputEvent]:
	var touch: InputEventScreenTouch = InputEventScreenTouch.new()
	touch.index = finger
	touch.pressed = pressed
	touch.position = at
	var click: InputEventMouseButton = InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = pressed
	click.position = at
	click.global_position = at
	click.device = InputEvent.DEVICE_ID_EMULATION
	return [touch, click]


## A finger `finger` dragged to `at`, with its emulated mouse motion.
func _drag(finger: int, at: Vector2) -> Array[InputEvent]:
	var drag: InputEventScreenDrag = InputEventScreenDrag.new()
	drag.index = finger
	drag.position = at
	var motion: InputEventMouseMotion = InputEventMouseMotion.new()
	motion.position = at
	motion.global_position = at
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion.device = InputEvent.DEVICE_ID_EMULATION
	return [drag, motion]


func _state() -> String:
	return GameState.Phase.keys()[_h.run.machine.state()]


## Plays into a Run, so the next Game Over places on the Scoreboard.
func _into_flight() -> void:
	_h.reach_title()
	_h.bus.flow.announce_play_requested()
	_h.run.reach_skirmish()


func test_held_input_does_not_skip_run_end() -> void:
	_into_flight()
	# Flight: fire (Space), an aim arrow, gamepad A and the left stick all held.
	await _push([_key(KEY_SPACE), _key(KEY_UP), _pad(JOY_BUTTON_A), _stick(JOY_AXIS_LEFT_Y, 1.0)])
	_h.reach_game_over(3)
	var game_over: RunEndScreen = _h.screen(&"GameOver") as RunEndScreen
	var held: Array[InputEvent] = [
		_key(KEY_SPACE, true, true),
		_key(KEY_UP, true, true),
		_stick(JOY_AXIS_LEFT_Y, 1.0),
	]
	# The held inputs repeat into Game Over: the tally keeps counting.
	_clock.seconds += LATE
	await _push(held)
	var tally_counting: bool = not game_over.tally().is_finished()
	# A fresh press after the guard time skips the tally; the initials appear.
	await _push([_key(KEY_ENTER), _key(KEY_ENTER, false)])
	var tally_skipped: bool = game_over.tally().is_finished()
	var asking: bool = game_over.is_asking_initials()
	# Still held, the inputs neither change a letter nor submit; nor does a
	# press made in the guard time after the initials appeared.
	_clock.seconds += EARLY
	await _push(held)
	await _push([_key(KEY_SPACE, false), _pad(JOY_BUTTON_A, false), _key(KEY_ENTER)])
	await _push([_key(KEY_ENTER, false), _pad(JOY_BUTTON_A), _pad(JOY_BUTTON_A, false)])
	var letters_kept: String = game_over.picker().initials()
	var still_asking: bool = game_over.is_asking_initials()
	# Past the guard time, fresh presses work, and a key pressed here repeats
	# (Down, then its repeat: two letters on).
	_clock.seconds += LATE
	await _push([_key(KEY_DOWN), _key(KEY_DOWN, true, true), _key(KEY_DOWN, false)])
	var typed: String = game_over.picker().initials()
	await _push([_key(KEY_ENTER)])
	var submitted: String = _state()
	# The Enter that submitted is still held on the Scoreboard: it repeats and
	# lets go without pressing Play, and a quick fresh press does nothing.
	await _push([_key(KEY_ENTER, true, true), _key(KEY_ENTER, false)])
	_clock.seconds += EARLY
	await _push([_pad(JOY_BUTTON_A), _pad(JOY_BUTTON_A, false)])
	var stayed: String = _state()
	var runs_while_held: int = _runs_started
	_clock.seconds += LATE
	await _push([_pad(JOY_BUTTON_A), _pad(JOY_BUTTON_A, false)])
	var _counting: GdUnitAssert = assert_bool(tally_counting).is_true()
	var _skipped: GdUnitAssert = assert_bool(tally_skipped).is_true()
	var _asked: GdUnitAssert = assert_bool(asking).is_true()
	var _kept: GdUnitAssert = assert_str(letters_kept).is_equal("AAA")
	var _still: GdUnitAssert = assert_bool(still_asking).is_true()
	var _typed: GdUnitAssert = assert_str(typed).is_equal("CAA")
	var _board: GdUnitAssert = assert_str(submitted).is_equal("SCOREBOARD")
	var _saved: GdUnitAssert = assert_str(_h.scoreboard.entries()[0].initials).is_equal("CAA")
	var _stayed: GdUnitAssert = assert_str(stayed).is_equal("SCOREBOARD")
	var _one_run: GdUnitAssert = assert_int(runs_while_held).is_equal(1)
	var _played: GdUnitAssert = assert_int(_runs_started).is_equal(2)
	var _intro: GdUnitAssert = assert_str(_state()).is_equal("LEVEL_INTRO")


func test_held_touch_does_not_skip_run_end() -> void:
	_into_flight()
	# Flight: a finger on the move stick.
	await _push(_finger(0, Vector2(200.0, 400.0), true))
	_h.reach_game_over(3)
	var game_over: RunEndScreen = _h.screen(&"GameOver") as RunEndScreen
	_clock.seconds += LATE
	# The finger slides over the screen: the tally keeps counting.
	await _push(_drag(0, Vector2(500.0, 300.0)))
	var tally_counting: bool = not game_over.tally().is_finished()
	game_over.tally().finish()
	var buttons: Array[BaseButton] = game_over.picker().buttons()
	var ok: BaseButton = buttons[buttons.size() - 1]
	await await_idle_frame()
	var on_ok: Vector2 = ok.get_global_rect().get_center()
	# Still down, it slides onto OK and lifts there: nothing is submitted, nor
	# by a fresh tap in the guard time after the initials appeared.
	await _push(_drag(0, on_ok))
	await _push(_finger(0, on_ok, false))
	_clock.seconds += EARLY
	await _push(_finger(1, on_ok, true))
	await _push(_finger(1, on_ok, false))
	var still_asking: bool = game_over.is_asking_initials()
	# A finger put down now stays down into the Scoreboard.
	_clock.seconds += LATE
	await _push(_finger(2, Vector2(10.0, 10.0), true))
	await _push(_finger(1, on_ok, true))
	await _push(_finger(1, on_ok, false))
	var submitted: String = _state()
	var board: ScoreboardScreen = _h.screen(&"Scoreboard") as ScoreboardScreen
	await await_idle_frame()
	var on_play: Vector2 = (board.default_focus() as Button).get_global_rect().get_center()
	await _push(_drag(2, on_play))
	await _push(_finger(2, on_play, false))
	_clock.seconds += EARLY
	await _push(_finger(3, on_play, true))
	await _push(_finger(3, on_play, false))
	var stayed: String = _state()
	_clock.seconds += LATE
	await _push(_finger(3, on_play, true))
	await _push(_finger(3, on_play, false))
	var _counting: GdUnitAssert = assert_bool(tally_counting).is_true()
	var _still: GdUnitAssert = assert_bool(still_asking).is_true()
	var _board: GdUnitAssert = assert_str(submitted).is_equal("SCOREBOARD")
	var _stayed: GdUnitAssert = assert_str(stayed).is_equal("SCOREBOARD")
	var _played: GdUnitAssert = assert_int(_runs_started).is_equal(2)


## Level Clear: a press in the guard time after it appears does not skip the
## tally, and the guard starts again when Continue appears, so the press that
## skipped the tally, still held or pressed again at once, does not continue.
func test_level_clear_guards_and_rearms_on_continue() -> void:
	_into_flight()
	await _push([_key(KEY_SPACE)])
	_h.run.fill_gauge()
	_h.run.advance(RunRules.BOSS_WARNING_DURATION + RunHarness.STEP)
	_h.run.defeat_boss()
	var clear: LevelClearScreen = _h.screen(&"LevelClear") as LevelClearScreen
	var shown: String = _state()
	_clock.seconds += EARLY
	await _push([_key(KEY_ENTER), _key(KEY_ENTER, false), _key(KEY_SPACE, true, true)])
	var counting_early: bool = not clear.tally().is_finished()
	_clock.seconds += LATE
	await _push([_key(KEY_ENTER), _key(KEY_ENTER, false)])
	var skipped: bool = clear.tally().is_finished()
	var continue_shown: bool = clear.continue_button().visible
	_clock.seconds += EARLY
	await _push([_key(KEY_SPACE, true, true), _key(KEY_ENTER), _key(KEY_ENTER, false)])
	var stayed: String = _state()
	_clock.seconds += LATE
	await _push([_key(KEY_ENTER), _key(KEY_ENTER, false)])
	var _shown: GdUnitAssert = assert_str(shown).is_equal("LEVEL_CLEAR")
	var _counting: GdUnitAssert = assert_bool(counting_early).is_true()
	var _skipped: GdUnitAssert = assert_bool(skipped).is_true()
	var _continue: GdUnitAssert = assert_bool(continue_shown).is_true()
	var _stayed: GdUnitAssert = assert_str(stayed).is_equal("LEVEL_CLEAR")
	var _next: GdUnitAssert = assert_str(_state()).is_equal("LEVEL_INTRO")


## Game Over without a place: the guard starts again when the buttons appear,
## so a press right after the one that skipped the tally does not play again.
func test_game_over_rearms_when_buttons_appear() -> void:
	_into_flight()
	_h.reach_game_over(0)
	var game_over: RunEndScreen = _h.screen(&"GameOver") as RunEndScreen
	_clock.seconds += LATE
	await _push([_key(KEY_ENTER), _key(KEY_ENTER, false)])
	var buttons_shown: bool = game_over.play_again_button().is_visible_in_tree()
	var focused: bool = game_over.play_again_button().has_focus()
	_clock.seconds += EARLY
	await _push([_key(KEY_ENTER), _key(KEY_ENTER, false)])
	await _push([_pad(JOY_BUTTON_A), _pad(JOY_BUTTON_A, false)])
	var stayed: String = _state()
	var runs_early: int = _runs_started
	_clock.seconds += LATE
	await _push([_key(KEY_ENTER), _key(KEY_ENTER, false)])
	var _shown: GdUnitAssert = assert_bool(buttons_shown).is_true()
	var _focus: GdUnitAssert = assert_bool(focused).is_true()
	var _stayed: GdUnitAssert = assert_str(stayed).is_equal("GAME_OVER")
	var _one_run: GdUnitAssert = assert_int(runs_early).is_equal(1)
	var _played: GdUnitAssert = assert_int(_runs_started).is_equal(2)
