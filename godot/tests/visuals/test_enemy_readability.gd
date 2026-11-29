extends GdUnitTestSuite
## Every enemy stands out against every Level's sky (#135), measured from real
## rendered frames: ReadabilityCapture renders each enemy kind and the player
## mech in front of each Level's sky with the game's renderer, lighting, fog,
## glow and gameplay camera, at three heights on a phone's portrait screen, and
## these tests measure those frames (ReadabilityFrames, whose low_contrast() and
## alike() the ci check's re-render also has to pass). The frames must be the
## current visuals' (ReadabilityFingerprint): after a change to a model, a
## material, a sky or the camera, run `task godot:capture:readability` and
## commit the new captures.

const SKY_COMMON: ShaderInclude = preload("res://game/visuals/sky/sky_common.gdshaderinc")
const NIGHT_SKY: Shader = preload("res://game/visuals/sky/themes/night.gdshader")
## sky_out()'s body, exactly: _sky_out() below is its mirror, so the shader
## cannot change without the mirror (and the tests on it) changing too.
const SKY_OUT_BODY: String = """vec3 sky_out(vec3 color) {
	float peak = max(color.r, max(color.g, color.b));
	if (peak <= SKY_KNEE) {
		return color;
	}
	float room = SKY_MAX - SKY_KNEE;
	float eased = SKY_KNEE + room * (1.0 - exp((SKY_KNEE - peak) / room));
	float heat = smoothstep(1.5 * SKY_MAX, 3.0 * SKY_MAX, peak) * SKY_HEAT;
	return mix(color * (eased / peak), vec3(eased), heat);
}"""


func test_every_enemy_reads_against_every_level_sky() -> void:
	var frames: ReadabilityFrames = ReadabilityFrames.committed()
	var _current: GdUnitAssert = assert_array(_capture_problems(frames)).is_empty()
	var _readable: GdUnitAssert = (
		assert_array(frames.low_contrast(ReadabilityFrames.Vision.NORMAL)).is_empty()
	)


func test_enemy_contrast_survives_colour_blind_simulation() -> void:
	var frames: ReadabilityFrames = ReadabilityFrames.committed()
	var _current: GdUnitAssert = assert_array(_capture_problems(frames)).is_empty()
	var _deuteranopia: GdUnitAssert = (
		assert_array(frames.low_contrast(ReadabilityFrames.Vision.DEUTERANOPIA)).is_empty()
	)
	var _protanopia: GdUnitAssert = (
		assert_array(frames.low_contrast(ReadabilityFrames.Vision.PROTANOPIA)).is_empty()
	)


func test_player_and_enemies_stay_distinct() -> void:
	var frames: ReadabilityFrames = ReadabilityFrames.committed()
	var _current: GdUnitAssert = assert_array(_capture_problems(frames)).is_empty()
	var alike: Array[String] = frames.alike()
	var pairs: int = frames.player_enemy_pairs()
	var places: int = 0
	for level: LevelDefinition in _levels():
		places += ReadabilityCapture.places(level).size()
	var _all_pairs: GdUnitAssert = assert_int(pairs).is_equal(
		places * EnemyKind.IDS.size() * ReadabilityCapture.SPOTS.size()
	)
	var _distinct: GdUnitAssert = assert_array(alike).is_empty()


func test_enemies_wear_the_hostile_material_matched_to_the_followed_sky() -> void:
	# The captures only vouch for play if the game wires the same look: every
	# enemy (and only enemies) wears the shared hostile material, a flash
	# restores it, and the sky being followed sets its accent.
	var wrong: Array[String] = []
	var hostile: ShaderMaterial = VisualPiece.HOSTILE_MATERIAL
	for sky_id: StringName in SkyLibrary.ids():
		var sky: SkyEnvironment = SkyLibrary.instantiate(sky_id)
		add_child(sky)
		sky.follow(Vector3.ZERO)
		if not sky.hostiles_match():
			wrong.append("%s: following it does not match the hostiles" % sky_id)
		if hostile.get_shader_parameter(&"hostile_accent") != sky.hostile_accent:
			wrong.append("%s: hostile accent not the sky's" % sky_id)
		sky.free()
	# A freed sky's id never matches the next one's.
	var next: SkyEnvironment = SkyLibrary.instantiate(&"dawn")
	add_child(next)
	if next.hostiles_match():
		wrong.append("a new sky matches before it is followed")
	next.free()
	for enemy_id: StringName in EnemyKind.IDS:
		var enemy: EnemyVisual = VisualLibrary.enemy(enemy_id)
		add_child(enemy)
		enemy.set_flash(true)
		enemy.set_flash(false)
		for piece: VisualPiece in enemy.pieces():
			if piece.material_override != hostile:
				wrong.append("%s: %s is not hostile after a flash" % [enemy_id, piece.name])
		enemy.free()
	var mech: PlayerMechVisual = VisualLibrary.player_mech()
	add_child(mech)
	for piece: VisualPiece in mech.pieces():
		if piece.material_override != VisualPiece.HULL_MATERIAL:
			wrong.append("player %s does not wear the hull material" % piece.name)
	mech.free()
	var _wired: GdUnitAssert = assert_array(wrong).is_empty()


