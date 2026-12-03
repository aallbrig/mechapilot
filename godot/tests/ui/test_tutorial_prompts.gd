extends GdUnitTestSuite
## The first-flight prompts on the HUD look and behave like an action game's
## button prompts: a key cap and a verb, small, at the bottom edge clear of the
## flight area and the HUD, fading in and out in FADE_TIME, never two at once,
## and the Boss Gauge explains itself on its own label.

## The prompt line's largest share of the screen's area.
const MAX_AREA_SHARE: float = 0.03
## Where the player flies: the central share of the screen on each axis.
const FLIGHT_SHARE: float = 0.6
const SIZES: Array[Vector2] = [
	UiHarness.LANDSCAPE, UiHarness.PORTRAIT, Vector2(853.0, 640.0), Vector2(640.0, 1385.0)
]
const BANNER_PROMPTS: Array[TutorialPrompt.Id] = [
	TutorialPrompt.Id.MOVE, TutorialPrompt.Id.AIM_AND_FIRE, TutorialPrompt.Id.EVADE
]
const DEVICES: Array[InputDevice.Kind] = [
	InputDevice.Kind.KEYBOARD,
	InputDevice.Kind.KEYBOARD_MOUSE,
	InputDevice.Kind.GAMEPAD,
	InputDevice.Kind.TOUCH,
]


func _hud_in_skirmish(h: UiHarness) -> Hud:
	h.reach_title()
	h.bus.flow.announce_play_requested()
	h.run.advance(h.run.levels[0].intro_duration + RunHarness.STEP)
	await await_idle_frame()
	await await_idle_frame()
	return h.screen(&"Hud") as Hud


func _word_count(text: String) -> int:
	return text.split(" ", false).size()


## Every prompt, on every device: one or two key caps, each with a verb, at
## most PROMPT_MAX_WORDS words in all, no "TIP" chip and no sentence.
func test_tutorial_prompt_copy_is_a_glyph_and_a_verb() -> void:
	var wordy: Array[String] = []
	for device: InputDevice.Kind in DEVICES:
		for prompt: TutorialPrompt.Id in BANNER_PROMPTS:
			var segments: Array[InputGlyphs.Segment] = InputGlyphs.tutorial(prompt, device)
			var words: int = 0
			for segment: InputGlyphs.Segment in segments:
				words += _word_count(segment.words)
				if segment.glyph.is_empty() or segment.glyph.to_upper() == "TIP":
					wordy.append("%s %s chip '%s'" % [device, prompt, segment.glyph])
				if segment.words.contains(":") or segment.words.contains("."):
					wordy.append("%s %s sentence '%s'" % [device, prompt, segment.words])
			if segments.is_empty() or segments.size() > 2:
				wordy.append("%s %s has %d segments" % [device, prompt, segments.size()])
			if words > InputGlyphs.PROMPT_MAX_WORDS:
				wordy.append("%s %s has %d words" % [device, prompt, words])
	var gauge: Array[InputGlyphs.Segment] = InputGlyphs.tutorial(
		TutorialPrompt.Id.BOSS_GAUGE, InputDevice.Kind.KEYBOARD
	)
	var _terse: GdUnitAssert = assert_array(wordy).is_empty()
	var _gauge_has_no_line: GdUnitAssert = assert_array(gauge).is_empty()
	var _callout: GdUnitAssert = assert_int(_word_count(Hud.GAUGE_CALLOUT)).is_less_equal(4)


## On every screen shape and device, every prompt stays on one small line at
## the bottom edge: inside the safe margin, out of the central flight area,
## clear of the Boss Gauge, the armor row and the touch controls.
func test_tutorial_prompt_stays_small_and_clear_of_flight_and_hud() -> void:
	var problems: Array[String] = []
	for screen_size: Vector2 in SIZES:
		var h: UiHarness = UiHarness.new(screen_size)
		add_child(h.host)
		var hud: Hud = await _hud_in_skirmish(h)
		var screen: Rect2 = Rect2(Vector2.ZERO, screen_size)
		var safe: Rect2 = screen.grow(-UiBuild.SCREEN_MARGIN + 1.0)
		var flight: Rect2 = Rect2(
			screen_size * (1.0 - FLIGHT_SHARE) * 0.5, screen_size * FLIGHT_SHARE
		)
		var touch: TouchControls = TouchControls.new()
		touch.size = screen_size
		var others: Dictionary[String, Rect2] = {
			"flight area": flight,
			"armor row": hud.armor_row_rect(),
			"move zone": touch.move_zone_rect(),
			"aim zone": touch.aim_zone_rect(),
			"evade button": touch.evade_button_rect(),
			"pause button": touch.pause_button_rect(),
		}
		touch.free()
		for device: InputDevice.Kind in DEVICES:
			h.bus.flow.announce_input_device_changed(device)
			for prompt: TutorialPrompt.Id in BANNER_PROMPTS:
				h.bus.run.announce_tutorial_prompt_shown(prompt)
				await await_idle_frame()
				await await_idle_frame()
				var rect: Rect2 = hud.tutorial_rect()
				var at: String = "%s %s %s %s" % [screen_size, device, prompt, rect]
				var share: float = rect.get_area() / screen.get_area()
				if share > MAX_AREA_SHARE:
					problems.append("%s covers %.3f of the screen" % [at, share])
				if not safe.encloses(rect):
					problems.append("%s leaves the safe margin" % at)
				if rect.intersects(hud.gauge_rect()):
					problems.append("%s covers the Boss Gauge" % at)
				for other: String in others:
					if rect.intersects(others[other]):
						problems.append("%s covers the %s %s" % [at, other, others[other]])
				h.bus.run.announce_tutorial_prompt_dismissed(prompt, true)
		# The gauge's own callout keeps the gauge clear of the touch controls.
		h.bus.run.announce_tutorial_prompt_shown(TutorialPrompt.Id.BOSS_GAUGE)
		await await_idle_frame()
		await await_idle_frame()
		for other: String in ["move zone", "aim zone", "evade button", "armor row"]:
			if hud.gauge_rect().intersects(others[other]):
				problems.append("%s callout covers the %s" % [screen_size, other])
		h.dispose()
	var _clear: GdUnitAssert = assert_array(problems).is_empty()


