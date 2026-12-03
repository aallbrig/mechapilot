extends GdUnitTestSuite
## The Credits carry the Godot Engine's notices (#190): its MIT licence, every
## third-party component it bundles and the full text of every licence those
## use, read from the running engine, and the list scrolls with keys, gamepad
## and touch.

const MIT_PERMISSION: String = (
	"Permission is hereby granted, free of charge, to any person obtaining a copy"
	+ ' of this software and associated documentation files (the "Software"), to deal'
	+ " in the Software without restriction"
)
const MIT_CONDITION: String = (
	"The above copyright notice and this permission notice shall be included in all"
	+ " copies or substantial portions of the Software."
)
const SETTLE_FRAMES: int = 3

var _h: UiHarness


func before_test() -> void:
	_h = UiHarness.new(UiHarness.LANDSCAPE, false)
	add_child(_h.host)


func after_test() -> void:
	Input.action_release(&"ui_down")
	_h.dispose()


func _open() -> CreditsScreen:
	_h.reach_title()
	_h.ui.open(&"credits")
	for i: int in SETTLE_FRAMES:
		await await_idle_frame()
	return _h.screen(&"Credits") as CreditsScreen


## Every Label text inside the list, in order, as the player sees it.
func _shown_text(screen: CreditsScreen) -> String:
	var texts: PackedStringArray = []
	_collect(screen.scroll_box(), texts)
	return "\n".join(texts)


func _collect(node: Node, texts: PackedStringArray) -> void:
	for child: Node in node.get_children():
		var label: Label = child as Label
		if label != null and label.is_visible_in_tree():
			var _added: bool = texts.append(label.text)
		_collect(child, texts)


## `text` with every run of whitespace as one space (the licence wraps lines).
func _flat(text: String) -> String:
	return RegEx.create_from_string("\\s+").sub(text, " ", true)


func _key(keycode: Key, pressed: bool) -> void:
	var key: InputEventKey = InputEventKey.new()
	key.keycode = keycode
	key.physical_keycode = keycode
	key.pressed = pressed
	Input.parse_input_event(key)
	await await_idle_frame()


## Presses and releases `keycode`.
func _tap(keycode: Key) -> void:
	await _key(keycode, true)
	await _key(keycode, false)


func test_credits_show_the_engine_mit_licence() -> void:
	var screen: CreditsScreen = await _open()
	var shown: String = _flat(_shown_text(screen))
	var licence: String = CreditsScreen.engine_licence_text()
	var _permission: GdUnitAssert = assert_str(shown).contains(MIT_PERMISSION)
	var _condition: GdUnitAssert = assert_str(shown).contains(MIT_CONDITION)
	var _holders: GdUnitAssert = assert_str(shown).contains("Godot Engine contributors")
	var _whole: GdUnitAssert = assert_str(shown).contains(_flat(licence))
	var _first: GdUnitAssert = assert_str(screen.engine_notice()[0]).is_equal(licence)


func test_credits_list_every_engine_component() -> void:
	var screen: CreditsScreen = await _open()
	var shown: String = _shown_text(screen)
	var components: Array[Dictionary] = CreditsScreen.engine_components()
	var names: Array[String] = []
	var missing: Array[String] = []
	for component: Dictionary in components:
		var component_name: String = str(component["name"])
		names.append(component_name)
		if not shown.contains(component_name):
			missing.append(component_name)
		for part: Dictionary in component["parts"]:
			for holder: String in part["copyright"]:
				if not shown.contains("Copyright: %s" % holder):
					missing.append("%s: %s" % [component_name, holder])
			if not shown.contains("License: %s" % part["license"]):
				missing.append("%s: %s" % [component_name, part["license"]])
	var _many: GdUnitAssert = assert_int(components.size()).is_greater(1)
	var _known: GdUnitAssert = assert_array(names).contains(
		["Godot Engine", "The FreeType Project"]
	)
	var _all: GdUnitAssert = assert_array(missing).is_empty()


