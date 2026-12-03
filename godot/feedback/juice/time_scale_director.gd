class_name TimeScaleDirector
extends Node
## Hit-stop and slow-mo (#26, #9's juice spec). A kill freezes time for about
## 40 ms, and a shot that lands without killing (an enemy or the boss) for two
## frames (#196), at most once per HIT_HITSTOP_GAP so a stream of hits never
## stutters. Hit-stops never add up: the longest one wins, so a killing shot
## (enemy_hit, then enemy_destroyed) freezes once, for the kill. The player's
## death, a boss kill and a Perfect Evade (#107, a short beat) slow it, then
## ease it back. It counts real time, so it always ends, and every effect
## ends at exactly 1.0. Reduced motion turns hit-stop off; slow-mo stays (it
## paces the moment, it is not motion). Leaving play (Pause, Title,
## Scoreboard) restores 1.0 at once. Real time comes from RealClock, never
## from the frame's scaled delta, and an effect counts from the moment it
## starts, even mid-frame (from a kill announced in _physics_process).
##
## Rendering at a fixed FPS (Movie Maker, fixed_frames) it counts frames instead,
## so a hit-stop spans HITSTOP_SECONDS of the output, not of render time.
## It writes Engine.time_scale only once drive_engine() is called (main.gd), so
## tests read time_scale() instead of the engine's.

## The hit-stop of one kill: its length (s, real time) and the time scale.
const HITSTOP_SECONDS: float = 0.04
const HITSTOP_SCALE: float = 0.02
## A shot that lands (and may not kill): two frames at 60 fps, at most once
## per HIT_HITSTOP_GAP of real time.
const HIT_HITSTOP_SECONDS: float = 0.035
const HIT_HITSTOP_GAP: float = 0.25
## A boss phase change freezes a little longer.
const PHASE_HITSTOP_SECONDS: float = 0.08
## Hit-stop never runs longer than this in one go, however many kills land.
const MAX_HITSTOP: float = 0.12
## The death slow-mo: its length (s, real time) and its deepest scale.
const DEATH_SLOWMO_SECONDS: float = 0.9
const DEATH_SLOWMO_SCALE: float = 0.2
## The boss kill: a longer, deeper slow-mo for the defeat sequence.
const BOSS_SLOWMO_SECONDS: float = 1.6
const BOSS_SLOWMO_SCALE: float = 0.25
## The Perfect Evade beat: short and shallow, so the dodge reads without
## stealing the fight.
const PERFECT_EVADE_SLOWMO_SECONDS: float = 0.45
const PERFECT_EVADE_SLOWMO_SCALE: float = 0.3
## Real time per frame is never taken as longer than this (a stall).

## Count frames instead of the wall clock: true while rendering at a fixed FPS
## (main.gd sets it for Movie Maker; see frame()).
var fixed_frames: bool = false

var _clock: RealClock = RealClock.new()
var _hitstop_left: float = 0.0
## Real time until a landed shot may freeze again.
var _hit_gap_left: float = 0.0
var _slowmo_left: float = 0.0
var _slowmo_length: float = 1.0
var _slowmo_scale: float = 1.0
var _scale: float = 1.0
## The time scale the next frame's delta is scaled by (the one in force when
## that frame begins).
var _frame_scale: float = 1.0
var _drives_engine: bool = false
var _settings: GameSettings = GameSettings.new()


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	frame(delta)


## One rendered frame whose (scaled) process delta is `delta`. In normal play
## the effects count real time (the wall clock). Rendering at a fixed FPS (Movie
## Maker), a frame is 1/fps of the output however long it took to draw, so they
## count frames instead: the delta unscaled by the time scale this frame began
## with (the scale before any change made during it).
func frame(delta: float) -> void:
	if fixed_frames:
		advance(delta / _frame_scale)
	else:
		advance(_clock.step())
	_frame_scale = _scale