## A prompt fades in over FADE_TIME and out over FADE_TIME: it passes through
## partial opacity on the way (no pop, no jump), whatever the frame rate.
func test_tutorial_prompt_fades_in_and_out() -> void:
	var h: UiHarness = UiHarness.new(UiHarness.LANDSCAPE, false)
	add_child(h.host)
	var hud: Hud = await _hud_in_skirmish(h)
	h.bus.run.announce_tutorial_prompt_shown(TutorialPrompt.Id.EVADE)
	var at_once: float = hud.tutorial_opacity()
	var fading_in: Array[float] = await _ramp(hud, 1.0)
	h.bus.run.announce_tutorial_prompt_dismissed(TutorialPrompt.Id.EVADE, true)
	var text_after: String = hud.tutorial_text()
	var leaving: float = hud.tutorial_opacity()
	var fading_out: Array[float] = await _ramp(hud, 0.0)
	h.dispose()
	var _fade_time: GdUnitAssert = assert_float(TutorialBanner.FADE_TIME).is_between(0.15, 0.25)
	var _starts_clear: GdUnitAssert = assert_float(at_once).is_less(0.1)
	var _in: GdUnitAssert = assert_float(fading_in[-1]).is_equal_approx(1.0, 0.001)
	var _gradual_in: GdUnitAssert = assert_bool(_has_partial(fading_in)).is_true()
	var _done: GdUnitAssert = assert_str(text_after).is_empty()
	var _still_up: GdUnitAssert = assert_float(leaving).is_greater(0.5)
	var _out: GdUnitAssert = assert_float(fading_out[-1]).is_equal(0.0)
	var _gradual_out: GdUnitAssert = assert_bool(_has_partial(fading_out)).is_true()


## The prompt's opacity each frame until it reaches `target` (or 2 s pass).
func _ramp(hud: Hud, target: float) -> Array[float]:
	var now: float = hud.tutorial_opacity()
	var seen: Array[float] = [now]
	var waited: int = 0
	while not is_equal_approx(now, target) and waited < 2000:
		await await_millis(5)
		waited += 5
		now = hud.tutorial_opacity()
		seen.append(now)
	return seen


func _has_partial(values: Array[float]) -> bool:
	for value: float in values:
		if value > 0.02 and value < 0.98:
			return true
	return false


## The Boss Gauge's prompt is the gauge itself: its label says what it is for
## while the prompt is up, and no prompt line shows.
func test_boss_gauge_prompt_shows_on_the_gauge_itself() -> void:
	var h: UiHarness = UiHarness.new()
	add_child(h.host)
	var hud: Hud = await _hud_in_skirmish(h)
	var at_rest: String = hud.gauge_label_text()
	h.bus.run.announce_tutorial_prompt_shown(TutorialPrompt.Id.BOSS_GAUGE)
	var callout: String = hud.gauge_label_text()
	var line: String = hud.tutorial_text()
	h.bus.run.announce_tutorial_prompt_dismissed(TutorialPrompt.Id.BOSS_GAUGE, true)
	var restored: String = hud.gauge_label_text()
	h.dispose()
	var _title: GdUnitAssert = assert_str(at_rest).is_equal(Hud.GAUGE_TITLE)
	var _says_it: GdUnitAssert = assert_str(callout).is_equal(Hud.GAUGE_CALLOUT)
	var _no_line: GdUnitAssert = assert_str(line).is_empty()
	var _back: GdUnitAssert = assert_str(restored).is_equal(Hud.GAUGE_TITLE)


## The real rules on the real HUD: a prompt up when the mech is destroyed goes
## away at once and only comes back after the respawn's invulnerability.
func test_tutorial_prompt_hidden_while_dead_on_the_hud() -> void:
	var h: UiHarness = UiHarness.new()
	add_child(h.host)
	var progress: TutorialProgress = TutorialProgress.new(MemoryDocumentStore.new())
	progress.restore()
	var coach: TutorialCoach = TutorialCoach.new(h.bus, progress)
	var hud: Hud = await _hud_in_skirmish(h)
	h.bus.player.announce_player_moved()
	h.bus.player.announce_armor_changed(0, 100, -100)
	var on_hit: String = hud.tutorial_text()
	h.bus.player.announce_player_destroyed(Vector3.ZERO, DestroyCause.Cause.SHOT)
	var dead: String = hud.tutorial_text()
	h.bus.player.announce_player_respawned()
	coach.tick(TutorialCoach.HOLD_TIME)
	var respawning: String = hud.tutorial_text()
	h.bus.player.announce_invulnerability_ended()
	var back: String = hud.tutorial_text()
	h.dispose()
	var _evade: GdUnitAssert = assert_str(on_hit).is_equal("[Shift] Evade")
	var _dead: GdUnitAssert = assert_str(dead).is_empty()
	var _respawning: GdUnitAssert = assert_str(respawning).is_empty()
	var _back: GdUnitAssert = assert_str(back).is_equal("[Shift] Evade")
