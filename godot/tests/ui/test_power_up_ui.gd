extends GdUnitTestSuite
## Power-ups on the screens (#145): the HUD's countdown ring shows the active
## power-up and its time, clear of every other HUD element and the touch
## controls, and the Intel codex has an entry for every power-up.

const TOLERANCE: float = 1.0
## Landscape and a 390x844 phone in portrait (640 UI pixels wide).
const SIZES: Array[Vector2] = [UiHarness.LANDSCAPE, Vector2(640.0, 1385.0)]


func _hud_in_skirmish(h: UiHarness) -> Hud:
	h.reach_title()
	h.bus.flow.announce_play_requested()
	h.run.advance(h.run.levels[0].intro_duration + RunHarness.STEP)
	await await_idle_frame()
	return h.screen(&"Hud") as Hud


func test_hud_shows_active_power_up() -> void:
	var seen: Array[String] = []
	var overlaps: Array[String] = []
	for screen_size: Vector2 in SIZES:
		var h: UiHarness = UiHarness.new(screen_size)
		add_child(h.host)
		var hud: Hud = await _hud_in_skirmish(h)
		var before_any: String = hud.power_up_text()
		h.bus.player.announce_power_up_started(PowerUp.Kind.SPREAD, PowerUp.DURATION)
		var shown: String = hud.power_up_text()
		var full: float = hud.power_up_ratio()
		hud.advance(PowerUp.DURATION * 0.4)
		var counted: float = hud.power_up_ratio()
		# Paused, the ring holds, as the rules' clock does.
		h.bus.flow.announce_game_state_changed(GameState.Phase.SKIRMISH, GameState.Phase.PAUSED)
		hud.advance(1.0)
		var paused: float = hud.power_up_ratio()
		h.bus.flow.announce_game_state_changed(GameState.Phase.PAUSED, GameState.Phase.SKIRMISH)
		# The same kind again refreshes it; another kind replaces it.
		h.bus.player.announce_power_up_started(PowerUp.Kind.SPREAD, PowerUp.DURATION)
		var refreshed: float = hud.power_up_ratio()
		# The ring follows the rules' clock when it reports.
		h.bus.player.announce_power_up_clock_changed(PowerUp.Kind.SPREAD, 3.0)
		var synced: float = hud.power_up_ratio()
		h.bus.player.announce_power_up_clock_changed(PowerUp.Kind.RAPID, 1.0)
		var other_kind: float = hud.power_up_ratio()
		h.bus.player.announce_power_up_ended(PowerUp.Kind.SPREAD)
		h.bus.player.announce_power_up_started(PowerUp.Kind.SHIELD, PowerUp.DURATION)
		var replaced: String = hud.power_up_text()
		h.bus.run.announce_combo_changed(4)
		# The Developer console's DEV button (#116) shows in Developer mode.
		var developer: GameSettings = h.settings.current()
		developer.developer_mode = true
		h.bus.profile.announce_settings_change_requested(developer)
		await await_idle_frame()
		overlaps.append_array(_overlaps(h, hud, screen_size))
		h.bus.player.announce_power_up_ended(PowerUp.Kind.SHIELD)
		var after_end: String = hud.power_up_text()
		(
			seen
			. append(
				(
					"%s|%s|%.2f|%.2f|%.2f|%.2f|%.2f|%.2f|%s|%s"
					% [
						before_any,
						shown,
						full,
						counted,
						paused,
						refreshed,
						synced,
						other_kind,
						replaced,
						after_end,
					]
				)
			)
		)
		h.dispose()
	var _shows: GdUnitAssert = (
		assert_array(seen)
		. is_equal(
			[
				"|SPREAD|1.00|0.60|0.60|1.00|0.30|0.30|SHIELD|",
				"|SPREAD|1.00|0.60|0.60|1.00|0.30|0.30|SHIELD|",
			]
		)
	)
	var _clear: GdUnitAssert = assert_array(overlaps).is_empty()


