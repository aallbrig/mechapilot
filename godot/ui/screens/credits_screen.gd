class_name CreditsScreen
extends UiScreen
## Credits (#73): every asset and its licence, scrolling. The list is read from
## res://CREDITS.md, the same table the asset-credits check reads, so the
## screen can never drift from it (the Web export includes the file). Each
## credit shows the asset's name, its author and its licence (file paths are
## for the asset-credits check, not for players). The full SIL Open Font
## Licence of each bundled font follows the list: the OFL requires it to ship
## with the font, and the Web export includes those files too. The list opens
## with the game's creator (#105), read from the same file's "Created by" line.
##
## The Godot Engine's own notices close the list (#190): its MIT licence text,
## one entry per third-party component it bundles (name, copyright holders and
## licence) and the full text of every licence those components use, all read
## from the running engine, so they always match the engine that ships. They
## are laid out the first time the screen opens, not at boot: they are about
## 100 KB of text, and most players never open the Credits.
##
## The list rolls on its own after a pause, and the player can take over at any
## time: Up and Down (arrow keys, W and S, D-pad or left stick) scroll while
## held, Page Up, Page Down, Home and End jump, and a touch drag or the mouse
## wheel scrolls. Any of them stops the roll.

const SCROLL_SPEED: float = 40.0
const SCROLL_START_DELAY: float = 1.5
const LIST_HEIGHT: float = 360.0
const CREATOR_PREFIX: String = "Created by "
const CREATOR_GAP: int = 4
const CREATOR_POP_FROM: float = 0.85
const CREATOR_POP_DELAY: float = 0.1
## The creator's name starts at the TitleLabel size and steps down by this
## until it fits the column on one line, but never below the floor.
const CREATOR_FIT_STEP: int = 2
const CREATOR_MIN_FONT_SIZE: int = 32
## Held Up or Down scrolls this many pixels a second.
const HOLD_SCROLL_SPEED: float = 720.0
## Page Up and Page Down move this share of the visible list.
const PAGE_FRACTION: float = 0.9
## A touch drag must move this far before the engine's own drag scrolling
## starts. It never does: the screen scrolls touch drags itself (_on_scroll_input),
## the same on every device, so the two can never both move the list.
const NATIVE_DRAG_DEADZONE: int = 1 << 30
## Actions that scroll while held: Godot's menu actions, then the game's own
## movement (W and S, the D-pad and the left stick) when it is bound.
const SCROLL_UP_ACTIONS: Array[StringName] = [&"ui_up", &"move_up"]
const SCROLL_DOWN_ACTIONS: Array[StringName] = [&"ui_down", &"move_down"]
## The roll keeps its pace in slow motion (time scale as low as this).
const MIN_TIME_SCALE: float = 0.05

var _scroll: ScrollContainer
var _list: VBoxContainer
var _opening: VBoxContainer
var _creator_name: Label

var _back: Button
## Seconds until the roll starts; negative while it is stopped.
var _roll_wait: float = -1.0
## The roll's position, kept apart because the scroll bar holds whole pixels.
var _roll_at: float = 0.0
var _credits: Array[PackedStringArray] = []
var _licences: PackedStringArray = []
var _engine_notice: PackedStringArray = []


func _ready() -> void:
	var content: VBoxContainer = UiBuild.centered_panel(self)
	content.add_child(UiBuild.label("CREDITS", &"HeaderLabel"))
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size = Vector2(UiBuild.COLUMN_WIDTH, LIST_HEIGHT)
	_scroll.scroll_deadzone = NATIVE_DRAG_DEADZONE
	if _scroll.gui_input.connect(_on_scroll_input) != OK:
		push_error("CreditsScreen: could not hear the list's input")
	content.add_child(_scroll)
	_list = UiBuild.column(18)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_list)
	_add_opening(read_creator())
	_credits = read_credits()
	for credit: PackedStringArray in _credits:
		var entry: VBoxContainer = UiBuild.column(2)
		entry.add_child(UiBuild.paragraph(credit[0], &"BodyLabel"))
		entry.add_child(UiBuild.paragraph("%s  -  %s" % [credit[1], credit[2]], &"HintLabel"))
		_list.add_child(entry)
	_list.add_child(
		UiBuild.paragraph(
			(
				"Mecha Fighter is an independent remix inspired by Konami's 1982 arcade game"
				+ " Time Pilot. It uses no Konami assets and is not affiliated with Konami."
			),
			&"HintLabel"
		)
	)
	_list.add_child(UiBuild.label("FONT LICENCES", &"ComboLabel"))
	_licences = read_font_licences()
	for licence: String in _licences:
		_list.add_child(UiBuild.paragraph(licence, &"HintLabel"))
	_back = UiBuild.button("BACK")
	if _back.pressed.connect(request_back) != OK:
		push_error("CreditsScreen: could not wire Back")
	content.add_child(_back)
	juice(_back, UiCue.Cue.BACK)


