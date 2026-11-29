class_name Hud
extends UiScreen
## The in-play HUD (#73): Armor bar, lives icons, score with a punch, the
## combo, the Boss Gauge and, in the Boss Fight, the boss's health bar, plus
## the first-flight tutorial prompts (run.tutorial_prompt_*) with glyphs, and
## what hit the player (#152): a cause label per hit ("RAMMED BY FIGHTER"),
## held through a death, and on the first death of a Run a hint on how to
## avoid that cause. Tips sit in the strip at the bottom edge, above the Boss
## Gauge, clear of where the player flies, and hide from a death until the
## respawn's invulnerability ends. The
## pause keys (Esc, P, Start) are routed by UiRoot. The one on-screen pause
## button is the touch controls' (game/input/touch_controls.gd, #25 and #84).
## Everything lets the pointer through to the game, so touches reach the sticks.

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
## The cause label (#152): seconds it holds after a hit the mech survives,
## then fades; its pop on a hit and its punch on a death.
const CAUSE_HOLD: float = 1.2
const CAUSE_FADE: float = 0.3
const CAUSE_POP: float = 0.4
const DEATH_PUNCH: float = 0.5
## The cause label always fits the safe width with this much room to grow, so
## the pop's overshoot (at most POP_OVERSHOOT) and the death punch stay on
## screen. It shrinks its font from CAUSE_FONT to CAUSE_MIN_FONT to fit, then
## wraps.
const CAUSE_HEADROOM: float = 0.15
const POP_OVERSHOOT: float = 0.1
const CAUSE_FONT: int = 36
const CAUSE_MIN_FONT: int = 26
const CAUSE_FONT_STEP: int = 2
## The gap between the tips and the Boss Gauge at the bottom edge.
const TIP_GAP: int = 4

var _top_row: HBoxContainer
var _armor_bar: ProgressBar
var _lives: LifeIcons
var _score: Label
var _combo: Label
var _gauge_row: Control
var _gauge_bar: ProgressBar
var _boss_row: Control
var _boss_name: Label
var _boss_bar: ProgressBar
var _one_up: Label
var _tutorial: TutorialBanner
var _cause: Label
var _cause_tween: Tween
var _cause_peak: float = 1.0
var _death_hint: TutorialBanner
var _last_source: DamageSource.Source = DamageSource.Source.ENEMY_COLLISION
var _last_attacker: Attacker = null
var _down: bool = false
var _respawning: bool = false
var _deaths: int = 0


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
	_cause = UiBuild.label("", &"CauseLabel")
	_cause.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cause.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# Keeps its room while hidden (transparent), so the boss bar never jumps.
	_cause.modulate.a = 0.0
	layout.add_child(_cause)
	_boss_row = _bar_row("BOSS", &"BossBar")
	_boss_name = _boss_row.get_child(0) as Label
	_boss_bar = _boss_row.get_child(1) as ProgressBar
	layout.add_child(_boss_row)
	_one_up = UiBuild.label("1UP!", &"TitleLabel")
	_one_up.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_one_up.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_one_up.grow_vertical = Control.GROW_DIRECTION_BOTH
	_one_up.visible = false
	add_child(_one_up)
	var bottom: MarginContainer = UiBuild.full_margin()
	add_child(bottom)
	var bottom_box: VBoxContainer = UiBuild.column(TIP_GAP)
	bottom_box.alignment = BoxContainer.ALIGNMENT_END
	bottom.add_child(bottom_box)
	_tutorial = TutorialBanner.new()
	_tutorial.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bottom_box.add_child(_tutorial)
	_death_hint = TutorialBanner.new()
	_death_hint.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bottom_box.add_child(_death_hint)
	# The Boss Gauge (#127) sits last, at the bottom centre between the thumb
	# zones, so the top of the screen stays on the sky.
	_gauge_row = _bar_row("BOSS GAUGE", &"GaugeBar", GAUGE_BAR_SIZE)
	(_gauge_row.get_child(0) as Label).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gauge_bar = _gauge_row.get_child(1) as ProgressBar
	bottom_box.add_child(_gauge_row)
	var _fit: int = resized.connect(_fit_to_screen)
	_fit_to_screen()
	_reset()


