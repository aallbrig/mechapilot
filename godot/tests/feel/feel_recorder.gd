class_name FeelRecorder
extends RefCounted
## Measures one Level's pacing (#140) for the game-feel skill: dead air, what
## is on screen, kills, close calls, damage, the length of the Skirmish and of
## the boss fight, the Boss Gauge's flat stretches, which enemy kinds were seen
## and the hits that came without a telegraph. FeelMetrics names each metric;
## godot/tests/feel/bands.json holds their target bands.
##
## It only listens: the Events bus for what the rules decided, and one
## FeelFrame per physics tick (sample()) for what the scene shows. It never
## announces and never calls the rules (the contract of ui/dev/dev_telemetry.gd).
## "On screen" is inside `camera`'s view frustum (Camera3D.is_position_in_frustum).
##
## Time is its own clock, moved on by sample(): each frame stands for the
## `delta` seconds that follow it, and bus events land at the clock's current
## time (between two frames). So tests with known frames get exact answers.
##
## Windows: the Skirmish runs from the target Level's SKIRMISH to its Boss
## Warning; the fight runs from the Skirmish to the boss's defeat (or the end of
## the Level, or the Run). Per-minute rates of kills and shots use the Skirmish;
## close calls and damage use the whole fight.
##
## Close calls: a hostile (enemy, boss or projectile) whose gap to the mech
## falls to CLOSE_CALL_RADIUS or less is near; when it leaves (its gap grows
## past CLOSE_CALL_RADIUS + CLOSE_CALL_EXIT_MARGIN, so jitter at the edge is
## one pass) or leaves play, that is one close call, unless it hit the mech.
## Each player_hit is pinned on the hostile closest to the mech in the frame
## before it. Nothing counts while the mech is destroyed, and a pass that is
## near while the mech is invulnerable (hits pass through it then) is no close
## call either.
##
## Telegraphs come from the bus (enemy.enemy_telegraph_started and
## boss.boss_telegraph_started). A hostile is warned from the first frame it
## shows on screen; a projectile is warned from the telegraph it was fired
## from, when that telegraph started on screen: a new projectile belongs to the
## closest hostile with an open telegraph (one no shot has claimed yet, under
## TELL_MAX_AGE old; a volley's shots in one frame share it). A hit is
## untelegraphed unless its hostile was warned TELEGRAPH_LEAD seconds or more
## before it.

enum Stage { WAITING, SKIRMISH, WARNING, BOSS, DONE }

## Close-call distance (units, between the mech's surface and the hostile's).
const CLOSE_CALL_RADIUS: float = 1.5
## A near hostile must move this much further out before its pass is over.
const CLOSE_CALL_EXIT_MARGIN: float = 0.5
## A hit needs a warning at least this long before it (seconds).
const TELEGRAPH_LEAD: float = 0.3
## A telegraph older than this no longer explains a new projectile (seconds).
const TELL_MAX_AGE: float = 3.0
const SECONDS_PER_MINUTE: float = 60.0


## What the recorder remembers about one hostile while it is in play.
class Track:
	extends RefCounted

	## Clock time it was first warned of, or -1.
	var warned_at: float = -1.0
	## Its latest telegraph: when it started (-1 when it started off screen),
	## whether a projectile may still claim it, and when one first did.
	var tell_at: float = -1.0
	var tell_open: bool = false
	var tell_started: float = -1.0
	var claimed_at: float = -1.0
	var near: bool = false
	## It hit the mech during its current pass.
	var struck: bool = false


var _camera: Camera3D
var _level: int = 0
var _metrics: FeelMetrics = FeelMetrics.new()
var _now: float = 0.0
var _level_seen: int = 0
var _stage: Stage = Stage.WAITING
var _skirmish_at: float = 0.0
var _warning_at: float = -1.0
var _defeated_at: float = -1.0
## Clock time the boss fight was closed by Level Clear or Victory, or -1.
var _closed_at: float = -1.0
var _skirmish_time: float = 0.0
var _fight_time: float = 0.0
var _dead_run: float = 0.0
var _dead_total: float = 0.0
var _dead_longest: float = 0.0
var _first_contact: float = -1.0
var _enemy_counts: Array[int] = []
var _shot_counts: Array[int] = []
var _shot_kills: int = 0
var _fired: int = 0
var _gauge: int = 0
var _last_rise: float = 0.0
var _flat_longest: float = 0.0
## EnemyKind.Kind -> seconds into the Skirmish it was first on screen.
var _kind_seen: Dictionary[int, float] = {}
var _close_calls: int = 0
var _hits: int = 0
var _untelegraphed: int = 0
var _down: bool = false
var _invulnerable: bool = false
var _tracks: Dictionary[int, Track] = {}
var _last: Array[FeelFrame.Hostile] = []


