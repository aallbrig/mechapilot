class_name EvadeGauge
extends Control
## The Evade cooldown (#107), drawn on the mech itself rather than as another
## HUD bar, so the eye never leaves the fight: while the cooldown runs, a thin
## ring around the mech fills clockwise from the top; when the next Evade is
## ready the ring pops outward once and fades. While a Perfect Evade's
## overdrive runs, a gold ring shrinks with the time left.
##
## It only reads the mech (evade_cooldown_ratio(), overdrive_ratio()) and
## projects it through `projector`; RunDirector shows it in play only, on the
## indicator layer. Every device sees it; the touch Evade button repeats the
## cooldown under the thumb.

## The ring's radius around the mech (px) and its line widths.
const RADIUS: float = 46.0
const WIDTH: float = 3.0
const FILL_WIDTH: float = 5.0
const ARC_POINTS: int = 40
const TRACK: Color = Color(0.92, 0.97, 1.0, 0.22)
const FILL: Color = Color(0.35, 0.9, 1.0, 0.85)
const OVERDRIVE: Color = Color(1.0, 0.8, 0.25, 0.9)
## The ready pop: how far it grows (share of RADIUS) and how long it lasts (s).
const READY_GROWTH: float = 0.45
const READY_SECONDS: float = 0.25

var mech: PlayerMech
var projector: ScreenProjector

var _ready_left: float = 0.0
var _was_cooling: bool = false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE


func _process(delta: float) -> void:
	advance(delta)
	queue_redraw()


## Move the ready pop on by `delta` seconds and notice the cooldown ending.
func advance(delta: float) -> void:
	_ready_left = maxf(_ready_left - delta, 0.0)
	var cooling: bool = cooldown() > 0.0
	if _was_cooling and not cooling:
		_ready_left = READY_SECONDS
	_was_cooling = cooling


## The share of the cooldown still to run (0 with no mech, or when ready).
func cooldown() -> float:
	if mech == null or not mech.is_alive():
		return 0.0
	return mech.evade_cooldown_ratio()


## True while the ready pop shows.
func is_popping() -> bool:
	return _ready_left > 0.0


func _draw() -> void:
	if mech == null or projector == null or not mech.is_alive():
		return
	var at: Vector3 = mech.global_position if mech.is_inside_tree() else mech.position
	if projector.is_behind(at):
		return
	var centre: Vector2 = projector.to_screen(at, size)
	var top: float = -PI * 0.5
	var cooling: float = cooldown()
	if cooling > 0.0:
		draw_arc(centre, RADIUS, 0.0, TAU, ARC_POINTS, TRACK, WIDTH, true)
		var share: float = 1.0 - cooling
		if share > 0.0:
			draw_arc(centre, RADIUS, top, top + TAU * share, ARC_POINTS, FILL, FILL_WIDTH, true)
	elif _ready_left > 0.0:
		var k: float = 1.0 - _ready_left / READY_SECONDS
		var pop: Color = FILL
		pop.a *= 1.0 - k
		draw_arc(
			centre, RADIUS * (1.0 + READY_GROWTH * k), 0.0, TAU, ARC_POINTS, pop, FILL_WIDTH, true
		)
	var overdrive: float = mech.overdrive_ratio()
	if overdrive > 0.0:
		var inner: float = RADIUS - FILL_WIDTH * 2.0
		draw_arc(centre, inner, top, top + TAU * overdrive, ARC_POINTS, OVERDRIVE, FILL_WIDTH, true)