## Subscribe to `bus` (the Events autoload, or a test bus).
func bind(bus: EventBus) -> void:
	(
		BusLinks
		. require_ok(
			"TimeScaleDirector",
			[
				bus.enemy.enemy_destroyed.connect(_on_enemy_destroyed),
				bus.enemy.enemy_hit.connect(_on_enemy_hit),
				bus.boss.boss_hit.connect(_on_boss_hit),
				bus.player.player_destroyed.connect(_on_player_destroyed),
				bus.boss.boss_defeated.connect(_on_boss_defeated),
				bus.boss.boss_phase_changed.connect(_on_boss_phase_changed),
				bus.player.perfect_evade.connect(_on_perfect_evade),
				bus.flow.game_state_changed.connect(_on_game_state_changed),
				bus.profile.settings_changed.connect(_on_settings_changed),
			]
		)
	)


## From now on, write the time scale to Engine.time_scale (the game, not tests).
func drive_engine() -> void:
	_drives_engine = true
	_apply()


## Stop writing Engine.time_scale, and put it back to 1.0.
func release_engine() -> void:
	if _drives_engine:
		Engine.time_scale = 1.0
	_drives_engine = false


## The time scale in effect.
func time_scale() -> float:
	return _scale


## Move the effects on by `real_delta` seconds of real time.
func advance(real_delta: float) -> void:
	_hitstop_left = maxf(0.0, _hitstop_left - real_delta)
	_hit_gap_left = maxf(0.0, _hit_gap_left - real_delta)
	_slowmo_left = maxf(0.0, _slowmo_left - real_delta)
	_apply()


func _freeze(seconds: float) -> void:
	if not JuiceSettings.hitstop(_settings):
		return
	_hitstop_left = minf(maxf(_hitstop_left, seconds), MAX_HITSTOP)
	_clock.mark()
	_apply()


func _slow(seconds: float, deepest: float) -> void:
	_slowmo_length = seconds
	_slowmo_left = seconds
	_slowmo_scale = deepest
	_clock.mark()
	_apply()


func _restore() -> void:
	_hitstop_left = 0.0
	_hit_gap_left = 0.0
	_slowmo_left = 0.0
	_apply()


func _apply() -> void:
	if _hitstop_left > 0.0:
		_scale = HITSTOP_SCALE
	elif _slowmo_left > 0.0:
		_scale = lerpf(1.0, _slowmo_scale, _slowmo_left / _slowmo_length)
	else:
		_scale = 1.0
	if _drives_engine:
		Engine.time_scale = _scale


func _on_enemy_destroyed(
	_enemy_id: int, _kind: EnemyKind.Kind, _position: Vector3, _cause: DestroyCause.Cause
) -> void:
	_freeze(HITSTOP_SECONDS)


## A landed shot's two-frame freeze, unless one froze within HIT_HITSTOP_GAP.
func _hit_freeze() -> void:
	if _hit_gap_left > 0.0:
		return
	_hit_gap_left = HIT_HITSTOP_GAP
	_freeze(HIT_HITSTOP_SECONDS)


func _on_enemy_hit(_enemy_id: int, _position: Vector3) -> void:
	_hit_freeze()


func _on_boss_hit(_damage: int, _position: Vector3) -> void:
	_hit_freeze()


func _on_player_destroyed(_position: Vector3, _cause: DestroyCause.Cause) -> void:
	_slow(DEATH_SLOWMO_SECONDS, DEATH_SLOWMO_SCALE)


func _on_boss_defeated(_boss_id: StringName, _position: Vector3) -> void:
	_slow(BOSS_SLOWMO_SECONDS, BOSS_SLOWMO_SCALE)


func _on_boss_phase_changed(_phase: int, _phases: int) -> void:
	_freeze(PHASE_HITSTOP_SECONDS)


## A deeper slow-mo already running (the death, a boss kill) is never cut short.
func _on_perfect_evade(_position: Vector3, _overdrive: float) -> void:
	if _slowmo_left > 0.0 and _slowmo_scale <= PERFECT_EVADE_SLOWMO_SCALE:
		return
	_slow(PERFECT_EVADE_SLOWMO_SECONDS, PERFECT_EVADE_SLOWMO_SCALE)


func _on_game_state_changed(_from: GameState.Phase, to: GameState.Phase) -> void:
	if (
		to == GameState.Phase.PAUSED
		or to == GameState.Phase.TITLE
		or to == GameState.Phase.SCOREBOARD
		or to == GameState.Phase.BOOT
	):
		_restore()


func _on_settings_changed(settings: GameSettings) -> void:
	_settings = settings.copy()
	if not JuiceSettings.hitstop(_settings):
		_hitstop_left = 0.0
		_apply()