## The score shown, as displayed.
func score_text() -> String:
	return _score.text


## The combo shown ("" when there is no combo).
func combo_text() -> String:
	return _combo.text if _combo.visible else ""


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


## Asks to pause (the pause keys reach this through UiRoot, which makes one
## decision per key press).
func request_pause() -> void:
	_request_pause()


## The tutorial prompt shown, glyphs in brackets ("" when none).
func tutorial_text() -> String:
	return _tutorial.text()


## The tutorial prompt's banner, in canvas coordinates.
func tutorial_rect() -> Rect2:
	return _tutorial.get_global_rect()


## The cause label shown ("" when none).
func cause_text() -> String:
	return _cause.text if _cause.modulate.a > 0.0 else ""


## Where the cause label reaches at its largest (its pop's overshoot, or the
## death punch), in canvas coordinates.
func cause_peak_rect() -> Rect2:
	var parent: Control = _cause.get_parent_control()
	var box: Rect2 = Rect2(parent.global_position + _cause.position, _cause.size)
	var grow: Vector2 = _cause.size * (_cause_peak - 1.0) * 0.5
	return box.grow_individual(grow.x, grow.y, grow.x, grow.y)


## The first-death hint shown, glyphs in brackets ("" when none).
func death_hint_text() -> String:
	return _death_hint.text()


func _subscribe() -> void:
	var _ok: bool = _require(
		[
			_bus.run.run_started.connect(_on_run_started),
			_bus.run.level_intro_started.connect(_on_level_intro_started),
			_bus.run.level_intro_completed.connect(_on_level_intro_completed),
			_bus.run.score_changed.connect(_on_score_changed),
			_bus.run.combo_changed.connect(_on_combo_changed),
			_bus.run.boss_gauge_changed.connect(_on_boss_gauge_changed),
			_bus.player.armor_changed.connect(_on_armor_changed),
			_bus.player.lives_changed.connect(_on_lives_changed),
			_bus.player.bonus_life_awarded.connect(_on_bonus_life_awarded),
			_bus.boss.boss_summoned.connect(_on_boss_summoned),
			_bus.boss.boss_damaged.connect(_on_boss_damaged),
			_bus.boss.boss_defeated.connect(_on_boss_defeated),
			_bus.run.tutorial_prompt_shown.connect(_on_tutorial_prompt_shown),
			_bus.run.tutorial_prompt_dismissed.connect(_tutorial.dismiss),
			_bus.player.player_hit.connect(_on_player_hit),
			_bus.player.player_destroyed.connect(_on_player_destroyed),
			_bus.player.player_respawned.connect(_on_player_respawned),
			_bus.player.invulnerability_ended.connect(_on_invulnerability_ended),
		]
	)


func _on_device_changed() -> void:
	_tutorial.set_device(_device)


func _on_tutorial_prompt_shown(prompt: TutorialPrompt.Id) -> void:
	if not _tutorial.is_held():
		cue(UiCue.Cue.POP)
	_tutorial.show_prompt(prompt)


func _request_pause() -> void:
	_bus.flow.announce_pause_requested()


func _reset() -> void:
	_clear_death()
	_deaths = 0
	_score.text = UiFormat.score(0)
	_combo.visible = false
	_gauge_bar.value = 0.0
	_gauge_row.visible = true
	_boss_row.visible = false
	_armor_bar.value = _armor_bar.max_value


func _on_run_started(_level_number: int) -> void:
	_reset()


func _on_level_intro_started(
	_level_number: int, _level_name: String, _objective: String, _duration: float
) -> void:
	_clear_death()
	# The Level Intro card owns the middle of the screen: the gauge waits.
	_boss_row.visible = false
	_gauge_row.visible = false


func _on_level_intro_completed(_level_number: int) -> void:
	_gauge_row.visible = true


func _on_score_changed(total: int, _delta: int) -> void:
	_score.text = UiFormat.score(total)
	TweenFx.punch(_score, SCORE_PUNCH)


func _on_combo_changed(multiplier: int) -> void:
	_combo.visible = multiplier > 1
	_combo.text = "x%d COMBO" % multiplier
	if multiplier > 1:
		TweenFx.punch(_combo, COMBO_PUNCH + COMBO_PUNCH_PER_STEP * multiplier)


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


