class_name TouchControls
extends Control
## The on-screen controls (#25): twin virtual touch sticks and the game's one
## on-screen pause button (#84), drawn over the flight. The stick rules live in
## TouchSticks; this node routes the screen events to them, feeds PlayerInput's
## touch seam (set_touch_sticks and request_tap_shot), and draws:
##
## - the sticks only while a finger holds them (the aim stick once a touch is a
##   hold, never during a tap), at the Settings touch stick opacity, with a pop
##   when they open and a hot knob while the aim stick fires;
## - the pause button in the top-right corner, sized for a thumb. A touch that
##   starts on it (or within PAUSE_GUARD of it) is the button's and never a
##   stick or a shot; lifting it on the button announces pause_requested. A
##   real (not emulated) left click on it pauses at once, on the press, so the
##   click never also fires a shot; it lights up under the cursor.
## - the Evade button (#107) at the right edge, just above the aim stick's thumb
##   zone (clear of the pause button above it, the DEV button and the Boss
##   Gauge below), shown with the sticks (touch, on a touch screen). A touch
##   that starts on it (or within EVADE_GUARD) evades at once, on the press, and
##   stays the button's until it lifts, so it is never a stick or a shot. It
##   shows the Evade cooldown (watch_evade()) as a filling sweep and glows
##   when the next Evade is ready.
##
## Everything shows only in play (Level Intro to Boss Fight). The sticks work
## only on a touch screen. The pause button shows while the last-used device is
## touch (on a touch screen) or keyboard + mouse, and hides for keyboard or
## gamepad, which pause with Esc, P or Start. Leaving play drops every touch,
## zeroes the sticks and clears any pending tap, so no finger keeps steering and
## no tap fires after Pause or Game Over. The node reads input in
## _unhandled_input, so a touch or click on any UI control never reaches it.
## Menus get taps as emulated clicks, which this node ignores.
## main.tscn anchors it to the full screen; the halves split at its centre.

## The pause button: its side (px), its distance from the screen edges, and the
## extra band around it that still belongs to it.
const PAUSE_SIZE: float = 72.0
const PAUSE_MARGIN: float = 24.0
const PAUSE_GUARD: float = 16.0
const PAUSE_BAR_SIZE: Vector2 = Vector2(10.0, 32.0)
const PAUSE_BAR_GAP: float = 10.0
const PAUSE_FILL: Color = Color(0.05, 0.08, 0.16, 0.55)
const PAUSE_PRESSED_FILL: Color = Color(0.25, 0.55, 1.0, 0.75)
const PAUSE_HOVER_FILL: Color = Color(0.12, 0.25, 0.5, 0.7)
const PAUSE_INK: Color = Color(0.92, 0.97, 1.0, 0.9)
const PAUSE_PRESS_SCALE: float = 0.9
## Stick drawing: the base ring follows TouchSticks.STICK_RANGE.
const BASE_FILL: Color = Color(0.05, 0.08, 0.16, 0.45)
const BASE_RING: Color = Color(0.92, 0.97, 1.0, 0.8)
const BASE_RING_WIDTH: float = 3.0
const KNOB_RADIUS: float = 28.0
const KNOB_COLOR: Color = Color(0.92, 0.97, 1.0, 0.9)
const KNOB_FIRING_COLOR: Color = Color(1.0, 0.55, 0.2, 0.95)
const ARC_POINTS: int = 48
## Juice: a stick opens with a pop that settles at POP_SETTLE per second.
const OPEN_POP: float = 0.35
const POP_SETTLE: float = 10.0
## The Evade button (#107): its radius (px), its distance from the right edge,
## the gap above the aim stick's thumb zone, and the extra band that is still
## the button's.
const EVADE_RADIUS: float = 44.0
const EVADE_MARGIN: float = 24.0
const EVADE_GAP: float = 24.0
const EVADE_GUARD: float = 12.0
const EVADE_FILL: Color = Color(0.05, 0.08, 0.16, 0.55)
const EVADE_READY: Color = Color(0.35, 0.9, 1.0, 0.95)
const EVADE_COOLING: Color = Color(0.92, 0.97, 1.0, 0.35)
const EVADE_PRESSED_FILL: Color = Color(0.25, 0.75, 1.0, 0.75)
const EVADE_LABEL: String = "EVADE"
const EVADE_FONT_SIZE: int = 16
## The thumb zones (#127): the square in each bottom corner where a resting
## thumb opens its stick, as wide as a stick drawn at its full open pop. The
## sticks still open anywhere in their half; these squares are the space other
## HUD elements (the Boss Gauge) keep clear of.
const THUMB_ZONE: float = 2.0 * TouchSticks.STICK_RANGE * (1.0 + OPEN_POP)

