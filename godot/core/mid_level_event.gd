class_name MidLevelEvent
extends RefCounted
## The mid-Level event (#146): the beat that breaks up the Skirmish. Once per
## Level, the first time the Boss Gauge reaches RunRules.MID_EVENT_GAUGE_SHARE
## of the threshold in the Skirmish, it stages the Level's event
## (MidEventDefinition) and announces its banner. After RunRules.MID_EVENT_LEAD
## seconds the event's content arrives:
##
##   wing     its members are ordered one by one; the objective is to down
##            every one (a crash into the player downs it too, at the cost of
##            Armor). One that escapes the Play Sphere fails it at once.
##   hazards  each strip is warned, then strikes its telegraph later (never
##            less than RunRules.MIN_TELEGRAPH); the objective is to come
##            through without a hazard hit.
##   ace      the Ace flies in with its health; game/ reports shot hits, and
##            the objective is to shoot it down before the time is up, when
##            it leaves.
##
## The event ends when its objective is met or failed, or after its duration;
## a met objective's bonus rides on mid_event_ended (RunLedger scores it). Its
## clock stops while paused and while the player is destroyed. A Boss Gauge
## filled meanwhile waits for the end (LevelProgression), so the boss never
## cuts an event short; leaving play (Game Over, quit to Title) does, with no bonus.
##
## Listens: flow.game_state_changed, run.level_intro_started,
## run.boss_gauge_changed, player.player_hit, player.player_destroyed,
## player.player_respawned, enemy.enemy_destroyed, enemy.enemy_left_play_sphere,
## mid_event.wing_member_spawned and mid_event.ace_hit.
## Announces: mid_event.mid_event_started, mid_event.mid_event_clock_changed,
## mid_event.mid_event_ended, mid_event.wing_member_ordered,
## mid_event.hazard_warned, mid_event.hazard_struck, mid_event.ace_summoned,
## mid_event.ace_damaged and mid_event.ace_downed.

var _events: EventBus
var _rng: RandomNumberGenerator
var _levels: Array[LevelDefinition] = []
var _level: LevelDefinition = null
var _phase: GameState.Phase = GameState.Phase.BOOT
var _player_down: bool = false
var _staged: bool = false
var _running: bool = false
var _event: MidEventDefinition = null
var _clock: float = 0.0
var _seconds_shown: int = -1
var _ordered: int = 0
var _wave_angle: float = 0.0
var _members: Dictionary[int, bool] = {}
var _downed: int = 0
var _warned: int = 0
var _next_hazard_id: int = 1
var _strikes: Array[HazardOrder] = []
var _strike_due: Array[float] = []
var _hazard_hit: bool = false
var _ace_health: int = 0


func _init(events: EventBus, rng: RandomNumberGenerator, levels: Array[LevelDefinition]) -> void:
	_events = events
	_rng = rng
	_levels = levels.duplicate()
	var subscribed: Array[int] = [
		_events.flow.game_state_changed.connect(_on_game_state_changed),
		_events.run.level_intro_started.connect(_on_level_intro_started),
		_events.run.boss_gauge_changed.connect(_on_boss_gauge_changed),
		_events.player.player_hit.connect(_on_player_hit),
		_events.player.player_destroyed.connect(_on_player_destroyed),
		_events.player.player_respawned.connect(_on_player_respawned),
		_events.enemy.enemy_destroyed.connect(_on_enemy_destroyed),
		_events.enemy.enemy_left_play_sphere.connect(_on_enemy_left_play_sphere),
		_events.mid_event.wing_member_spawned.connect(_on_wing_member_spawned),
		_events.mid_event.ace_hit.connect(_on_ace_hit),
	]
	Subscriptions.require_ok("MidLevelEvent", subscribed)


## Advances the event's clock by `delta` seconds: its waves, warnings and
## strikes fall due, and its duration runs out. Nothing advances while
## paused, while the player is destroyed, or when no event runs.
func tick(delta: float) -> void:
	if not _running or _phase == GameState.Phase.PAUSED or _player_down or delta <= 0.0:
		return
	_clock += delta
	if _event.wing != null:
		_order_due_members()
	if _event.hazards != null:
		_warn_due_hazards()
		_strike_due_hazards()
	if not _running:
		return
	_announce_clock()
	if _clock >= _event.duration:
		_finish(_event.hazards != null and not _hazard_hit)


## True while this Level's event runs.
func is_running() -> bool:
	return _running


## The running event's definition, or null.
func current() -> MidEventDefinition:
	return _event if _running else null


## Seconds the running event has run (0 when none runs).
func elapsed() -> float:
	return _clock if _running else 0.0


## The Ace's health (0 when no Ace is in the duel).
func ace_health() -> int:
	return _ace_health


func _start() -> void:
	_staged = true
	_running = true
	_event = _level.mid_event
	_clock = 0.0
	_seconds_shown = -1
	_ordered = 0
	_members.clear()
	_downed = 0
	_warned = 0
	_strikes.clear()
	_strike_due.clear()
	_hazard_hit = false
	_ace_health = 0
	_events.mid_event.announce_mid_event_started(
		_event.kind, _event.display_name, _event.objective, _event.duration
	)
	if _event.ace != null:
		_ace_health = _event.ace.health
		_events.mid_event.announce_ace_summoned(
			_event.ace.display_name, _event.ace.health, _event.duration
		)
	_announce_clock()


