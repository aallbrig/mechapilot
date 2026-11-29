class_name GlyphHint
extends HFlowContainer
## A prompt line such as "[Enter] select": each glyph is drawn as a key cap,
## followed by its words. It wraps on narrow screens, and long words wrap
## inside their own line so a tip never runs off a phone.

## Words longer than this wrap: within WRAP_WIDTH, or as fit_line() says.
const WRAP_AFTER: int = 24
const WRAP_WIDTH: float = 400.0
const H_SEPARATION: int = 10
## A wrapped label is never narrower than this (UI pixels).
const MIN_WRAP: float = 160.0

## 0: long words wrap within WRAP_WIDTH. Else the line's widest (fit_line()).
var _max_width: float = 0.0


func _init() -> void:
	alignment = FlowContainer.ALIGNMENT_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"h_separation", H_SEPARATION)
	add_theme_constant_override(&"v_separation", 6)


## Shows `segments`, replacing what was shown before.
func show_segments(segments: Array[InputGlyphs.Segment]) -> void:
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	for segment: InputGlyphs.Segment in segments:
		var chip: PanelContainer = PanelContainer.new()
		chip.theme_type_variation = &"GlyphChip"
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_child(UiBuild.label(segment.glyph, &"GlyphLabel"))
		add_child(chip)
		add_child(UiBuild.label(segment.words, &"HintLabel"))
	_lay_out()


## Keeps the line within `width` from now on: on one line when it fits, else
## its long words wrap. 0 restores the default (long words wrap within WRAP_WIDTH).
func fit_line(width: float) -> void:
	_max_width = width
	_lay_out()


func _lay_out() -> void:
	var long_words: Array[Label] = []
	var chip_before: Dictionary[Label, float] = {}
	var last_chip: float = 0.0
	for child: Node in get_children():
		if child is PanelContainer:
			last_chip = (child as Control).get_combined_minimum_size().x
		elif child is Label and (child as Label).text.length() > WRAP_AFTER:
			var words: Label = child as Label
			words.autowrap_mode = TextServer.AUTOWRAP_OFF
			words.custom_minimum_size = Vector2.ZERO
			long_words.append(words)
			chip_before[words] = last_chip
	custom_minimum_size = Vector2.ZERO
	if _max_width <= 0.0:
		for words: Label in long_words:
			words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			words.custom_minimum_size = Vector2(WRAP_WIDTH, 0.0)
		return
	var natural: float = _line_width()
	custom_minimum_size.x = minf(natural, _max_width)
	if natural > _max_width:
		_wrap(long_words, chip_before, _max_width)


## The width of everything shown on one line.
func _line_width() -> float:
	var width: float = 0.0
	var count: int = 0
	for child: Node in get_children():
		if child is Control and not (child as Control).is_queued_for_deletion():
			width += (child as Control).get_combined_minimum_size().x
			count += 1
	return width + H_SEPARATION * maxi(count - 1, 0)


static func _wrap(labels: Array[Label], chip_before: Dictionary[Label, float], room: float) -> void:
	for words: Label in labels:
		words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var wide: float = room - chip_before[words] - H_SEPARATION
		words.custom_minimum_size = Vector2(maxf(wide, MIN_WRAP), 0.0)


## The text shown, glyphs in brackets: "[Enter] select" (for tests and logs).
func text() -> String:
	var parts: PackedStringArray = []
	for child: Node in get_children():
		if child is PanelContainer:
			var glyph: Label = child.get_child(0) as Label
			var _added: bool = parts.append("[%s]" % glyph.text)
		elif child is Label:
			var _added: bool = parts.append((child as Label).text)
	return " ".join(parts)
