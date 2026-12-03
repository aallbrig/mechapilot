class_name ScreenOverlay
extends CanvasLayer
## Full-screen juice drawn over the sky and under the screens (#26, #73):
##
##   damage vignette   a red edge that flares on every hit, stronger for
##                     bigger hits, then fades; a steady glow while Armor is low
##   boss edge         a thin crimson-magenta frame for the Boss Warning
##                     (#183): one pulse as the warning starts, settling to a
##                     faint line until the Boss Fight starts, then gone; it
##                     never pulses again, so the red vignette still means
##                     only damage
##   desaturate        the world drains to grey when the mech is destroyed and
##                     comes back on respawn, a new Run or the Title
##   perfect evade     a cyan edge flash on a Perfect Evade (#107) that fades
##                     fast; off with reduced motion, like every flash
##
## It runs in real time, so hit-stop and slow-mo never freeze it, except the
## boss edge, which keeps the Boss Warning's game time: it slows with the game
## and holds while Paused, so it lasts exactly as long as the warning. Reduced motion
## stops the pulsing (the edges hold steady instead). Canvas shaders only, so it
## is safe in the Compatibility renderer; the desaturate pass is hidden while it
## is not in use, so it costs nothing in normal play.

## Below the default canvas layer: over the 3D world, under every screen.
const LAYER: int = -1
## A hit flares to DAMAGE_BASE plus DAMAGE_PER_POINT per Armor lost, at most 1.
const DAMAGE_BASE: float = 0.35
const DAMAGE_PER_POINT: float = 0.02
## How fast a hit's flare fades (intensity per second).
const DAMAGE_FADE: float = 1.6
## Armor at or below this share of the maximum glows the edge.
const LOW_ARMOR_SHARE: float = 0.3
const LOW_ARMOR_LEVEL: float = 0.35
## The damage and low-Armor vignette's colour.
const DAMAGE_TINT: Color = Color(0.9, 0.05, 0.05, 1.0)
## The Boss Warning's edge (#183): a crisp line BOSS_EDGE_LINE of the screen's
## shorter side thick along every edge, over a glow (BOSS_EDGE_GLOW of the
## line's strength) that fades out BOSS_EDGE_WIDTH deep, so the middle of the
## playfield stays clear; under the screens, so the HUD is never tinted. A deep
## crimson-magenta: it darkens the bright skies and tints the dark ones, and
## its hue sits apart from the damage red. It rises to
## BOSS_EDGE_PEAK in BOSS_EDGE_RISE seconds, eases down to BOSS_EDGE_STEADY by
## BOSS_EDGE_SETTLE seconds, holds there and fades out in BOSS_EDGE_FADE
## seconds as the warning ends, all in game time; it is cleared the moment the
## Boss Warning ends. With flashes off it holds BOSS_EDGE_STEADY.
const BOSS_EDGE_TINT: Color = Color(0.95, 0.08, 0.5, 1.0)
const BOSS_EDGE_LINE: float = 0.008
const BOSS_EDGE_GLOW: float = 0.55
const BOSS_EDGE_WIDTH: float = 0.05
const BOSS_EDGE_PEAK: float = 0.48
const BOSS_EDGE_STEADY: float = 0.16
const BOSS_EDGE_RISE: float = 0.12
const BOSS_EDGE_SETTLE: float = 1.0
const BOSS_EDGE_FADE: float = 0.4
## The Perfect Evade flash: its peak and how fast it fades (per second).
const EVADE_FLASH_LEVEL: float = 0.85
const EVADE_FLASH_FADE: float = 3.0
const EVADE_TINT: Color = Color(0.35, 0.9, 1.0, 1.0)
## Pulse rate of the low-Armor edge (radians per second).
const PULSE_SPEED: float = 9.0
## How fast the world drains to grey and back (per second).
const DESATURATE_SPEED: float = 2.5
const VIGNETTE_SHADER: String = """
shader_type canvas_item;

uniform vec4 tint : source_color = vec4(0.9, 0.05, 0.05, 1.0);
uniform float intensity = 0.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float d = length(p * vec2(1.0, 0.85));
	float edge = smoothstep(0.55, 1.45, d);
	COLOR = vec4(tint.rgb, tint.a * edge * clamp(intensity, 0.0, 1.0));
}
"""
## The boss edge: a `line` (a share of the shorter side) at `level` over a glow
## that falls to 0 at `width` inside the edge, as in boss_edge_alpha().
const BOSS_EDGE_SHADER: String = """
shader_type canvas_item;

uniform vec4 tint : source_color = vec4(0.95, 0.08, 0.5, 1.0);
uniform float level = 0.0;
uniform float line = 0.008;
uniform float glow = 0.55;
uniform float width = 0.05;

void fragment() {
	vec2 size = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 px = UV * size;
	float d = min(min(px.x, size.x - px.x), min(px.y, size.y - px.y)) / min(size.x, size.y);
	float crisp = 1.0 - smoothstep(line * 0.5, line, d);
	float t = 1.0 - clamp(d / width, 0.0, 1.0);
	float a = max(crisp, glow * t * t);
	COLOR = vec4(tint.rgb, tint.a * clamp(level, 0.0, 1.0) * a);
}
"""
const DESATURATE_SHADER: String = """
shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
uniform float amount = 0.0;

void fragment() {
	vec3 c = texture(screen_texture, SCREEN_UV).rgb;
	float grey = dot(c, vec3(0.299, 0.587, 0.114));
	COLOR = vec4(mix(c, vec3(grey) * 0.85, clamp(amount, 0.0, 1.0)), 1.0);
}
"""

