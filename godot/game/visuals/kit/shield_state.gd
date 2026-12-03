class_name ShieldState
extends RefCounted
## The life of an energy shield (#196), whatever draws it: the player's bubble
## (EnergyShield) or a boss's shield over its own hull (BossLook). It owns no
## rules: its owner raises it, breaks it and reports where hits glanced off.
##
##   down      not shown
##   raising   fades in over RAISE_TIME, then up
##   up        shown; a glancing hit starts a ripple
##   breaking  every hex cell flares and drops over BREAK_TIME, then down
##
## It runs on its owner's clock (advance()), so it pauses with the fight and
## keeps step with hit-stop.

## The shield broke (a sound or rumble hook).
signal broke

enum State { DOWN, RAISING, UP, BREAKING }

const RAISE_TIME: float = 0.15
const BREAK_TIME: float = 0.4
## A ripple is spent after this long (s); a new hit restarts it.
const RIPPLE_SPENT: float = 10.0

var _state: State = State.DOWN
var _clock: float = 0.0
var _ripple_age: float = RIPPLE_SPENT
var _ripple_at: Vector3 = Vector3.ZERO


## Bring it up (fading in), unless it already is.
func raise() -> void:
	if is_up():
		return
	_state = State.RAISING
	_clock = 0.0
	_ripple_age = RIPPLE_SPENT


## Break it: the flare, then down. Does nothing unless it is up or raising.
func break_now() -> void:
	if not is_up():
		return
	_state = State.BREAKING
	_clock = 0.0
	broke.emit()


## Down at once, with no break (the owner left play).
func drop() -> void:
	_state = State.DOWN
	_clock = 0.0
	_ripple_age = RIPPLE_SPENT


## A hit glanced off at `at` (world space): a ring runs out from there.
## Returns false (and does nothing) unless the shield is up.
func ripple(at: Vector3) -> bool:
	if not is_up():
		return false
	_ripple_at = at
	_ripple_age = 0.0
	return true


## Move it on by `delta` seconds.
func advance(delta: float) -> void:
	if _state == State.DOWN or delta <= 0.0:
		return
	_clock += delta
	_ripple_age = minf(_ripple_age + delta, RIPPLE_SPENT)
	if _state == State.RAISING and _clock >= RAISE_TIME:
		_state = State.UP
	elif _state == State.BREAKING and _clock >= BREAK_TIME:
		_state = State.DOWN


func state() -> State:
	return _state


## True while it is up or coming up (not breaking, not down).
func is_up() -> bool:
	return _state == State.UP or _state == State.RAISING


func is_breaking() -> bool:
	return _state == State.BREAKING


## True unless it is down.
func is_shown() -> bool:
	return _state != State.DOWN


## How far up it shows (0..1): fading in, then 1, held through the break.
func strength() -> float:
	match _state:
		State.RAISING:
			return clampf(_clock / RAISE_TIME, 0.0, 1.0)
		State.UP, State.BREAKING:
			return 1.0
		_:
			return 0.0


## How far the break has gone (0..1; 0 unless breaking).
func break_progress() -> float:
	return clampf(_clock / BREAK_TIME, 0.0, 1.0) if _state == State.BREAKING else 0.0


## Seconds since the last ripple started (RIPPLE_SPENT when there is none).
func ripple_age() -> float:
	return _ripple_age


## Where the last ripple started (world space).
func ripple_at() -> Vector3:
	return _ripple_at
