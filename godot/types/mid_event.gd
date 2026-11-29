class_name MidEvent
extends RefCounted
## The mid-Level events (#146): once per Level, when the Boss Gauge crosses
## half, the Level stages its event. Level data names the kind by its id.
##
##   CONVOY         a slow line of transports crosses the sky (a wing)
##   LIGHTNING      telegraphed lightning bolts strike enemies and the player alike
##   ACE            a named elite fighter duels the player
##   SEARCHLIGHTS   searchlights sweep the sky and expose stealthy drones (a wing)
##   SQUADRON_RUSH  three squadrons back to back (a wing in waves)
##   DEBRIS         telegraphed debris drifts through in lanes

enum Kind { CONVOY, LIGHTNING, ACE, SEARCHLIGHTS, SQUADRON_RUSH, DEBRIS }

const IDS: Array[StringName] = [
	&"convoy", &"lightning", &"ace", &"searchlights", &"squadron_rush", &"debris"
]


## The data id of a kind, as used in Level data and Intel.
static func id_of(kind: Kind) -> StringName:
	return IDS[kind]


## True when `id` names a kind.
static func is_id(id: StringName) -> bool:
	return IDS.has(id)


## The kind named by `id`. Check is_id() first: an unknown id is a programming
## error, pushes an error and returns CONVOY.
static func from_id(id: StringName) -> Kind:
	var index: int = IDS.find(id)
	if index < 0:
		push_error("MidEvent: unknown id %s" % id)
		return Kind.CONVOY
	return index as Kind


## True for the events whose objective is a wing of enemies to shoot down.
static func has_wing(kind: Kind) -> bool:
	return kind == Kind.CONVOY or kind == Kind.SEARCHLIGHTS or kind == Kind.SQUADRON_RUSH


## True for the events that strike with telegraphed hazards.
static func has_hazards(kind: Kind) -> bool:
	return kind == Kind.LIGHTNING or kind == Kind.DEBRIS
