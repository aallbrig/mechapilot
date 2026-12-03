extends GdUnitTestSuite
## Screen transitions (#193): the Level start reveal, the Level Clear sweep,
## the boss's letterbox cut and the Game Over iris.

const STEP: float = 1.0 / 60.0
## The shortest Level Intro card a Level may have (schemas/level.schema.json).
const SHORTEST_INTRO: float = 0.5

var _bus: EventBus
var _transition: ScreenTransition


func before_test() -> void:
	_bus = EventBus.new()
	_transition = ScreenTransition.new()
	add_child(_transition)
	_transition.bind(_bus)


func after_test() -> void:
	_transition.free()
	_bus.free()


func _advance(seconds: float) -> void:
	var left: float = seconds
	while left > 0.0:
		_transition.advance(STEP)
		left -= STEP


## The cover at each step until the transition ends, plus a little after.
func _covers(seconds: float) -> Array[float]:
	var out: Array[float] = []
	var left: float = seconds
	while left > 0.0:
		out.append(_transition.cover())
		_transition.advance(STEP)
		left -= STEP
	return out


func _reduce_motion() -> void:
	var settings: GameSettings = GameSettings.new()
	settings.reduced_motion = true
	_bus.profile.announce_settings_changed(settings)


func test_level_start_reveals_with_hex_panels_inside_the_intro() -> void:
	_bus.run.announce_level_intro_started(1, "Dawn Patrol", "Fill the Boss Gauge", SHORTEST_INTRO)
	var pattern: ScreenTransition.Pattern = _transition.pattern()
	var first: float = _transition.cover()
	var length: float = _transition.duration()
	var covers: Array[float] = _covers(SHORTEST_INTRO)
	var _hex: GdUnitAssert = assert_int(pattern).is_equal(ScreenTransition.Pattern.HEX_PANELS)
	var _covered: GdUnitAssert = assert_float(first).is_equal(1.0)
	var _short: GdUnitAssert = assert_float(length).is_less_equal(ScreenTransition.MAX_DURATION)
	var _inside: GdUnitAssert = assert_float(length).is_less(SHORTEST_INTRO)
	var _clear: GdUnitAssert = assert_float(covers.back()).is_equal(0.0)
	var _idle: GdUnitAssert = assert_bool(_transition.drawing()).is_false()


func test_level_clear_sweeps_blades_across_and_away() -> void:
	_bus.flow.announce_game_state_changed(GameState.Phase.BOSS_FIGHT, GameState.Phase.LEVEL_CLEAR)
	var pattern: ScreenTransition.Pattern = _transition.pattern()
	var length: float = _transition.duration()
	var covers: Array[float] = _covers(1.0)
	var _blades: GdUnitAssert = assert_int(pattern).is_equal(ScreenTransition.Pattern.BLADES)
	var _starts_clear: GdUnitAssert = assert_float(covers[0]).is_equal(0.0)
	var _covers_fully: GdUnitAssert = assert_float(covers.max()).is_equal(1.0)
	var _short: GdUnitAssert = assert_float(length).is_less_equal(ScreenTransition.MAX_DURATION)
	var _ends_clear: GdUnitAssert = assert_float(covers.back()).is_equal(0.0)


func test_boss_intro_slams_letterbox_bars_with_a_flash() -> void:
	_bus.boss.announce_boss_summoned(&"albatross", "Albatross", 100, 3)
	var pattern: ScreenTransition.Pattern = _transition.pattern()
	var length: float = _transition.duration()
	var flashes: Array[float] = []
	var left: float = 1.0
	while left > 0.0:
		flashes.append(_transition.flash())
		_transition.advance(STEP)
		left -= STEP
	var _bars: GdUnitAssert = assert_int(pattern).is_equal(ScreenTransition.Pattern.LETTERBOX)
	var _thin: GdUnitAssert = assert_float(ScreenTransition.BAR_HEIGHT).is_less_equal(0.1)
	var _flash: GdUnitAssert = assert_float(flashes.max()).is_greater(0.0)
	var _short: GdUnitAssert = assert_float(length).is_less_equal(ScreenTransition.MAX_DURATION)
	var _gone: GdUnitAssert = assert_float(flashes.back()).is_equal(0.0)
	var _idle: GdUnitAssert = assert_bool(_transition.drawing()).is_false()


