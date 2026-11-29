class_name TutorialBanner
extends PanelContainer
## The first-flight tutorial prompt on the HUD (#73, #75): one prompt at a
## time, with the current device's glyphs. It pops in when the rules show a
## prompt and fades out when they dismiss it (with a pop when it was done).
## It is compact (TipPanel) so it fits the strip at the bottom of the screen,
## clear of where the player flies (#152). hold() keeps it hidden through a
## death and the respawn, and shows the prompt again after, if it is still up.
## show_words() shows a one-off tip instead of a prompt (the first-death hint).

const DONE_PUNCH: float = 0.2
const NO_PROMPT: int = -1
## The panel's padding and border either side of the line (TipPanel).
const CHROME: float = 32.0

var _hint: GlyphHint
var _prompt: int = NO_PROMPT
var _words: String = ""
var _held: bool = false
var _device: InputDevice.Kind = InputDevice.Kind.KEYBOARD


func _init() -> void:
	theme_type_variation = &"TipPanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_hint = GlyphHint.new()
	add_child(_hint)


## Shows `prompt` for the current device.
func show_prompt(prompt: TutorialPrompt.Id) -> void:
	_prompt = prompt
	_words = ""
	_refresh()
	_appear()


## Shows a one-off tip of `words`.
func show_words(words: String) -> void:
	_prompt = NO_PROMPT
	_words = words
	_refresh()
	_appear()


## Hides `prompt` if it is the one shown; `completed` pops it first.
func dismiss(prompt: TutorialPrompt.Id, completed: bool) -> void:
	if _prompt != prompt:
		return
	_prompt = NO_PROMPT
	if completed:
		TweenFx.punch(self, DONE_PUNCH)
	visible = false


## Hides whatever is shown.
func clear() -> void:
	_prompt = NO_PROMPT
	_words = ""
	visible = false


## Keeps the banner hidden while `on` (a death and the respawn); when released
## it shows again whatever is still up.
func hold(on: bool) -> void:
	if _held == on:
		return
	_held = on
	if on:
		visible = false
	elif _prompt != NO_PROMPT or _words != "":
		_appear()


func is_held() -> bool:
	return _held


## Keeps the banner within `width` UI pixels: on one line when it fits.
func fit_width(width: float) -> void:
	_hint.fit_line(maxf(width - CHROME, GlyphHint.MIN_WRAP))


## Switches the glyphs to `device`.
func set_device(device: InputDevice.Kind) -> void:
	_device = device
	_refresh()


## The prompt shown, or -1.
func shown_prompt() -> int:
	return _prompt


## The prompt's text, glyphs in brackets ("" when hidden).
func text() -> String:
	return _hint.text() if visible else ""


func _appear() -> void:
	if _held:
		return
	visible = true
	modulate.a = 1.0
	TweenFx.pop(self)


func _refresh() -> void:
	if _prompt != NO_PROMPT:
		_hint.show_segments(InputGlyphs.tutorial(_prompt as TutorialPrompt.Id, _device))
	elif _words != "":
		var tip: Array[InputGlyphs.Segment] = [InputGlyphs.Segment.new(InputGlyphs.TIP, _words)]
		_hint.show_segments(tip)
