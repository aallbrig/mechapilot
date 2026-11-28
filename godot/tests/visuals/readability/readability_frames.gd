class_name ReadabilityFrames
extends RefCounted
## The enemy readability captures (#135) and the measures taken from them.
##
## The headless test run has no GPU (its renderer is a dummy), so the frames are
## rendered by ReadabilityCapture with the game's real renderer, sky, lighting,
## fog, glow and gameplay camera (`task godot:capture:readability`), and saved
## as data in CAPTURES: for every Level, spot on screen and subject (each enemy
## kind and the player mech), the rendered pixels of the subject's silhouette
## and of the sky in a ring around it. The captures carry the fingerprint of the
## render inputs they were made from (ReadabilityFingerprint): when a model,
## material, shader, sky or the camera changes, the captures are stale and the
## readability tests fail until they are captured again.
##
## Pixels are 8-bit sRGB as rendered. Luminance is WCAG relative luminance (of
## linear RGB), and contrast is the WCAG ratio (L1 + 0.05) / (L2 + 0.05).

## Colour vision used to view a frame: normal, or a full-severity dichromacy
## simulated with Machado, Oliveira and Fernandes (2009).
enum Vision { NORMAL, DEUTERANOPIA, PROTANOPIA }

const PLAYER: StringName = &"player"
## Saturation and value a pixel needs to count towards a dominant hue.
const HUE_MIN_SATURATION: float = 0.25
const HUE_MIN_VALUE: float = 0.12
## Width of the hue histogram's bins (degrees).
const HUE_BIN: float = 15.0
## Share of the weighted hue histogram the peak needs to be a dominant hue.
const HUE_MIN_SHARE: float = 0.05
## WCAG's minimum contrast for large graphical objects: every enemy against
## its sky, under every vision (low_contrast()).
const MIN_CONTRAST: float = 3.0
## The player and an enemy differ by this much hue, or this much luminance
## (alike()).
const MIN_HUE_GAP: float = 60.0
const MIN_PLAYER_CONTRAST: float = 3.0
## How far a re-render's mean colours may stray from the committed captures'
## (differences()). GPUs and drivers round and blend differently, and the
## skies' value noise lands differently on Mesa's llvmpipe than on Metal: the
## measured worst was 0.058, behind Edge of Orbit's Earth (#135).
const COMPARE_COLOR: float = 0.08
## Machado et al. (2009), severity 1.0, rows of a 3x3 matrix on linear RGB.
const DEUTERANOPIA_MATRIX: PackedFloat32Array = [
	0.367322,
	0.860646,
	-0.227968,
	0.280085,
	0.672501,
	0.047413,
	-0.011820,
	0.042940,
	0.968881,
]
const PROTANOPIA_MATRIX: PackedFloat32Array = [
	0.152286,
	1.052583,
	-0.204868,
	0.114503,
	0.786281,
	0.099216,
	-0.003882,
	-0.048116,
	1.051998,
]

## The fingerprint of the render inputs the captures were made from.
var fingerprint: String = ""
## What rendered them (adapter, Godot version), for the record.
var renderer: String = ""
var samples: Array[Sample] = []
## Problems reading the captures (none when they loaded).
var errors: Array[String] = []


## One captured subject in front of one Level's sky.
class Sample:
	extends RefCounted
	var level: int = 0
	var theme: StringName = &""
	## An enemy id (EnemyKind.IDS) or PLAYER.
	var subject: StringName = &""
	## The camera's altitude (one of ReadabilityCapture.ALTITUDES).
	var altitude: int = 0
	## Which spot on screen (ReadabilityCapture.SPOTS).
	var spot: int = 0
	var silhouette: PackedColorArray = PackedColorArray()
	var sky: PackedColorArray = PackedColorArray()

	func is_player() -> bool:
		return subject == PLAYER

	func label() -> String:
		return "level %d %s, %s at altitude %d spot %d" % [level, theme, subject, altitude, spot]

	## The contrast between the silhouette and the sky around it.
	func contrast(vision: Vision) -> float:
		return ReadabilityFrames.contrast_ratio(
			ReadabilityFrames.mean_luminance(silhouette, vision),
			ReadabilityFrames.mean_luminance(sky, vision)
		)


