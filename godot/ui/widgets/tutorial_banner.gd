class_name TutorialBanner
extends HBoxContainer
## The first-flight tutorial prompt on the HUD (#73, #75): one short line, a
## key cap and a verb ("[Shift] Evade") in the current device's glyphs. No box,
## no "TIP" label: outlined words over the sky, as action games draw their
## button prompts. It fades in over FADE_TIME when the rules show a prompt and
## fades out over FADE_TIME when they dismiss it; a completed prompt tints
## green as it goes, so the pilot sees they did it.

## Seconds of the fade in and the fade out.
const FADE_TIME: float = 0.2
const NO_PROMPT: int = -1
const SEPARATION: int = 8
## The tint of a prompt the pilot just completed, as it fades out.
const DONE_TINT: Color = Color(0.6, 1.0, 0.7)

var _prompt: int = NO_PROMPT
var _device: InputDevice.Kind = InputDevice.Kind.KEYBOARD
var _fade: Tween


func _init() -> void:
	alignment = BoxContainer.ALIGNMENT_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"separation", SEPARATION)
	visible = false
	modulate.a = 0.0


## Shows `prompt` for the current device (a prompt with no control to show,
## such as the Boss Gauge's, is not this banner's).
func show_prompt(prompt: TutorialPrompt.Id) -> void:
	if InputGlyphs.tutorial(prompt, _device).is_empty():
		return
	_prompt = prompt
	_refresh()
	visible = true
	self_modulate = Color.WHITE
	_fade_to(1.0)


## Hides `prompt` if it is the one shown; `completed` tints it green first.
func dismiss(prompt: TutorialPrompt.Id, completed: bool) -> void:
	if _prompt != prompt:
		return
	_prompt = NO_PROMPT
	if completed:
		self_modulate = DONE_TINT
	_fade_to(0.0)


## Switches the glyphs to `device`.
func set_device(device: InputDevice.Kind) -> void:
	_device = device
	_refresh()


## The prompt shown, or -1.
func shown_prompt() -> int:
	return _prompt


## The prompt's text, glyphs in brackets: "[Shift] Evade" ("" when none).
func text() -> String:
	if _prompt == NO_PROMPT:
		return ""
	var parts: PackedStringArray = []
	for child: Node in get_children():
		if child is PanelContainer:
			var _glyph: bool = parts.append("[%s]" % (child.get_child(0) as Label).text)
		elif child is Label:
			var _words: bool = parts.append((child as Label).text)
	return " ".join(parts)


## How opaque it is now, 0 to 1 (the fade's progress).
func opacity() -> float:
	return modulate.a if visible else 0.0


func _fade_to(alpha: float) -> void:
	if _fade != null:
		_fade.kill()
	var length: float = (
		minf(FADE_TIME, TweenFx.REDUCED_FADE_TIME) if TweenFx.reduced_motion else FADE_TIME
	)
	_fade = TweenFx.make(self)
	var _step: PropertyTweener = _fade.tween_property(self, "modulate:a", alpha, length)
	if alpha <= 0.0:
		var _hide: CallbackTweener = _fade.tween_callback(_hide_when_clear)


func _hide_when_clear() -> void:
	if _prompt == NO_PROMPT:
		visible = false


func _refresh() -> void:
	if _prompt == NO_PROMPT:
		return
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	for segment: InputGlyphs.Segment in InputGlyphs.tutorial(_prompt as TutorialPrompt.Id, _device):
		var chip: PanelContainer = PanelContainer.new()
		chip.theme_type_variation = &"PromptChip"
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		chip.add_child(UiBuild.label(segment.glyph, &"PromptGlyphLabel"))
		add_child(chip)
		add_child(UiBuild.label(segment.words, &"PromptLabel"))
