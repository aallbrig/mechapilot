class_name SquadronFormation
extends RefCounted
## The shapes a Squadron flies in (#143) and where each slot sits in them.
## Level data names shapes by id; core/ decides a squadron's shape and size,
## and game/ places each member at its slot behind the leader.
##
## Slot 0 is the leader, at the formation's origin. A slot offset is in the
## formation's frame: +x is along the shared heading (ahead), +y is to the
## left of it. Every slot behind the leader trails it, so the leader reads as
## the point of the formation.

enum Shape { V, LINE, ECHELON }

const IDS: Array[StringName] = [&"v", &"line", &"echelon"]
## A squadron has 3 to 6 members, the leader included.
const MIN_SIZE: int = 3
const MAX_SIZE: int = 6
## World units between neighbouring slots.
const SPACING: float = 2.2
## How far back (along -x) each rank of a line trails the leader: a shallow
## arc, so a line abreast still shows its point.
const LINE_TRAIL: float = 0.35
## An echelon steps back and to the right by this (a unit step) per slot.
const ECHELON_STEP: Vector2 = Vector2(-0.6, -0.8)


## The data id of a shape, as used in Level data.
static func id_of(shape: Shape) -> StringName:
	return IDS[shape]


## True when `id` names a shape.
static func is_id(id: StringName) -> bool:
	return IDS.has(id)


## The shape named by `id`. Check is_id() first: an unknown id is a programming
## error, pushes an error and returns V.
static func from_id(id: StringName) -> Shape:
	var index: int = IDS.find(id)
	if index < 0:
		push_error("SquadronFormation: unknown id %s" % id)
		return Shape.V
	return index as Shape


## True when `size` is a legal squadron size.
static func is_size(size: int) -> bool:
	return size >= MIN_SIZE and size <= MAX_SIZE


## Where `slot` sits relative to the leader, in the formation's frame.
static func slot_offset(shape: Shape, slot: int) -> Vector2:
	if slot <= 0:
		return Vector2.ZERO
	# Wingmen alternate left and right, one rank further out each pair.
	var rank: float = float(floori((slot + 1) / 2.0))
	var side: float = 1.0 if slot % 2 == 1 else -1.0
	match shape:
		Shape.V:
			return Vector2(-rank, side * rank) * SPACING
		Shape.LINE:
			return Vector2(-rank * LINE_TRAIL, side * rank) * SPACING
		Shape.ECHELON:
			return ECHELON_STEP * float(slot) * SPACING
	return Vector2.ZERO


## `slot`'s offset from the leader in the play plane, for a formation flying
## along `heading` (any length; zero is treated as +X).
static func world_offset(shape: Shape, slot: int, heading: Vector2) -> Vector2:
	var forward: Vector2 = heading.normalized() if heading.length() > 0.0 else Vector2.RIGHT
	var left: Vector2 = Vector2(-forward.y, forward.x)
	var local: Vector2 = slot_offset(shape, slot)
	return forward * local.x + left * local.y


## The farthest any slot of a `size` squadron in `shape` sits from its leader:
## how far beyond the leader's spawn point the formation reaches.
static func reach(shape: Shape, size: int) -> float:
	var most: float = 0.0
	for slot: int in size:
		most = maxf(most, slot_offset(shape, slot).length())
	return most