var _real_time: RealClock = RealClock.new()
var _vignette: ColorRect = ColorRect.new()
var _evade_flash: ColorRect = ColorRect.new()
var _evade_material: ShaderMaterial = ShaderMaterial.new()
var _evade: float = 0.0
var _desaturate: ColorRect = ColorRect.new()
var _boss_edge: ColorRect = ColorRect.new()
var _boss_edge_material: ShaderMaterial = ShaderMaterial.new()
var _vignette_material: ShaderMaterial = ShaderMaterial.new()
var _desaturate_material: ShaderMaterial = ShaderMaterial.new()
var _damage: float = 0.0
var _low_armor: bool = false
var _warning_left: float = 0.0
var _warning_age: float = 0.0
var _paused: bool = false
var _desaturation: float = 0.0
var _desaturate_to: float = 0.0
var _pulse_clock: float = 0.0
var _pulses: bool = true


func _init() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	_desaturate_material.shader = _shader(DESATURATE_SHADER)
	_vignette_material.shader = _shader(VIGNETTE_SHADER)
	_vignette_material.set_shader_parameter(&"tint", DAMAGE_TINT)
	_evade_material.shader = _vignette_material.shader
	_evade_material.set_shader_parameter(&"tint", EVADE_TINT)
	_boss_edge_material.shader = _shader(BOSS_EDGE_SHADER)
	_boss_edge_material.set_shader_parameter(&"tint", BOSS_EDGE_TINT)
	_boss_edge_material.set_shader_parameter(&"line", BOSS_EDGE_LINE)
	_boss_edge_material.set_shader_parameter(&"glow", BOSS_EDGE_GLOW)
	_boss_edge_material.set_shader_parameter(&"width", BOSS_EDGE_WIDTH)
	for rect: ColorRect in [_desaturate, _boss_edge, _vignette, _evade_flash]:
		rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.color = Color.WHITE
		add_child(rect)
	_desaturate.material = _desaturate_material
	_vignette.material = _vignette_material
	_boss_edge.material = _boss_edge_material
	_evade_flash.material = _evade_material
	_show()


func _process(_delta: float) -> void:
	advance(_real_time.step())


## Subscribe to `bus` (the Events autoload, or a test bus).
func bind(bus: EventBus) -> void:
	(
		BusLinks
		. require_ok(
			"ScreenOverlay",
			[
				bus.player.armor_changed.connect(_on_armor_changed),
				bus.player.player_destroyed.connect(_on_player_destroyed),
				bus.player.player_respawned.connect(_on_restored),
				bus.player.perfect_evade.connect(_on_perfect_evade),
				bus.run.run_started.connect(_on_run_started),
				bus.boss.boss_warning_started.connect(_on_boss_warning_started),
				bus.flow.game_state_changed.connect(_on_game_state_changed),
				bus.profile.settings_changed.connect(_on_settings_changed),
			]
		)
	)


## Move the overlay on by `real_delta` seconds of real time.
func advance(real_delta: float) -> void:
	_pulse_clock += real_delta
	_damage = maxf(0.0, _damage - DAMAGE_FADE * real_delta)
	_evade = maxf(0.0, _evade - EVADE_FLASH_FADE * real_delta)
	var game_delta: float = 0.0 if _paused else real_delta * Engine.time_scale
	_warning_left = maxf(0.0, _warning_left - game_delta)
	_warning_age += game_delta
	_desaturation = move_toward(_desaturation, _desaturate_to, DESATURATE_SPEED * real_delta)
	_show()


## The red edge's strength now (0..1).
func vignette() -> float:
	var level: float = _damage
	if _low_armor:
		level = maxf(level, LOW_ARMOR_LEVEL * _pulse())
	return minf(level, 1.0)


