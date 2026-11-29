class_name RumbleDirector
extends Node
## Gamepad rumble (#73: on hits and on boss kills, and it can be turned off;
## #143: on a Squadron clear; #146: a lightning bolt's thunder and the Ace's
## shoot-down).
## A hit rumbles more the more Armor it costs; the player's death and a boss
## kill rumble hard. A graze ticks the light motor and a point-blank kill
## thumps (#144); a Perfect Evade (#107) taps. The rumble setting silences it.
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
## Grazes and point-blank kills (#144): a light tick and a thump.
const GRAZE_WEAK: float = 0.2
const GRAZE_SECONDS: float = 0.05
const POINT_BLANK_WEAK: float = 0.3
const POINT_BLANK_STRONG: float = 0.5
const POINT_BLANK_SECONDS: float = 0.12
## A Perfect Evade (#107): a crisp double-weight tap, lighter than a hit.
const PERFECT_EVADE_WEAK: float = 0.6
const PERFECT_EVADE_STRONG: float = 0.15
const PERFECT_EVADE_SECONDS: float = 0.12
## A mid-Level event (#146): a lightning bolt's thunder, and the Ace downed.
const THUNDER_WEAK: float = 0.3
const THUNDER_STRONG: float = 0.15
const THUNDER_SECONDS: float = 0.25
const ACE_WEAK: float = 0.7
const ACE_STRONG: float = 0.8
const ACE_SECONDS: float = 0.5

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
				bus.run.graze_scored.connect(_on_graze_scored),
				bus.run.point_blank_scored.connect(_on_point_blank_scored),
				bus.player.perfect_evade.connect(_on_perfect_evade),
				bus.mid_event.hazard_struck.connect(_on_hazard_struck),
				bus.mid_event.ace_downed.connect(_on_ace_downed),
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


func _on_graze_scored(_points: int, _position: Vector3) -> void:
	_rumble(GRAZE_WEAK, 0.0, GRAZE_SECONDS)


func _on_point_blank_scored(_bonus: int, _position: Vector3) -> void:
	_rumble(POINT_BLANK_WEAK, POINT_BLANK_STRONG, POINT_BLANK_SECONDS)


func _on_perfect_evade(_position: Vector3, _overdrive: float) -> void:
	_rumble(PERFECT_EVADE_WEAK, PERFECT_EVADE_STRONG, PERFECT_EVADE_SECONDS)


func _on_hazard_struck(_hazard_id: int, kind: MidEvent.Kind) -> void:
	if kind == MidEvent.Kind.LIGHTNING:
		_rumble(THUNDER_WEAK, THUNDER_STRONG, THUNDER_SECONDS)


func _on_ace_downed(_position: Vector3) -> void:
	_rumble(ACE_WEAK, ACE_STRONG, ACE_SECONDS)


func _on_settings_changed(settings: GameSettings) -> void:
	_settings = settings.copy()
	if not JuiceSettings.rumble(_settings) and _drives_input:
		for device: int in Input.get_connected_joypads():
			Input.stop_joy_vibration(device)
