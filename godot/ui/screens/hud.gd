class_name Hud
extends UiScreen
## The in-play HUD (#73): Armor bar, lives icons, score with a punch, the
## combo with its draining timer bar under the score (#144), the Boss Gauge
## and, in the Boss Fight, the boss's health bar, plus the first-flight
## tutorial prompts (run.tutorial_prompt_*) with glyphs, and the mid-Level
## event (#146): its banner (title and objective, then how it went), its row
## with the time left and, in the Ace duel, the Ace's health bar. The pause
## keys (Esc, P, Start) are routed by UiRoot. The one on-screen pause button is
## the touch controls' (game/input/touch_controls.gd, #25 and #84). Everything
## lets the pointer through to the game, so touches reach the sticks.

const BAR_SIZE: Vector2 = Vector2(220.0, 24.0)
const WIDE_BAR_SIZE: Vector2 = Vector2(360.0, 22.0)
## Room kept at the top right for the touch controls' pause button (72 px, the
## same size), so the score never sits under it. ui/ can't name game/, so the
## size is repeated here.
const PAUSE_CLEARANCE: Vector2 = Vector2(72.0, 72.0)
## The Boss Gauge's bar (#127), smaller than WIDE_BAR_SIZE: with its label the
## row stays narrower than the gap between the touch controls' bottom-corner
## thumb zones (TouchControls.THUMB_ZONE, 189 px each) on a 640 px wide phone.
const GAUGE_BAR_SIZE: Vector2 = Vector2(200.0, 12.0)
const BAR_TWEEN_TIME: float = 0.25
const HIT_SHAKE: float = 10.0
const HIT_SHAKE_TIME: float = 0.3
const HIT_FLASH: Color = Color(1.0, 0.35, 0.35)
const SCORE_PUNCH: float = 0.3
const COMBO_PUNCH: float = 0.15
const COMBO_PUNCH_PER_STEP: float = 0.04
const ONE_UP_POP: float = 0.1
const ONE_UP_HOLD: float = 0.8
const ONE_UP_FADE: float = 0.4
const GAUGE_FULL_PUNCH: float = 0.2
## The combo timer's bar (#144): thin, right-aligned under the combo, so it sits
## in the top row beside the score and clear of the pause button's room.
const COMBO_BAR_SIZE: Vector2 = Vector2(140.0, 6.0)
## Below this share of its window the combo timer turns hot, to say "kill now".
const COMBO_LOW_SHARE: float = 0.3
const COMBO_LOW_COLOR: Color = Color(1.0, 0.35, 0.3)
## The mid-Level event's banner pops in, holds, then fades.
const EVENT_POP_TIME: float = 0.3
## The banner's top edge, as a share of the screen height.
const EVENT_BANNER_TOP: float = 0.24
const EVENT_HOLD: float = 2.6
const EVENT_FADE: float = 0.5
const EVENT_RESULT_HOLD: float = 1.8
const EVENT_CLEARED_COLOR: Color = Color(0.45, 1.0, 0.6)
const EVENT_FAILED_COLOR: Color = Color(1.0, 0.55, 0.45)
## What the banner says when each event's objective is met, and when it fails.
const EVENT_CLEARED: Dictionary[MidEvent.Kind, String] = {
	MidEvent.Kind.CONVOY: "CONVOY DOWN!",
	MidEvent.Kind.LIGHTNING: "STORM WEATHERED!",
	MidEvent.Kind.ACE: "ACE SHOT DOWN!",
	MidEvent.Kind.SEARCHLIGHTS: "DRONE PACK DOWN!",
	MidEvent.Kind.SQUADRON_RUSH: "RUSH BROKEN!",
	MidEvent.Kind.DEBRIS: "DEBRIS FIELD CLEARED!",
}
const EVENT_FAILED: Dictionary[MidEvent.Kind, String] = {
	MidEvent.Kind.CONVOY: "THE CONVOY GOT AWAY",
	MidEvent.Kind.LIGHTNING: "THE STORM LEFT ITS MARK",
	MidEvent.Kind.ACE: "THE ACE BROKE OFF",
	MidEvent.Kind.SEARCHLIGHTS: "THE DRONES SLIPPED AWAY",
	MidEvent.Kind.SQUADRON_RUSH: "A SQUADRON GOT AWAY",
	MidEvent.Kind.DEBRIS: "THE DEBRIS LEFT ITS MARK",
}

