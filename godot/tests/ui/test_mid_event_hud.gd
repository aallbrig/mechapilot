extends GdUnitTestSuite
## The mid-Level event on screen (#146): the HUD's banner (title and
## objective, then how it went), the event row with the time left and the
## Ace's health bar; the Intel codex lists and unlocks every event.

## Phone portrait in UI pixels and in device pixels, and 720p landscape.
const BANNER_SIZES: Array[Vector2] = [
	UiHarness.PORTRAIT, Vector2(390.0, 844.0), Vector2(1280.0, 720.0)
]

var _h: UiHarness


func before_test() -> void:
	_h = UiHarness.new()
	add_child(_h.host)
	_h.boot()


func after_test() -> void:
	_h.dispose()


func test_hud_announces_the_event_and_its_result() -> void:
	var hud: Hud = _in_skirmish()
	var event: MidEventDefinition = _h.run.levels[0].mid_event
	_h.bus.mid_event.announce_mid_event_started(
		event.kind, event.display_name, event.objective, event.duration
	)
	_h.bus.mid_event.announce_mid_event_clock_changed(28, event.duration)
	var banner: String = hud.event_banner_text()
	var row: String = hud.event_row_text()
	var row_shown: bool = hud.event_row_shown()
	var ace_bar: bool = hud.ace_bar_shown()
	_h.bus.mid_event.announce_mid_event_ended(event.kind, true, event.bonus)
	var _titled: GdUnitAssert = assert_str(banner).is_equal("SUPPLY CONVOY\n%s" % event.objective)
	var _clock: GdUnitAssert = assert_str(row).is_equal("SUPPLY CONVOY  0:28")
	var _row: GdUnitAssert = assert_bool(row_shown).is_true()
	var _no_ace: GdUnitAssert = assert_bool(ace_bar).is_false()
	var _result: GdUnitAssert = assert_str(hud.event_banner_text()).is_equal(
		"CONVOY DOWN!\n+2,500 BONUS"
	)
	var _row_gone: GdUnitAssert = assert_bool(hud.event_row_shown()).is_false()
	# The Boss Warning takes the screen: the result banner steps aside.
	_h.bus.boss.announce_boss_warning_started("BOSS", RunRules.BOSS_WARNING_DURATION)
	var _no_stack: GdUnitAssert = assert_str(hud.event_banner_text()).is_empty()


func test_hud_shows_the_aces_health_bar() -> void:
	var hud: Hud = _in_skirmish()
	_h.bus.mid_event.announce_mid_event_started(
		MidEvent.Kind.ACE, "Ace Duel", "Shoot down the Ace.", 30.0
	)
	_h.bus.mid_event.announce_ace_summoned("Vesper", 45, 30.0)
	_h.bus.mid_event.announce_mid_event_clock_changed(30, 30.0)
	var full: float = hud.ace_ratio()
	_h.bus.mid_event.announce_ace_damaged(30, 45)
	var shown: bool = hud.ace_bar_shown()
	var row: String = hud.event_row_text()
	_h.bus.mid_event.announce_mid_event_ended(MidEvent.Kind.ACE, false, 0)
	var _full: GdUnitAssert = assert_float(full).is_equal(1.0)
	var _shown: GdUnitAssert = assert_bool(shown).is_true()
	var _damaged: GdUnitAssert = assert_float(hud.ace_ratio()).is_equal_approx(30.0 / 45.0, 1e-4)
	var _named: GdUnitAssert = assert_str(row).is_equal("ACE DUEL  VESPER  0:30")
	var _left: GdUnitAssert = assert_str(hud.event_banner_text()).is_equal("THE ACE BROKE OFF\n")
	var _bar_gone: GdUnitAssert = assert_bool(hud.ace_bar_shown()).is_false()


func test_intel_lists_and_unlocks_every_mid_level_event() -> void:
	var levels: Array[LevelDefinition] = _h.run.levels
	var entries: Array[IntelEntry] = IntelCodex.entries_for(levels)
	var catalog: Array[StringName] = IntelCodex.catalog(levels)
	var codex: IntelCodex = IntelCodex.new(_h.bus, MemoryDocumentStore.new(), catalog, entries)
	codex.restore()
	var events: Array[StringName] = []
	var stats: Array[String] = []
	for entry: IntelEntry in entries:
		if entry.mid_event:
			events.append(entry.id)
	var _in_play: GdUnitAssert = assert_bool(codex.is_unlocked(&"ace")).is_false()
	var _hud: Hud = _in_skirmish()
	_h.bus.mid_event.announce_mid_event_started(MidEvent.Kind.ACE, "Ace Duel", "Duel.", 30.0)
	var intel: IntelScreen = _h.screen(&"Intel") as IntelScreen
	intel.select(&"ace")
	stats.append(intel.lines()[2])
	intel.select(&"lightning")
	stats.append(intel.lines()[2])
	var _all_six: GdUnitAssert = assert_array(events).is_equal(MidEvent.IDS)
	var _catalogued: GdUnitAssert = assert_bool(catalog.has(&"debris")).is_true()
	var _unlocked: GdUnitAssert = assert_bool(codex.is_unlocked(&"ace")).is_true()
	var _ace_stats: GdUnitAssert = assert_str(stats[0]).is_equal(
		"%s HP   BONUS %s PTS" % [levels[2].mid_event.ace.health, "9,000"]
	)
	var _locked_stats: GdUnitAssert = assert_str(stats[1]).is_equal("BONUS ??? PTS")


## Every event's banner, as it opens and as it ends, fits on screen: each line
## inside the viewport in phone portrait (UI and device sizes) and landscape.
func test_every_event_banner_fits_the_screen() -> void:
	var outside: Array[String] = []
	for screen_size: Vector2 in BANNER_SIZES:
		var h: UiHarness = UiHarness.new(screen_size)
		add_child(h.host)
		h.reach_title()
		h.bus.flow.announce_play_requested()
		h.run.advance(h.run.levels[0].intro_duration + RunHarness.STEP)
		var hud: Hud = h.screen(&"Hud") as Hud
		var screen: Rect2 = Rect2(Vector2.ZERO, screen_size)
		for level: LevelDefinition in h.run.levels:
			var event: MidEventDefinition = level.mid_event
			h.bus.mid_event.announce_mid_event_started(
				event.kind, event.display_name, event.objective, event.duration
			)
			await await_idle_frame()
			await await_idle_frame()
			_check_banner(hud, screen, "%s L%d open" % [screen_size, level.number], outside)
			h.bus.mid_event.announce_mid_event_ended(event.kind, true, event.bonus)
			await await_idle_frame()
			await await_idle_frame()
			_check_banner(hud, screen, "%s L%d result" % [screen_size, level.number], outside)
		h.dispose()
	var _inside: GdUnitAssert = assert_array(outside).is_empty()


func _check_banner(hud: Hud, screen: Rect2, label: String, outside: Array[String]) -> void:
	for rect: Rect2 in hud.event_banner_rects():
		if rect.size.x <= 0.0 or not screen.encloses(rect):
			outside.append("%s: %s" % [label, rect])


func _in_skirmish() -> Hud:
	_h.reach_title()
	_h.bus.flow.announce_play_requested()
	_h.run.advance(_h.run.levels[0].intro_duration + RunHarness.STEP)
	return _h.screen(&"Hud") as Hud