var _sticks: TouchSticks = TouchSticks.new()
var _input: PlayerInput
var _touch_screen: bool = false
var _in_play: bool = false
var _bus: EventBus
var _opacity: float = GameSettings.DEFAULT_TOUCH_STICK_OPACITY
var _pause_finger: int = TouchSticks.NO_TOUCH
var _pause_pressed: bool = false
var _pause_hovered: bool = false
var _device: InputDevice.Kind = InputDevice.Kind.KEYBOARD
var _move_pop: float = 0.0
var _aim_pop: float = 0.0
var _move_was_shown: bool = false
var _aim_was_shown: bool = false
var _evade_finger: int = TouchSticks.NO_TOUCH
var _evade_mech: PlayerMech


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	visible = false


## Wire the controls to `bus` and `input`. `touch_screen`: the device has one
## (DisplayServer.is_touchscreen_available() in the game); without one the
## sticks stay off and ignore every touch. The pause button follows `input`'s
## last-used device.
func attach(bus: EventBus, input: PlayerInput, touch_screen: bool) -> void:
	_bus = bus
	_input = input
	_touch_screen = touch_screen
	_device = input.current_device()
	(
		Subscriptions
		. require_ok(
			"TouchControls",
			[
				bus.flow.game_state_changed.connect(_on_game_state_changed),
				bus.profile.settings_changed.connect(_on_settings_changed),
				input.device_changed.connect(_on_device_changed),
			]
		)
	)
	_refresh_visibility()


func _unhandled_input(event: InputEvent) -> void:
	handle_event(event, Time.get_ticks_usec() / PlayerInput.USEC_PER_SECOND)


func _process(delta: float) -> void:
	if not _is_active():
		if is_pause_button_shown():
			queue_redraw()
		return
	update(Time.get_ticks_usec() / PlayerInput.USEC_PER_SECOND)
	var settle: float = exp(-POP_SETTLE * delta)
	_move_pop *= settle
	_aim_pop *= settle
	queue_redraw()


## Feed one event observed at `now` seconds (the engine calls this through
## _unhandled_input): screen touches and drags for the sticks and the pause
## button, real mouse clicks and moves for the pause button. Every other
## event, and every emulated mouse event, is ignored.
func handle_event(event: InputEvent, now: float) -> void:
	if event is InputEventMouse:
		_on_mouse(event as InputEventMouse)
		return
	if not _is_active():
		return
	if event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event as InputEventScreenTouch
		var at: Vector2 = _local(touch.position)
		if touch.pressed:
			_on_press(touch.index, at, now)
		else:
			_on_release(touch.index, at, now, touch.canceled)
	elif event is InputEventScreenDrag:
		var drag: InputEventScreenDrag = event as InputEventScreenDrag
		var to: Vector2 = _local(drag.position)
		if drag.index == _pause_finger:
			_pause_pressed = _pause_hit_rect().has_point(to)
		elif drag.index != _evade_finger:
			_sticks.drag(drag.index, to, now)
	_push()


## Let time pass to `now` seconds: a held aim touch becomes the aim stick.
func update(now: float) -> void:
	if not _is_active():
		return
	_sticks.update(now)
	_push()


## Show `mech`'s Evade cooldown on the Evade button.
func watch_evade(mech: PlayerMech) -> void:
	_evade_mech = mech


## The Evade button's bounding square, in this node's coordinates.
func evade_button_rect() -> Rect2:
	var centre: Vector2 = Vector2(
		size.x - EVADE_MARGIN - EVADE_RADIUS, size.y - THUMB_ZONE - EVADE_GAP - EVADE_RADIUS
	)
	var half: Vector2 = Vector2(EVADE_RADIUS, EVADE_RADIUS)
	return Rect2(centre - half, half * 2.0)


## Shown with the sticks: in play, on a touch screen.
func is_evade_button_shown() -> bool:
	return _is_active()


## The pause button, in this node's coordinates.
func pause_button_rect() -> Rect2:
	var side: Vector2 = Vector2(PAUSE_SIZE, PAUSE_SIZE)
	return Rect2(Vector2(size.x - PAUSE_MARGIN - PAUSE_SIZE, PAUSE_MARGIN), side)


## The move stick's thumb zone (bottom left), in this node's coordinates.
func move_zone_rect() -> Rect2:
	return Rect2(Vector2(0.0, size.y - THUMB_ZONE), Vector2(THUMB_ZONE, THUMB_ZONE))