## Records Level `level_number` as announced on `bus`, judging "on screen"
## through `camera` (which must be in the scene tree). `roster` is the
## Level's enemy kind ids.
func _init(
	bus: EventBus, camera: Camera3D, level_number: int, roster: Array[StringName] = []
) -> void:
	_camera = camera
	_level = level_number
	_metrics.level = level_number
	_metrics.roster = roster.duplicate()
	var subscribed: Array[int] = [
		bus.flow.game_state_changed.connect(_on_game_state_changed),
		bus.run.level_intro_started.connect(_on_level_intro_started),
		bus.run.boss_gauge_changed.connect(_on_boss_gauge_changed),
		bus.run.run_ended.connect(_on_run_ended),
		bus.player.player_fired.connect(_on_player_fired),
		bus.player.player_hit.connect(_on_player_hit),
		bus.player.player_destroyed.connect(_on_player_destroyed),
		bus.player.player_respawned.connect(_on_player_respawned),
		bus.player.invulnerability_started.connect(_on_invulnerability_started),
		bus.player.invulnerability_ended.connect(_on_invulnerability_ended),
		bus.enemy.enemy_destroyed.connect(_on_enemy_destroyed),
		bus.enemy.enemy_telegraph_started.connect(_on_enemy_telegraph_started),
		bus.boss.boss_defeated.connect(_on_boss_defeated),
		bus.boss.boss_telegraph_started.connect(_on_boss_telegraph_started),
	]
	if subscribed.count(OK) != subscribed.size():
		push_error("FeelRecorder: could not hear the bus")


## True once the target Level is over (boss defeated, Level closed or Run ended).
func is_finished() -> bool:
	return _stage == Stage.DONE


## True once the target Level's Boss Warning has started (its Skirmish is over).
func has_warned() -> bool:
	return _warning_at >= 0.0


## True from the target Level's Skirmish on.
func has_started() -> bool:
	return _stage != Stage.WAITING


## The clock: seconds of frames sampled so far.
func now() -> float:
	return _now


## Takes in one physics tick: `frame` shows the scene for the next `delta` seconds.
func sample(delta: float, frame: FeelFrame) -> void:
	if delta <= 0.0:
		return
	var t: float = _now
	var fighting: bool = _stage in [Stage.SKIRMISH, Stage.WARNING, Stage.BOSS]
	var on_screen: Array[bool] = []
	var seen: Dictionary[int, bool] = {}
	for hostile: FeelFrame.Hostile in frame.hostiles:
		on_screen.append(_camera.is_position_in_frustum(hostile.position))
		seen[hostile.id] = true
	for i: int in frame.hostiles.size():
		var hostile: FeelFrame.Hostile = frame.hostiles[i]
		if hostile.is_shot and not _tracks.has(hostile.id):
			_track(hostile.id).warned_at = _claim_tell(hostile, frame, t)
		var track: Track = _track(hostile.id)
		if track.warned_at < 0.0 and on_screen[i]:
			track.warned_at = t
		if fighting and not _down:
			_follow_pass(track, hostile.gap)
	for id: int in _tracks.keys():
		if not seen.has(id):
			if _tracks[id].near:
				_resolve_pass(_tracks[id])
			var _gone: bool = _tracks.erase(id)
	if _stage == Stage.SKIRMISH:
		_count_skirmish(frame, on_screen, t, delta)
	if fighting:
		_fight_time += delta
	_last = frame.hostiles.duplicate()
	_now += delta


