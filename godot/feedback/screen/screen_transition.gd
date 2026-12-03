class_name ScreenTransition
extends CanvasLayer
## Screen transitions (#193): short panel wipes that mark the
## Run's beats, drawn by one canvas shader (screen_transition.gdshader) on one
## ColorRect, reused for every transition.
##
##   Level start   hex panels cover the sky and peel away toward the bottom
##                 right as the Level Intro card opens
##   Level Clear   slanted blades sweep across the screen and away again
##   boss intro    letterbox bars slam in with a white flash as the boss
##                 enters, then pull back
##   Game Over     a hexagon closes on the centre, then opens on the screen
##
## Every transition lasts at most MAX_DURATION and is only drawn: it takes no
## input and holds back no Game State, so it never eats play time. The Level
## start reveal ends before the Level Intro card does, so the Skirmish always
## starts on a clear screen. It sits on the overlay's layer, over the 3D world
## and under every screen and the HUD, and it is hidden when idle, so it costs
## nothing in normal play. It runs in real time, so hit-stop never freezes it.
##
## Reduced motion turns every wipe into a plain fade of the same length with no
## flash, and drops the boss intro (the Boss Warning already announced it).

enum Kind { NONE, LEVEL_START, LEVEL_CLEAR, BOSS_INTRO, GAME_OVER }
## The shader's patterns (its `pattern` uniform).
enum Pattern { HEX_PANELS, BLADES, HEX_IRIS, LETTERBOX, FADE }

## Over the 3D world, under every screen (the same layer as ScreenOverlay).
const LAYER: int = -1
## No transition lasts longer than this (s).
const MAX_DURATION: float = 0.6
## The Level start reveal ends within this share of the Level Intro card's
## time, so the Skirmish always starts on a clear screen.
const INTRO_SHARE: float = 0.8
## The boss intro's flash at its peak (0..1), and how long it fades (s).
const FLASH_PEAK: float = 0.55
const FLASH_FADE: float = 0.18
## Each letterbox bar's height at full cover, as a share of the screen height.
const BAR_HEIGHT: float = 0.09
const PANEL_COLOR: Color = Color(0.03, 0.06, 0.16, 1.0)
const EDGE_COLOR: Color = Color(0.55, 0.85, 1.0, 1.0)
const GAME_OVER_PANEL: Color = Color(0.06, 0.02, 0.03, 1.0)
const GAME_OVER_EDGE: Color = Color(1.0, 0.25, 0.2, 1.0)
const BOSS_EDGE: Color = Color(0.95, 0.12, 0.1, 1.0)
const SHADER: Shader = preload("res://feedback/screen/screen_transition.gdshader")

var _real_time: RealClock = RealClock.new()
var _rect: ColorRect = ColorRect.new()
var _material: ShaderMaterial = ShaderMaterial.new()
var _kind: Kind = Kind.NONE
var _pattern: Pattern = Pattern.FADE
## Seconds to cover, to hold covered and to uncover.
var _cover_time: float = 0.0
var _hold_time: float = 0.0
var _uncover_time: float = 0.0
var _flash_peak: float = 0.0
var _elapsed: float = 0.0
var _motion: bool = true


func _init() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	_material.shader = SHADER
	_material.set_shader_parameter(&"bar_height", BAR_HEIGHT)
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.focus_mode = Control.FOCUS_NONE
	_rect.color = Color.WHITE
	_rect.material = _material
	add_child(_rect)
	_show()


func _process(_delta: float) -> void:
	advance(_real_time.step())


## Subscribe to `bus` (the Events autoload, or a test bus).
func bind(bus: EventBus) -> void:
	(
		BusLinks
		. require_ok(
			"ScreenTransition",
			[
				bus.run.level_intro_started.connect(_on_level_intro_started),
				bus.boss.boss_summoned.connect(_on_boss_summoned),
				bus.flow.game_state_changed.connect(_on_game_state_changed),
				bus.profile.settings_changed.connect(_on_settings_changed),
			]
		)
	)


