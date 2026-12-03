// The shared full-screen post pass (#191), drawn by feedback/screen/screen_post.gd.
// Original work written for this repository. The techniques (a radial UV
// ripple, a per-channel offset, radial edge streaks and a radial vignette) are
// the common ones; no third-party shader code is copied.
//
// One screen-texture read per pixel, or three taps of the same read while the
// aberration pulses. Every effect is a uniform that rests at zero, and
// ScreenPost hides the pass while all of them are zero.
//
//   ring0..ring3   shockwave rings: xy centre (SCREEN_UV), z radius (screen
//                  heights), w strength (UV displacement; 0 = off)
//   aberration     RGB split in pixels at the corners, none at the centre
//   lines          edge speed lines, 0..1; lines_time scrolls them
//   vignette       dark, desaturated low-Armor edge, 0..1
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear, repeat_disable;
uniform vec4 ring0 = vec4(0.5, 0.5, 0.0, 0.0);
uniform vec4 ring1 = vec4(0.5, 0.5, 0.0, 0.0);
uniform vec4 ring2 = vec4(0.5, 0.5, 0.0, 0.0);
uniform vec4 ring3 = vec4(0.5, 0.5, 0.0, 0.0);
uniform float ring_width = 0.07;
uniform float aberration = 0.0;
uniform float lines = 0.0;
uniform float lines_time = 0.0;
uniform vec4 lines_tint : source_color = vec4(0.85, 0.95, 1.0, 1.0);
uniform float vignette = 0.0;
uniform vec4 vignette_tint : source_color = vec4(0.03, 0.03, 0.05, 1.0);

const float LINE_CELLS = 90.0;

// The ring's pull on `uv`: a band around the radius pushes pixels outward on
// its inner side and inward on its outer side, so the world ripples.
vec2 ring_pull(vec4 ring, vec2 uv, vec2 aspect) {
	if (ring.w <= 0.0) {
		return vec2(0.0);
	}
	vec2 d = (uv - ring.xy) * aspect;
	float dist = length(d);
	if (dist < 0.0001) {
		return vec2(0.0);
	}
	float band = (dist - ring.z) / ring_width;
	float shape = band * exp(-band * band * 2.5);
	return (d / dist) / aspect * (-shape * ring.w);
}

float hash(float x) {
	return fract(sin(x * 12.9898) * 43758.5453);
}

void fragment() {
	vec2 aspect = vec2(SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x, 1.0);
	vec2 uv = SCREEN_UV;
	uv += ring_pull(ring0, SCREEN_UV, aspect);
	uv += ring_pull(ring1, SCREEN_UV, aspect);
	uv += ring_pull(ring2, SCREEN_UV, aspect);
	uv += ring_pull(ring3, SCREEN_UV, aspect);
	// 0 at the centre, 1 at a corner, whatever the aspect.
	vec2 p = (SCREEN_UV - 0.5) * aspect;
	float reach = length(p) / length(0.5 * aspect);

	vec3 c;
	if (aberration > 0.0) {
		vec2 shift = (SCREEN_UV - 0.5) * 2.0 * reach * aberration * SCREEN_PIXEL_SIZE;
		c.r = texture(screen_texture, uv + shift).r;
		c.g = texture(screen_texture, uv).g;
		c.b = texture(screen_texture, uv - shift).b;
	} else {
		c = texture(screen_texture, uv).rgb;
	}

	if (lines > 0.0) {
		float around = (atan(p.y, p.x) / TAU + 0.5) * LINE_CELLS;
		float cell = floor(around);
		float h = hash(cell);
		float across = abs(fract(around) - 0.5) * 2.0;
		float thin = 1.0 - smoothstep(0.1, 0.4, across);
		float on = step(0.5, h);
		float run = fract(reach * 1.4 - lines_time * (1.6 + h) + h * 7.0);
		float dash = smoothstep(0.0, 0.2, run) * (1.0 - smoothstep(0.5, 0.85, run));
		float edge = smoothstep(0.55, 0.95, reach);
		c = mix(c, lines_tint.rgb, clamp(lines, 0.0, 1.0) * on * thin * dash * edge * 0.6);
	}

	if (vignette > 0.0) {
		float v = smoothstep(0.4, 1.05, reach) * clamp(vignette, 0.0, 1.0);
		float grey = dot(c, vec3(0.299, 0.587, 0.114));
		c = mix(c, vec3(grey), v * 0.7);
		c = mix(c, vignette_tint.rgb, v * 0.6);
	}
	COLOR = vec4(c, 1.0);
}