## What the ring overlaps, or where it leaves the screen, at `screen_size`.
func _overlaps(h: UiHarness, hud: Hud, screen_size: Vector2) -> Array[String]:
	var out: Array[String] = []
	var touch: TouchControls = TouchControls.new()
	touch.size = screen_size
	var ring: Rect2 = hud.power_up_rect()
	var others: Dictionary[String, Rect2] = {
		"Boss Gauge": hud.gauge_rect(),
		"move zone": touch.move_zone_rect(),
		"aim zone": touch.aim_zone_rect(),
		"pause button": touch.pause_button_rect(),
		"DEV button": h.ui.dev_console().dev_button().get_global_rect(),
		"combo": hud.combo_rect(),
	}
	touch.free()
	if ring.size == Vector2.ZERO:
		out.append("%s ring not laid out" % screen_size)
	if not Rect2(Vector2.ZERO, screen_size).grow(TOLERANCE).encloses(ring):
		out.append("%s ring off screen: %s" % [screen_size, ring])
	for other: String in others:
		if ring.intersects(others[other]):
			out.append("%s ring %s vs %s %s" % [screen_size, ring, other, others[other]])
	return out


func test_codex_lists_every_power_up() -> void:
	var h: UiHarness = UiHarness.new()
	add_child(h.host)
	var catalog: Array[IntelEntry] = IntelCodex.entries_for(h.run.levels)
	var codex: IntelCodex = IntelCodex.new(
		h.bus, MemoryDocumentStore.new(), IntelCodex.catalog(h.run.levels), catalog
	)
	codex.restore()
	h.reach_title()
	var listed: Array[String] = []
	var known: Array[StringName] = IntelCodex.catalog(h.run.levels)
	for entry: IntelEntry in catalog:
		if entry.is_power_up():
			(
				listed
				. append(
					(
						"%s|%s|%s|%s"
						% [
							entry.id,
							entry.display_name,
							not entry.description.is_empty(),
							known.has(entry.id),
						]
					)
				)
			)
	# Collecting one in play unlocks its entry, which then shows on the screen.
	h.bus.flow.announce_game_state_changed(GameState.Phase.TITLE, GameState.Phase.SKIRMISH)
	for kind: int in PowerUp.Kind.size():
		h.bus.player.announce_power_up_started(kind as PowerUp.Kind, PowerUp.DURATION)
	h.bus.flow.announce_game_state_changed(GameState.Phase.SKIRMISH, GameState.Phase.TITLE)
	h.ui.open(&"intel")
	var intel: IntelScreen = h.screen(&"Intel") as IntelScreen
	var shown: Array[String] = []
	for id: StringName in PowerUp.IDS:
		intel.select(id)
		shown.append(" / ".join(intel.lines()))
	var unlocked: Array[bool] = []
	for id: StringName in PowerUp.IDS:
		unlocked.append(codex.is_unlocked(id))
	h.dispose()
	var _every_power_up: GdUnitAssert = (
		assert_array(listed)
		. is_equal(
			[
				"spread|Spread|true|true",
				"rapid|Rapid|true|true",
				"pierce|Pierce|true|true",
				"shield|Shield|true|true",
			]
		)
	)
	var _unlocks: GdUnitAssert = assert_array(unlocked).is_equal([true, true, true, true])
	var _screen: GdUnitAssert = (
		assert_array(shown)
		. is_equal(
			[
				"SPREAD / %s / POWER-UP   10 S" % PowerUp.DESCRIPTIONS[PowerUp.Kind.SPREAD],
				"RAPID / %s / POWER-UP   10 S" % PowerUp.DESCRIPTIONS[PowerUp.Kind.RAPID],
				"PIERCE / %s / POWER-UP   10 S" % PowerUp.DESCRIPTIONS[PowerUp.Kind.PIERCE],
				"SHIELD / %s / POWER-UP   10 S" % PowerUp.DESCRIPTIONS[PowerUp.Kind.SHIELD],
			]
		)
	)
