class_name PowerUpRing
extends HBoxContainer
## The HUD's active power-up (#145): a countdown ring in the power-up's colour
## with its letter inside, and its name beside it. The ring empties clockwise
## as the time runs out and blinks over the last BLINK_FROM seconds. Hidden
## while no power-up is active. The HUD runs its clock (advance()) in timed
## play only, as the rules do.

const RING_SIZE: Vector2 = Vector2(52.0, 52.0)
const RING_WIDTH: float = 6.0
const RING_POINTS: int = 48
const TRACK_COLOR: Color = Color(0.05, 0.08, 0.16, 0.6)
const LETTER_SIZE: int = 26
const BLINK_FROM: float = 2.0
const BLINK_RATE: float = 6.0
const POP_AMOUNT: float = 0.35

var _dial: Dial = Dial.new()
var _name: Label
var _kind: int = -1
var _total: float = 1.0
var _left: float = 0.0


## The ring itself, drawn in code.
class Dial:
	extends Control

	var ratio: float = 0.0
	var color: Color = Color.WHITE
	var letter: String = ""

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = RING_SIZE

	func _draw() -> void:
		var middle: Vector2 = size * 0.5
		var radius: float = minf(size.x, size.y) * 0.5 - RING_WIDTH * 0.5
		draw_circle(middle, radius + RING_WIDTH * 0.5, TRACK_COLOR)
		if ratio > 0.0:
			var start: float = -PI * 0.5
			draw_arc(
				middle, radius, start, start + TAU * ratio, RING_POINTS, color, RING_WIDTH, true
			)
		var font: Font = get_theme_default_font()
		var width: float = (
			font.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, LETTER_SIZE).x
		)
		var baseline: float = middle.y + font.get_ascent(LETTER_SIZE) * 0.5 - 2.0
		draw_string(
			font,
			Vector2(middle.x - width * 0.5, baseline),
			letter,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			LETTER_SIZE,
			Color.WHITE
		)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"separation", 8)
	alignment = BoxContainer.ALIGNMENT_BEGIN
	_dial.name = "Dial"
	add_child(_dial)
	_name = UiBuild.label("", &"HintLabel")
	_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_name)
	visible = false


## Shows power-up `kind` with a full ring of `duration` seconds.
func show_power_up(kind: PowerUp.Kind, duration: float) -> void:
	_kind = kind
	_total = maxf(duration, 1e-3)
	_left = duration
	var color: Color = PowerUp.color_of(kind)
	_dial.color = color
	_dial.letter = PowerUp.name_of(kind).left(1)
	_name.text = PowerUp.name_of(kind).to_upper()
	_name.add_theme_color_override(&"font_color", color)
	visible = true
	modulate.a = 1.0
	_redraw()
	TweenFx.punch(self, POP_AMOUNT)


## Hides the ring, if it shows `kind`.
func clear(kind: PowerUp.Kind) -> void:
	if _kind == kind:
		clear_all()


## Hides the ring.
func clear_all() -> void:
	_kind = -1
	_left = 0.0
	visible = false


## Sets the time left to the rules' clock (player.power_up_clock_changed), so
## the ring never drifts from it; advance() only smooths between reports.
func sync(kind: PowerUp.Kind, seconds_left: float) -> void:
	if _kind != kind:
		return
	_left = clampf(seconds_left, 0.0, _total)
	_redraw()


## Runs the countdown on by `delta` seconds.
func advance(delta: float) -> void:
	if _kind < 0:
		return
	_left = maxf(_left - delta, 0.0)
	modulate.a = 1.0
	if _left < BLINK_FROM and fposmod(_left * BLINK_RATE, 1.0) < 0.35:
		modulate.a = 0.35
	_redraw()


## The PowerUp.Kind shown, or -1.
func shown_kind() -> int:
	return _kind


## The ring's fill: the share of the power-up's time left (0 when hidden).
func ratio() -> float:
	return clampf(_left / _total, 0.0, 1.0) if _kind >= 0 else 0.0


## Seconds left on the shown power-up.
func time_left() -> float:
	return _left


## The name shown ("" when hidden).
func text() -> String:
	return _name.text if _kind >= 0 else ""


func _redraw() -> void:
	_dial.ratio = ratio()
	_dial.queue_redraw()
