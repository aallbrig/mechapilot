extends GdUnitTestSuite
## Full-screen juice (#26): the damage vignette, the low-Armor glow, the Boss
## Warning's boss edge (#183) and the desaturate effect on the player's death.

const STEP: float = 1.0 / 60.0

var _bus: EventBus
var _overlay: ScreenOverlay


func before_test() -> void:
	_bus = EventBus.new()
	_overlay = ScreenOverlay.new()
	add_child(_overlay)
	_overlay.bind(_bus)


func after_test() -> void:
	_overlay.free()
	_bus.free()


func _advance(seconds: float) -> void:
	var left: float = seconds
	while left > 0.0:
		_overlay.advance(STEP)
		left -= STEP


func test_player_hit_shows_damage_vignette_then_fades() -> void:
	var calm: float = _overlay.vignette()
	_bus.player.announce_armor_changed(90, 100, -10)
	var small_hit: float = _overlay.vignette()
	_advance(1.0)
	var faded: float = _overlay.vignette()
	_bus.player.announce_armor_changed(60, 100, -30)
	var big_hit: float = _overlay.vignette()
	var _calm: GdUnitAssert = assert_float(calm).is_equal(0.0)
	var _flares: GdUnitAssert = assert_float(small_hit).is_greater(0.0)
	var _fades: GdUnitAssert = assert_float(faded).is_equal(0.0)
	var _bigger: GdUnitAssert = assert_float(big_hit).is_greater(small_hit)


func test_low_armor_keeps_the_edge_glowing_until_repaired() -> void:
	_bus.player.announce_armor_changed(20, 100, -30)
	_advance(1.0)
	var low: float = _overlay.vignette()
	_bus.player.announce_armor_changed(50, 100, 30)
	_advance(1.0)
	var _glows: GdUnitAssert = assert_float(low).is_greater(0.0)
	var _repaired: GdUnitAssert = assert_float(_overlay.vignette()).is_equal(0.0)


## #183: the Boss Warning's edge is one pulse on arrival that settles to a
## faint frame. Bounds are literals so a louder edge fails here.
func test_boss_edge_pulses_once_then_settles() -> void:
	_bus.boss.announce_boss_warning_started("Albatross", 3.0)
	var peak: float = 0.0
	var peak_at: float = 0.0
	var settled: Array[float] = []
	var settled_max: float = 0.0
	var t: float = 0.0
	while t < 3.0 - STEP:
		_overlay.advance(STEP)
		t += STEP
		var level: float = _overlay.boss_edge()
		if level > peak:
			peak = level
			peak_at = t
		if t >= 1.2:
			settled_max = maxf(settled_max, level)
		if t >= 1.2 and t <= 2.6:
			settled.append(level)
	_advance(0.5)
	var ended: float = _overlay.boss_edge()
	_bus.flow.announce_game_state_changed(GameState.Phase.BOSS_WARNING, GameState.Phase.BOSS_FIGHT)
	_advance(2.0)
	var _bounded: GdUnitAssert = assert_float(peak).is_between(0.3, 0.5)
	var _quick: GdUnitAssert = assert_float(peak_at).is_less_equal(0.25)
	var _faint: GdUnitAssert = assert_float(settled_max).is_less_equal(0.2)
	var _still_there: GdUnitAssert = assert_float(settled.min()).is_greater_equal(0.05)
	var _gone: GdUnitAssert = assert_float(ended).is_equal(0.0)
	var _none_in_fight: GdUnitAssert = assert_float(_overlay.boss_edge()).is_equal(0.0)


## #183: at full strength the edge is a thin band: under 20% of the pixels
## get any tint and the middle 80% of each axis none; its mean opacity over
## the screen is under 0.06, and it is under half opacity from 1% of the
## shorter side in (7 px at 720 px), landscape and portrait.
func test_boss_edge_covers_a_thin_band() -> void:
	var problems: Array[String] = []
	for size: Vector2 in [Vector2(1280.0, 720.0), Vector2(390.0, 844.0)]:
		var tinted: int = 0
		var total: int = 0
		var opacity: float = 0.0
		var y: float = 0.5
		while y < size.y:
			var x: float = 0.5
			while x < size.x:
				var alpha: float = ScreenOverlay.boss_edge_alpha(Vector2(x, y), size, 1.0)
				total += 1
				opacity += alpha
				if alpha > 0.0:
					tinted += 1
				var inner: bool = (
					absf(x - size.x * 0.5) < size.x * 0.4 and absf(y - size.y * 0.5) < size.y * 0.4
				)
				if inner and alpha > 0.0:
					problems.append("%s tints the middle at %s" % [size, Vector2(x, y)])
				x += 2.0
			y += 2.0
		var share: float = float(tinted) / float(total)
		if share >= 0.2:
			problems.append("%s tints %.3f of the screen" % [size, share])
		var mean: float = opacity / float(total)
		if mean >= 0.06:
			problems.append("%s mean opacity %.4f" % [size, mean])
		var depth: float = 0.01 * minf(size.x, size.y)
		var at_depth: float = ScreenOverlay.boss_edge_alpha(Vector2(depth, size.y * 0.5), size, 1.0)
		if at_depth >= 0.5:
			problems.append("%s still %.3f opaque %.1f px in" % [size, at_depth, depth])
	var edge: float = ScreenOverlay.boss_edge_alpha(Vector2.ZERO, Vector2(1280.0, 720.0), 0.5)
	var _thin: GdUnitAssert = assert_array(problems).is_empty()
	var _edge_is_level: GdUnitAssert = assert_float(edge).is_equal_approx(0.5, 0.001)


