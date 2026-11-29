class_name HazardOrder
extends RefCounted
## One telegraphed hazard of a mid-Level event (#146), announced by
## core/mid_level_event.gd as `Events.mid_event.hazard_warned`, then, at least
## `telegraph` seconds later (never less than RunRules.MIN_TELEGRAPH), as
## `hazard_struck` with the same id. game/ fixes the strip where it is warned
## and resolves what it hits when it strikes.
##
## A hazard is a strip across the sky, `half_width` either side of its line:
##   LIGHTNING  a vertical strip `offset` units right of the player (left when
##              negative); the bolt strikes the whole strip at once.
##   DEBRIS     a horizontal strip `offset` units above the player (below when
##              negative); a chunk of debris drifts along it for `sweep_time`
##              seconds, from the left when `direction` is 1, the right when -1.

## Unique within the Run, so a strike always names the warning it ends.
var hazard_id: int = 0
## LIGHTNING or DEBRIS.
var kind: MidEvent.Kind = MidEvent.Kind.LIGHTNING
## The strip's line, relative to the player when it is warned (world units).
var offset: float = 0.0
## Half the strip's width (world units).
var half_width: float = 0.0
## Seconds from the warning to the strike.
var telegraph: float = 0.0
## Seconds the strike lasts (debris drifting along its lane; 0 for a bolt).
var sweep_time: float = 0.0
## Which way debris drifts: 1 from the left, -1 from the right.
var direction: float = 1.0


func _init(
	order_id: int,
	order_kind: MidEvent.Kind,
	order_offset: float,
	order_half_width: float,
	order_telegraph: float,
	order_sweep_time: float,
	order_direction: float
) -> void:
	hazard_id = order_id
	kind = order_kind
	offset = order_offset
	half_width = order_half_width
	telegraph = order_telegraph
	sweep_time = order_sweep_time
	direction = order_direction
