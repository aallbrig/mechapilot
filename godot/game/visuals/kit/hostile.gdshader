// The shared material of every regular enemy's baked pieces (#135). It keeps
// the hull's faceted, palette-coloured look but sets each enemy's brightness
// against the sky actually drawn behind it, so a hostile never melts into a
// Level's sky, wherever the camera is:
//  - It reads the frame drawn so far (the screen texture: the sky with its
//    gradient, sun, Earth, stars and searchlights, and anything opaque) at a
//    ring of points around the enemy and at its centre. Enemies draw after the
//    opaque pass, so the ring sees the sky, not the enemy.
//  - In front of a bright sky the enemy is drawn dark, in front of a dark one
//    light, at least contrast_goal (a WCAG ratio) away from the sky. Brightness,
//    not hue, carries the contrast, so it holds for colour-blind players too.
//  - Its colours lean toward the Level's hostile accent (SkyEnvironment sets
//    it), chosen against that sky and away from the player mech's blue and
//    white; a fresnel rim of the accent outlines the silhouette.
// Unshaded and unfogged, so neither the sun nor the haze can wash an enemy back
// into the sky; a fixed key light keeps the facets. Glowing parts (vertex alpha
// 0) still glow. One material for every enemy: no extra draw per enemy (the
// screen copy is made once per frame).
shader_type spatial;
render_mode unshaded, fog_disabled, cull_back, depth_draw_always, blend_mix;

#include "res://game/visuals/kit/material_fx.gdshaderinc"

uniform sampler2D screen_texture : hint_screen_texture, filter_linear, repeat_disable;
uniform vec3 hostile_accent : source_color = vec3(1.0, 0.35, 0.1);
uniform float accent_amount : hint_range(0.0, 1.0) = 0.85;
uniform float dark_accent_amount : hint_range(0.0, 1.0) = 0.35;
uniform float contrast_goal : hint_range(1.0, 21.0) = 6.0;
// Dark enemies aim further: colour-blind eyes see a warm sky darker.
uniform float dark_contrast_goal : hint_range(1.0, 21.0) = 8.0;
// Light enemies are never dimmer than this (headroom over the sky's detail).
uniform float light_floor : hint_range(0.0, 1.0) = 0.75;
// Light enemies stop short of white, so they keep their accent's hue.
uniform float light_ceiling : hint_range(0.0, 1.0) = 0.8;
// World radius of the ring the sky is read on, about an enemy's half length.
uniform float probe_radius : hint_range(0.0, 10.0) = 2.5;
uniform float facet_amount : hint_range(0.0, 0.5) = 0.15;
uniform float rim_amount : hint_range(0.0, 1.0) = 0.6;
uniform float glow_energy : hint_range(0.0, 16.0) = 2.0;
// How far past its body a light enemy's rim glows (0: no glow, 1: twice).
uniform float rim_glow : hint_range(0.0, 2.0) = 0.5;

// WCAG relative luminance weights (linear RGB).
const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);
// The key light, in view space: from the upper left, toward the screen.
const vec3 KEY = vec3(-0.36, 0.8, 0.48);
const int PROBES = 12;

// The Compatibility renderer shows colours as they are written (the palette's
// and the sky's are sRGB, see MeshBaker), so luminance is worked out in linear
// light and the result is written back as sRGB.
vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

vec3 to_srgb(vec3 c) {
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

// `c`'s hue at luminance `l` (0..1): scaled, then blended toward grey (which
// keeps the luminance) as far as needed to stay within 0..1.
vec3 at_luminance(vec3 c, float l) {
	vec3 scaled = c * (l / max(dot(c, LUMA), 1e-4));
	float top = max(max(scaled.r, scaled.g), scaled.b);
	if (top > 1.0) {
		scaled = vec3(l) + (scaled - vec3(l)) * ((1.0 - l) / max(top - l, 1e-4));
	}
	return clamp(scaled, 0.0, 1.0);
}

float sky_luminance(vec2 uv) {
	return dot(to_linear(textureLod(screen_texture, clamp(uv, 0.0, 1.0), 0.0).rgb), LUMA);
}

void vertex() {
	fx_place = fx_place_of(VERTEX, MODEL_MATRIX);
}

void fragment() {
	float burn = fx_burn();
	// Where the enemy's origin is on screen, worked out from this fragment's own
	// screen position so it holds whichever way up the renderer's UVs run.
	vec4 here_clip = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
	vec2 here_ndc = here_clip.xy / here_clip.w;
	float up = abs(SCREEN_UV.y - (here_ndc.y * 0.5 + 0.5)) < abs(SCREEN_UV.y - (0.5 - here_ndc.y * 0.5))
		? 1.0 : -1.0;
	vec4 origin_clip = PROJECTION_MATRIX * VIEW_MATRIX * vec4(NODE_POSITION_WORLD, 1.0);
	vec2 origin_ndc = origin_clip.xy / origin_clip.w;
	vec2 origin_uv = SCREEN_UV + (origin_ndc - here_ndc) * 0.5 * vec2(1.0, up);
	vec2 radius = probe_radius / origin_clip.w * vec2(PROJECTION_MATRIX[0][0], PROJECTION_MATRIX[1][1]) * 0.5;
	// The sky's luminance around the whole enemy, so one enemy never splits
	// into a dark and a light half.
	float sky_l = sky_luminance(origin_uv);
	for (int i = 0; i < PROBES; i++) {
		float a = 6.2831853 * float(i) / float(PROBES);
		sky_l += sky_luminance(origin_uv + vec2(cos(a), sin(a)) * radius);
	}
	sky_l /= float(PROBES + 1);
	// Dark when that reaches more contrast than light at its brightest
	// (light_ceiling): above about 0.16 of sky luminance.
	bool dark = sky_l > sqrt((light_ceiling + 0.05) * 0.05) - 0.05;
	float target = dark
		? max((sky_l + 0.05) / dark_contrast_goal - 0.05, 0.0)
		: clamp((sky_l + 0.05) * contrast_goal - 0.05, light_floor, light_ceiling);
	float facet = 1.0 + facet_amount * clamp(dot(NORMAL, normalize(KEY)), -1.0, 1.0);
	vec3 accent = to_linear(hostile_accent);
	// A light enemy wears mostly the accent (a bright hue that stays saturated
	// that light); a dark one keeps more of its own palette.
	vec3 base = mix(to_linear(COLOR.rgb), accent, dark ? dark_accent_amount : accent_amount);
	vec3 body = at_luminance(base, clamp(target * facet, 0.0, 1.0));
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0) * rim_amount;
	body = mix(body, at_luminance(accent, target), rim);
	// Glowing parts glow less on a dark enemy, so its silhouette stays dark.
	float glow = (1.0 - COLOR.a) * (dark ? 0.3 : 1.0);
	ALBEDO = mix(to_srgb(body), COLOR.rgb * glow_energy, glow);
	// The rim's glow: only a light enemy's, which is already brighter than its sky.
	ALBEDO += dark ? vec3(0.0) : to_srgb(at_luminance(accent, target)) * rim * rim_glow;
	ALBEDO = mix(ALBEDO, burn_color * burn_energy, burn);
	ALBEDO = mix(ALBEDO, vec3(1.0), fx_flash_amount());
	// Drawn with the transparent objects, after the screen copy it reads.
	ALPHA = 1.0;
}