## The aim stick's thumb zone (bottom right), in this node's coordinates.
func aim_zone_rect() -> Rect2:
	var corner: Vector2 = Vector2(size.x - THUMB_ZONE, size.y - THUMB_ZONE)
	return Rect2(corner, Vector2(THUMB_ZONE, THUMB_ZONE))


## Shown in play while the last-used device is touch (on a touch screen) or
## keyboard + mouse.
func is_pause_button_shown() -> bool:
	if not _in_play or _input == null:
		return false
	if _device == InputDevice.Kind.KEYBOARD_MOUSE:
		return true
	return _device == InputDevice.Kind.TOUCH and _touch_screen


func is_move_stick_shown() -> bool:
	return _is_active() and _sticks.is_move_held()


func is_aim_stick_shown() -> bool:
	return _is_active() and _sticks.is_aim_holding()


## The sticks' opacity, from the player's settings.
func stick_opacity() -> float:
	return _opacity


func _draw() -> void:
	if is_move_stick_shown():
		_draw_stick(_sticks.move_stick(), _move_pop, false)
	if is_aim_stick_shown():
		var firing: bool = _sticks.aim().length() > PlayerInput.TOUCH_AIM_THRESHOLD
		_draw_stick(_sticks.aim_stick(), _aim_pop, firing)
	if is_pause_button_shown():
		_draw_pause_button()
	if is_evade_button_shown():
		_draw_evade_button()


func _on_press(index: int, at: Vector2, now: float) -> void:
	if _sticks.is_tracking(index) or index == _pause_finger or index == _evade_finger:
		return
	# A touch on the Evade button dodges now: a dodge can't wait for the lift.
	if is_evade_button_shown() and _evade_hit(at):
		if _evade_finger == TouchSticks.NO_TOUCH:
			_evade_finger = index
			_input.request_evade()
		return
	# Any touch on the button is the button's, even while another finger holds it.
	if is_pause_button_shown() and _pause_hit_rect().has_point(at):
		if _pause_finger == TouchSticks.NO_TOUCH:
			_pause_finger = index
			_pause_pressed = true
		return
	_sticks.split_x = size.x * 0.5
	_sticks.press(index, at, now)


func _on_release(index: int, at: Vector2, now: float, cancelled: bool) -> void:
	if index == _evade_finger:
		_evade_finger = TouchSticks.NO_TOUCH
		return
	if index != _pause_finger:
		_sticks.release(index, at, now, cancelled)
		return
	var pressed: bool = _pause_pressed and not cancelled and _pause_hit_rect().has_point(at)
	_pause_finger = TouchSticks.NO_TOUCH
	_pause_pressed = false
	if pressed:
		_bus.flow.announce_pause_requested()


## A real left click on the shown button pauses at once; moves light it up.
func _on_mouse(event: InputEventMouse) -> void:
	if event.device == InputEvent.DEVICE_ID_EMULATION or not is_pause_button_shown():
		_pause_hovered = false
		return
	var at: Vector2 = _local(event.position)
	_pause_hovered = pause_button_rect().has_point(at)
	var click: InputEventMouseButton = event as InputEventMouseButton
	if (
		click != null
		and click.pressed
		and click.button_index == MOUSE_BUTTON_LEFT
		and _pause_hovered
	):
		_bus.flow.announce_pause_requested()
	queue_redraw()


## Hand the sticks and any taps to PlayerInput, and start the open pops.
func _push() -> void:
	if _input == null:
		return
	_input.set_touch_sticks(_sticks.move(), _sticks.aim())
	for tap: Vector2 in _sticks.take_taps():
		_input.request_tap_shot(get_global_transform_with_canvas() * tap)
	var move_shown: bool = is_move_stick_shown()
	var aim_shown: bool = is_aim_stick_shown()
	if move_shown and not _move_was_shown:
		_move_pop = OPEN_POP
	if aim_shown and not _aim_was_shown:
		_aim_pop = OPEN_POP
	_move_was_shown = move_shown
	_aim_was_shown = aim_shown
	queue_redraw()


func _is_active() -> bool:
	return _touch_screen and _in_play and _input != null


func _refresh_visibility() -> void:
	visible = _is_active() or is_pause_button_shown()
	_pause_hovered = _pause_hovered and is_pause_button_shown()
	if not _is_active():
		_sticks.reset()
		_pause_finger = TouchSticks.NO_TOUCH
		_pause_pressed = false
		_evade_finger = TouchSticks.NO_TOUCH
		_move_was_shown = false
		_aim_was_shown = false
		if _input != null:
			_input.clear_touch()
	queue_redraw()


