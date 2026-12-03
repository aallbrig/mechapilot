class_name ScreenPost
extends CanvasLayer
## The shared full-screen post pass (#191): one shader (screen_post.gdshader),
## one screen-texture read, a uniform per effect, driven from the Events bus:
##
##   shockwave     a radial ripple from a boss hit, projected to the screen;
##                 bigger for a Boss Gauge quarter, a boss phase and the boss's
##                 defeat. Pooled: at most MAX_RINGS at once.
##   aberration    a brief RGB split, stronger at the edges, when the mech takes
##                 damage and on a Perfect Evade
##   speed lines   edge streaks for exactly the Evade's invulnerable window,
##                 fainter for a Perfect Evade's overdrive (the fire-rate boost)
##   low Armor     a dark, desaturated edge with a heartbeat, quicker the lower
##                 the Armor. Not red: red is the damage flare (ScreenOverlay)
##                 and amber-red the Boss Warning edge, so "the boss is coming"
##                 never reads as "you are about to die".
##
## The Screen effects setting scales all four (Off, Low, Full); reduced motion
## turns off the ripple and the split, freezes the lines and holds the vignette
## steady. Real time, so hit-stop and slow-mo never freeze it. The pass is
## hidden while every effect is idle, so calm play costs nothing.

## Under ScreenOverlay (-1): the damage flare and the death grey draw over it.
const LAYER: int = -2
const SHADER: Shader = preload("res://feedback/screen/screen_post.gdshader")

## The shockwave pool.
const MAX_RINGS: int = 4
## A ring per boss hit at most this often (s), so a stream of shots ripples
## instead of boiling.
const HIT_RING_GAP: float = 0.12

## Each event's ring: how far it spreads (screen heights), how hard it pulls
## (UV displacement at the band) and how long it lives (s). A boss hit < a
## Boss Gauge quarter < a boss phase < the boss's defeat.
const HIT_REACH: float = 0.16
const HIT_REACH_PER_DAMAGE: float = 0.008
const HIT_REACH_MAX: float = 0.26
const HIT_POWER: float = 0.006
const HIT_LIFE: float = 0.3
const GAUGE_REACH: float = 0.45
const GAUGE_POWER: float = 0.01
const GAUGE_LIFE: float = 0.45
const PHASE_REACH: float = 0.8
const PHASE_POWER: float = 0.016
const PHASE_LIFE: float = 0.6
const DEFEAT_REACH: float = 1.3
const DEFEAT_POWER: float = 0.024
const DEFEAT_LIFE: float = 0.8
## Boss Gauge milestones: a ring each time it crosses a quarter.
const GAUGE_STEPS: int = 4

## The aberration pulse: peak pixels at the corners, how long it lasts (s).
const DAMAGE_ABERRATION: float = 3.0
const DAMAGE_ABERRATION_PER_POINT: float = 0.1
const MAX_ABERRATION: float = 6.0
const DAMAGE_ABERRATION_SECONDS: float = 0.22
const EVADE_ABERRATION: float = 4.0
const EVADE_ABERRATION_SECONDS: float = 0.18

## Speed lines: the Evade window's level and the overdrive's; how fast they run.
## main.gd sets evade_window from the rules (RunRules.EVADE_WINDOW).
const EVADE_LINES: float = 1.0
const OVERDRIVE_LINES: float = 0.35
const DEFAULT_EVADE_WINDOW: float = 0.35

## Low Armor at or below this share of the maximum shows the vignette, from
## LOW_ARMOR_BASE (at the share) up to LOW_ARMOR_PEAK (near 0); the heartbeat
## runs from BEAT_SLOW to BEAT_FAST beats per second and dips the level to
## BEAT_FLOOR of itself between beats.
const LOW_ARMOR_SHARE: float = 0.3
const LOW_ARMOR_BASE: float = 0.7
const LOW_ARMOR_PEAK: float = 1.0
const BEAT_SLOW: float = 1.1
const BEAT_FAST: float = 2.2
const BEAT_FLOOR: float = 0.7
## The second thump of a beat, this far into it (share of a beat).
const BEAT_SECOND: float = 0.18

