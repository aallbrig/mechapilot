class_name RumbleDirector
extends Node
## Gamepad rumble (#73: on hits and on boss kills, and it can be turned off;
## #143: on a Squadron clear; #145: on a power-up pickup and a Shield pop).
## A hit rumbles more the more Armor it costs; the player's death and a boss
## kill rumble hard. The rumble setting silences it.
##
## It vibrates the connected gamepads only once drive_input() is called
## (main.gd); tests read the `rumbled` signal instead.

## A rumble was decided: motor strengths (0..1) and how long (s).
signal rumbled(weak: float, strong: float, seconds: float)

## A hit: the base strengths, what each Armor point lost adds, and how long.
const HIT_WEAK: float = 0.35
const HIT_STRONG: float = 0.25
const HIT_PER_POINT: float = 0.012
const HIT_SECONDS: float = 0.18
const DEATH_WEAK: float = 0.8
const DEATH_STRONG: float = 1.0
const DEATH_SECONDS: float = 0.6
const BOSS_WEAK: float = 1.0
const BOSS_STRONG: float = 1.0
const BOSS_SECONDS: float = 0.9
## A Squadron clear (#143): a short, bright buzz.
const SQUADRON_WEAK: float = 0.6
const SQUADRON_STRONG: float = 0.3
const SQUADRON_SECONDS: float = 0.25
## A power-up pickup (#145): a light tick; the Shield popping: a firmer thud.
const POWER_UP_WEAK: float = 0.35
const POWER_UP_STRONG: float = 0.0
const POWER_UP_SECONDS: float = 0.12
const SHIELD_POP_WEAK: float = 0.5
const SHIELD_POP_STRONG: float = 0.45
const SHIELD_POP_SECONDS: float = 0.22

var _settings: GameSettings = GameSettings.new()
var _drives_input: bool = false


## Subscribe to `bus` (the Events autoload, or a test bus).
func bind(bus: EventBus) -> void:
	(
		BusLinks
		. require_ok(
			"RumbleDirector",
			[
				bus.player.armor_changed.connect(_on_armor_changed),
				bus.player.player_destroyed.connect(_on_player_destroyed),
				bus.boss.boss_defeated.connect(_on_boss_defeated),
				bus.run.squadron_cleared.connect(_on_squadron_cleared),
				bus.player.power_up_collected.connect(_on_power_up_collected),
				bus.player.shield_absorbed.connect(_on_shield_absorbed),
				bus.profile.settings_changed.connect(_on_settings_changed),
			]
		)
	)


## From now on, vibrate the connected gamepads (the game, not tests).
func drive_input() -> void:
	_drives_input = true


func _rumble(weak: float, strong: float, seconds: float) -> void:
	if not JuiceSettings.rumble(_settings):
		return
	var w: float = clampf(weak, 0.0, 1.0)
	var s: float = clampf(strong, 0.0, 1.0)
	rumbled.emit(w, s, seconds)
	if _drives_input:
		for device: int in Input.get_connected_joypads():
			Input.start_joy_vibration(device, w, s, seconds)


func _on_armor_changed(_armor: int, _max_armor: int, delta: int) -> void:
	if delta < 0:
		var extra: float = HIT_PER_POINT * float(-delta)
		_rumble(HIT_WEAK + extra, HIT_STRONG + extra, HIT_SECONDS)


func _on_player_destroyed(_position: Vector3, _cause: DestroyCause.Cause) -> void:
	_rumble(DEATH_WEAK, DEATH_STRONG, DEATH_SECONDS)


func _on_boss_defeated(_boss_id: StringName, _position: Vector3) -> void:
	_rumble(BOSS_WEAK, BOSS_STRONG, BOSS_SECONDS)


func _on_squadron_cleared(_squadron_id: int, _bonus: int, _position: Vector3) -> void:
	_rumble(SQUADRON_WEAK, SQUADRON_STRONG, SQUADRON_SECONDS)


func _on_power_up_collected(_kind: PowerUp.Kind, _position: Vector3) -> void:
	_rumble(POWER_UP_WEAK, POWER_UP_STRONG, POWER_UP_SECONDS)


func _on_shield_absorbed(_position: Vector3) -> void:
	_rumble(SHIELD_POP_WEAK, SHIELD_POP_STRONG, SHIELD_POP_SECONDS)


func _on_settings_changed(settings: GameSettings) -> void:
	_settings = settings.copy()
	if not JuiceSettings.rumble(_settings) and _drives_input:
		for device: int in Input.get_connected_joypads():
			Input.stop_joy_vibration(device)
