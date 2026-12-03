class_name BossWarning
extends UiScreen
## The Boss Warning (#73): a flashing "WARNING" banner with the boss's name
## over the HUD, for the warning's duration. Its edge is the ScreenOverlay's
## boss edge (#183), drawn under the screens so the HUD is never tinted.

const FLASH_PERIOD: float = 0.5
const FLASH_LOW_ALPHA: float = 0.25

var _banner: Label
var _boss_name: Label
var _flash: Tween
var _duration: float = 0.0


func _ready() -> void:
	var content: VBoxContainer = UiBuild.column(8)
	UiBuild.centered(self).add_child(content)
	_banner = UiBuild.label("WARNING", &"BannerLabel")
	_boss_name = UiBuild.paragraph("", &"HeaderLabel")
	content.add_child(_banner)
	content.add_child(_boss_name)


## The banner's lines: "WARNING" and the boss's name.
func lines() -> PackedStringArray:
	return PackedStringArray([_banner.text, _boss_name.text])


## How long the last warning lasts, in seconds.
func duration() -> float:
	return _duration


func _subscribe() -> void:
	var _ok: bool = _require([_bus.boss.boss_warning_started.connect(_on_boss_warning_started)])


func _on_boss_warning_started(boss_name: String, duration_seconds: float) -> void:
	_boss_name.text = "%s INCOMING" % boss_name.to_upper()
	_duration = duration_seconds


func _on_enter() -> void:
	cue(UiCue.Cue.WARNING)
	TweenFx.pop(_banner, TweenFx.POP_FROM)
	if _flash != null:
		_flash.kill()
	_flash = TweenFx.make(self).set_loops(maxi(ceili(_duration / FLASH_PERIOD), 1))
	var low: float = 1.0 if TweenFx.reduced_motion else FLASH_LOW_ALPHA
	var half: float = FLASH_PERIOD * 0.5
	var _down: PropertyTweener = _flash.tween_property(_banner, "modulate:a", low, half)
	var _up: PropertyTweener = _flash.tween_property(_banner, "modulate:a", 1.0, half)


func _on_leave() -> void:
	if _flash != null:
		_flash.kill()
		_flash = null
	_banner.modulate.a = 1.0
