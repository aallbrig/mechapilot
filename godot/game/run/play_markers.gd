class_name PlayMarkers
extends Node
## Console markers that let the browser tests (tests/e2e/web-smoke.mjs and the
## playtest, tests/e2e/playtest/) see real play in the browser: a Level's
## Skirmish began, the player fired a shot (once per Run), the mech flew under
## thrust from the move input (once per Run; PlayerMech.thrust past its dead
## zone: nothing but the pilot's move intent sets it), a Developer command the
## rules applied, and a boss summoned. One line per fact, never per frame.

## Printed with each marker line, for whoever watches (tests).
signal marker_printed(line: String)

const PLAY_MARKER: String = "mechapilot: level %d in play"
const FIRED_MARKER: String = "mechapilot: player fired"
const STEERED_MARKER: String = "mechapilot: player steered"
const DEV_COMMAND_MARKER: String = "mechapilot: dev command %s applied"
const BOSS_MARKER: String = "mechapilot: boss %s summoned"

var _mech: PlayerMech
var _fired: bool = false
var _steered: bool = false


## Watch `events` and `mech`. Call once.
func setup(events: EventBus, mech: PlayerMech) -> void:
	_mech = mech
	var subscribed: Array[int] = [
		events.run.run_started.connect(_on_run_started),
		events.run.level_intro_completed.connect(_on_level_in_play),
		events.player.player_fired.connect(_on_fired),
		events.dev.dev_command_applied.connect(_on_dev_command_applied),
		events.boss.boss_summoned.connect(_on_boss_summoned),
	]
	if subscribed.count(OK) != subscribed.size():
		push_error("PlayMarkers: could not subscribe to the bus")
	set_physics_process(false)


func _physics_process(_delta: float) -> void:
	if not _steered and _mech.thrust > _mech.tuning.thrust_deadzone:
		_steered = true
		set_physics_process(false)
		_mark(STEERED_MARKER)


func _mark(line: String) -> void:
	print(line)
	marker_printed.emit(line)


func _on_run_started(_level_number: int) -> void:
	_fired = false
	_steered = false
	set_physics_process(true)


func _on_level_in_play(level_number: int) -> void:
	_mark(PLAY_MARKER % level_number)


func _on_fired(_origin: Vector3, _direction: Vector3) -> void:
	if not _fired:
		_fired = true
		_mark(FIRED_MARKER)


func _on_dev_command_applied(command: DevCommand.Command) -> void:
	_mark(DEV_COMMAND_MARKER % DevCommand.Command.keys()[command])


func _on_boss_summoned(boss_id: StringName, _name: String, _health: int, _phases: int) -> void:
	_mark(BOSS_MARKER % boss_id)
