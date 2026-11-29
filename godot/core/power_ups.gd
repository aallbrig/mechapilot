class_name PowerUps
extends RefCounted
## The power-up rules (#145). Drops come from a seeded table (the injected
## RandomNumberGenerator, weighted by DROP_WEIGHTS):
##
##   a Squadron                      exactly one: where its leader falls to a
##                                   shot, or, if the leader did not drop one,
##                                   at the clear's last kill
##   any other shot kill             drops one with KILL_DROP_CHANCE
##
## When the leader is the last kill, run.squadron_cleared and its
## enemy_destroyed arrive in the same event, in either order: whichever comes
## first drops, at the same spot, and the other drops nothing.
## Kills only drop in the timed phases while the player is in play. A
## collected power-up is granted whenever the mech can collect it (a pickup
## flown through during Level Clear counts, since the player earned it) and is
## active for PowerUp.DURATION seconds of timed play (the clock holds through
## Pause, the Level Intro and Level Clear, so it waits for the next Level's
## play). The clock is the one source of truth: power_up_clock_changed reports
## it every whole second, and the HUD ring follows it. One is
## active at a time: the same kind again refreshes its clock, and a different
## kind replaces the active one. Shield also ends when it absorbs a hit. A lost
## life, a new Run and the Title end the active power-up.
##
## Listens: flow.game_state_changed, run.run_started, run.level_intro_started,
## run.squadron_cleared, enemy.squadron_member_spawned, enemy.enemy_destroyed,
## enemy.enemy_left_play_sphere, player.player_destroyed,
## player.player_respawned, player.power_up_collected and player.shield_absorbed.
## Announces: player.power_up_dropped, player.power_up_started,
## player.power_up_clock_changed and player.power_up_ended.

## No power-up is active.
const NONE: int = -1
## The chance that a shot kill outside a Squadron's drop drops one. Kept low:
## Level 1 sends a Squadron every 16 s, so its drops alone reach the 1-per-
## 20-40 s target, and at 20 to 45 kills a minute this adds at most ~0.5.
const KILL_DROP_CHANCE: float = 0.01
## The drop table's weight of each PowerUp.Kind (SPREAD, RAPID, PIERCE, SHIELD).
const DROP_WEIGHTS: Array[float] = [3.0, 3.0, 2.0, 2.0]

var _events: EventBus
var _rng: RandomNumberGenerator
var _phase: GameState.Phase = GameState.Phase.BOOT
var _down: bool = false
## Leader enemy id -> its Squadron id.
var _leaders: Dictionary[int, int] = {}
## Squadrons that already dropped their one power-up this Level.
var _dropped: Dictionary[int, bool] = {}
## The whole seconds last reported by power_up_clock_changed.
var _shown_seconds: int = 0
var _active: int = NONE
var _left: float = 0.0


func _init(events: EventBus, rng: RandomNumberGenerator) -> void:
	_events = events
	_rng = rng
	var subscribed: Array[int] = [
		_events.flow.game_state_changed.connect(_on_game_state_changed),
		_events.run.run_started.connect(_on_run_started),
		_events.run.level_intro_started.connect(_on_level_intro_started),
		_events.run.squadron_cleared.connect(_on_squadron_cleared),
		_events.enemy.squadron_member_spawned.connect(_on_squadron_member_spawned),
		_events.enemy.enemy_destroyed.connect(_on_enemy_destroyed),
		_events.enemy.enemy_left_play_sphere.connect(_on_enemy_left_play_sphere),
		_events.player.player_destroyed.connect(_on_player_destroyed),
		_events.player.player_respawned.connect(_on_player_respawned),
		_events.player.power_up_collected.connect(_on_power_up_collected),
		_events.player.shield_absorbed.connect(_on_shield_absorbed),
	]
	Subscriptions.require_ok("PowerUps", subscribed)


