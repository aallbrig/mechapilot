// The shared material of every baked model piece of the player mech and the
// bosses. Albedo comes from the vertex colour; the vertex colour's alpha marks
// glow (0 = full glow), which becomes emission so the Environment's glow
// blooms it. A lit rim keeps the facets readable, and an emissive fresnel rim
// (#196) in the colour the Level's sky picks (SkyEnvironment sets rim_color
// and rim_energy) lifts the silhouette's edge off that sky, so a mech never
// melts into a bright dawn or sunset. The hit flash and the kill dissolve are
// per instance (material_fx).
//
// A boss's energy shield (#196) is drawn over its own hull, per piece: a
// fresnel glow and a scrolling hex lattice in shield_color, a ring running out
// from where a shot glanced off (fx_ripple_at, world space), and a break that
// flares each cell and drops it. Hugging the hull, it covers no more of the
// screen than the boss does, so it never hides a bullet, and it costs no draw.
// BossLook sets it (ShieldState). Compatibility-safe.
shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_schlick_ggx;

#include "res://game/visuals/kit/material_fx.gdshaderinc"
#include "res://game/visuals/kit/hex_lattice.gdshaderinc"

instance uniform float fx_shield : hint_range(0.0, 1.0) = 0.0;
instance uniform float fx_shield_break : hint_range(0.0, 1.0) = 0.0;
instance uniform vec3 fx_ripple_at = vec3(0.0);
instance uniform float fx_ripple_age = 10.0;

uniform float glow_energy : hint_range(0.0, 16.0) = 5.0;
uniform float rim_amount : hint_range(0.0, 1.0) = 0.35;
uniform float rim_tint : hint_range(0.0, 1.0) = 0.6;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.55;
uniform float metallic_value : hint_range(0.0, 1.0) = 0.25;
// The emissive fresnel rim: its colour, brightness and how tight it hugs the
// silhouette (a higher power is a thinner rim).
uniform vec3 rim_color : source_color = vec3(0.55, 0.85, 1.0);
uniform float rim_energy : hint_range(0.0, 4.0) = 0.8;
uniform float rim_power : hint_range(0.5, 8.0) = 1.6;
// The boss shield: warm, so it never reads as the player's blue.
uniform vec3 shield_color : source_color = vec3(1.0, 0.45, 0.25);
uniform float shield_energy : hint_range(0.0, 8.0) = 1.6;
// Hex cells per world unit, and how fast the lattice scrolls (cells/s).
uniform float shield_cells : hint_range(0.05, 4.0) = 0.6;
uniform float shield_scroll : hint_range(0.0, 2.0) = 0.3;
// The ripple's speed (units/s), width (units) and life (s).
uniform float shield_ripple_speed : hint_range(1.0, 100.0) = 30.0;
uniform float shield_ripple_width : hint_range(0.1, 8.0) = 1.5;
uniform float shield_ripple_life : hint_range(0.05, 2.0) = 0.45;
// The break's flare, from the player's settings (MaterialFx).
uniform float flare_scale : hint_range(0.0, 1.0) = 1.0;

varying vec3 hull_world;

void vertex() {
	fx_place = fx_place_of(VERTEX, MODEL_MATRIX);
	hull_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// The shield's glow on this fragment (0 when there is no shield).
float shield_glow(float fresnel, float time) {
	if (fx_shield <= 0.0) {
		return 0.0;
	}
	vec4 cell = hex_cell(hull_world.xy * shield_cells + vec2(0.0, time * shield_scroll));
	float lattice = hex_lines(cell);
	float flare = hex_break(cell.zw, fx_shield_break);
	if (flare < 0.0) {
		return 0.0;
	}
	float reach = distance(hull_world.xy, fx_ripple_at.xy);
	float front = fx_ripple_age * shield_ripple_speed;
	float fade = 1.0 - clamp(fx_ripple_age / shield_ripple_life, 0.0, 1.0);
	float ring = (1.0 - smoothstep(0.0, shield_ripple_width, abs(reach - front))) * fade;
	float glow = 0.12 + fresnel * 0.8 + lattice * (0.3 + fresnel * 0.6) + ring * (0.5 + lattice);
	return glow * fx_shield + flare * flare_scale * (0.8 + lattice) * 1.5;
}

void fragment() {
	float burn = fx_burn();
	float flash = fx_flash_amount();
	float glow = 1.0 - COLOR.a;
	float facing = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = pow(facing, rim_power);
	vec3 emission = COLOR.rgb * glow * glow_energy + rim_color * fresnel * rim_energy;
	emission += shield_color * shield_energy * shield_glow(facing * facing, TIME);
	emission = mix(emission, burn_color * burn_energy, burn);
	ALBEDO = mix(COLOR.rgb, vec3(0.0), max(flash, burn));
	EMISSION = mix(emission, vec3(1.0), flash);
	ROUGHNESS = roughness_value;
	METALLIC = metallic_value * (1.0 - glow);
	RIM = rim_amount;
	RIM_TINT = rim_tint;
}