## #183: the Boss Warning keeps off the red damage vignette, which still glows
## for low Armor during it; the two are drawn at least 0.07 of the hue circle
## (25 degrees) apart.
func test_boss_warning_leaves_the_damage_vignette_alone() -> void:
	_bus.boss.announce_boss_warning_started("Albatross", 3.0)
	_advance(0.5)
	var warning_only: float = _overlay.vignette()
	_bus.player.announce_armor_changed(20, 100, -30)
	_advance(1.0)
	var low_armor: float = _overlay.vignette()
	var boss: Color = _drawn_tint(_overlay.boss_edge_material())
	var damage: Color = _drawn_tint(_overlay.damage_material())
	var hue_gap: float = absf(boss.h - damage.h)
	hue_gap = minf(hue_gap, 1.0 - hue_gap)
	var _calm: GdUnitAssert = assert_float(warning_only).is_equal(0.0)
	var _glows: GdUnitAssert = assert_float(low_armor).is_greater(0.0)
	var _still_boss: GdUnitAssert = assert_float(_overlay.boss_edge()).is_greater(0.0)
	var _own_colour: GdUnitAssert = assert_float(hue_gap).is_greater_equal(0.07)


## #183: the shader draws what boss_edge_alpha() measures. Its fragment() is
## pinned to this text, and boss_edge_alpha() to the same formula evaluated
## here, so neither can change alone.
func test_boss_edge_shader_matches_its_measure() -> void:
	var source: String = ScreenOverlay.BOSS_EDGE_SHADER
	var start: int = source.find("void fragment() {")
	var body: String = source.substr(start, source.find("}", start) - start + 1)
	var expected: String = (
		"\n"
		. join(
			PackedStringArray(
				[
					"void fragment() {",
					"vec2 size = 1.0 / SCREEN_PIXEL_SIZE;",
					"vec2 px = UV * size;",
					(
						"float d = min(min(px.x, size.x - px.x), min(px.y, size.y - px.y))"
						+ " / min(size.x, size.y);"
					),
					"float crisp = 1.0 - smoothstep(line * 0.5, line, d);",
					"float t = 1.0 - clamp(d / width, 0.0, 1.0);",
					"float a = max(crisp, glow * t * t);",
					"COLOR = vec4(tint.rgb, tint.a * clamp(level, 0.0, 1.0) * a);",
					"}",
				]
			)
		)
	)
	var lines: Array[String] = []
	for raw: String in body.split("\n"):
		if not raw.strip_edges().is_empty():
			lines.append(raw.strip_edges())
	var drift: Array[String] = []
	var size: Vector2 = Vector2(1280.0, 720.0)
	var short: float = minf(size.x, size.y)
	var x: float = 0.0
	while x < 60.0:
		var d: float = x / short
		var crisp: float = (
			1.0 - smoothstep(ScreenOverlay.BOSS_EDGE_LINE * 0.5, ScreenOverlay.BOSS_EDGE_LINE, d)
		)
		var t: float = 1.0 - clampf(d / ScreenOverlay.BOSS_EDGE_WIDTH, 0.0, 1.0)
		var want: float = 0.7 * maxf(crisp, ScreenOverlay.BOSS_EDGE_GLOW * t * t)
		var got: float = ScreenOverlay.boss_edge_alpha(Vector2(x, 300.0), size, 0.7)
		if absf(got - want) > 0.0001:
			drift.append("%.1f px: %.4f, the shader gives %.4f" % [x, got, want])
		x += 0.5
	var _shader: GdUnitAssert = assert_str("\n".join(PackedStringArray(lines))).is_equal(expected)
	var _measure: GdUnitAssert = assert_array(drift).is_empty()
	var _opaque: GdUnitAssert = assert_float(ScreenOverlay.BOSS_EDGE_TINT.a).is_equal(1.0)


