class_name UiClock
extends RefCounted
## The real time screens judge input by (UiInputGuard, #149). Tests give a
## guard a subclass whose now() they move on themselves.


## Real seconds since the engine started.
func now() -> float:
	return float(Time.get_ticks_usec()) / 1000000.0
