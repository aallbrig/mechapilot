class_name PlayerBusLink
extends Node
## The one place the player mech and its input meet the Events bus (#21's
## catalog, see godot/core/README.md). Nodes report, rules decide:
##
##   reported   PlayerMech.steered       -> player.player_moved
##              PlayerMech.fired         -> player.player_fired
##              ShotPool.missed          -> player.shot_missed (when the mech has a pool)
##              PlayerMech.repaired      -> player.repair_collected
##              PlayerMech.evaded        -> player.evade_started
##              PlayerMech.dodged        -> player.hit_evaded
##              PlayerInput.device_changed -> flow.input_device_changed
##   decided    player.armor_changed (a loss)  -> PlayerMech.react_to_hit()
##              player.invulnerability_started -> PlayerMech.guard_for()
##              player.invulnerability_ended   -> PlayerMech.end_guard()
##              player.player_destroyed        -> PlayerMech.destroy()
##              player.player_respawned        -> PlayerMech.respawn() where it fell
##              player.perfect_evade           -> PlayerMech.overdrive_for()
##              run.run_started                -> end_guard(), then respawn() at the origin
##              flow.game_state_changed        -> PlayerMech.drop_queued_tap(),
##                                                PlayerInput.drop_pending_evade()
##
## Once linked, the mech stops guarding itself: the RunLedger owns the window.
## Hits are not forwarded from here: CombatTarget.strike() (through
## PlayerTarget) is the one place that announces `player_hit` (#84), so a hit
## the mech takes is counted exactly once.

## Where a new Run starts the mech.
const RUN_START: Vector3 = Vector3.ZERO

var _player: PlayerMech
var _input: PlayerInput
var _errors: int = 0


## Wire `player` and `input` to `bus` (the Events autoload, or a test bus).
func link(bus: EventBus, player: PlayerMech, input: PlayerInput) -> void:
	_player = player
	_input = input
	player.self_guarding = false
	_check(player.steered.connect(bus.player.announce_player_moved) as Error)
	_check(player.fired.connect(bus.player.announce_player_fired) as Error)
	if player.shots != null:
		_check(player.shots.missed.connect(bus.player.announce_shot_missed) as Error)
	_check(player.repaired.connect(bus.player.announce_repair_collected) as Error)
	_check(player.evaded.connect(bus.player.announce_evade_started) as Error)
	_check(player.dodged.connect(bus.player.announce_hit_evaded) as Error)
	_check(bus.player.perfect_evade.connect(_on_perfect_evade) as Error)
	_check(input.device_changed.connect(bus.flow.announce_input_device_changed) as Error)
	_check(bus.player.armor_changed.connect(_on_armor_changed) as Error)
	_check(bus.player.invulnerability_started.connect(player.guard_for) as Error)
	_check(bus.player.invulnerability_ended.connect(player.end_guard) as Error)
	_check(bus.player.player_destroyed.connect(_on_player_destroyed) as Error)
	_check(bus.player.player_respawned.connect(_on_player_respawned) as Error)
	_check(bus.run.run_started.connect(_on_run_started) as Error)
	_check(bus.flow.game_state_changed.connect(_on_game_state_changed) as Error)


## Connections that failed (0 when fully linked).
func error_count() -> int:
	return _errors


func _on_armor_changed(_armor: int, _max_armor: int, delta: int) -> void:
	if delta < 0:
		_player.react_to_hit()


func _on_player_destroyed(_position: Vector3, _cause: DestroyCause.Cause) -> void:
	_player.destroy()


func _on_perfect_evade(_position: Vector3, overdrive: float) -> void:
	_player.overdrive_for(overdrive)


func _on_player_respawned() -> void:
	_player.respawn(_player.position)


func _on_run_started(_level_number: int) -> void:
	# RunLedger.start_run() zeroes its window without announcing
	# invulnerability_ended, and a linked respawn() keeps whatever window is open,
	# so a window left over from the last Run would outlive it.
	_player.end_guard()
	_player.respawn(RUN_START)


func _check(err: Error) -> void:
	if err != OK:
		_errors += 1
		push_error("PlayerBusLink: could not connect: %s" % error_string(err))


## A Tap Shot or an Evade from before a Pause (or any change of Game State)
## never fires after it.
func _on_game_state_changed(_from: GameState.Phase, _to: GameState.Phase) -> void:
	_player.drop_queued_tap()
	_input.drop_pending_evade()