var _top_row: HBoxContainer
var _armor_bar: ProgressBar
var _lives: LifeIcons
var _score: Label
var _combo: Label
var _combo_bar: ProgressBar
var _multiplier: int = 1
var _gauge_row: Control
var _gauge_bar: ProgressBar
var _boss_row: Control
var _boss_name: Label
var _boss_bar: ProgressBar
var _one_up: Label
var _event_banner: VBoxContainer
var _event_title: Label
var _event_line: Label
var _event_row: VBoxContainer
var _event_clock: Label
var _ace_bar: ProgressBar
var _event_name: String = ""
var _tutorial: TutorialBanner


func _ready() -> void:
	var margin: MarginContainer = UiBuild.full_margin()
	add_child(margin)
	var layout: VBoxContainer = UiBuild.column(8)
	layout.alignment = BoxContainer.ALIGNMENT_BEGIN
	margin.add_child(layout)
	_top_row = UiBuild.row(16)
	_top_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	layout.add_child(_top_row)
	_top_row.add_child(_build_status())
	_top_row.add_child(_build_score())
	var clearance: Control = Control.new()
	clearance.custom_minimum_size = PAUSE_CLEARANCE
	clearance.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_row.add_child(clearance)
	_boss_row = _bar_row("BOSS", &"BossBar")
	_boss_name = _boss_row.get_child(0) as Label
	_boss_bar = _boss_row.get_child(1) as ProgressBar
	layout.add_child(_boss_row)
	layout.add_child(_build_event_row())
	_one_up = UiBuild.label("1UP!", &"TitleLabel")
	_one_up.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_one_up.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_one_up.grow_vertical = Control.GROW_DIRECTION_BOTH
	_one_up.visible = false
	add_child(_one_up)
	add_child(_build_event_banner())
	var bottom: MarginContainer = UiBuild.full_margin()
	add_child(bottom)
	var bottom_box: VBoxContainer = UiBuild.column()
	bottom_box.alignment = BoxContainer.ALIGNMENT_END
	bottom.add_child(bottom_box)
	_tutorial = TutorialBanner.new()
	_tutorial.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bottom_box.add_child(_tutorial)
	# The Boss Gauge (#127) sits last, at the bottom centre between the thumb
	# zones, so the top of the screen stays on the sky.
	_gauge_row = _bar_row("BOSS GAUGE", &"GaugeBar", GAUGE_BAR_SIZE)
	(_gauge_row.get_child(0) as Label).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gauge_bar = _gauge_row.get_child(1) as ProgressBar
	bottom_box.add_child(_gauge_row)
	_reset()


## The score shown, as displayed.
func score_text() -> String:
	return _score.text


## The combo shown ("" when there is no combo).
func combo_text() -> String:
	return _combo.text if _combo.visible else ""


## True while the combo timer's bar is shown (a combo window is running).
func combo_timer_shown() -> bool:
	return _combo_bar.visible


## The combo timer left, as a share of its window (0 when none is running).
func combo_timer_ratio() -> float:
	return _combo_bar.ratio if _combo_bar.visible else 0.0


## The Armor the bar is heading to.
func armor_value() -> float:
	return _armor_bar.value


## The lives shown.
func lives_shown() -> int:
	return _lives.lives()


## True while the Boss Gauge is shown (not behind the Level Intro card).
func gauge_shown() -> bool:
	return _gauge_row.visible


## The Boss Gauge row (label and bar), in canvas coordinates.
func gauge_rect() -> Rect2:
	return _gauge_row.get_global_rect()


## The top row (armor, lives, score and the pause button's room), in canvas
## coordinates.
func armor_row_rect() -> Rect2:
	return _top_row.get_global_rect()


## Boss Gauge fill, 0 to 1.
func gauge_ratio() -> float:
	return _gauge_bar.ratio if _gauge_row.visible else 0.0


## True while the boss's health bar is shown.
func boss_bar_shown() -> bool:
	return _boss_row.visible


## Boss health, 0 to 1.
func boss_ratio() -> float:
	return _boss_bar.ratio


## The mid-Level event banner's two labels (title, line), in canvas coordinates.
func event_banner_rects() -> Array[Rect2]:
	return [_event_title.get_global_rect(), _event_line.get_global_rect()]


## The mid-Level event banner's lines ("" when it is not on show).
func event_banner_text() -> String:
	if not _event_banner.visible:
		return ""
	return "%s\n%s" % [_event_title.text, _event_line.text]


## True while the mid-Level event's row (name and time left) shows.
func event_row_shown() -> bool:
	return _event_row.visible


## The mid-Level event's row: its name and the time left ("SUPPLY CONVOY  0:12").
func event_row_text() -> String:
	return _event_clock.text


