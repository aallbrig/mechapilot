class_name MaterialFx
extends RefCounted
## The per-instance effects every baked model piece wears on top of its shared
## material (#196, material_fx.gdshaderinc): the white hit flash, the kill
## dissolve, and a boss's energy shield over its hull (hull.gdshader). They are
## instance uniforms, so a flashing, dissolving or shielded model keeps the one
## shared hull or hostile material (no swap, no extra draw), and the flash can
## fade over frames instead of switching off.
##
## The player's settings set one strength for all of them (apply_settings()):
## reduced motion keeps a tint where the hit flash would be white, and dims the
## energy shields' break flare (the player's bubble and the bosses' hulls).

## The instance uniforms (material_fx.gdshaderinc).
const FLASH: StringName = &"fx_flash"
const DISSOLVE: StringName = &"fx_dissolve"
## A boss's shield over its hull (hull.gdshader).
const SHIELD: StringName = &"fx_shield"
const SHIELD_BREAK: StringName = &"fx_shield_break"
const RIPPLE_AT: StringName = &"fx_ripple_at"
const RIPPLE_AGE: StringName = &"fx_ripple_age"
## The shared uniforms the settings set.
const FLASH_SCALE: StringName = &"flash_scale"
const FLARE_SCALE: StringName = &"flare_scale"
## The hit flash's strength under reduced motion: a tint, never a white strobe.
const REDUCED_FLASH: float = 0.35
## The shields' break flare under reduced motion.
const REDUCED_FLARE: float = 0.3

const SHIELD_MATERIAL: ShaderMaterial = preload(
	"res://game/visuals/kit/energy_shield_material.tres"
)


## The hit flash `left` seconds before a flash of `length` seconds ends:
## full white for the first half, then fading out, so a hit reads as a punch
## and not a blink.
static func flash_fade(left: float, length: float) -> float:
	if length <= 0.0:
		return 0.0
	return clampf(2.0 * left / length, 0.0, 1.0)


## The hit flash's strength `settings` allow (1 is full white).
static func flash_strength(settings: GameSettings) -> float:
	return REDUCED_FLASH if settings.reduced_motion else 1.0


## The shields' break flare `settings` allow.
static func flare_strength(settings: GameSettings) -> float:
	return REDUCED_FLARE if settings.reduced_motion else 1.0


## Set every shared material's effect strengths from `settings`.
static func apply_settings(settings: GameSettings) -> void:
	var flash: float = flash_strength(settings)
	VisualPiece.HULL_MATERIAL.set_shader_parameter(FLASH_SCALE, flash)
	VisualPiece.HOSTILE_MATERIAL.set_shader_parameter(FLASH_SCALE, flash)
	var flare: float = flare_strength(settings)
	SHIELD_MATERIAL.set_shader_parameter(FLARE_SCALE, flare)
	VisualPiece.HULL_MATERIAL.set_shader_parameter(FLARE_SCALE, flare)


## The hit flash's strength in effect now (what apply_settings() set last).
static func flash_scale() -> float:
	var value: Variant = VisualPiece.HULL_MATERIAL.get_shader_parameter(FLASH_SCALE)
	return value if value is float else 1.0
