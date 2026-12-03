// Thruster heat haze: the air behind the mech's thrusters shimmers.
// Original work for Mecha Fighter. The technique (offset SCREEN_UV by scrolling
// noise and read the screen texture) follows the Godot manual's
// "Screen-reading shaders" page; no third-party shader code is used.
//
// Each haze quad's UV runs across the plume (x) and from the nozzle (y = 0) to
// its tail (y = 1); vertex colour alpha carries its strength (0..1).
// Compatibility (WebGL2) notes: the screen copy is taken once per frame after
// the opaque pass whenever a visible material reads it, and every haze quad
// shares this one material and mesh, so the haze costs one copy and one draw.
// filter_linear, not a mipmap filter, so the copy builds no mip chain.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear, repeat_disable;
// Largest screen offset at full strength, as a share of the screen.
uniform float distortion = 0.012;
// How fast the shimmer rises along the plume (UV per second).
uniform float scroll = 2.6;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	float across = abs(UV.x - 0.5) * 2.0;
	float body = 1.0 - smoothstep(0.3, 1.0, across);
	float ends = smoothstep(0.0, 0.12, UV.y) * (1.0 - smoothstep(0.5, 1.0, UV.y));
	float mask = body * ends * COLOR.a;
	vec2 p = vec2(UV.x * 3.0, UV.y * 5.0 - TIME * scroll);
	vec2 wobble = vec2(vnoise(p), vnoise(p + vec2(17.0, 5.3))) - 0.5;
	vec2 uv = clamp(SCREEN_UV + wobble * distortion * mask, vec2(0.0), vec2(1.0));
	ALBEDO = texture(screen_texture, uv).rgb;
	ALPHA = smoothstep(0.0, 0.05, mask);
}