## True while the Ace's health bar shows.
func ace_bar_shown() -> bool:
	return _event_row.visible and _ace_bar.visible


## The Ace's health, 0 to 1.
func ace_ratio() -> float:
	return _ace_bar.ratio


## Asks to pause (the pause keys reach this through UiRoot, which makes one
## decision per key press).
func request_pause() -> void:
	_request_pause()


## The tutorial prompt shown, glyphs in brackets ("" when none).
func tutorial_text() -> String:
	return _tutorial.text()


func _subscribe() -> void:
	var _ok: bool = _require(
		[
			_bus.run.run_started.connect(_on_run_started),
			_bus.run.level_intro_started.connect(_on_level_intro_started),
			_bus.run.level_intro_completed.connect(_on_level_intro_completed),
			_bus.run.score_changed.connect(_on_score_changed),
			_bus.run.combo_changed.connect(_on_combo_changed),
			_bus.run.combo_timer_changed.connect(_on_combo_timer_changed),
			_bus.run.boss_gauge_changed.connect(_on_boss_gauge_changed),
			_bus.player.armor_changed.connect(_on_armor_changed),
			_bus.player.lives_changed.connect(_on_lives_changed),
			_bus.player.bonus_life_awarded.connect(_on_bonus_life_awarded),
			_bus.boss.boss_warning_started.connect(_on_boss_warning_started),
			_bus.boss.boss_summoned.connect(_on_boss_summoned),
			_bus.boss.boss_damaged.connect(_on_boss_damaged),
			_bus.boss.boss_defeated.connect(_on_boss_defeated),
			_bus.run.tutorial_prompt_shown.connect(_on_tutorial_prompt_shown),
			_bus.run.tutorial_prompt_dismissed.connect(_tutorial.dismiss),
			_bus.mid_event.mid_event_started.connect(_on_mid_event_started),
			_bus.mid_event.mid_event_clock_changed.connect(_on_mid_event_clock_changed),
			_bus.mid_event.mid_event_ended.connect(_on_mid_event_ended),
			_bus.mid_event.ace_summoned.connect(_on_ace_summoned),
			_bus.mid_event.ace_damaged.connect(_on_ace_damaged),
		]
	)


func _on_device_changed() -> void:
	_tutorial.set_device(_device)


func _on_tutorial_prompt_shown(prompt: TutorialPrompt.Id) -> void:
	cue(UiCue.Cue.POP)
	_tutorial.show_prompt(prompt)


func _request_pause() -> void:
	_bus.flow.announce_pause_requested()


func _reset() -> void:
	_score.text = UiFormat.score(0)
	_multiplier = 1
	_combo.visible = false
	_combo_bar.visible = false
	_combo_bar.value = 0.0
	_gauge_bar.value = 0.0
	_gauge_row.visible = true
	_boss_row.visible = false
	_event_row.visible = false
	_event_banner.visible = false
	_armor_bar.value = _armor_bar.max_value


func _on_run_started(_level_number: int) -> void:
	_reset()


func _on_level_intro_started(
	_level_number: int, _level_name: String, _objective: String, _duration: float
) -> void:
	# The Level Intro card owns the middle of the screen: the gauge waits.
	_boss_row.visible = false
	_gauge_row.visible = false
	_event_row.visible = false
	_event_banner.visible = false


func _on_level_intro_completed(_level_number: int) -> void:
	_gauge_row.visible = true


func _on_score_changed(total: int, _delta: int) -> void:
	_score.text = UiFormat.score(total)
	TweenFx.punch(_score, SCORE_PUNCH)


func _on_combo_changed(multiplier: int) -> void:
	_multiplier = multiplier
	_combo.text = "x%d COMBO" % multiplier
	_show_combo()
	if multiplier > 1:
		TweenFx.punch(_combo, COMBO_PUNCH + COMBO_PUNCH_PER_STEP * multiplier)


## The bar follows the ledger's timer exactly (it announces every tick), so it
## drains with play time and holds still while paused.
func _on_combo_timer_changed(seconds_left: float, window: float) -> void:
	_combo_bar.max_value = maxf(window, 0.001)
	var refilled: bool = seconds_left > _combo_bar.value + 0.001
	_combo_bar.value = clampf(seconds_left, 0.0, _combo_bar.max_value)
	_combo_bar.self_modulate = (
		COMBO_LOW_COLOR if _combo_bar.ratio < COMBO_LOW_SHARE else Color.WHITE
	)
	_combo_bar.visible = seconds_left > 0.0
	_show_combo()
	if refilled and _multiplier <= 1:
		TweenFx.punch(_combo_bar, COMBO_PUNCH)