func default_focus() -> Control:
	return _back


func handle_cancel() -> bool:
	request_back()
	return true


## The labels of the entry the list opens with: "Created by", then the
## creator's name in the title style.
func opening() -> Array[Label]:
	var labels: Array[Label] = []
	if _opening != null:
		for child: Node in _opening.get_children():
			labels.append(child as Label)
	return labels


## Where the creator entry sits in the list (0: before every other entry).
func opening_index() -> int:
	return _opening.get_index() if _opening != null else -1


## The credits shown: [asset, source, licence] per row of CREDITS.md.
func credits() -> Array[PackedStringArray]:
	return _credits.duplicate()


## The full text of each bundled font's licence (SIL OFL 1.1).
func licence_texts() -> PackedStringArray:
	return _licences.duplicate()


## The Godot Engine notices on screen, one text per entry, in order: the
## engine's licence, each third-party component, then each licence's text.
func engine_notice() -> PackedStringArray:
	return _engine_notice.duplicate()


## The list's scroll box (tests drive and read it).
func scroll_box() -> ScrollContainer:
	return _scroll


## Scrolls the list by `pixels` (negative: up) and stops the roll.
func scroll_by(pixels: float) -> void:
	stop_roll()
	var bar: VScrollBar = _scroll.get_v_scroll_bar()
	bar.value = clampf(bar.value + pixels, bar.min_value, bar.max_value)


## Stops the list rolling on its own (the player took over).
func stop_roll() -> void:
	_roll_wait = -1.0


## True while the list rolls on its own (or waits to start).
func rolling() -> bool:
	return _roll_wait >= 0.0


## The engine's own licence (MIT), as the running engine reports it.
static func engine_licence_text() -> String:
	return Engine.get_license_text().strip_edges()


## The engine's third-party components, as the running engine reports them:
## each a Dictionary with a "name" and "parts", each part with "copyright"
## lines and a "license" expression.
static func engine_components() -> Array[Dictionary]:
	var components: Array[Dictionary] = []
	for component: Dictionary in Engine.get_copyright_info():
		components.append(component)
	return components


## The full text of every licence the engine's components use, by identifier.
static func engine_licences() -> Dictionary:
	return Engine.get_license_info()


## The engine notices as texts to show, in order: the engine's licence, one
## entry per component (its name, each part's copyright lines and licence),
## then each licence's identifier and full text.
static func engine_notice_texts() -> PackedStringArray:
	var texts: PackedStringArray = [engine_licence_text()]
	for component: Dictionary in engine_components():
		var lines: PackedStringArray = [str(component["name"])]
		for part: Dictionary in component["parts"]:
			for holder: String in part["copyright"]:
				var _holder: bool = lines.append("Copyright: %s" % holder)
			var _licence: bool = lines.append("License: %s" % part["license"])
		var _entry: bool = texts.append("\n".join(lines))
	var licences: Dictionary = engine_licences()
	var ids: Array = licences.keys()
	ids.sort()
	for id: String in ids:
		var _text: bool = texts.append("%s\n\n%s" % [id, str(licences[id]).strip_edges()])
	return texts