## Runs the active power-up's clock on by `delta` seconds of timed play,
## reports it each whole second, and ends the power-up when it runs out.
func tick(delta: float) -> void:
	if _active == NONE or delta <= 0.0 or not GameState.is_timed(_phase):
		return
	_left -= delta
	if _left <= 1e-6:
		_end()
		return
	var seconds: int = ceili(_left)
	if seconds != _shown_seconds:
		_shown_seconds = seconds
		_events.player.announce_power_up_clock_changed(_active as PowerUp.Kind, _left)


## The active PowerUp.Kind, or NONE (-1).
func active() -> int:
	return _active


## Seconds left on the active power-up (0 when none is active).
func time_left() -> float:
	return maxf(_left, 0.0) if _active != NONE else 0.0


## A pick from the seeded drop table.
func roll_kind() -> PowerUp.Kind:
	var total: float = 0.0
	for weight: float in DROP_WEIGHTS:
		total += weight
	var roll: float = _rng.randf() * total
	for kind: int in DROP_WEIGHTS.size():
		roll -= DROP_WEIGHTS[kind]
		if roll < 0.0:
			return kind as PowerUp.Kind
	return (DROP_WEIGHTS.size() - 1) as PowerUp.Kind


func _drop(position: Vector3) -> void:
	_events.player.announce_power_up_dropped(roll_kind(), position)


func _end() -> void:
	if _active == NONE:
		return
	var ended: PowerUp.Kind = _active as PowerUp.Kind
	_active = NONE
	_left = 0.0
	_events.player.announce_power_up_ended(ended)


func _can_drop() -> bool:
	return GameState.is_timed(_phase) and not _down


func _on_game_state_changed(_from: GameState.Phase, to: GameState.Phase) -> void:
	_phase = to
	if to == GameState.Phase.TITLE:
		_end()
		_forget_squadrons()


func _on_run_started(_level_number: int) -> void:
	_end()
	_down = false
	_forget_squadrons()


func _on_level_intro_started(
	_level_number: int, _level_name: String, _objective: String, _duration: float
) -> void:
	_forget_squadrons()


func _forget_squadrons() -> void:
	_leaders.clear()
	_dropped.clear()


## Drops Squadron `squadron_id`'s one power-up at `position`, unless it has.
func _drop_for_squadron(squadron_id: int, position: Vector3) -> void:
	if _dropped.has(squadron_id):
		return
	_dropped[squadron_id] = true
	_drop(position)


func _on_squadron_member_spawned(enemy_id: int, squadron_id: int, _size: int, leader: bool) -> void:
	if leader and squadron_id != 0:
		_leaders[enemy_id] = squadron_id


func _on_enemy_destroyed(
	enemy_id: int, _kind: EnemyKind.Kind, position: Vector3, cause: DestroyCause.Cause
) -> void:
	var squadron_id: int = 0
	if _leaders.has(enemy_id):
		squadron_id = _leaders[enemy_id]
		var _forgot: bool = _leaders.erase(enemy_id)
	if cause != DestroyCause.Cause.SHOT or not _can_drop():
		return
	if squadron_id != 0:
		_drop_for_squadron(squadron_id, position)
	elif _rng.randf() < KILL_DROP_CHANCE:
		_drop(position)


func _on_enemy_left_play_sphere(enemy_id: int) -> void:
	var _was_leader: bool = _leaders.erase(enemy_id)


func _on_squadron_cleared(squadron_id: int, _bonus: int, position: Vector3) -> void:
	if _can_drop():
		_drop_for_squadron(squadron_id, position)


func _on_player_destroyed(_position: Vector3, _cause: DestroyCause.Cause) -> void:
	_down = true
	_end()


func _on_player_respawned() -> void:
	_down = false


func _on_power_up_collected(kind: PowerUp.Kind, _position: Vector3) -> void:
	if _down or _phase == GameState.Phase.TITLE:
		return
	if _active != NONE and _active != kind:
		_end()
	_active = kind
	_left = PowerUp.DURATION
	_shown_seconds = ceili(_left)
	_events.player.announce_power_up_started(kind, PowerUp.DURATION)


func _on_shield_absorbed(_position: Vector3) -> void:
	if _active == PowerUp.Kind.SHIELD:
		_end()
