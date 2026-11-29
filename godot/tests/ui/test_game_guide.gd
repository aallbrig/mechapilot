extends GdUnitTestSuite
## The game guide (#75): How to Play with the current device's glyphs, the
## first-flight tutorial prompts on the HUD, and the Intel codex.

var _h: UiHarness


func before_test() -> void:
	_h = UiHarness.new()
	add_child(_h.host)


func after_test() -> void:
	_h.dispose()


func _button(screen_name: StringName, text: String) -> Button:
	for control: Control in _h.screen(screen_name).juiced_controls():
		if control is Button and (control as Button).text == text:
			return control as Button
	return null


func test_how_to_play_shows_current_device_glyphs() -> void:
	_h.reach_title()
	_h.ui.open(&"how_to_play")
	var guide: HowToPlayScreen = _h.screen(&"HowToPlay") as HowToPlayScreen
	var every_control: String = guide.controls_text()
	guide.turn(1)
	var seen: Array[String] = [guide.controls_text()]
	for device: InputDevice.Kind in [InputDevice.Kind.GAMEPAD, InputDevice.Kind.TOUCH]:
		_h.bus.flow.announce_input_device_changed(device)
		seen.append(guide.controls_text())
	guide.turn(-1)
	var every_touch_control: String = guide.controls_text()
	guide.turn(2)
	var aiming_touch: String = guide.controls_text()
	_h.bus.flow.announce_input_device_changed(InputDevice.Kind.KEYBOARD_MOUSE)
	var aiming_mouse: String = guide.controls_text()
	var _overview: GdUnitAssert = assert_str(every_control).is_equal(
		"[WASD] move [Arrows] aim and fire [Space] fire ahead [Shift] evade [Esc] pause"
	)
	var _touch_overview: GdUnitAssert = (
		assert_str(every_touch_control)
		. is_equal(
			"[Left thumb] move [Tap right] fire there [Hold right] aim and fire [EVADE] evade [II] pause"
		)
	)
	var _glyphs: GdUnitAssert = assert_array(seen).is_equal(
		["[WASD] move", "[Left stick] move", "[Left thumb] move"]
	)
	var _page: GdUnitAssert = assert_str(guide.page_title()).is_equal("AIMING AND GRAVITY SHOTS")
	var _touch: GdUnitAssert = assert_str(aiming_touch).contains("[Tap right]")
	var _mouse: GdUnitAssert = assert_str(aiming_mouse).is_equal("[Mouse] aim [Click] fire")


func test_how_to_play_has_a_page_per_topic() -> void:
	_h.reach_title()
	_h.ui.open(&"how_to_play")
	var guide: HowToPlayScreen = _h.screen(&"HowToPlay") as HowToPlayScreen
	var titles: Array[String] = []
	for i: int in GuidePages.count():
		titles.append(guide.page_title())
		guide.turn(1)
	var _every_topic: GdUnitAssert = (
		assert_array(titles)
		. is_equal(
			[
				"CONTROLS",
				"MOVING",
				"AIMING AND GRAVITY SHOTS",
				"EVADE",
				"ARMOR AND REPAIR KITS",
				"LIVES AND THE BONUS LIFE",
				"COMBOS",
				"SQUADRONS",
				"GRAZES AND POINT BLANK",
				"THE BOSS GAUGE AND BOSSES",
				"LEVELS",
				"MID-LEVEL EVENTS",
			]
		)
	)
	var _wraps: GdUnitAssert = assert_int(guide.page()).is_equal(0)