## The combo shows while it multiplies or while its window runs.
func _show_combo() -> void:
	_combo.visible = _multiplier > 1 or _combo_bar.visible


func _on_boss_gauge_changed(points: int, threshold: int) -> void:
	_gauge_bar.max_value = maxi(threshold, 1)
	_tween_bar(_gauge_bar, points)
	if points >= threshold and threshold > 0:
		TweenFx.punch(_gauge_bar, GAUGE_FULL_PUNCH)


func _on_armor_changed(armor: int, max_armor: int, delta: int) -> void:
	_armor_bar.max_value = maxi(max_armor, 1)
	_tween_bar(_armor_bar, armor)
	if delta < 0:
		TweenFx.shake(_armor_bar, HIT_SHAKE, HIT_SHAKE_TIME)
		_armor_bar.modulate = HIT_FLASH
		var tween: Tween = TweenFx.make(_armor_bar)
		var _flash: PropertyTweener = tween.tween_property(
			_armor_bar, "modulate", Color.WHITE, HIT_SHAKE_TIME
		)
	elif delta > 0:
		TweenFx.punch(_armor_bar, COMBO_PUNCH)


func _on_lives_changed(lives: int) -> void:
	_lives.show_lives(lives)


func _on_bonus_life_awarded(_lives_now: int) -> void:
	cue(UiCue.Cue.POP)
	_one_up.visible = true
	_one_up.modulate.a = 1.0
	TweenFx.pop(_one_up, ONE_UP_POP)
	TweenFx.fade(_one_up, 0.0, ONE_UP_FADE, ONE_UP_HOLD)


## The Boss Warning takes the screen: an event's result banner, which has had
## RunRules.MID_EVENT_RESULT_BEAT to be read, steps aside rather than stack.
func _on_boss_warning_started(_name_shown: String, _warning_time: float) -> void:
	_event_banner.visible = false


func _on_boss_summoned(
	_boss_id: StringName, boss_name: String, max_health: int, _phases: int
) -> void:
	_gauge_row.visible = false
	_boss_row.visible = true
	_boss_name.text = boss_name.to_upper()
	_boss_bar.max_value = maxi(max_health, 1)
	_boss_bar.value = _boss_bar.max_value
	TweenFx.pop(_boss_row)


func _on_boss_damaged(health: int, max_health: int) -> void:
	_boss_bar.max_value = maxi(max_health, 1)
	_tween_bar(_boss_bar, health)


func _on_boss_defeated(_boss_id: StringName, _position: Vector3) -> void:
	_boss_row.visible = false


func _on_mid_event_started(
	_kind: MidEvent.Kind, event_name: String, objective: String, _duration: float
) -> void:
	_event_name = event_name.to_upper()
	_show_event_banner(_event_name, objective, Color.WHITE, EVENT_HOLD)
	_event_row.visible = true
	_ace_bar.visible = false
	TweenFx.pop(_event_row)


func _on_mid_event_clock_changed(seconds_left: int, _duration: float) -> void:
	var minutes: int = floori(seconds_left / 60.0)
	_event_clock.text = "%s  %d:%02d" % [_event_name, minutes, seconds_left - minutes * 60]


func _on_mid_event_ended(kind: MidEvent.Kind, succeeded: bool, bonus: int) -> void:
	_event_row.visible = false
	if not _gauge_row.visible and not _boss_row.visible:
		return
	var line: String = "+%s BONUS" % UiFormat.score(bonus) if bonus > 0 else ""
	var said: String = EVENT_CLEARED[kind] if succeeded else EVENT_FAILED[kind]
	var color: Color = EVENT_CLEARED_COLOR if succeeded else EVENT_FAILED_COLOR
	_show_event_banner(said, line, color, EVENT_RESULT_HOLD)


func _on_ace_summoned(ace_name: String, health: int, _duration: float) -> void:
	_ace_bar.visible = true
	_ace_bar.max_value = maxi(health, 1)
	_ace_bar.value = _ace_bar.max_value
	_event_name = "%s  %s" % [_event_name, ace_name.to_upper()]


func _on_ace_damaged(health: int, max_health: int) -> void:
	_ace_bar.max_value = maxi(max_health, 1)
	_tween_bar(_ace_bar, health)
	TweenFx.punch(_ace_bar, COMBO_PUNCH)