## The committed captures.
static func committed() -> ReadabilityFrames:
	var frames: ReadabilityFrames = ReadabilityFrames.new()
	var file: FileAccess = _open_captures()
	if file == null:
		frames.errors.append("no captures (run: task godot:capture:readability)")
		return frames
	frames.read_json(file.get_as_text())
	return frames


static func _open_captures() -> FileAccess:
	return FileAccess.open("res://tests/visuals/readability/captures.json", FileAccess.READ)


## Fill these captures from their JSON text (ReadabilityCapture writes it).
func read_json(text: String) -> void:
	var data: Dictionary = {}
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		data = parsed
	else:
		errors.append("captures are not a JSON object")
		return
	fingerprint = str(_field(data, "fingerprint", ""))
	renderer = str(_field(data, "renderer", ""))
	var found: Variant = _field(data, "samples", [])
	if not found is Array:
		errors.append("captures have no samples")
		return
	var rows: Array = found
	for row: Variant in rows:
		if not row is Dictionary:
			errors.append("a sample is not a JSON object")
			continue
		var entry: Dictionary = row
		var sample: Sample = Sample.new()
		sample.level = _number(_field(entry, "level", 0))
		sample.theme = StringName(str(_field(entry, "theme", "")))
		sample.subject = StringName(str(_field(entry, "subject", "")))
		sample.altitude = _number(_field(entry, "altitude", -1))
		sample.spot = _number(_field(entry, "spot", -1))
		sample.silhouette = decode(str(_field(entry, "silhouette", "")))
		sample.sky = decode(str(_field(entry, "sky", "")))
		if sample.silhouette.is_empty() or sample.sky.is_empty():
			errors.append("%s has no pixels" % sample.label())
		samples.append(sample)


## The samples of one Level, optionally of one subject only.
func of_level(level: int, subject: StringName = &"") -> Array[Sample]:
	var out: Array[Sample] = []
	for sample: Sample in samples:
		if sample.level == level and (subject == &"" or sample.subject == subject):
			out.append(sample)
	return out


## The sample of one subject at one altitude and spot in one Level, or null.
func find(level: int, subject: StringName, altitude: int, spot: int) -> Sample:
	for sample: Sample in of_level(level, subject):
		if sample.altitude == altitude and sample.spot == spot:
			return sample
	return null


## Why `rendered`, the same visuals rendered again (on another machine or
## GPU, by the ci check), does not vouch for these committed captures: a
## different fingerprint, a missing or extra sample, a silhouette or sky whose
## mean colour differs by more than COMPARE_COLOR in any linear channel, or a
## rendered frame that itself fails the readability bar (low_contrast() under
## any vision, or alike()). So a committed capture that claims a pass the real
## visuals do not earn fails, whatever its numbers. Empty when they agree.
func differences(rendered: ReadabilityFrames) -> Array[String]:
	var out: Array[String] = []
	out.append_array(errors)
	out.append_array(rendered.errors)
	if fingerprint != rendered.fingerprint:
		out.append("fingerprints differ: %s, rendered %s" % [fingerprint, rendered.fingerprint])
	if samples.size() != rendered.samples.size():
		out.append("%d samples, rendered %d" % [samples.size(), rendered.samples.size()])
	for sample: Sample in samples:
		var other: Sample = rendered.find(
			sample.level, sample.subject, sample.altitude, sample.spot
		)
		if other == null:
			out.append("%s was not rendered" % sample.label())
			continue
		var silhouette_gap: float = _colour_gap(sample.silhouette, other.silhouette)
		var sky_gap: float = _colour_gap(sample.sky, other.sky)
		if silhouette_gap > COMPARE_COLOR or sky_gap > COMPARE_COLOR:
			out.append(
				(
					"%s: colours differ by %.3f (silhouette), %.3f (sky)"
					% [sample.label(), silhouette_gap, sky_gap]
				)
			)
	for vision: Vision in [Vision.NORMAL, Vision.DEUTERANOPIA, Vision.PROTANOPIA]:
		for low: String in rendered.low_contrast(vision):
			out.append("rendered: %s" % low)
	for alike_pair: String in rendered.alike():
		out.append("rendered: %s" % alike_pair)
	return out


