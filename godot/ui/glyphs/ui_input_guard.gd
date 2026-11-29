class_name UiInputGuard
extends RefCounted
## Keeps input that was already held when a screen appeared from acting on it
## (#149). A player still holding fire, an arrow, a gamepad button, a stick or
## a finger from flight must not confirm Game Over, the initials or the
## Scoreboard.
##
## arm() starts a guard. From then on admits() lets an input through only when
## it belongs to a fresh press made after arming:
##
## - a press (key, mouse button, touch, gamepad button, action) is fresh when it
##   is not a key repeat and comes at least UiInput.HELD_INPUT_GUARD seconds
##   after arming; a quicker one (a fire button still being mashed) is dropped;
## - a key repeat, a release or a finger drag passes only when the press it
##   belongs to was let through, so a key held from flight never repeats into
##   the screen, while one pressed on it still repeats (the initials' arrows);
## - a stick past UiInput.STICK_PRESS counts as pressed: a stick held from
##   flight must come back to the centre before it is fresh;
## - everything else (pointer motion, gestures) passes.
##
## The clock is real time (UiClock) unless use_clock() gives another one.

var _clock: UiClock = UiClock.new()
var _armed: bool = false
var _armed_at: float = 0.0
## Inputs whose press was let through since arming (see _id()).
var _admitted: Dictionary[String, bool] = {}
## Sticks seen back at the centre since arming.
var _centred: Dictionary[String, bool] = {}


## Reads the time from `clock` instead (tests).
func use_clock(clock: UiClock) -> void:
	_clock = clock


## Starts guarding now: every input already held is ignored until released.
func arm() -> void:
	_armed = true
	_armed_at = _now()
	_admitted.clear()
	_centred.clear()


## Stops guarding: every input passes.
func disarm() -> void:
	_armed = false


## True while armed.
func is_armed() -> bool:
	return _armed


## True once the guard time has passed since arming (or when not armed).
func is_settled() -> bool:
	return not _armed or _now() - _armed_at >= UiInput.HELD_INPUT_GUARD


## True when `event` may act on the guarded screen.
func admits(event: InputEvent) -> bool:
	var id: String = _id(event) if _armed else ""
	if id.is_empty():
		return true
	if event is InputEventJoypadMotion:
		return _admits_stick(event as InputEventJoypadMotion, id)
	if event is InputEventScreenDrag or event.is_echo():
		return _admitted.has(id)
	if not event.is_pressed():
		return _admitted.erase(id)
	return _admit_press(id)


## A fresh press of `id` passes once the guard time is over.
func _admit_press(id: String) -> bool:
	if not is_settled():
		return false
	_admitted[id] = true
	return true


func _admits_stick(motion: InputEventJoypadMotion, id: String) -> bool:
	if absf(motion.axis_value) < UiInput.STICK_PRESS:
		_centred[id] = true
		var _released: bool = _admitted.erase(id)
		return true
	if _admitted.has(id):
		return true
	return _centred.has(id) and _admit_press(id)


## One name per physical input: the key, the mouse button, the finger, the
## gamepad button or stick axis, or the action. Empty: not a held input.
static func _id(event: InputEvent) -> String:
	if event is InputEventKey:
		var key: InputEventKey = event as InputEventKey
		var code: Key = key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
		return "key:%d" % code
	if event is InputEventMouseButton:
		return "mouse:%d" % (event as InputEventMouseButton).button_index
	if event is InputEventScreenTouch:
		return "touch:%d" % (event as InputEventScreenTouch).index
	if event is InputEventScreenDrag:
		return "touch:%d" % (event as InputEventScreenDrag).index
	if event is InputEventJoypadButton:
		var pad: InputEventJoypadButton = event as InputEventJoypadButton
		return "pad:%d:%d" % [pad.device, pad.button_index]
	if event is InputEventJoypadMotion:
		var stick: InputEventJoypadMotion = event as InputEventJoypadMotion
		return "axis:%d:%d" % [stick.device, stick.axis]
	if event is InputEventAction:
		return "action:%s" % (event as InputEventAction).action
	return ""


func _now() -> float:
	return _clock.now()