func _show_event_banner(title: String, line: String, color: Color, hold: float) -> void:
	_event_title.text = title
	_event_title.modulate = color
	_event_line.text = line
	_event_line.visible = not line.is_empty()
	_event_banner.visible = true
	_event_banner.modulate.a = 1.0
	TweenFx.pop(_event_banner, TweenFx.POP_FROM, EVENT_POP_TIME)
	TweenFx.fade(_event_banner, 0.0, EVENT_FADE, hold)


## Sets the bar's value at once (tests and logic read it) and tweens what it
## shows through a short overshoot-free ease.
func _tween_bar(bar: ProgressBar, to: float) -> void:
	var from: float = bar.value
	bar.value = to
	if TweenFx.reduced_motion or is_equal_approx(from, to):
		return
	var fill: float = clampf(to / bar.max_value, 0.0, 1.0)
	var tween: Tween = TweenFx.make(bar)
	bar.self_modulate = Color(1.0, 1.0, 1.0, 0.75 + 0.25 * fill)
	var _ease: PropertyTweener = tween.tween_property(
		bar, "self_modulate", Color.WHITE, BAR_TWEEN_TIME
	)


func _build_event_row() -> Control:
	_event_row = UiBuild.column(2)
	_event_row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_event_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_event_clock = UiBuild.label("", &"HintLabel")
	_event_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_event_row.add_child(_event_clock)
	_ace_bar = _bar(&"BossBar")
	_ace_bar.custom_minimum_size = GAUGE_BAR_SIZE
	_ace_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_event_row.add_child(_ace_bar)
	_event_row.visible = false
	return _event_row


## The mid-Level event's banner: a title and one line, in the upper middle,
## clear of the top row and of the Boss Gauge. It spans the screen inside the
## screen margins and both lines wrap, so no objective runs off a phone.
func _build_event_banner() -> Control:
	_event_banner = UiBuild.column(4)
	_event_banner.anchor_left = 0.0
	_event_banner.anchor_right = 1.0
	_event_banner.anchor_top = EVENT_BANNER_TOP
	_event_banner.anchor_bottom = EVENT_BANNER_TOP
	_event_banner.offset_left = UiBuild.SCREEN_MARGIN
	_event_banner.offset_right = -UiBuild.SCREEN_MARGIN
	_event_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_event_title = _banner_label(&"HeaderLabel")
	_event_line = _banner_label(&"HintLabel")
	_event_banner.add_child(_event_title)
	_event_banner.add_child(_event_line)
	_event_banner.visible = false
	return _event_banner


func _banner_label(variation: StringName) -> Label:
	var made: Label = UiBuild.label("", variation)
	made.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	made.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	made.size_flags_horizontal = Control.SIZE_FILL
	return made


func _build_status() -> Control:
	var status: VBoxContainer = UiBuild.column(6)
	status.alignment = BoxContainer.ALIGNMENT_BEGIN
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var holder: Control = Control.new()
	holder.custom_minimum_size = BAR_SIZE
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_armor_bar = _bar(&"ArmorBar")
	_armor_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.add_child(_armor_bar)
	status.add_child(UiBuild.label("ARMOR", &"HintLabel"))
	status.add_child(holder)
	_lives = LifeIcons.new()
	status.add_child(_lives)
	for child: Node in status.get_children():
		(child as Control).size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return status


func _build_score() -> Control:
	var center: VBoxContainer = UiBuild.column(0)
	center.alignment = BoxContainer.ALIGNMENT_BEGIN
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_score = UiBuild.label("0", &"ScoreLabel")
	_score.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_combo = UiBuild.label("", &"ComboLabel")
	_combo.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_combo_bar = _bar(&"GaugeBar")
	_combo_bar.custom_minimum_size = COMBO_BAR_SIZE
	_combo_bar.size_flags_horizontal = Control.SIZE_SHRINK_END
	center.add_child(_score)
	center.add_child(_combo)
	center.add_child(_combo_bar)
	return center


func _bar_row(title: String, variation: StringName, bar_size: Vector2 = WIDE_BAR_SIZE) -> Control:
	var bar_row: VBoxContainer = UiBuild.column(2)
	bar_row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bar_row.add_child(UiBuild.label(title, &"HintLabel"))
	var bar: ProgressBar = _bar(variation)
	bar.custom_minimum_size = bar_size
	bar_row.add_child(bar)
	return bar_row


func _bar(variation: StringName) -> ProgressBar:
	var bar: ProgressBar = ProgressBar.new()
	bar.theme_type_variation = variation
	bar.show_percentage = false
	bar.max_value = 100.0
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return bar
