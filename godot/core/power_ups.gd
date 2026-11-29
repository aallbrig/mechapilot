class_name PowerUps
extends RefCounted
## The power-up rules (#145). Drops come from a seeded table (the injected
## RandomNumberGenerator, weighted by DROP_WEIGHTS):
##
##   a Squadron leader's shot kill   always drops one where it fell
##   a Squadron clear                always drops one at the last kill
##   any other shot kill             drops one with KILL_DROP_CHANCE
##
## A leader's drop waits for the next tick(): when the leader was the last
## member and its kill cleared the Squadron (run.squadron_cleared follows the
## kill within the same event, before or after this class hears the kill), the
## clear's drop stands for both, so two pickups never land on one spot.
## Kills only drop in the timed phases while the player is in play. A
## collected power-up is active for PowerUp.DURATION seconds of timed play
## (the clock holds through Pause, the Level Intro and Level Clear). One is
## active at a time: the same kind again refreshes its clock, and a different
## kind replaces the active one. Shield also ends when it absorbs a hit. A lost
## life, a new Run and the Title end the active power-up.
##
## Listens: flow.game_state_changed, run.run_started, run.level_intro_started,
## run.squadron_cleared, enemy.squadron_member_spawned, enemy.enemy_destroyed,
## enemy.enemy_left_play_sphere, player.player_destroyed,
## player.player_respawned, player.power_up_collected and player.shield_absorbed.
## Announces: player.power_up_dropped, player.power_up_started and
## player.power_up_ended.

## No power-up is active.
const NONE: int = -1
## The chance that a shot kill that is neither a leader nor a clear drops one.
const KILL_DROP_CHANCE: float = 0.03
## The drop table's weight of each PowerUp.Kind (SPREAD, RAPID, PIERCE, SHIELD).
const DROP_WEIGHTS: Array[float] = [3.0, 3.0, 2.0, 2.0]

var _events: EventBus
var _rng: RandomNumberGenerator
var _phase: GameState.Phase = GameState.Phase.BOOT
var _down: bool = false
## Leader enemy id -> its Squadron id.
var _leaders: Dictionary[int, int] = {}
## Squadron id -> where its leader fell, until the next tick() drops it.
var _leader_drops: Dictionary[int, Vector3] = {}
## Squadrons cleared since the last tick().
var _cleared: Dictionary[int, bool] = {}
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


## Drops what the leaders' kills left, then runs the active power-up's clock
## on by `delta` seconds of timed play, and ends it when it runs out.
func tick(delta: float) -> void:
	for squadron_id: int in _leader_drops:
		_drop(_leader_drops[squadron_id])
	_leader_drops.clear()
	_cleared.clear()
	if _active == NONE or delta <= 0.0 or not GameState.is_timed(_phase):
		return
	_left -= delta
	if _left <= 1e-6:
		_end()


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
	_leader_drops.clear()
	_cleared.clear()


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
		if not _cleared.has(squadron_id):
			_leader_drops[squadron_id] = position
	elif _rng.randf() < KILL_DROP_CHANCE:
		_drop(position)


func _on_enemy_left_play_sphere(enemy_id: int) -> void:
	var _was_leader: bool = _leaders.erase(enemy_id)


func _on_squadron_cleared(squadron_id: int, _bonus: int, position: Vector3) -> void:
	var _leader_dropped: bool = _leader_drops.erase(squadron_id)
	_cleared[squadron_id] = true
	if _can_drop():
		_drop(position)


func _on_player_destroyed(_position: Vector3, _cause: DestroyCause.Cause) -> void:
	_down = true
	_end()


func _on_player_respawned() -> void:
	_down = false


func _on_power_up_collected(kind: PowerUp.Kind, _position: Vector3) -> void:
	if _down or not GameState.is_play(_phase):
		return
	if _active != NONE and _active != kind:
		_end()
	_active = kind
	_left = PowerUp.DURATION
	_events.player.announce_power_up_started(kind, PowerUp.DURATION)


func _on_shield_absorbed(_position: Vector3) -> void:
	if _active == PowerUp.Kind.SHIELD:
		_end()