## Every enemy sample under `vision` with less than MIN_CONTRAST against its
## sky (and a line if there are no enemy samples at all).
func low_contrast(vision: Vision) -> Array[String]:
	var low: Array[String] = []
	var enemies: int = 0
	for sample: Sample in samples:
		if sample.is_player():
			continue
		enemies += 1
		var ratio: float = sample.contrast(vision)
		if ratio < MIN_CONTRAST:
			low.append("%s: %.2f:1 (%s)" % [sample.label(), ratio, Vision.keys()[vision]])
	if enemies == 0:
		low.append("no enemy samples")
	return low


## Every enemy sample the player at the same place (Level, altitude and spot,
## so in front of the same sky) does not stand apart from: dominant hues
## (colour_gap()) less than MIN_HUE_GAP apart and luminances less than
## MIN_PLAYER_CONTRAST apart.
func alike() -> Array[String]:
	var out: Array[String] = []
	for player: Sample in samples:
		if not player.is_player():
			continue
		var player_hue: float = dominant_hue(player.silhouette)
		var player_luminance: float = mean_luminance(player.silhouette)
		for enemy: Sample in _beside(player):
			var enemy_hue: float = dominant_hue(enemy.silhouette)
			var hue_gap: float = colour_gap(player_hue, enemy_hue)
			var ratio: float = contrast_ratio(player_luminance, mean_luminance(enemy.silhouette))
			if hue_gap < MIN_HUE_GAP and ratio < MIN_PLAYER_CONTRAST:
				out.append(
					(
						"%s: player hue %.0f, enemy hue %.0f (gap %.0f), luminance %.2f:1"
						% [enemy.label(), player_hue, enemy_hue, hue_gap, ratio]
					)
				)
	return out


## How many (player, enemy) pairs alike() compares.
func player_enemy_pairs() -> int:
	var pairs: int = 0
	for player: Sample in samples:
		if player.is_player():
			pairs += _beside(player).size()
	return pairs


## The enemy samples at the player sample's place.
func _beside(player: Sample) -> Array[Sample]:
	var out: Array[Sample] = []
	for enemy: Sample in of_level(player.level):
		if enemy.is_player() or enemy.altitude != player.altitude or enemy.spot != player.spot:
			continue
		out.append(enemy)
	return out


## The mean linear colour of some pixels.
static func mean_colour(pixels: PackedColorArray) -> Vector3:
	var total: Vector3 = Vector3.ZERO
	for pixel: Color in pixels:
		total += seen(pixel, Vision.NORMAL)
	return total / maxf(pixels.size(), 1.0)


## The largest per-channel gap between two sets of pixels' mean linear colours.
static func _colour_gap(a: PackedColorArray, b: PackedColorArray) -> float:
	var gap: Vector3 = (mean_colour(a) - mean_colour(b)).abs()
	return maxf(gap.x, maxf(gap.y, gap.z))


## Pixels as hex: three bytes (R, G, B) per pixel.
static func encode(pixels: PackedColorArray) -> String:
	var bytes: PackedByteArray = PackedByteArray()
	var _sized: int = bytes.resize(pixels.size() * 3)
	for i: int in pixels.size():
		bytes[i * 3] = pixels[i].r8
		bytes[i * 3 + 1] = pixels[i].g8
		bytes[i * 3 + 2] = pixels[i].b8
	return bytes.hex_encode()


static func decode(hex: String) -> PackedColorArray:
	var out: PackedColorArray = PackedColorArray()
	if hex.length() % 6 != 0:
		return out
	var bytes: PackedByteArray = hex.hex_decode()
	for i: int in range(0, bytes.size() - 2, 3):
		var _added: bool = out.push_back(Color8(bytes[i], bytes[i + 1], bytes[i + 2]))
	return out


## sRGB channel (0..1) to linear light.
static func to_linear(channel: float) -> float:
	if channel <= 0.04045:
		return channel / 12.92
	return pow((channel + 0.055) / 1.055, 2.4)


## Linear RGB of an sRGB pixel, as seen with `vision`.
static func seen(pixel: Color, vision: Vision) -> Vector3:
	var rgb: Vector3 = Vector3(to_linear(pixel.r), to_linear(pixel.g), to_linear(pixel.b))
	match vision:
		Vision.DEUTERANOPIA:
			return _transform(DEUTERANOPIA_MATRIX, rgb)
		Vision.PROTANOPIA:
			return _transform(PROTANOPIA_MATRIX, rgb)
		_:
			return rgb


