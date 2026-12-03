class_name BtBlackboard
extends RefCounted
## What a behaviour tree reads and writes. It carries the tree's clock and the
## frame step (so nodes never read the engine's time), a small keyed memory for
## state a leaf keeps across ticks, and the trail of the actions that ran this
## tick. Pilots extend it with their typed perception and outputs (PilotBoard).

## Seconds of tree time so far, and the step of the current tick.
var clock: float = 0.0
var delta: float = 0.0

var _memory: Dictionary[StringName, Variant] = {}
var _trail: Array[String] = []


## Start a tick `step` seconds after the last one: the clock advances and the
## trail is cleared.
func begin_tick(step: float) -> void:
	delta = maxf(step, 0.0)
	clock += delta
	_trail.clear()


## Keep `value` under `key` until forgotten.
func remember(key: StringName, value: Variant) -> void:
	_memory[key] = value


## The value under `key`, or `fallback` when there is none.
func recall(key: StringName, fallback: Variant = null) -> Variant:
	if _memory.has(key):
		return _memory[key]
	return fallback


## The number under `key`, or `fallback` when there is none (or it is not one).
func recall_float(key: StringName, fallback: float) -> float:
	var value: Variant = recall(key)
	if value is float:
		return value
	return fallback


## The plane direction under `key`, or `fallback` (as recall_float()).
func recall_vector2(key: StringName, fallback: Vector2) -> Vector2:
	var value: Variant = recall(key)
	if value is Vector2:
		return value
	return fallback


## The point or vector under `key`, or `fallback` (as recall_float()).
func recall_vector3(key: StringName, fallback: Vector3) -> Vector3:
	var value: Variant = recall(key)
	if value is Vector3:
		return value
	return fallback


func knows(key: StringName) -> bool:
	return _memory.has(key)


func forget(key: StringName) -> void:
	var _erased: bool = _memory.erase(key)


## Record that the action `action_label` ran this tick.
func note(action_label: String) -> void:
	_trail.append(action_label)


## The labels of the actions that ran this tick, in order.
func trail() -> Array[String]:
	return _trail.duplicate()