## Reads the OFL text shipped next to each bundled font.
static func read_font_licences() -> PackedStringArray:
	var texts: PackedStringArray = []
	for file: FileAccess in [
		FileAccess.open("res://ui/theme/fonts/Orbitron-OFL.txt", FileAccess.READ),
		FileAccess.open("res://ui/theme/fonts/ChakraPetch-OFL.txt", FileAccess.READ),
	]:
		if file == null:
			push_error("CreditsScreen: a font licence file is missing")
			continue
		var _added: bool = texts.append(file.get_as_text().strip_edges())
	return texts


## The creator named on the "Created by <name>." line of res://CREDITS.md,
## or "" when the file has no such line above its asset table.
static func read_creator() -> String:
	var file: FileAccess = FileAccess.open("res://CREDITS.md", FileAccess.READ)
	if file == null:
		push_error("CreditsScreen: res://CREDITS.md is missing")
		return ""
	var creator: String = creator_in(file.get_as_text())
	if creator.is_empty():
		push_error('CreditsScreen: res://CREDITS.md has no "Created by" line above its table')
	return creator


## The name on the first "Created by <name>." line of a CREDITS.md text that
## comes before the asset table; a table cell or a line below the table never
## counts. "" when there is none.
static func creator_in(text: String) -> String:
	for raw: String in text.split("\n"):
		var line: String = raw.strip_edges()
		if line.begins_with("|"):
			break
		if line.begins_with(CREATOR_PREFIX) and line.ends_with("."):
			return line.trim_prefix(CREATOR_PREFIX).trim_suffix(".").strip_edges()
	return ""


## The rows of the asset table in res://CREDITS.md, as plain text cells.
static func read_credits() -> Array[PackedStringArray]:
	var rows: Array[PackedStringArray] = []
	var file: FileAccess = FileAccess.open("res://CREDITS.md", FileAccess.READ)
	if file == null:
		push_error("CreditsScreen: res://CREDITS.md is missing")
		return rows
	while not file.eof_reached():
		var cells: PackedStringArray = parse_row(file.get_line())
		if cells.size() == 3:
			rows.append(cells)
	return rows


## One Markdown table row as three plain cells (links become their text,
## backticks are dropped); empty for the header, the rule or any other line.
static func parse_row(line: String) -> PackedStringArray:
	var trimmed: String = line.strip_edges()
	if not trimmed.begins_with("|") or trimmed.begins_with("| ---") or trimmed.begins_with("|---"):
		return PackedStringArray()
	var cells: PackedStringArray = trimmed.trim_prefix("|").trim_suffix("|").split("|")
	if cells.size() != 3 or cells[0].strip_edges() == "Asset":
		return PackedStringArray()
	var plain: PackedStringArray = []
	for cell: String in cells:
		var _added: bool = plain.append(plain_text(cell))
	return plain


## A Markdown cell as player-facing text: links become their text, and
## backticked file paths (with any "(licence: ...)" note left empty by them)
## are dropped.
static func plain_text(cell: String) -> String:
	var text: String = RegEx.create_from_string("\\[([^\\]]*)\\]\\([^)]*\\)").sub(cell, "$1", true)
	text = RegEx.create_from_string("`[^`]*`").sub(text, "", true)
	text = RegEx.create_from_string("\\(\\s*(licence:)?[\\s,]*\\)").sub(text, "", true)
	text = RegEx.create_from_string("\\s+").sub(text, " ", true)
	return text.replace(" ,", ",").strip_edges().trim_prefix(",").strip_edges()


func _add_engine_notice() -> void:
	if not _engine_notice.is_empty():
		return
	var texts: PackedStringArray = engine_notice_texts()
	var components: int = engine_components().size()
	for i: int in texts.size():
		if i == 0:
			_list.add_child(UiBuild.paragraph("GODOT ENGINE LICENCE", &"ComboLabel"))
		elif i == 1:
			_list.add_child(UiBuild.paragraph("GODOT THIRD-PARTY NOTICES", &"ComboLabel"))
		elif i == 1 + components:
			_list.add_child(UiBuild.paragraph("THIRD-PARTY LICENCES", &"ComboLabel"))
		_list.add_child(UiBuild.paragraph(texts[i], &"HintLabel"))
		var _shown: bool = _engine_notice.append(texts[i])