## The boss edge's strength now (0..1): its opacity at the screen's very edge.
func boss_edge() -> float:
	if _warning_left <= 0.0:
		return 0.0
	var fade_out: float = minf(_warning_left / BOSS_EDGE_FADE, 1.0)
	if not _pulses:
		return BOSS_EDGE_STEADY * fade_out
	var level: float = BOSS_EDGE_STEADY
	if _warning_age < BOSS_EDGE_RISE:
		level = BOSS_EDGE_PEAK * _warning_age / BOSS_EDGE_RISE
	elif _warning_age < BOSS_EDGE_SETTLE:
		var settle: float = (_warning_age - BOSS_EDGE_RISE) / (BOSS_EDGE_SETTLE - BOSS_EDGE_RISE)
		level = lerpf(BOSS_EDGE_PEAK, BOSS_EDGE_STEADY, smoothstep(0.0, 1.0, settle))
	return level * fade_out


## The boss edge's opacity at pixel `at` of a `size` screen when its strength
## is `level`: the shader's formula, for measuring how much of the screen the
## edge covers.
static func boss_edge_alpha(at: Vector2, size: Vector2, level: float) -> float:
	var edge: float = minf(minf(at.x, size.x - at.x), minf(at.y, size.y - at.y))
	var d: float = edge / minf(size.x, size.y)
	var crisp: float = 1.0 - smoothstep(BOSS_EDGE_LINE * 0.5, BOSS_EDGE_LINE, d)
	var t: float = 1.0 - clampf(d / BOSS_EDGE_WIDTH, 0.0, 1.0)
	var a: float = maxf(crisp, BOSS_EDGE_GLOW * t * t)
	return BOSS_EDGE_TINT.a * clampf(level, 0.0, 1.0) * a


## The material the boss edge is drawn with (its live uniforms).
func boss_edge_material() -> ShaderMaterial:
	return _boss_edge_material


## The material the damage and low-Armor vignette is drawn with.
func damage_material() -> ShaderMaterial:
	return _vignette_material


## The Perfect Evade flash's strength now (0..1).
func evade_flash() -> float:
	return _evade


## How grey the world is now (0..1).
func desaturation() -> float:
	return _desaturation


## True while the desaturate pass draws at all.
func desaturating() -> bool:
	return _desaturate.visible


func _pulse() -> float:
	if not _pulses:
		return 1.0
	return 0.6 + 0.4 * sin(_pulse_clock * PULSE_SPEED)


func _show() -> void:
	var level: float = vignette()
	_vignette.visible = level > 0.0
	_vignette_material.set_shader_parameter(&"intensity", level)
	var boss_level: float = boss_edge()
	_boss_edge.visible = boss_level > 0.0
	_boss_edge_material.set_shader_parameter(&"level", boss_level)
	_evade_flash.visible = _evade > 0.0
	_evade_material.set_shader_parameter(&"intensity", _evade)
	_desaturate.visible = _desaturation > 0.0
	_desaturate_material.set_shader_parameter(&"amount", _desaturation)


func _clear() -> void:
	_damage = 0.0
	_evade = 0.0
	_low_armor = false
	_warning_left = 0.0
	_desaturate_to = 0.0
	_desaturation = 0.0
	_show()


static func _shader(code: String) -> Shader:
	var shader: Shader = Shader.new()
	shader.code = code
	return shader


func _on_armor_changed(armor: int, max_armor: int, delta: int) -> void:
	if delta < 0:
		_damage = minf(1.0, maxf(_damage, DAMAGE_BASE + DAMAGE_PER_POINT * float(-delta)))
	_low_armor = armor > 0 and float(armor) <= float(max_armor) * LOW_ARMOR_SHARE
	_show()


func _on_player_destroyed(_position: Vector3, _cause: DestroyCause.Cause) -> void:
	_low_armor = false
	_desaturate_to = 1.0
	_show()


func _on_restored() -> void:
	_desaturate_to = 0.0


func _on_perfect_evade(_position: Vector3, _overdrive: float) -> void:
	if not _pulses:
		return
	_evade = EVADE_FLASH_LEVEL
	_show()


func _on_run_started(_level_number: int) -> void:
	_clear()


func _on_boss_warning_started(_boss_name: String, duration: float) -> void:
	_warning_left = duration
	_warning_age = 0.0
	_show()


func _on_game_state_changed(_from: GameState.Phase, to: GameState.Phase) -> void:
	_paused = to == GameState.Phase.PAUSED
	if to == GameState.Phase.TITLE or to == GameState.Phase.LEVEL_CLEAR:
		_clear()
	elif to != GameState.Phase.BOSS_WARNING and not _paused:
		# The Boss Warning is over (the Boss Fight, or the Run ended): no edge.
		_warning_left = 0.0
		_show()


func _on_settings_changed(settings: GameSettings) -> void:
	_pulses = JuiceSettings.flashes(settings)
