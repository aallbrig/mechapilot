// The player mech's energy shield bubble (#196): its respawn window. Additive
// and unshaded, so it only ever brightens what is behind it and never hides a
// bullet: a faint fill, a fresnel edge and a scrolling hexagon lattice. A hit
// ripples out from where it landed (ripple_at, a direction from the bubble's
// centre, ripple_age in seconds), and the break flares each hex cell in a
// random order, then drops it, while the bubble swells. One shared material:
// every bubble's state is per instance (EnergyShield sets it). flare_scale
// comes from the player's settings (reduced motion dims the break's flare).
// No screen or depth read. Written for this project.
shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never, fog_disabled, shadows_disabled;

#include "res://game/visuals/kit/hex_lattice.gdshaderinc"

instance uniform vec4 shield_color : source_color = vec4(0.35, 0.85, 1.0, 1.0);
// 0 hidden, 1 fully up (the raise fades it in).
instance uniform float shield_up : hint_range(0.0, 1.0) = 0.0;
// 0 whole, 1 every cell gone.
instance uniform float shield_break : hint_range(0.0, 1.0) = 0.0;
instance uniform vec3 ripple_at = vec3(0.0, 0.0, 1.0);
instance uniform float ripple_age = 10.0;

uniform float flare_scale : hint_range(0.0, 1.0) = 1.0;
uniform float hex_cells : hint_range(1.0, 20.0) = 3.0;
uniform float scroll_speed : hint_range(0.0, 2.0) = 0.18;
uniform float fresnel_power : hint_range(0.5, 8.0) = 2.2;
uniform float fill : hint_range(0.0, 0.5) = 0.02;
// The ripple's speed over the bubble (radians/s) and how long it lasts (s).
uniform float ripple_speed : hint_range(0.1, 12.0) = 5.0;
uniform float ripple_life : hint_range(0.05, 2.0) = 0.45;
// How much the bubble swells as it breaks (a share of its radius).
uniform float break_swell : hint_range(0.0, 1.0) = 0.25;

varying vec3 shield_dir;

void vertex() {
	shield_dir = normalize(VERTEX);
	VERTEX *= 1.0 + break_swell * shield_break;
}

void fragment() {
	vec2 p = shield_dir.xy * hex_cells + vec2(0.0, TIME * scroll_speed);
	vec4 cell = hex_cell(p);
	float lattice = hex_lines(cell);
	// The break: each cell flares in its own moment, then is gone.
	float flare = hex_break(cell.zw, shield_break);
	if (flare < 0.0) {
		discard;
	}
	flare *= flare_scale;
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), fresnel_power);
	// The ripple: a ring running over the bubble from where the hit landed.
	float angle = acos(clamp(dot(shield_dir, normalize(ripple_at)), -1.0, 1.0));
	float fade = 1.0 - clamp(ripple_age / ripple_life, 0.0, 1.0);
	float ring = (1.0 - smoothstep(0.0, 0.35, abs(angle - ripple_age * ripple_speed))) * fade;
	float glow = fill + fresnel * 0.6 + lattice * (0.06 + fresnel * 0.35);
	glow += ring * (0.3 + lattice * 0.5);
	glow = glow * shield_up + flare * (0.6 + lattice);
	ALBEDO = shield_color.rgb * (1.0 + flare);
	ALPHA = clamp(glow, 0.0, 1.0);
}
