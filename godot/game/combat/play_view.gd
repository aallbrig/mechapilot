class_name PlayView
extends RefCounted
## What the camera shows of the play plane right now (#151): the view's centre
## and half extents, and the safe frame inside it. The CameraRig owns one and
## refreshes it every frame; the enemy field and the boss read it, so nothing
## attacks from off screen (the arcade rule: an attacker may start a telegraph
## or fire only while its body is wholly inside the view, inset by MARGIN) and
## the craft that hold a spot near the player hold it on screen.
##
## A new PlayView is unbounded (it shows everything), for fights run without a
## camera.

## How far inside the view's edges an attacker's body must be (units).
const MARGIN: float = 1.0

var centre: Vector3 = Vector3.ZERO
## Half the visible width and height on the play plane (units).
var half: Vector2 = Vector2.INF
## Half extents of the safe frame, the part of the view the camera keeps the
## mech in (CameraRig.SAFE_FRAME_SHARE of `half`).
var safe_half: Vector2 = Vector2.INF


## True when a body of radius `reach` at `point` is wholly inside the view,
## inset by MARGIN.
func shows(point: Vector3, reach: float) -> bool:
	return (
		absf(point.x - centre.x) + reach <= half.x - MARGIN
		and absf(point.y - centre.y) + reach <= half.y - MARGIN
	)


## `spot` moved, per axis, just far enough to put a body of radius `reach`
## there wholly inside the safe frame (a spot already inside is unchanged).
func keep_inside(spot: Vector3, reach: float) -> Vector3:
	var room: Vector2 = Vector2(maxf(safe_half.x - reach, 0.0), maxf(safe_half.y - reach, 0.0))
	return Vector3(
		clampf(spot.x, centre.x - room.x, centre.x + room.x),
		clampf(spot.y, centre.y - room.y, centre.y + room.y),
		spot.z
	)