func _evade_hit(at: Vector2) -> bool:
	return at.distance_to(evade_button_rect().get_center()) <= EVADE_RADIUS + EVADE_GUARD


func _pause_hit_rect() -> Rect2:
	return pause_button_rect().grow(PAUSE_GUARD)


## A viewport point in this node's coordinates.
func _local(viewport_point: Vector2) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * viewport_point


func _draw_stick(stick: TouchSticks.Stick, pop: float, firing: bool) -> void:
	var base: Color = BASE_FILL
	base.a *= _opacity
	var ring: Color = BASE_RING
	ring.a *= _opacity
	var knob: Color = KNOB_FIRING_COLOR if firing else KNOB_COLOR
	knob.a *= _opacity
	var radius: float = TouchSticks.STICK_RANGE * (1.0 + pop)
	draw_circle(stick.anchor, radius, base)
	draw_arc(stick.anchor, radius, 0.0, TAU, ARC_POINTS, ring, BASE_RING_WIDTH, true)
	draw_circle(stick.anchor + stick.offset(), KNOB_RADIUS * (1.0 + pop), knob)


func _draw_pause_button() -> void:
	var rect: Rect2 = pause_button_rect()
	var center: Vector2 = rect.get_center()
	var scale_now: float = PAUSE_PRESS_SCALE if _pause_pressed else 1.0
	var drawn: Rect2 = Rect2(center - rect.size * 0.5 * scale_now, rect.size * scale_now)
	var fill: Color = PAUSE_FILL
	if _pause_pressed:
		fill = PAUSE_PRESSED_FILL
	elif _pause_hovered:
		fill = PAUSE_HOVER_FILL
	draw_rect(drawn, fill)
	draw_rect(drawn, PAUSE_INK, false, BASE_RING_WIDTH)
	var bar: Vector2 = PAUSE_BAR_SIZE * scale_now
	var gap: float = PAUSE_BAR_GAP * scale_now * 0.5
	draw_rect(Rect2(center + Vector2(-gap - bar.x, -bar.y * 0.5), bar), PAUSE_INK)
	draw_rect(Rect2(center + Vector2(gap, -bar.y * 0.5), bar), PAUSE_INK)


## A round button: a cooldown sweep that fills clockwise from the top, and a
## bright ring when the next Evade is ready.
func _draw_evade_button() -> void:
	var centre: Vector2 = evade_button_rect().get_center()
	var held: bool = _evade_finger != TouchSticks.NO_TOUCH
	var cooling: float = _evade_mech.evade_cooldown_ratio() if _evade_mech != null else 0.0
	var fill: Color = EVADE_PRESSED_FILL if held else EVADE_FILL
	fill.a *= _opacity
	draw_circle(centre, EVADE_RADIUS, fill)
	if cooling > 0.0:
		var ready_share: float = 1.0 - cooling
		var start: float = -PI * 0.5
		draw_arc(centre, EVADE_RADIUS, 0.0, TAU, ARC_POINTS, EVADE_COOLING, BASE_RING_WIDTH, true)
		if ready_share > 0.0:
			draw_arc(
				centre,
				EVADE_RADIUS,
				start,
				start + TAU * ready_share,
				ARC_POINTS,
				EVADE_READY,
				BASE_RING_WIDTH * 2.0,
				true
			)
	else:
		draw_arc(
			centre, EVADE_RADIUS, 0.0, TAU, ARC_POINTS, EVADE_READY, BASE_RING_WIDTH * 2.0, true
		)
	var font: Font = get_theme_default_font()
	var ink: Color = EVADE_READY if cooling <= 0.0 else EVADE_COOLING
	var width: float = EVADE_RADIUS * 2.0
	draw_string(
		font,
		centre + Vector2(-EVADE_RADIUS, EVADE_FONT_SIZE * 0.35),
		EVADE_LABEL,
		HORIZONTAL_ALIGNMENT_CENTER,
		width,
		EVADE_FONT_SIZE,
		ink
	)


func _on_game_state_changed(_from: GameState.Phase, to: GameState.Phase) -> void:
	_in_play = GameState.is_play(to)
	_refresh_visibility()


func _on_device_changed(device: InputDevice.Kind) -> void:
	_device = device
	_refresh_visibility()


func _on_settings_changed(settings: GameSettings) -> void:
	_opacity = clampf(
		settings.touch_stick_opacity,
		GameSettings.MIN_TOUCH_STICK_OPACITY,
		GameSettings.MAX_TOUCH_STICK_OPACITY
	)
	queue_redraw()
