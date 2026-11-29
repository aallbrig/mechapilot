class_name PowerUp
extends RefCounted
## The power-ups of #145: timed changes to how the mech fights, dropped by
## Squadron leaders and on Squadron clears (core/power_ups.gd decides). Only
## one is active at a time. Intel names them by their id.

enum Kind { SPREAD, RAPID, PIERCE, SHIELD }

const IDS: Array[StringName] = [&"spread", &"rapid", &"pierce", &"shield"]
const NAMES: Array[String] = ["Spread", "Rapid", "Pierce", "Shield"]
## The one-line Intel description of each kind.
const DESCRIPTIONS: Array[String] = [
	"Every trigger pull fires three arcs in a fan.",
	"Halves the time between shots: twice the fire rate.",
	"Glowing shots punch through enemies in their path. Bosses stop them.",
	"A bubble that absorbs the next hit, then pops.",
]
## The colour each kind wears: pickup, shots, HUD ring and pop-up.
const COLORS: Array[Color] = [
	Color(1.0, 0.6, 0.15),
	Color(0.35, 1.0, 0.4),
	Color(0.8, 0.45, 1.0),
	Color(0.3, 0.8, 1.0),
]
## Seconds a power-up lasts once collected (Shield also ends when it pops).
const DURATION: float = 10.0
## Spread: the angle between neighbouring arcs of the fan (radians).
const SPREAD_ANGLE: float = 0.2
## Spread: the number of arcs in the fan.
const SPREAD_ARCS: int = 3
## Rapid: the fire interval is multiplied by this.
const RAPID_INTERVAL_SCALE: float = 0.5


## The data id of a kind, as used by Intel.
static func id_of(kind: Kind) -> StringName:
	return IDS[kind]


## The shown name of a kind.
static func name_of(kind: Kind) -> String:
	return NAMES[kind]


## The pop-up called out when `kind` is collected ("SPREAD!").
static func callout(kind: Kind) -> String:
	return "%s!" % NAMES[kind].to_upper()


## The colour of a kind.
static func color_of(kind: Kind) -> Color:
	return COLORS[kind]