func _finish(succeeded: bool) -> void:
	if not _running:
		return
	_running = false
	_strikes.clear()
	_strike_due.clear()
	_members.clear()
	_ace_health = 0
	var bonus: int = _event.bonus if succeeded else 0
	_events.mid_event.announce_mid_event_ended(_event.kind, succeeded, bonus)


func _announce_clock() -> void:
	var left: int = maxi(ceili(_event.duration - _clock), 0)
	if left != _seconds_shown:
		_seconds_shown = left
		_events.mid_event.announce_mid_event_clock_changed(left, _event.duration)


## Orders every wing member whose time has come: member j of wave w enters at
## LEAD + w * wave_gap + j * stagger, all of a wave from one side.
func _order_due_members() -> void:
	var wing: MidEventDefinition.Wing = _event.wing
	while _ordered < wing.count * wing.waves:
		var wave: int = floori(float(_ordered) / wing.count)
		var place: int = _ordered % wing.count
		var due: float = RunRules.MID_EVENT_LEAD + wave * wing.wave_gap + place * wing.stagger
		if _clock < due:
			return
		if place == 0:
			_wave_angle = _side_angle()
		_ordered += 1
		var tuning: LevelDefinition.SpawnTuning = _level.spawn
		_events.mid_event.announce_wing_member_ordered(
			SpawnOrder.new(
				wing.kind,
				_wave_angle,
				tuning.spawn_distance,
				tuning.aggression_start,
				_level.enemy_speed_scale * wing.speed_scale,
				_level.enemy_fire_rate_scale,
				false
			)
		)


## A convoy crosses from the left or the right; other wings from anywhere.
func _side_angle() -> float:
	if _event.kind == MidEvent.Kind.CONVOY:
		return 0.0 if _rng.randf() < 0.5 else PI
	return _rng.randf() * TAU


func _warn_due_hazards() -> void:
	var hazards: MidEventDefinition.Hazards = _event.hazards
	while _warned < hazards.count:
		if _clock < RunRules.MID_EVENT_LEAD + _warned * hazards.interval:
			return
		_warned += 1
		var telegraph: float = maxf(hazards.telegraph, RunRules.MIN_TELEGRAPH)
		var order: HazardOrder = HazardOrder.new(
			_next_hazard_id,
			_event.kind,
			_rng.randf_range(-hazards.reach, hazards.reach),
			hazards.half_width,
			telegraph,
			hazards.sweep_time,
			1.0 if _rng.randf() < 0.5 else -1.0
		)
		_next_hazard_id += 1
		_strikes.append(order)
		_strike_due.append(_clock + telegraph)
		_events.mid_event.announce_hazard_warned(order)


func _strike_due_hazards() -> void:
	while not _strikes.is_empty() and _running and _clock >= _strike_due[0]:
		var order: HazardOrder = _strikes.pop_front()
		_strike_due.remove_at(0)
		_events.mid_event.announce_hazard_struck(order.hazard_id, order.kind)


## A wing member is gone: downed (any cause), or escaped the Play Sphere.
func _member_gone(enemy_id: int, escaped: bool) -> void:
	if not _running or not _members.erase(enemy_id):
		return
	if escaped:
		_finish(false)
		return
	_downed += 1
	var wing: MidEventDefinition.Wing = _event.wing
	if _downed >= wing.count * wing.waves:
		_finish(true)


func _on_game_state_changed(_from: GameState.Phase, to: GameState.Phase) -> void:
	_phase = to
	if _running and to != GameState.Phase.PAUSED and not GameState.is_timed(to):
		_finish(false)
	if to == GameState.Phase.TITLE:
		_level = null


func _on_level_intro_started(
	level_number: int, _level_name: String, _objective: String, _duration: float
) -> void:
	_running = false
	_staged = false
	_player_down = false
	_event = null
	if level_number < 1 or level_number > _levels.size():
		_level = null
		return
	_level = _levels[level_number - 1]


func _on_boss_gauge_changed(points: int, threshold: int) -> void:
	if _level == null or _staged or _phase != GameState.Phase.SKIRMISH or threshold <= 0:
		return
	if float(points) >= float(threshold) * RunRules.MID_EVENT_GAUGE_SHARE:
		_start()


func _on_player_hit(source: DamageSource.Source, _position: Vector3, _attack_damage: int) -> void:
	if _running and source == DamageSource.Source.HAZARD:
		_hazard_hit = true


func _on_player_destroyed(_position: Vector3, _cause: DestroyCause.Cause) -> void:
	_player_down = true


func _on_player_respawned() -> void:
	_player_down = false


func _on_enemy_destroyed(
	enemy_id: int, _kind: EnemyKind.Kind, _position: Vector3, _cause: DestroyCause.Cause
) -> void:
	_member_gone(enemy_id, false)


func _on_enemy_left_play_sphere(enemy_id: int) -> void:
	_member_gone(enemy_id, true)


func _on_wing_member_spawned(enemy_id: int) -> void:
	if _running and _event.wing != null:
		_members[enemy_id] = true


func _on_ace_hit(damage: int, position: Vector3) -> void:
	if not _running or _ace_health <= 0 or damage <= 0 or not GameState.is_timed(_phase):
		return
	_ace_health = maxi(_ace_health - damage, 0)
	_events.mid_event.announce_ace_damaged(_ace_health, _event.ace.health)
	if _ace_health == 0:
		_events.mid_event.announce_ace_downed(position)
		_finish(true)