func test_how_to_play_states_the_rules() -> void:
	# ui/ may not read core/, so the guide's numbers are text: keep them RunRules'.
	var expected: Dictionary[GuidePages.Topic, Array] = {
		GuidePages.Topic.ARMOR:
		[
			"%d Armor" % RunRules.MAX_ARMOR,
			"crash costs %d" % RunRules.COLLISION_DAMAGE,
			"bullet %d" % RunRules.BULLET_DAMAGE,
			"bomb or missile %d" % RunRules.BOMB_DAMAGE,
			"+%d" % RunRules.REPAIR_ARMOR,
		],
		GuidePages.Topic.LIVES:
		[
			"safe for %d seconds" % int(RunRules.RESPAWN_INVULNERABILITY),
			"start with %d lives" % RunRules.START_LIVES,
			"at %s points" % _grouped(RunRules.BONUS_LIFE_SCORE),
		],
		GuidePages.Topic.COMBOS:
		[
			"within %.1f seconds" % RunRules.COMBO_WINDOW,
			"up to x%d" % RunRules.COMBO_MAX_MULTIPLIER,
		],
		GuidePages.Topic.SQUADRONS:
		[
			"ringed leader",
			"pay their points again" if RunRules.SQUADRON_BONUS_SHARE == 1 else "unstated share",
		],
		GuidePages.Topic.RISK:
		[
			"within %.1f units of you" % RunRules.GRAZE_RADIUS,
			"%d points" % RunRules.GRAZE_POINTS,
			"within %d units is point blank" % int(RunRules.POINT_BLANK_RANGE),
			"x%.1f points" % RunRules.POINT_BLANK_FACTOR,
		],
		GuidePages.Topic.LEVELS:
		[
			"%d Levels" % RunRules.LEVEL_COUNT,
			"%d points per Armor" % RunRules.ARMOR_BONUS_PER_POINT,
			"plus %s if" % _grouped(RunRules.NO_DEATH_BONUS),
		],
	}
	var missing: Array[String] = []
	for topic: GuidePages.Topic in expected:
		var body: String = GuidePages.BODIES[topic]
		for fact: Variant in expected[topic]:
			if not body.contains(str(fact)):
				missing.append("%s: %s" % [GuidePages.TITLES[topic], str(fact)])
	var _bomb_is_missile: GdUnitAssert = assert_int(RunRules.MISSILE_DAMAGE).is_equal(
		RunRules.BOMB_DAMAGE
	)
	var _stated: GdUnitAssert = assert_array(missing).is_empty()


## `value` with thousands separators: 100000 -> "100,000".
func _grouped(value: int) -> String:
	var rest: String = str(value)
	var out: String = ""
	while rest.length() > 3:
		out = "," + rest.right(3) + out
		rest = rest.left(rest.length() - 3)
	return rest + out


func test_how_to_play_reachable_from_title_and_pause() -> void:
	_h.reach_title()
	_button(&"Title", "HOW TO PLAY").pressed.emit()
	var from_title: Array[StringName] = _h.ui.visible_screens()
	_h.ui.close_top()
	var back_on_title: Array[StringName] = _h.ui.visible_screens()
	_h.bus.flow.announce_play_requested()
	_h.bus.flow.announce_pause_requested()
	_button(&"Pause", "HOW TO PLAY").pressed.emit()
	var from_pause: Array[StringName] = _h.ui.visible_screens()
	_h.ui.close_top()
	var _title: GdUnitAssert = assert_array(from_title).is_equal([&"HowToPlay"])
	var _back: GdUnitAssert = assert_array(back_on_title).is_equal([&"Title"])
	var _pause: GdUnitAssert = assert_array(from_pause).is_equal([&"HowToPlay"])
	var _resume: GdUnitAssert = assert_array(_h.ui.visible_screens()).is_equal([&"Pause"])


func test_tutorial_prompt_shows_on_hud_with_device_glyphs() -> void:
	_h.reach_title()
	_h.bus.flow.announce_play_requested()
	var hud: Hud = _h.screen(&"Hud") as Hud
	_h.bus.run.announce_tutorial_prompt_shown(TutorialPrompt.Id.MOVE)
	var keyboard: String = hud.tutorial_text()
	_h.bus.flow.announce_input_device_changed(InputDevice.Kind.GAMEPAD)
	var gamepad: String = hud.tutorial_text()
	_h.bus.run.announce_tutorial_prompt_dismissed(TutorialPrompt.Id.MOVE, true)
	var _keys: GdUnitAssert = assert_str(keyboard).is_equal("[WASD] move")
	var _pad: GdUnitAssert = assert_str(gamepad).is_equal("[Left stick] move")
	var _gone: GdUnitAssert = assert_str(hud.tutorial_text()).is_empty()


func test_intel_entry_unlocks_on_first_encounter() -> void:
	var catalog: Array[IntelEntry] = IntelCodex.entries_for(_h.run.levels)
	var store: MemoryDocumentStore = MemoryDocumentStore.new()
	var codex: IntelCodex = IntelCodex.new(
		_h.bus, store, IntelCodex.catalog(_h.run.levels), catalog
	)
	codex.restore()
	_h.reach_title()
	_h.ui.open(&"intel")
	var intel: IntelScreen = _h.screen(&"Intel") as IntelScreen
	intel.select(&"heavy")
	var locked: PackedStringArray = intel.lines()
	var silhouette: bool = intel.preview_locked()
	_h.bus.flow.announce_game_state_changed(GameState.Phase.TITLE, GameState.Phase.SKIRMISH)
	_h.bus.enemy.announce_enemy_spawned(1, EnemyKind.Kind.HEAVY, Vector3.ZERO)
	_h.bus.flow.announce_game_state_changed(GameState.Phase.SKIRMISH, GameState.Phase.TITLE)
	_h.ui.open(&"intel")
	intel.select(&"heavy")
	var unlocked: PackedStringArray = intel.lines()
	var reloaded: IntelCodex = IntelCodex.new(
		_h.bus, store, IntelCodex.catalog(_h.run.levels), catalog
	)
	reloaded.restore()
	intel.select(&"heavy")
	var after_reload: PackedStringArray = intel.lines()
	var _count: GdUnitAssert = assert_int(intel.entry_count()).is_equal(catalog.size())
	var _hidden: GdUnitAssert = assert_array(locked).is_equal(
		["???", IntelScreen.LOCKED_DESCRIPTION, "??? HP   ??? PTS"]
	)
	var _dark: GdUnitAssert = assert_bool(silhouette).is_true()
	var _known: GdUnitAssert = assert_str(unlocked[0]).is_equal("HEAVY")
	var _stats: GdUnitAssert = assert_str(unlocked[2]).is_equal("4 HP   300 PTS")
	var _lit: GdUnitAssert = assert_bool(intel.preview_locked()).is_false()
	var _persisted: GdUnitAssert = assert_array(after_reload).is_equal(unlocked)