const RING_UNIFORMS: Array[StringName] = [&"ring0", &"ring1", &"ring2", &"ring3"]
const IDLE_RING: Vector4 = Vector4(0.5, 0.5, 0.0, 0.0)
const CENTRE: Vector2 = Vector2(0.5, 0.5)
## The low-Armor edge: near black with a cold cast, never red. The speed lines:
## a pale cyan-white, the Evade's colour.
const VIGNETTE_TINT: Color = Color(0.03, 0.03, 0.05, 1.0)
const LINES_TINT: Color = Color(0.85, 0.95, 1.0, 1.0)

## Seconds of the Evade's invulnerable window the lines show for.
var evade_window: float = DEFAULT_EVADE_WINDOW

var _real_time: RealClock = RealClock.new()
var _rect: ColorRect = ColorRect.new()
var _material: ShaderMaterial = ShaderMaterial.new()
var _camera: Camera3D = null
var _scale: float = 1.0
var _motion: bool = true

var _ring_centre: PackedVector2Array = PackedVector2Array()
var _ring_reach: PackedFloat32Array = PackedFloat32Array()
var _ring_power: PackedFloat32Array = PackedFloat32Array()
var _ring_life: PackedFloat32Array = PackedFloat32Array()
var _ring_age: PackedFloat32Array = PackedFloat32Array()
var _since_hit_ring: float = HIT_RING_GAP
var _last_boss_hit: Vector3 = Vector3.ZERO
var _has_boss_hit: bool = false
var _gauge_step: int = 0

var _aberration_peak: float = 0.0
var _aberration_length: float = 0.0
var _aberration_age: float = 0.0

var _evade_left: float = 0.0
var _overdrive_left: float = 0.0
var _lines_clock: float = 0.0

var _low_armor: bool = false
var _armor_share: float = 1.0
var _beat_clock: float = 0.0


func _init() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	_material.shader = SHADER
	_material.set_shader_parameter(&"vignette_tint", VIGNETTE_TINT)
	_material.set_shader_parameter(&"lines_tint", LINES_TINT)
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.color = Color.WHITE
	_rect.material = _material
	add_child(_rect)
	var _centres: int = _ring_centre.resize(MAX_RINGS)
	var _reaches: int = _ring_reach.resize(MAX_RINGS)
	var _powers: int = _ring_power.resize(MAX_RINGS)
	var _lives: int = _ring_life.resize(MAX_RINGS)
	var _ages: int = _ring_age.resize(MAX_RINGS)
	_reset_rings()
	_show()


func _process(_delta: float) -> void:
	advance(_real_time.step())


## Subscribe to `bus` (the Events autoload, or a test bus).
func bind(bus: EventBus) -> void:
	(
		BusLinks
		. require_ok(
			"ScreenPost",
			[
				bus.boss.boss_hit.connect(_on_boss_hit),
				bus.boss.boss_phase_changed.connect(_on_boss_phase_changed),
				bus.boss.boss_defeated.connect(_on_boss_defeated),
				bus.run.boss_gauge_changed.connect(_on_boss_gauge_changed),
				bus.run.run_started.connect(_on_run_started),
				bus.player.armor_changed.connect(_on_armor_changed),
				bus.player.evade_started.connect(_on_evade_started),
				bus.player.perfect_evade.connect(_on_perfect_evade),
				bus.player.player_destroyed.connect(_on_player_destroyed),
				bus.flow.game_state_changed.connect(_on_game_state_changed),
				bus.profile.settings_changed.connect(_on_settings_changed),
			]
		)
	)


## Project shockwave centres through `camera` (the game camera). Without one
## they start at the middle of the screen.
func attach_camera(camera: Camera3D) -> void:
	_camera = camera


## Move every effect on by `real_delta` seconds of real time.
func advance(real_delta: float) -> void:
	_since_hit_ring += real_delta
	for i: int in MAX_RINGS:
		if _ring_power[i] > 0.0:
			_ring_age[i] += real_delta
			if _ring_age[i] >= _ring_life[i]:
				_ring_power[i] = 0.0
	_aberration_age += real_delta
	_evade_left = maxf(0.0, _evade_left - real_delta)
	_overdrive_left = maxf(0.0, _overdrive_left - real_delta)
	if _motion:
		_lines_clock += real_delta
	_beat_clock += real_delta
	_show()


## The rings as the shader gets them: xy the centre (0..1 of the screen), z the
## radius (screen heights), w the pull (0 = off).
func rings() -> Array[Vector4]:
	var out: Array[Vector4] = []
	for i: int in MAX_RINGS:
		out.append(_ring(i))
	return out