func test_readability_measures_contrast_hue_and_colour_blindness() -> void:
	# The measures on known colours, so a broken formula cannot pass the tests above.
	var white: float = ReadabilityFrames.luminance(Color.WHITE)
	var black: float = ReadabilityFrames.luminance(Color.BLACK)
	var _range: GdUnitAssert = (
		assert_float(ReadabilityFrames.contrast_ratio(white, black)).is_equal_approx(21.0, 0.001)
	)
	var grey: float = ReadabilityFrames.luminance(Color8(118, 118, 118))
	# WCAG: #767676 on white is 4.54:1.
	var _grey: GdUnitAssert = (
		assert_float(ReadabilityFrames.contrast_ratio(white, grey)).is_equal_approx(4.54, 0.01)
	)
	# Red and green of equal luminance for most viewers collapse for dichromats.
	var red: Color = Color(1.0, 0.0, 0.0)
	var protan_red: float = ReadabilityFrames.luminance(red, ReadabilityFrames.Vision.PROTANOPIA)
	var _darker: GdUnitAssert = assert_float(protan_red).is_less(ReadabilityFrames.luminance(red))
	var hues: PackedColorArray = PackedColorArray(
		[Color(1.0, 0.1, 0.1), Color(1.0, 0.1, 0.1), Color.WHITE]
	)
	var _red: GdUnitAssert = assert_float(ReadabilityFrames.dominant_hue(hues)).is_less(5.0)
	var greys: PackedColorArray = PackedColorArray([Color.GRAY, Color.WHITE])
	var _none: GdUnitAssert = assert_float(ReadabilityFrames.dominant_hue(greys)).is_equal(-1.0)
	var _wrap: GdUnitAssert = (
		assert_float(ReadabilityFrames.hue_distance(350.0, 20.0)).is_equal_approx(30.0, 0.001)
	)
	# Without a dominant hue on either side there is no hue gap: luminance must do.
	var _greys: GdUnitAssert = assert_float(ReadabilityFrames.colour_gap(-1.0, -1.0)).is_less(0.0)
	var _one: GdUnitAssert = assert_float(ReadabilityFrames.colour_gap(-1.0, 40.0)).is_less(0.0)
	var _two: GdUnitAssert = assert_float(ReadabilityFrames.colour_gap(20.0, 40.0)).is_equal(20.0)
	var pixels: PackedColorArray = PackedColorArray([Color8(1, 2, 3), Color8(250, 128, 0)])
	var _round_trip: GdUnitAssert = (
		assert_array(ReadabilityFrames.decode(ReadabilityFrames.encode(pixels))).is_equal(pixels)
	)


## Why the committed captures cannot vouch for the current game: missing,
## unreadable, stale (made from other render inputs) or incomplete.
func _capture_problems(frames: ReadabilityFrames) -> Array[String]:
	var problems: Array[String] = []
	problems.append_array(frames.errors)
	var current: String = ReadabilityFingerprint.compute()
	if frames.fingerprint != current:
		problems.append(
			(
				(
					"captures are stale (made from %s, the visuals are now %s): "
					+ "run task godot:capture:readability"
				)
				% [frames.fingerprint.left(12), current.left(12)]
			)
		)
	for level: LevelDefinition in _levels():
		for subject: StringName in ReadabilityCapture.subjects():
			# Every camera place (each altitude the sky scrolls through and each
			# sun and searchlight brought on screen), every spot on screen.
			var seen: Array[Vector3i] = []
			for sample: ReadabilityFrames.Sample in frames.of_level(level.number, subject):
				if sample.theme != level.sky_theme:
					problems.append(
						"%s: Level %d's sky is %s" % [sample.label(), level.number, level.sky_theme]
					)
				seen.append(Vector3i(sample.camera_x, sample.altitude, sample.spot))
			seen.sort()
			var want: Array[Vector3i] = []
			for place: Vector2i in ReadabilityCapture.places(level):
				for spot: int in ReadabilityCapture.SPOTS.size():
					want.append(Vector3i(place.x, place.y, spot))
			want.sort()
			if seen != want:
				problems.append(
					(
						"level %d %s: captured at (x, altitude, spot) %s, want %s"
						% [level.number, subject, seen, want]
					)
				)
	return problems