## WCAG relative luminance of an sRGB pixel, as seen with `vision`.
static func luminance(pixel: Color, vision: Vision = Vision.NORMAL) -> float:
	var rgb: Vector3 = seen(pixel, vision)
	return 0.2126 * rgb.x + 0.7152 * rgb.y + 0.0722 * rgb.z


## The mean relative luminance of some pixels (0 for none).
static func mean_luminance(pixels: PackedColorArray, vision: Vision = Vision.NORMAL) -> float:
	if pixels.is_empty():
		return 0.0
	var total: float = 0.0
	for pixel: Color in pixels:
		total += luminance(pixel, vision)
	return total / pixels.size()


## The WCAG contrast ratio of two relative luminances (1 to 21).
static func contrast_ratio(a: float, b: float) -> float:
	return (maxf(a, b) + 0.05) / (minf(a, b) + 0.05)


## The dominant hue of some pixels in degrees (0..360), or -1 when too few of
## them are coloured to have one. Each pixel with enough saturation and value
## votes for its hue's bin, weighted by its saturation; the peak bin's
## weighted mean hue wins.
static func dominant_hue(pixels: PackedColorArray) -> float:
	var bins: int = roundi(360.0 / HUE_BIN)
	var weights: PackedFloat32Array = PackedFloat32Array()
	var sines: PackedFloat32Array = PackedFloat32Array()
	var cosines: PackedFloat32Array = PackedFloat32Array()
	var _w: int = weights.resize(bins)
	var _s: int = sines.resize(bins)
	var _c: int = cosines.resize(bins)
	var total: float = 0.0
	for pixel: Color in pixels:
		if pixel.s < HUE_MIN_SATURATION or pixel.v < HUE_MIN_VALUE:
			continue
		var hue: float = pixel.h * TAU
		var bin: int = clampi(floori(pixel.h * bins), 0, bins - 1)
		weights[bin] += pixel.s
		sines[bin] += sin(hue) * pixel.s
		cosines[bin] += cos(hue) * pixel.s
		total += pixel.s
	var best: int = -1
	for bin: int in bins:
		if best < 0 or weights[bin] > weights[best]:
			best = bin
	if pixels.is_empty() or total <= 0.0 or weights[best] < HUE_MIN_SHARE * pixels.size():
		return -1.0
	return fposmod(rad_to_deg(atan2(sines[best], cosines[best])), 360.0)


## How far apart two dominant hues (dominant_hue(), -1 for none) are: their
## distance around the wheel; 180 (as far as hues go) when exactly one has a
## hue, since a coloured silhouette never reads as a grey or white one; -1
## when neither has one (they can only differ in luminance).
static func colour_gap(a: float, b: float) -> float:
	if a < 0.0 and b < 0.0:
		return -1.0
	if a < 0.0 or b < 0.0:
		return 180.0
	return hue_distance(a, b)


## The distance between two hues around the colour wheel (0..180 degrees).
static func hue_distance(a: float, b: float) -> float:
	var d: float = fposmod(a - b, 360.0)
	return minf(d, 360.0 - d)


static func _transform(matrix: PackedFloat32Array, rgb: Vector3) -> Vector3:
	return Vector3(
		clampf(matrix[0] * rgb.x + matrix[1] * rgb.y + matrix[2] * rgb.z, 0.0, 1.0),
		clampf(matrix[3] * rgb.x + matrix[4] * rgb.y + matrix[5] * rgb.z, 0.0, 1.0),
		clampf(matrix[6] * rgb.x + matrix[7] * rgb.y + matrix[8] * rgb.z, 0.0, 1.0)
	)


static func _field(entry: Dictionary, key: String, fallback: Variant) -> Variant:
	return entry[key] if entry.has(key) else fallback


## A JSON number as an int (JSON numbers parse as floats); -1 if not a number.
static func _number(value: Variant) -> int:
	if value is float:
		var number: float = value
		return roundi(number)
	if value is int:
		var whole: int = value
		return whole
	return -1