## How many rings are rippling now.
func ring_count() -> int:
	var count: int = 0
	for i: int in MAX_RINGS:
		if _ring(i).w > 0.0:
			count += 1
	return count


## The aberration now: pixels of RGB split at the corners.
func aberration() -> float:
	if not _motion or _aberration_age >= _aberration_length:
		return 0.0
	return _aberration_peak * (1.0 - _aberration_age / _aberration_length) * _scale


## The speed lines' strength now (0..1).
func speed_lines() -> float:
	var level: float = 0.0
	if _evade_left > 0.0:
		level = EVADE_LINES
	elif _overdrive_left > 0.0:
		level = OVERDRIVE_LINES
	return level * _scale


## The speed lines' scroll clock (frozen with reduced motion).
func lines_clock() -> float:
	return _lines_clock


## The low-Armor vignette's strength now (0..1).
func low_armor_vignette() -> float:
	if not _low_armor:
		return 0.0
	var severity: float = clampf(1.0 - _armor_share / LOW_ARMOR_SHARE, 0.0, 1.0)
	var level: float = lerpf(LOW_ARMOR_BASE, LOW_ARMOR_PEAK, severity)
	if _motion:
		level *= lerpf(BEAT_FLOOR, 1.0, _heartbeat(lerpf(BEAT_SLOW, BEAT_FAST, severity)))
	return level * _scale


## The camera shockwave centres are projected through (null before attach_camera).
func attached_camera() -> Camera3D:
	return _camera


## The low-Armor vignette's colour.
func vignette_tint() -> Color:
	return VIGNETTE_TINT


## The pass's size in pixels (the whole screen).
func screen_size() -> Vector2:
	return _rect.size


## True while the pass draws at all.
func drawing() -> bool:
	return _rect.visible


## The Screen effects setting's scale now: 0 (Off) to 1 (Full).
func effects_scale() -> float:
	return _scale


## 0..1: a strong thump, then a softer one, at `rate` beats per second.
func _heartbeat(rate: float) -> float:
	var phase: float = fmod(_beat_clock * rate, 1.0)
	var beat: float = exp(-phase * 12.0)
	if phase >= BEAT_SECOND:
		beat += 0.6 * exp(-(phase - BEAT_SECOND) * 12.0)
	return minf(beat, 1.0)


func _ring(i: int) -> Vector4:
	if _ring_power[i] <= 0.0 or not _motion:
		return IDLE_RING
	var t: float = clampf(_ring_age[i] / _ring_life[i], 0.0, 1.0)
	var radius: float = _ring_reach[i] * (1.0 - pow(1.0 - t, 3.0))
	var pull: float = _ring_power[i] * pow(1.0 - t, 2.0) * _scale
	return Vector4(_ring_centre[i].x, _ring_centre[i].y, radius, pull)


func _show() -> void:
	var any: bool = false
	for i: int in MAX_RINGS:
		var ring: Vector4 = _ring(i)
		any = any or ring.w > 0.0
		_material.set_shader_parameter(RING_UNIFORMS[i], ring)
	var split: float = aberration()
	var streaks: float = speed_lines()
	var edge: float = low_armor_vignette()
	_material.set_shader_parameter(&"aberration", split)
	_material.set_shader_parameter(&"lines", streaks)
	_material.set_shader_parameter(&"lines_time", _lines_clock)
	_material.set_shader_parameter(&"vignette", edge)
	_rect.visible = any or split > 0.0 or streaks > 0.0 or edge > 0.0


## Start a ring at `centre`: a free slot, else the weakest one if this ring is
## stronger than what it holds now.
func _start_ring(centre: Vector2, reach: float, power: float, life: float) -> void:
	var slot: int = -1
	var weakest: float = INF
	for i: int in MAX_RINGS:
		if _ring_power[i] <= 0.0:
			slot = i
			break
		var now: float = _ring_power[i] * pow(1.0 - _ring_age[i] / _ring_life[i], 2.0)
		if now < weakest:
			weakest = now
			slot = i
	if _ring_power[slot] > 0.0 and power < weakest:
		return
	_ring_centre[slot] = centre
	_ring_reach[slot] = reach
	_ring_power[slot] = power
	_ring_life[slot] = life
	_ring_age[slot] = 0.0
	_show()