## A sky that blooms washes the enemies in front of it (a sun's bloom made them
## 1.00:1 in the round-2 review): every sky is drawn through sky_out(), capped
## under every Environment's glow threshold.
func test_skies_never_bloom_over_enemies() -> void:
	var wrong: Array[String] = []
	var common: ShaderInclude = SKY_COMMON
	var code: String = common.code if common != null else ""
	var cap: float = _shader_const(code, "SKY_MAX")
	if cap <= 0.0 or cap >= 1.0:
		wrong.append("sky_common's SKY_MAX %s is not under the display's white" % cap)
	if not code.contains(SKY_OUT_BODY):
		wrong.append("sky_out() is not the hue-keeping cap that _sky_out() mirrors")
	for sky_id: StringName in SkyLibrary.ids():
		var sky: SkyEnvironment = SkyLibrary.instantiate(sky_id)
		var shader: Shader = sky.sky_material().shader
		if shader.code.count("COLOR = ") != 1 or not shader.code.contains("COLOR = sky_out("):
			wrong.append("%s: the sky is not drawn through sky_out()" % sky_id)
		var environment: Environment = sky.environment()
		if environment.glow_enabled and environment.glow_hdr_threshold <= cap:
			wrong.append(
				(
					"%s: glow threshold %s is not above the sky's cap"
					% [sky_id, environment.glow_hdr_threshold]
				)
			)
		sky.free()
	var _capped: GdUnitAssert = assert_array(wrong).is_empty()


## The sky's cap must not grey the suns: capping each channel turned Level 1's
## dawn sun into a flat grey patch. A warm sun pixel through sky_out() keeps
## its hue within 3 degrees and at least 80% of its saturation, and stays
## under the cap; the per-channel cap it replaced fails the same check.
func test_sky_cap_keeps_warm_suns_warm() -> void:
	var common: ShaderInclude = SKY_COMMON
	var code: String = common.code if common != null else ""
	var cap: float = _shader_const(code, "SKY_MAX")
	var knee: float = _shader_const(code, "SKY_KNEE")
	var heat: float = _shader_const(code, "SKY_HEAT")
	var _body: GdUnitAssert = assert_bool(code.contains(SKY_OUT_BODY)).is_true()
	var _knee: GdUnitAssert = assert_bool(knee > 0.0 and knee < cap).is_true()
	var _heat: GdUnitAssert = assert_bool(heat >= 0.0 and heat <= 0.2).is_true()
	var dawn: SkyEnvironment = SkyLibrary.instantiate(&"dawn")
	var sun_param: Variant = dawn.sky_material().get_shader_parameter("sun_color")
	var horizon_param: Variant = dawn.sky_material().get_shader_parameter("horizon_color")
	dawn.free()
	var sun: Color = sun_param if sun_param is Color else Color.BLACK
	var horizon: Color = horizon_param if horizon_param is Color else Color.BLACK
	var _warm: GdUnitAssert = assert_float(sun.s).is_greater(0.2)
	var sky: PackedFloat32Array = PackedFloat32Array([cap, knee, heat])
	var _kept: GdUnitAssert = assert_array(_greyed_suns(sun, horizon, sky, false)).is_empty()
	var _replayed: GdUnitAssert = assert_array(_greyed_suns(sun, horizon, sky, true)).is_not_empty()


## The ways a cap greys or blooms warm sun pixels: dawn's sun colour over its
## horizon, from the halo's edge to the disc's core, through sky_out() (or,
## replayed, the per-channel cap sky_out() replaced).
func _greyed_suns(
	sun: Color, horizon: Color, sky: PackedFloat32Array, per_channel: bool
) -> Array[String]:
	var cap: float = sky[0]
	var wrong: Array[String] = []
	for strength: float in [0.4, 0.8, 1.2, 1.6, 2.4]:
		var pixel: Color = horizon + sun * strength
		var drawn: Color = (
			_per_channel_cap(pixel, cap) if per_channel else _sky_out(pixel, cap, sky[1], sky[2])
		)
		var hue_gap: float = absf(drawn.h - pixel.h) * 360.0
		hue_gap = minf(hue_gap, 360.0 - hue_gap)
		var peak: float = maxf(drawn.r, maxf(drawn.g, drawn.b))
		if hue_gap > 3.0:
			wrong.append("sun x%s: hue moved %.1f degrees" % [strength, hue_gap])
		if drawn.s < pixel.s * 0.8:
			wrong.append("sun x%s: saturation %.2f of %.2f" % [strength, drawn.s, pixel.s])
		if peak > cap + 0.0001:
			wrong.append("sun x%s: drawn at %.3f, over the cap" % [strength, peak])
	return wrong