func _add_opening(creator: String) -> void:
	if creator.is_empty():
		return
	_opening = UiBuild.column(CREATOR_GAP)
	var by: Label = UiBuild.label(CREATOR_PREFIX.strip_edges(), &"ComboLabel")
	by.uppercase = true
	_opening.add_child(by)
	_creator_name = UiBuild.paragraph(creator, &"TitleLabel")
	_opening.add_child(_creator_name)
	_list.add_child(_opening)
	_fit_on_one_line(_creator_name, UiBuild.COLUMN_WIDTH)


## Steps `label`'s font size down from its theme size until its text, with its
## outline, fits `width` on one line (or the size reaches the floor).
static func _fit_on_one_line(label: Label, width: float) -> void:
	var font: Font = label.get_theme_font(&"font")
	var outline: int = label.get_theme_constant(&"outline_size")
	var font_size: int = label.get_theme_font_size(&"font_size")
	while (
		font_size > CREATOR_MIN_FONT_SIZE
		and (
			font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + outline
			> width
		)
	):
		font_size -= CREATOR_FIT_STEP
	label.add_theme_font_size_override(&"font_size", font_size)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	if rolling():
		_roll(delta / maxf(Engine.time_scale, MIN_TIME_SCALE))
	var axis: float = 0.0
	for i: int in SCROLL_UP_ACTIONS.size():
		if (
			InputMap.has_action(SCROLL_UP_ACTIONS[i])
			and InputMap.has_action(SCROLL_DOWN_ACTIONS[i])
		):
			var held: float = Input.get_axis(SCROLL_UP_ACTIONS[i], SCROLL_DOWN_ACTIONS[i])
			if absf(held) > absf(axis):
				axis = held
	if not is_zero_approx(axis):
		scroll_by(axis * HOLD_SCROLL_SPEED * delta)


## Advances the roll by `real_delta` seconds: the wait first, then the list
## at SCROLL_SPEED until its end.
func _roll(real_delta: float) -> void:
	if _roll_wait > 0.0:
		_roll_wait = maxf(_roll_wait - real_delta, 0.0)
		return
	var bar: VScrollBar = _scroll.get_v_scroll_bar()
	var end: float = bar.max_value - bar.page
	_roll_at = minf(_roll_at + SCROLL_SPEED * real_delta, end)
	bar.value = _roll_at
	if _roll_at >= end:
		stop_roll()


## Page Up, Page Down, Home and End. Unhandled input, since keys go to the
## focused Back button and never climb to the screen.
func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var page: float = _scroll.size.y * PAGE_FRACTION
	var bar: VScrollBar = _scroll.get_v_scroll_bar()
	if event.is_action_pressed(&"ui_page_down", true, true):
		scroll_by(page)
	elif event.is_action_pressed(&"ui_page_up", true, true):
		scroll_by(-page)
	elif event.is_action_pressed(&"ui_end", false, true):
		scroll_by(bar.max_value - bar.value)
	elif event.is_action_pressed(&"ui_home", false, true):
		scroll_by(-bar.value)


## A touch drag moves the list with the finger; the mouse wheel (which the
## scroll box handles itself) only stops the roll.
func _on_scroll_input(event: InputEvent) -> void:
	var drag: InputEventScreenDrag = event as InputEventScreenDrag
	if drag != null:
		scroll_by(-drag.relative.y)
		return
	var wheel: InputEventMouseButton = event as InputEventMouseButton
	if (
		wheel != null
		and wheel.pressed
		and wheel.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]
	):
		stop_roll()


func _on_enter() -> void:
	_add_engine_notice()
	_scroll.scroll_vertical = 0
	_roll_at = 0.0
	if _creator_name != null:
		TweenFx.pop(_creator_name, CREATOR_POP_FROM, TweenFx.POP_TIME, CREATOR_POP_DELAY)
	_roll_wait = -1.0 if TweenFx.reduced_motion else SCROLL_START_DELAY


func _on_leave() -> void:
	stop_roll()