func _reset_rings() -> void:
	for i: int in MAX_RINGS:
		_ring_centre[i] = CENTRE
		_ring_reach[i] = 0.0
		_ring_power[i] = 0.0
		_ring_life[i] = 1.0
		_ring_age[i] = 0.0


## `at` on the screen, 0..1 on each axis; the middle without a camera or when
## `at` is behind it.
func _on_screen(at: Vector3) -> Vector2:
	var size: Vector2 = _rect.size
	if (
		_camera == null
		or not _camera.is_inside_tree()
		or _camera.is_position_behind(at)
		or size.x <= 0.0
		or size.y <= 0.0
	):
		return CENTRE
	var point: Vector2 = _camera.unproject_position(at) / size
	return point.clamp(Vector2.ZERO, Vector2.ONE)


func _clear() -> void:
	_reset_rings()
	_aberration_age = _aberration_length
	_evade_left = 0.0
	_overdrive_left = 0.0
	_low_armor = false
	_show()


## Start an aberration pulse, unless the one running is still stronger.
func _pulse_aberration(peak: float, seconds: float) -> void:
	var wanted: float = minf(peak, MAX_ABERRATION)
	if _aberration_age < _aberration_length:
		var running: float = _aberration_peak * (1.0 - _aberration_age / _aberration_length)
		if running > wanted:
			return
	_aberration_peak = wanted
	_aberration_length = seconds
	_aberration_age = 0.0
	_show()


func _on_boss_hit(damage: int, position: Vector3) -> void:
	_last_boss_hit = position
	_has_boss_hit = true
	if _since_hit_ring < HIT_RING_GAP:
		return
	_since_hit_ring = 0.0
	var reach: float = minf(HIT_REACH + HIT_REACH_PER_DAMAGE * float(damage), HIT_REACH_MAX)
	_start_ring(_on_screen(position), reach, HIT_POWER, HIT_LIFE)


func _on_boss_phase_changed(phase: int, _phases: int) -> void:
	if phase <= 0:
		return
	var centre: Vector2 = _on_screen(_last_boss_hit) if _has_boss_hit else CENTRE
	_start_ring(centre, PHASE_REACH, PHASE_POWER, PHASE_LIFE)


func _on_boss_defeated(_boss_id: StringName, position: Vector3) -> void:
	_start_ring(_on_screen(position), DEFEAT_REACH, DEFEAT_POWER, DEFEAT_LIFE)


func _on_boss_gauge_changed(points: int, threshold: int) -> void:
	if threshold <= 0:
		return
	var step: int = clampi(floori(float(points * GAUGE_STEPS) / float(threshold)), 0, GAUGE_STEPS)
	if step > _gauge_step:
		_start_ring(CENTRE, GAUGE_REACH, GAUGE_POWER, GAUGE_LIFE)
	_gauge_step = step


func _on_run_started(_level_number: int) -> void:
	_gauge_step = 0
	_has_boss_hit = false
	_clear()


func _on_armor_changed(armor: int, max_armor: int, delta: int) -> void:
	if delta < 0:
		_pulse_aberration(
			DAMAGE_ABERRATION + DAMAGE_ABERRATION_PER_POINT * float(-delta),
			DAMAGE_ABERRATION_SECONDS
		)
	_armor_share = float(armor) / float(maxi(max_armor, 1))
	_low_armor = armor > 0 and _armor_share <= LOW_ARMOR_SHARE
	_show()


func _on_evade_started(_position: Vector3, _direction: Vector3) -> void:
	_evade_left = evade_window
	_show()


func _on_perfect_evade(_position: Vector3, overdrive: float) -> void:
	_overdrive_left = overdrive
	_pulse_aberration(EVADE_ABERRATION, EVADE_ABERRATION_SECONDS)


func _on_player_destroyed(_position: Vector3, _cause: DestroyCause.Cause) -> void:
	_evade_left = 0.0
	_overdrive_left = 0.0
	_low_armor = false
	_show()


func _on_game_state_changed(_from: GameState.Phase, to: GameState.Phase) -> void:
	if to == GameState.Phase.TITLE or to == GameState.Phase.LEVEL_CLEAR:
		_gauge_step = 0
		_has_boss_hit = false
		_clear()


func _on_settings_changed(settings: GameSettings) -> void:
	_scale = JuiceSettings.screen_effects(settings)
	_motion = JuiceSettings.flashes(settings)
	_show()