## Start transition `which` now, replacing any that is running, squeezed if
## needed to end within `fit_within` seconds.
func play(which: Kind, fit_within: float = MAX_DURATION) -> void:
	_kind = which
	_elapsed = 0.0
	_flash_peak = 0.0
	match which:
		Kind.LEVEL_START:
			_timing(Pattern.HEX_PANELS, 0.0, 0.05, 0.45)
			_colors(PANEL_COLOR, EDGE_COLOR)
		Kind.LEVEL_CLEAR:
			_timing(Pattern.BLADES, 0.24, 0.06, 0.26)
			_colors(PANEL_COLOR, EDGE_COLOR)
		Kind.BOSS_INTRO:
			_timing(Pattern.LETTERBOX, 0.06, 0.24, 0.2)
			_colors(Color.BLACK, BOSS_EDGE)
			_flash_peak = FLASH_PEAK
		Kind.GAME_OVER:
			_timing(Pattern.HEX_IRIS, 0.3, 0.08, 0.22)
			_colors(GAME_OVER_PANEL, GAME_OVER_EDGE)
		_:
			_kind = Kind.NONE
	var total: float = _cover_time + _hold_time + _uncover_time
	var limit: float = minf(fit_within, MAX_DURATION)
	if total > limit and total > 0.0:
		var squeeze: float = maxf(limit, 0.0) / total
		_cover_time *= squeeze
		_hold_time *= squeeze
		_uncover_time *= squeeze
	if not _motion:
		if _kind == Kind.BOSS_INTRO:
			_kind = Kind.NONE
		_pattern = Pattern.FADE
		_flash_peak = 0.0
	_real_time.mark()
	_show()


## Move the transition on by `real_delta` seconds of real time.
func advance(real_delta: float) -> void:
	if _kind == Kind.NONE:
		return
	_elapsed += real_delta
	if _elapsed >= duration():
		_kind = Kind.NONE
	_show()


## The running transition (NONE when idle).
func kind() -> Kind:
	return _kind


## The running transition's pattern.
func pattern() -> Pattern:
	return _pattern


## How long the running transition lasts in all (s); 0 when idle.
func duration() -> float:
	if _kind == Kind.NONE:
		return 0.0
	return _cover_time + _hold_time + _uncover_time


## How much of the screen's panels are in now: 0 clear, 1 covered.
func cover() -> float:
	if _kind == Kind.NONE:
		return 0.0
	var t: float = _elapsed
	if t < _cover_time:
		return _ease_in(t / _cover_time)
	t -= _cover_time
	if t < _hold_time:
		return 1.0
	t -= _hold_time
	if t < _uncover_time:
		return 1.0 - _ease_out(t / _uncover_time)
	return 0.0


## The boss intro's white flash now (0..1).
func flash() -> float:
	if _kind == Kind.NONE or _flash_peak <= 0.0:
		return 0.0
	var since: float = _elapsed - _cover_time
	if since < 0.0:
		return 0.0
	return _flash_peak * maxf(0.0, 1.0 - since / FLASH_FADE)


## True once the transition is uncovering the screen.
func leaving() -> bool:
	return _kind != Kind.NONE and _elapsed >= _cover_time + _hold_time


## True while the transition draws at all.
func drawing() -> bool:
	return _rect.visible


## A cover time of 0 makes a reveal: it starts fully covered.
func _timing(pattern_id: Pattern, cover_time: float, hold_time: float, uncover_time: float) -> void:
	_pattern = pattern_id
	_cover_time = cover_time
	_hold_time = hold_time
	_uncover_time = uncover_time


func _colors(panel: Color, edge: Color) -> void:
	_material.set_shader_parameter(&"panel_color", panel)
	_material.set_shader_parameter(&"edge_color", edge)


func _show() -> void:
	var amount: float = cover()
	var white: float = flash()
	_rect.visible = _kind != Kind.NONE and (amount > 0.0 or white > 0.0)
	_material.set_shader_parameter(&"pattern", int(_pattern))
	_material.set_shader_parameter(&"cover", amount)
	_material.set_shader_parameter(&"leaving", leaving())
	_material.set_shader_parameter(&"flash", white)


static func _ease_in(x: float) -> float:
	return x * x


static func _ease_out(x: float) -> float:
	return 1.0 - (1.0 - x) * (1.0 - x)


func _on_level_intro_started(
	_level_number: int, _level_name: String, _objective: String, intro_duration: float
) -> void:
	play(Kind.LEVEL_START, intro_duration * INTRO_SHARE)


func _on_boss_summoned(
	_boss_id: StringName, _boss_name: String, _max_health: int, _phases: int
) -> void:
	play(Kind.BOSS_INTRO)


func _on_game_state_changed(_from: GameState.Phase, to: GameState.Phase) -> void:
	match to:
		GameState.Phase.LEVEL_CLEAR:
			play(Kind.LEVEL_CLEAR)
		GameState.Phase.GAME_OVER:
			play(Kind.GAME_OVER)
		GameState.Phase.TITLE:
			play(Kind.NONE)
		_:
			pass


func _on_settings_changed(settings: GameSettings) -> void:
	_motion = JuiceSettings.flashes(settings)