## #183: the edge is drawn with the shader and the uniforms the tests measure:
## BOSS_EDGE_SHADER, and its line, glow, width and tint constants.
func test_boss_edge_draws_with_the_measured_uniforms() -> void:
	var material: ShaderMaterial = _overlay.boss_edge_material()
	var wrong: Array[String] = []
	if material.shader == null or material.shader.code != ScreenOverlay.BOSS_EDGE_SHADER:
		wrong.append("shader")
	var want: Dictionary[StringName, float] = {
		&"line": ScreenOverlay.BOSS_EDGE_LINE,
		&"glow": ScreenOverlay.BOSS_EDGE_GLOW,
		&"width": ScreenOverlay.BOSS_EDGE_WIDTH,
	}
	for uniform: StringName in want:
		var value: Variant = material.get_shader_parameter(uniform)
		var number: float = -1.0
		if value is float:
			number = value
		if not is_equal_approx(number, want[uniform]):
			wrong.append("%s = %s" % [uniform, value])
	var tint: Variant = material.get_shader_parameter(&"tint")
	if not (tint is Color and tint == ScreenOverlay.BOSS_EDGE_TINT):
		wrong.append("tint = %s" % [tint])
	var _measured: GdUnitAssert = assert_array(wrong).is_empty()


## #183: the edge clears the moment the Boss Fight starts, however long the
## warning said it would last.
func test_boss_edge_clears_when_the_boss_fight_starts() -> void:
	_bus.boss.announce_boss_warning_started("Albatross", 30.0)
	_advance(1.5)
	var during: float = _overlay.boss_edge()
	_bus.flow.announce_game_state_changed(GameState.Phase.BOSS_WARNING, GameState.Phase.BOSS_FIGHT)
	var _shown: GdUnitAssert = assert_float(during).is_greater(0.0)
	var _cleared: GdUnitAssert = assert_float(_overlay.boss_edge()).is_equal(0.0)


## #183: the edge keeps the warning's game time: a pause longer than the whole
## warning holds it, and after the pause it ends with the warning, not before.
func test_boss_edge_keeps_game_time_through_pause() -> void:
	_bus.boss.announce_boss_warning_started("Albatross", 3.0)
	_advance(1.5)
	var before_pause: float = _overlay.boss_edge()
	_bus.flow.announce_game_state_changed(GameState.Phase.BOSS_WARNING, GameState.Phase.PAUSED)
	_advance(5.0)
	var paused: float = _overlay.boss_edge()
	_bus.flow.announce_game_state_changed(GameState.Phase.PAUSED, GameState.Phase.BOSS_WARNING)
	_advance(1.0)
	var resumed: float = _overlay.boss_edge()
	_advance(1.0)
	var _held: GdUnitAssert = assert_float(paused).is_equal_approx(before_pause, 0.0001)
	var _still_warning: GdUnitAssert = assert_float(resumed).is_greater(0.0)
	var _over: GdUnitAssert = assert_float(_overlay.boss_edge()).is_equal(0.0)


## #183: with reduced motion the boss edge never pulses: it holds faint until
## the warning's last moments, when it fades out.
func test_reduced_motion_holds_the_boss_edge_faint() -> void:
	var settings: GameSettings = GameSettings.new()
	settings.reduced_motion = true
	_bus.profile.announce_settings_changed(settings)
	_bus.boss.announce_boss_warning_started("Albatross", 3.0)
	var levels: Array[float] = []
	for _i: int in 20:
		_advance(0.1)
		levels.append(_overlay.boss_edge())
	var _steady: GdUnitAssert = assert_float(levels.min()).is_equal(levels.max())
	var _shown: GdUnitAssert = assert_float(levels.min()).is_greater(0.0)
	var _faint: GdUnitAssert = assert_float(levels.max()).is_less_equal(0.2)


## #26: with reduced motion the low-Armor glow holds steady instead of pulsing.
func test_reduced_motion_holds_the_low_armor_glow_steady() -> void:
	var settings: GameSettings = GameSettings.new()
	settings.reduced_motion = true
	_bus.profile.announce_settings_changed(settings)
	_bus.player.announce_armor_changed(20, 100, -30)
	_advance(1.0)
	var levels: Array[float] = []
	for _i: int in 10:
		_advance(0.1)
		levels.append(_overlay.vignette())
	var _glows: GdUnitAssert = assert_float(levels.min()).is_greater(0.0)
	var _steady: GdUnitAssert = assert_float(levels.min()).is_equal(levels.max())


func test_player_destroyed_desaturates_until_respawn() -> void:
	var idle_pass: bool = _overlay.desaturating()
	_bus.player.announce_player_destroyed(Vector3.ZERO, DestroyCause.Cause.SHOT)
	_advance(1.0)
	var grey: float = _overlay.desaturation()
	_bus.player.announce_player_respawned()
	_advance(1.0)
	var _no_idle_cost: GdUnitAssert = assert_bool(idle_pass).is_false()
	var _drained: GdUnitAssert = assert_float(grey).is_equal(1.0)
	var _colour_back: GdUnitAssert = assert_float(_overlay.desaturation()).is_equal(0.0)
	var _pass_off: GdUnitAssert = assert_bool(_overlay.desaturating()).is_false()


## The colour `material` draws with (its tint uniform), or transparent.
func _drawn_tint(material: ShaderMaterial) -> Color:
	var tint: Variant = material.get_shader_parameter(&"tint")
	if tint is Color:
		return tint
	return Color.TRANSPARENT