## GDScript's copy of sky_common's sky_out() (SKY_OUT_BODY).
static func _sky_out(color: Color, cap: float, knee: float, heat: float) -> Color:
	var peak: float = maxf(color.r, maxf(color.g, color.b))
	if peak <= knee:
		return color
	var room: float = cap - knee
	var eased: float = knee + room * (1.0 - exp((knee - peak) / room))
	var pale: float = smoothstep(1.5 * cap, 3.0 * cap, peak) * heat
	var scaled: Color = color * (eased / peak)
	var white: Color = Color(eased, eased, eased)
	return Color(
		lerpf(scaled.r, white.r, pale),
		lerpf(scaled.g, white.g, pale),
		lerpf(scaled.b, white.b, pale)
	)


## The cap sky_out() used to be, replayed: min(color, vec3(SKY_MAX)).
static func _per_channel_cap(color: Color, cap: float) -> Color:
	return Color(minf(color.r, cap), minf(color.g, cap), minf(color.b, cap))


static func _shader_const(code: String, const_name: String) -> float:
	var found: RegExMatch = (
		RegEx.create_from_string("const float %s = ([0-9.]+);" % const_name).search(code)
	)
	return found.get_string(1).to_float() if found != null else -1.0


## The camera places that ReadabilityCapture.places() must cover: each sun
## and searchlight, besides the altitudes. Checked against the skies' own data
## (sun_position, night.gdshader's searchlight roots, sky_common's parallax),
## so a moved sun or a new searchlight cannot go uncaptured.
func test_capture_places_cover_every_sun_and_searchlight() -> void:
	var missing: Array[String] = []
	var common: ShaderInclude = SKY_COMMON
	var night: Shader = NIGHT_SKY
	var defaults: String = common.code if common != null else ""
	if not defaults.contains("uniform vec2 parallax = vec2(0.0015, 0.004);"):
		missing.append("sky_common's default parallax is not ReadabilityCapture.SKY_PARALLAX")
	var beams: String = night.code if night != null else ""
	var roots: int = beams.count("beam(p, ")
	if roots != ReadabilityCapture.SEARCHLIGHT_ROOTS.size():
		missing.append(
			(
				"night has %d searchlights, the capture %d"
				% [roots, ReadabilityCapture.SEARCHLIGHT_ROOTS.size()]
			)
		)
	for root: float in ReadabilityCapture.SEARCHLIGHT_ROOTS:
		if not beams.contains("beam(p, %s," % root):
			missing.append("night has no searchlight at %s" % root)
	for level: LevelDefinition in _levels():
		var places: Array[Vector2i] = ReadabilityCapture.places(level)
		var sky: SkyEnvironment = SkyLibrary.for_level(level)
		var shader: Shader = sky.sky_material().shader
		var sun: Variant = sky.sky_material().get_shader_parameter(&"sun_position")
		var has_sun: bool = shader.code.contains("sun_position")
		if has_sun and not sun is Vector2:
			missing.append("%s: sun_position is not set in the sky scene" % level.sky_theme)
		if sun is Vector2:
			var at: Vector2 = sun
			var place: Vector2i = Vector2i(
				roundi(at.x / ReadabilityCapture.SKY_PARALLAX.x),
				roundi(at.y / ReadabilityCapture.SKY_PARALLAX.y)
			)
			if not places.has(place):
				missing.append(
					"%s: no place puts the sun on screen (%s)" % [level.sky_theme, place]
				)
		var want: int = ReadabilityCapture.ALTITUDES.size() + (1 if sun is Vector2 else 0)
		if sky.sky_id == &"night":
			want += ReadabilityCapture.SEARCHLIGHT_ROOTS.size()
		if places.size() != want:
			missing.append("%s: %d places, want %d" % [level.sky_theme, places.size(), want])
		sky.free()
	var _covered: GdUnitAssert = assert_array(missing).is_empty()


func _levels() -> Array[LevelDefinition]:
	var errors: Array[String] = []
	var levels: Array[LevelDefinition] = LevelLibrary.all_levels(errors)
	var _loaded: GdUnitAssert = assert_array(errors).is_empty()
	var _six: GdUnitAssert = assert_int(levels.size()).is_equal(6)
	return levels