func _on_player_hit(
	source: DamageSource.Source, _position: Vector3, _attack_damage: int, attacker: Attacker
) -> void:
	_last_source = source
	_last_attacker = attacker
	_show_cause(HitCauseText.label(source, attacker))


func _on_player_destroyed(_position: Vector3, _cause_kind: DestroyCause.Cause) -> void:
	_down = true
	_deaths += 1
	_tutorial.hold(true)
	# The Run ledger announces the death from inside its player_hit handler, so
	# the killing hit may reach this screen just after: wait a frame for it.
	var wait: Tween = TweenFx.make(self)
	var _next_frame: CallbackTweener = wait.tween_callback(_show_death.bind(_deaths))


func _show_death(death: int) -> void:
	if not _down or death != _deaths or _last_attacker == null:
		return
	cue(UiCue.Cue.POP)
	_show_cause(HitCauseText.label(_last_source, _last_attacker))
	if death == 1:
		_death_hint.show_words(HitCauseText.hint(_last_source))


func _on_player_respawned() -> void:
	_respawning = _down
	_down = false
	_hide_cause()
	_death_hint.clear()


func _on_invulnerability_ended() -> void:
	if _respawning:
		_respawning = false
		_tutorial.hold(false)


func _clear_death() -> void:
	_down = false
	_respawning = false
	_last_attacker = null
	_hide_cause()
	_death_hint.clear()
	_tutorial.hold(false)


## Shows `text` as the cause: it pops in, and fades after CAUSE_HOLD unless
## the mech is down (then it stays until the respawn).
func _show_cause(text: String) -> void:
	if _cause_tween != null:
		_cause_tween.kill()
	_cause.text = text
	_cause.modulate.a = 1.0
	var width: float = _fit_cause()
	if _down:
		var punch: float = clampf(_safe_width() / maxf(width, 1.0) - 1.0, 0.0, DEATH_PUNCH)
		_cause_peak = 1.0 + punch
		TweenFx.punch(_cause, punch)
		return
	_cause_peak = 1.0 + POP_OVERSHOOT
	TweenFx.pop(_cause, CAUSE_POP)
	_cause_tween = TweenFx.make(_cause)
	var _hold: IntervalTweener = _cause_tween.tween_interval(CAUSE_HOLD)
	var _fade: PropertyTweener = _cause_tween.tween_property(_cause, "modulate:a", 0.0, CAUSE_FADE)


func _hide_cause() -> void:
	if _cause_tween != null:
		_cause_tween.kill()
		_cause_tween = null
	_cause.modulate.a = 0.0


## Sizes the cause label to fit the safe width with CAUSE_HEADROOM to spare:
## a smaller font first, then two lines. Returns its width.
func _fit_cause() -> float:
	var room: float = _safe_width() / (1.0 + CAUSE_HEADROOM)
	var font: Font = _cause.get_theme_font(&"font")
	var outline: float = 2.0 * _cause.get_theme_constant(&"outline_size")
	var font_size: int = CAUSE_FONT
	var width: float = _line_width(font, font_size) + outline
	while width > room and font_size > CAUSE_MIN_FONT:
		font_size -= CAUSE_FONT_STEP
		width = _line_width(font, font_size) + outline
	_cause.add_theme_font_size_override(&"font_size", font_size)
	if width > room:
		_cause.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_cause.custom_minimum_size = Vector2(room, 0.0)
		width = room
	else:
		_cause.autowrap_mode = TextServer.AUTOWRAP_OFF
		_cause.custom_minimum_size = Vector2.ZERO
	_cause.reset_size()
	return width


func _line_width(font: Font, font_size: int) -> float:
	return font.get_string_size(_cause.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x


func _safe_width() -> float:
	return size.x - 2.0 * UiBuild.SCREEN_MARGIN


## Keeps the tips within the screen's safe width, on one line where it fits,
## so they stay in the strip at the bottom edge, and refits the cause label.
func _fit_to_screen() -> void:
	var room: float = _safe_width()
	_tutorial.fit_width(room)
	_death_hint.fit_width(room)
	if _cause.text != "":
		var _width: float = _fit_cause()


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
	center.add_child(_score)
	center.add_child(_combo)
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