## What the Level measured so far (final once is_finished()).
func metrics() -> FeelMetrics:
	var m: FeelMetrics = _metrics
	if _stage == Stage.WAITING:
		return m
	var skirmish_end: float = _warning_at if _warning_at >= 0.0 else _now
	if _skirmish_time > 0.0:
		var minutes: float = _skirmish_time / SECONDS_PER_MINUTE
		m.put(&"dead_air_share", _dead_total / _skirmish_time)
		m.put(&"dead_air_longest_s", maxf(_dead_longest, _dead_run))
		m.put(&"enemies_on_screen_p50", median(_enemy_counts))
		m.put(&"hostile_shots_on_screen_p50", median(_shot_counts))
		m.put(&"kills_per_min", _shot_kills / minutes)
		m.put(&"gauge_flat_longest_s", maxf(_flat_longest, skirmish_end - _last_rise))
	if _first_contact >= 0.0:
		m.put(&"first_contact_s", _first_contact)
	if _shot_kills > 0:
		m.put(&"shots_per_kill", float(_fired) / _shot_kills)
	if _fight_time > 0.0:
		var fight_minutes: float = _fight_time / SECONDS_PER_MINUTE
		m.put(&"close_calls_per_min", _close_calls / fight_minutes)
		m.put(&"damage_events_per_min", _hits / fight_minutes)
	m.put(&"untelegraphed_hits", _untelegraphed)
	if _warning_at >= 0.0:
		var skirmish: float = _warning_at - _skirmish_at
		m.put(&"skirmish_s", skirmish)
		var by_half: int = 0
		for kind: int in _kind_seen:
			if _kind_seen[kind] <= skirmish * 0.5:
				by_half += 1
		m.put(&"kinds_seen_by_half", by_half)
		if _defeated_at >= 0.0:
			m.put(&"boss_fight_s", _defeated_at - _warning_at)
	return m


## The median of `counts` (the mean of the middle two for an even count); 0 when empty.
static func median(counts: Array[int]) -> float:
	if counts.is_empty():
		return 0.0
	var sorted: Array[int] = counts.duplicate()
	sorted.sort()
	var middle: int = sorted.size() >> 1
	if sorted.size() % 2 == 1:
		return float(sorted[middle])
	return (sorted[middle - 1] + sorted[middle]) * 0.5


func _track(id: int) -> Track:
	if not _tracks.has(id):
		_tracks[id] = Track.new()
	return _tracks[id]


## When the player was warned of a new projectile: the on-screen start of the
## open telegraph it was fired from (the closest such hostile in `frame`), or
## -1 when none explains it.
func _claim_tell(shot: FeelFrame.Hostile, frame: FeelFrame, t: float) -> float:
	var best: FeelFrame.Hostile = null
	for source: FeelFrame.Hostile in frame.hostiles:
		if source.is_shot or not _tracks.has(source.id):
			continue
		var track: Track = _tracks[source.id]
		var open: bool = track.tell_open and t - track.tell_started <= TELL_MAX_AGE
		if not open and track.claimed_at != t:
			continue
		if (
			best == null
			or source.position.distance_to(shot.position) < best.position.distance_to(shot.position)
		):
			best = source
	if best == null:
		return -1.0
	var claimed: Track = _tracks[best.id]
	claimed.tell_open = false
	claimed.claimed_at = t
	return claimed.tell_at


func _follow_pass(track: Track, gap: float) -> void:
	if gap <= CLOSE_CALL_RADIUS:
		track.near = true
		track.struck = track.struck or _invulnerable
	elif track.near and gap > CLOSE_CALL_RADIUS + CLOSE_CALL_EXIT_MARGIN:
		_resolve_pass(track)


func _resolve_pass(track: Track) -> void:
	if not track.struck:
		_close_calls += 1
	track.near = false
	track.struck = false


func _count_skirmish(frame: FeelFrame, on_screen: Array[bool], t: float, delta: float) -> void:
	var enemies: int = 0
	var shots: int = 0
	for i: int in frame.hostiles.size():
		if not on_screen[i]:
			continue
		var hostile: FeelFrame.Hostile = frame.hostiles[i]
		if hostile.is_shot:
			shots += 1
		elif hostile.is_enemy():
			enemies += 1
			if not _kind_seen.has(hostile.kind):
				_kind_seen[hostile.kind] = t - _skirmish_at
	_enemy_counts.append(enemies)
	_shot_counts.append(shots)
	if enemies > 0:
		if _first_contact < 0.0:
			_first_contact = t - _skirmish_at
		_dead_longest = maxf(_dead_longest, _dead_run)
		_dead_run = 0.0
	else:
		_dead_run += delta
		_dead_total += delta
	_skirmish_time += delta


func _end(outcome: String) -> void:
	if _stage == Stage.WAITING or _stage == Stage.DONE:
		return
	if _stage == Stage.SKIRMISH:
		_flat_longest = maxf(_flat_longest, _now - _last_rise)
	_stage = Stage.DONE
	_metrics.outcome = outcome


