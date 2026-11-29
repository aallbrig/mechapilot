class_name AceDuel
extends Node3D
## Brings in the Ace of a mid-Level Ace duel (#146) and runs it. On
## `ace_summoned` it builds the AceFighter from the current Level's event,
## which swoops in and duels; on `ace_downed` it falls; when the event ends
## with the Ace still flying (its time is up) it climbs away. Player shots
## reach it through resolve_shot(). The rules decide its health and the one
## shoot-down (MidLevelEvent); the duel only reports hits.
##
## It shares the enemy field's projectiles and target, runs while in play,
## and removes the Ace at once when a Level starts or play stops.
##
## Listens: flow.game_state_changed, run.level_intro_started,
## mid_event.ace_summoned, mid_event.ace_downed and mid_event.mid_event_ended.
## Announces (through AceFighter): mid_event.ace_hit.

## The Ace's attack telegraph started at `position` (charge SFX hook, the same
## shape as EnemyField.enemy_telegraphed).
signal ace_telegraphed(position: Vector3, kind: EnemyKind.Kind)

const NO_LOOKS: Array[EnemyLook] = []

var _events: EventBus
var _levels: Array[LevelDefinition] = []
var _field: EnemyField
var _level: LevelDefinition = null
var _ace: AceFighter = null
var _glows: TelegraphGlows = TelegraphGlows.new()


func _init() -> void:
	_glows.name = "AceGlow"
	add_child(_glows)


## Wire the duel: the bus, the Levels (for the Ace's data and the player's
## shot damage) and the enemy field whose shots and target it shares.
func setup(events: EventBus, levels: Array[LevelDefinition], field: EnemyField) -> void:
	_events = events
	_levels = levels.duplicate()
	_field = field
	var subscribed: Array[int] = [
		_events.flow.game_state_changed.connect(_on_game_state_changed),
		_events.run.level_intro_started.connect(_on_level_intro_started),
		_events.mid_event.ace_summoned.connect(_on_ace_summoned),
		_events.mid_event.ace_downed.connect(_on_ace_downed),
		_events.mid_event.mid_event_ended.connect(_on_mid_event_ended),
	]
	if subscribed.count(OK) != subscribed.size():
		push_error("AceDuel: could not subscribe to the bus")


## Advance the Ace `delta` seconds.
func step(delta: float) -> void:
	if _ace == null or _level == null:
		return
	_ace.step(delta, _field.player_target(), _field.shots(), _level.enemy_bullet_speed_scale)
	var looks: Array[EnemyLook] = []
	if _ace != null:
		looks.append(_ace.look())
	_glows.show_glows(looks)


## A player shot of contact `shot_radius` at `at`. Returns true when it
## struck the Ace, so the caller spends the shot.
func resolve_shot(at: Vector3, shot_radius: float) -> bool:
	return _ace != null and _ace.resolve_shot(at, shot_radius)


## The Ace in play, or null.
func ace() -> AceFighter:
	return _ace


func _remove_ace() -> void:
	if _ace != null:
		_ace.free()
		_ace = null
	_glows.show_glows(NO_LOOKS)


func _on_ace_summoned(_ace_name: String, _health: int, _duration: float) -> void:
	_remove_ace()
	if _level == null or _level.mid_event.ace == null or _field.player_target() == null:
		push_error("AceDuel: no Ace in the current Level")
		return
	_ace = AceFighter.new()
	_ace.name = "Ace"
	add_child(_ace)
	var errs: Array[int] = [
		_ace.telegraphed.connect(_on_telegraphed),
		_ace.gone.connect(_on_gone),
	]
	if errs.count(OK) != errs.size():
		push_error("AceDuel: could not watch the Ace")
	_ace.begin(
		_events,
		_level.mid_event.ace,
		_field.player_target().position(),
		_level.player.projectile_damage
	)


func _on_ace_downed(_position: Vector3) -> void:
	if _ace != null:
		_ace.down()


func _on_mid_event_ended(_kind: MidEvent.Kind, _succeeded: bool, _bonus: int) -> void:
	if _ace != null:
		_ace.leave()


func _on_telegraphed(telegraphing: AceFighter) -> void:
	ace_telegraphed.emit(telegraphing.position, AceFighter.LOOK_KIND)


func _on_gone(_gone_ace: AceFighter) -> void:
	# Freed after the signal returns, never from inside the Ace's own step.
	var leaving: AceFighter = _ace
	_ace = null
	_glows.show_glows(NO_LOOKS)
	if leaving != null:
		leaving.queue_free()


func _on_game_state_changed(_from: GameState.Phase, to: GameState.Phase) -> void:
	if not GameState.is_play(to) and to != GameState.Phase.PAUSED:
		_remove_ace()


func _on_level_intro_started(
	level_number: int, _level_name: String, _objective: String, _duration: float
) -> void:
	_remove_ace()
	if level_number < 1 or level_number > _levels.size():
		_level = null
		return
	_level = _levels[level_number - 1]