func test_game_over_closes_and_opens_a_hex_iris() -> void:
	_bus.flow.announce_game_state_changed(GameState.Phase.SKIRMISH, GameState.Phase.GAME_OVER)
	var pattern: ScreenTransition.Pattern = _transition.pattern()
	var length: float = _transition.duration()
	var covers: Array[float] = _covers(1.0)
	var _iris: GdUnitAssert = assert_int(pattern).is_equal(ScreenTransition.Pattern.HEX_IRIS)
	var _closes: GdUnitAssert = assert_float(covers.max()).is_equal(1.0)
	var _short: GdUnitAssert = assert_float(length).is_less_equal(ScreenTransition.MAX_DURATION)
	var _opens: GdUnitAssert = assert_float(covers.back()).is_equal(0.0)


func test_transitions_are_short_and_never_take_input() -> void:
	var longest: float = 0.0
	for kind: ScreenTransition.Kind in [
		ScreenTransition.Kind.LEVEL_START,
		ScreenTransition.Kind.LEVEL_CLEAR,
		ScreenTransition.Kind.BOSS_INTRO,
		ScreenTransition.Kind.GAME_OVER,
	]:
		_transition.play(kind)
		longest = maxf(longest, _transition.duration())
	var rect: ColorRect = _transition.get_child(0) as ColorRect
	var _short: GdUnitAssert = assert_float(longest).is_less_equal(0.6)
	var _ignores_pointer: GdUnitAssert = assert_int(rect.mouse_filter).is_equal(
		Control.MOUSE_FILTER_IGNORE
	)
	var _no_focus: GdUnitAssert = assert_int(rect.focus_mode).is_equal(Control.FOCUS_NONE)
	var _under_screens: GdUnitAssert = assert_int(_transition.layer).is_less(0)


func test_reduced_motion_fades_without_flash_and_skips_the_boss_cut() -> void:
	_reduce_motion()
	_bus.run.announce_level_intro_started(1, "Dawn Patrol", "Fill the Boss Gauge", SHORTEST_INTRO)
	var start_pattern: ScreenTransition.Pattern = _transition.pattern()
	_advance(1.0)
	_bus.flow.announce_game_state_changed(GameState.Phase.SKIRMISH, GameState.Phase.GAME_OVER)
	var over_pattern: ScreenTransition.Pattern = _transition.pattern()
	_advance(1.0)
	_bus.boss.announce_boss_summoned(&"albatross", "Albatross", 100, 3)
	var boss_kind: ScreenTransition.Kind = _transition.kind()
	var boss_flash: float = _transition.flash()
	var _fade: GdUnitAssert = assert_int(start_pattern).is_equal(ScreenTransition.Pattern.FADE)
	var _fade_over: GdUnitAssert = assert_int(over_pattern).is_equal(ScreenTransition.Pattern.FADE)
	var _no_cut: GdUnitAssert = assert_int(boss_kind).is_equal(ScreenTransition.Kind.NONE)
	var _no_flash: GdUnitAssert = assert_float(boss_flash).is_equal(0.0)
	var _idle: GdUnitAssert = assert_bool(_transition.drawing()).is_false()


func test_transition_is_hidden_when_idle_and_restarts_cleanly() -> void:
	var idle: bool = _transition.drawing()
	_bus.flow.announce_game_state_changed(GameState.Phase.BOSS_FIGHT, GameState.Phase.LEVEL_CLEAR)
	_advance(0.3)
	var mid: bool = _transition.drawing()
	# A new transition replaces the running one from its own start.
	_bus.run.announce_level_intro_started(2, "Storm Front", "Fill the Boss Gauge", SHORTEST_INTRO)
	var restarted: float = _transition.cover()
	var kind: ScreenTransition.Kind = _transition.kind()
	_advance(1.0)
	_bus.flow.announce_game_state_changed(GameState.Phase.PAUSED, GameState.Phase.TITLE)
	var _idle: GdUnitAssert = assert_bool(idle).is_false()
	var _drawing: GdUnitAssert = assert_bool(mid).is_true()
	var _restarted: GdUnitAssert = assert_float(restarted).is_equal(1.0)
	var _replaced: GdUnitAssert = assert_int(kind).is_equal(ScreenTransition.Kind.LEVEL_START)
	var _hidden: GdUnitAssert = assert_bool(_transition.drawing()).is_false()


func test_feedback_rig_plays_the_level_start_transition() -> void:
	var bus: EventBus = EventBus.new()
	var rig: FeedbackRig = FeedbackRig.new()
	add_child(rig)
	rig.bind(bus)
	bus.run.announce_level_intro_started(1, "Dawn Patrol", "Fill the Boss Gauge", 2.5)
	var kind: ScreenTransition.Kind = rig.transition.kind()
	var drawing: bool = rig.transition.drawing()
	rig.free()
	bus.free()
	var _plays: GdUnitAssert = assert_int(kind).is_equal(ScreenTransition.Kind.LEVEL_START)
	var _draws: GdUnitAssert = assert_bool(drawing).is_true()