func _on_game_state_changed(_from: GameState.Phase, to: GameState.Phase) -> void:
	match to:
		GameState.Phase.SKIRMISH:
			if _stage == Stage.WAITING and _level_seen == _level:
				_stage = Stage.SKIRMISH
				_skirmish_at = _now
				_last_rise = _now
		GameState.Phase.BOSS_WARNING:
			if _stage == Stage.SKIRMISH:
				_stage = Stage.WARNING
				_warning_at = _now
				_flat_longest = maxf(_flat_longest, _now - _last_rise)
		GameState.Phase.BOSS_FIGHT:
			if _stage == Stage.WARNING:
				_stage = Stage.BOSS
		GameState.Phase.GAME_OVER:
			_end(FeelMetrics.OUTCOME_GAME_OVER)
		GameState.Phase.LEVEL_CLEAR, GameState.Phase.VICTORY, GameState.Phase.TITLE:
			if _stage == Stage.BOSS:
				_closed_at = _now
			_end(FeelMetrics.OUTCOME_SKIPPED)
		_:
			pass


func _on_level_intro_started(level_number: int, _n: String, _o: String, _d: float) -> void:
	_level_seen = level_number
	if _stage == Stage.WAITING:
		_gauge = 0


func _on_boss_gauge_changed(points: int, _threshold: int) -> void:
	if _stage != Stage.SKIRMISH:
		return
	if points > _gauge:
		_flat_longest = maxf(_flat_longest, _now - _last_rise)
		_last_rise = _now
	_gauge = points


func _on_run_ended(summary: RunSummary) -> void:
	_end(FeelMetrics.OUTCOME_CLEARED if summary.victory else FeelMetrics.OUTCOME_GAME_OVER)


func _on_player_fired(_origin: Vector3, _direction: Vector3) -> void:
	if _stage == Stage.SKIRMISH:
		_fired += 1


func _on_player_hit(_source: DamageSource.Source, _position: Vector3, _damage: int) -> void:
	if not _stage in [Stage.SKIRMISH, Stage.WARNING, Stage.BOSS]:
		return
	_hits += 1
	var culprit: FeelFrame.Hostile = null
	for hostile: FeelFrame.Hostile in _last:
		if culprit == null or hostile.gap < culprit.gap:
			culprit = hostile
	if culprit == null or not _tracks.has(culprit.id):
		_untelegraphed += 1
		return
	var track: Track = _tracks[culprit.id]
	track.struck = true
	if track.warned_at < 0.0 or _now - track.warned_at < TELEGRAPH_LEAD:
		_untelegraphed += 1


func _on_player_destroyed(_position: Vector3, _cause: DestroyCause.Cause) -> void:
	_down = true
	for id: int in _tracks:
		_tracks[id].near = false
		_tracks[id].struck = false


func _on_player_respawned() -> void:
	_down = false


func _on_invulnerability_started(_duration: float) -> void:
	_invulnerable = true
	for id: int in _tracks:
		if _tracks[id].near:
			_tracks[id].struck = true


func _on_invulnerability_ended() -> void:
	_invulnerable = false


func _on_enemy_destroyed(
	_enemy_id: int, _kind: EnemyKind.Kind, _position: Vector3, cause: DestroyCause.Cause
) -> void:
	if _stage == Stage.SKIRMISH and cause == DestroyCause.Cause.SHOT:
		_shot_kills += 1


## LevelProgression hears boss_defeated first and closes the Level before this
## does, so a defeat at the moment the boss fight closed is the Level's clear.
func _on_enemy_telegraph_started(enemy_id: int, _kind: EnemyKind.Kind, at: Vector3) -> void:
	_tell(enemy_id, at)


func _on_boss_telegraph_started(_attack_id: StringName, at: Vector3) -> void:
	_tell(FeelFrame.BOSS_ID, at)


func _tell(id: int, at: Vector3) -> void:
	var track: Track = _track(id)
	track.tell_open = true
	track.tell_started = _now
	track.claimed_at = -1.0
	track.tell_at = _now if _camera.is_position_in_frustum(at) else -1.0


func _on_boss_defeated(_boss_id: StringName, _position: Vector3) -> void:
	var just_closed: bool = _stage == Stage.DONE and _closed_at >= 0.0 and _closed_at == _now
	if _stage != Stage.BOSS and not just_closed:
		return
	_defeated_at = _now
	_end(FeelMetrics.OUTCOME_CLEARED)
	_metrics.outcome = FeelMetrics.OUTCOME_CLEARED