func test_intel_lists_every_enemy_and_boss() -> void:
	var catalog: Array[IntelEntry] = IntelCodex.entries_for(_h.run.levels)
	var bosses: int = 0
	var events: int = 0
	var missing: Array[String] = []
	for entry: IntelEntry in catalog:
		bosses += 1 if entry.boss else 0
		events += 1 if entry.mid_event else 0
		# A mid-Level event has no hit points, except the Ace (#146).
		var needs_health: bool = not entry.mid_event or entry.id == &"ace"
		var no_health: bool = needs_health and entry.hit_points <= 0
		if entry.description.is_empty() or no_health or entry.points <= 0:
			missing.append(str(entry.id))
	var _all: GdUnitAssert = assert_int(catalog.size()).is_equal(
		EnemyKind.IDS.size() + RunRules.LEVEL_COUNT * 2
	)
	var _six_bosses: GdUnitAssert = assert_int(bosses).is_equal(RunRules.LEVEL_COUNT)
	var _six_events: GdUnitAssert = assert_int(events).is_equal(RunRules.LEVEL_COUNT)
	var _complete: GdUnitAssert = assert_array(missing).is_empty()


## Every laid-out control under `root` (what a ScrollContainer holds scrolls).
func _laid_out(root: Node) -> Array[Control]:
	var found: Array[Control] = []
	for child: Node in root.get_children():
		if child is Control:
			found.append(child as Control)
		if not child is ScrollContainer:
			found.append_array(_laid_out(child))
	return found


func _outside(screen_node: Control, bounds: Rect2, where: String) -> Array[String]:
	var out: Array[String] = []
	for control: Control in _laid_out(screen_node):
		var rect: Rect2 = control.get_global_rect()
		if (
			control.is_visible_in_tree()
			and control.size != Vector2.ZERO
			and not bounds.encloses(rect)
		):
			out.append("%s %s %s" % [where, control.name, rect])
	return out


func test_guide_screens_fit_phone_portrait_to_4k() -> void:
	var overflow: Array[String] = []
	for screen_size: Vector2 in [UiHarness.PORTRAIT, UiHarness.LANDSCAPE, Vector2(853.0, 640.0)]:
		var h: UiHarness = UiHarness.new(screen_size)
		add_child(h.host)
		h.boot()
		var empty: Array[StringName] = []
		var codex: IntelCodex = IntelCodex.new(
			h.bus, MemoryDocumentStore.new(), empty, IntelCodex.entries_for(h.run.levels)
		)
		codex.restore()
		h.bus.flow.announce_start_requested()
		var bounds: Rect2 = Rect2(Vector2.ZERO, screen_size).grow(1.0)
		h.ui.open(&"how_to_play")
		var guide: HowToPlayScreen = h.screen(&"HowToPlay") as HowToPlayScreen
		for page: int in GuidePages.count():
			await await_idle_frame()
			await await_idle_frame()
			overflow.append_array(_outside(guide, bounds, "%s guide %d" % [screen_size, page]))
			guide.turn(1)
		h.ui.close_top()
		h.ui.open(&"intel")
		var intel: IntelScreen = h.screen(&"Intel") as IntelScreen
		for entry: int in intel.entry_count():
			await await_idle_frame()
			overflow.append_array(_outside(intel, bounds, "%s intel %d" % [screen_size, entry]))
			intel.choose(1)
		h.ui.close_top()
		h.bus.flow.announce_play_requested()
		h.bus.run.announce_tutorial_prompt_shown(TutorialPrompt.Id.SHOTS_DROP)
		await await_idle_frame()
		await await_idle_frame()
		overflow.append_array(_outside(h.screen(&"Hud"), bounds, "%s hud" % screen_size))
		h.dispose()
	var _fits: GdUnitAssert = assert_array(overflow).is_empty()