func test_credits_show_every_engine_licence_text() -> void:
	var screen: CreditsScreen = await _open()
	var shown: String = _flat(_shown_text(screen))
	var licences: Dictionary = CreditsScreen.engine_licences()
	var unknown: Array[String] = []
	for component: Dictionary in CreditsScreen.engine_components():
		for part: Dictionary in component["parts"]:
			var expression: String = str(part["license"])
			for id: String in expression.replace(" and ", "|").replace(" or ", "|").split("|"):
				if not licences.has(id.strip_edges()):
					unknown.append(expression)
	var missing: Array[String] = []
	for id: String in licences:
		var text: String = _flat(str(licences[id]).strip_edges())
		if text.is_empty() or not shown.contains(text):
			missing.append(id)
	var _some: GdUnitAssert = assert_int(licences.size()).is_greater(1)
	var _apache: GdUnitAssert = assert_bool(licences.has("Apache-2.0")).is_true()
	var _known: GdUnitAssert = assert_array(unknown).is_empty()
	var _all: GdUnitAssert = assert_array(missing).is_empty()


func test_credits_scroll_with_keyboard_and_gamepad() -> void:
	InputBindings.install()
	var screen: CreditsScreen = await _open()
	var bar: VScrollBar = screen.scroll_box().get_v_scroll_bar()
	var rolled: bool = screen.rolling()
	await _key(KEY_DOWN, true)
	for i: int in SETTLE_FRAMES:
		await await_idle_frame()
	await _key(KEY_DOWN, false)
	var held: float = bar.value
	var stopped: bool = screen.rolling()
	await _tap(KEY_PAGEDOWN)
	var paged: float = bar.value
	await _tap(KEY_END)
	var end: float = bar.value
	await _tap(KEY_HOME)
	var home: float = bar.value
	var stick: InputEventJoypadMotion = InputEventJoypadMotion.new()
	stick.axis = JOY_AXIS_LEFT_Y
	stick.axis_value = 1.0
	Input.parse_input_event(stick)
	for i: int in SETTLE_FRAMES:
		await await_idle_frame()
	stick.axis_value = 0.0
	Input.parse_input_event(stick)
	var _rolled: GdUnitAssert = assert_bool(rolled).is_true()
	var _held: GdUnitAssert = assert_float(held).is_greater(0.0)
	var _stopped: GdUnitAssert = assert_bool(stopped).is_false()
	var _paged: GdUnitAssert = assert_float(paged).is_greater(held)
	var _end: GdUnitAssert = assert_float(end).is_equal_approx(bar.max_value - bar.page, 1.0)
	var _home: GdUnitAssert = assert_float(home).is_equal(0.0)
	var _stick: GdUnitAssert = assert_float(bar.value).is_greater(0.0)


func test_credits_scroll_with_a_touch_drag() -> void:
	var screen: CreditsScreen = await _open()
	var box: ScrollContainer = screen.scroll_box()
	var bar: VScrollBar = box.get_v_scroll_bar()
	var start: float = bar.value
	var drag: InputEventScreenDrag = InputEventScreenDrag.new()
	drag.relative = Vector2(0.0, -200.0)
	box.gui_input.emit(drag)
	var down: float = bar.value - start
	drag.relative = Vector2(0.0, 50.0)
	box.gui_input.emit(drag)
	var _reaches: GdUnitAssert = assert_int(box.mouse_filter).is_not_equal(
		Control.MOUSE_FILTER_IGNORE
	)
	var _down: GdUnitAssert = assert_float(down).is_equal_approx(200.0, 0.5)
	var _up: GdUnitAssert = assert_float(bar.value - start).is_equal_approx(150.0, 0.5)
	var _taken_over: GdUnitAssert = assert_bool(screen.rolling()).is_false()
	var _no_native_drag: GdUnitAssert = assert_int(box.scroll_deadzone).is_equal(
		CreditsScreen.NATIVE_DRAG_DEADZONE
	)
