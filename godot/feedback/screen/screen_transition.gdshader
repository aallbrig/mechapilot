// Screen transitions (Level start, Level Clear, the boss's entrance, Game
// Over): panels in the game's navy-and-cyan look that cover the screen and
// uncover it again. Pure maths on the ColorRect's UV, with no screen texture,
// so it is one cheap full-screen pass, drawn only while a transition runs.
// Written for this game (ScreenTransition drives it); the staggered-grid idea
// was studied in cashew-olddew/Universal-Transition-Shader (CC0), no code taken.
//
// `cover` runs 0 (clear) to 1 (covered). The pattern decides which pixels go
// first. While `leaving`, the screen uncovers in the same order it covered, so
// the wipe travels on across the screen instead of rolling back.
shader_type canvas_item;

// 0 hex panels, 1 slanted blades, 2 hex iris, 3 letterbox bars, 4 plain fade.
uniform int pattern : hint_range(0, 4) = 0;
uniform float cover : hint_range(0.0, 1.0) = 0.0;
uniform bool leaving = false;
uniform vec4 panel_color : source_color = vec4(0.03, 0.06, 0.16, 1.0);
uniform vec4 edge_color : source_color = vec4(0.55, 0.85, 1.0, 1.0);
// A white flash over everything (0 to 1), already scaled by the settings.
uniform float flash : hint_range(0.0, 1.0) = 0.0;
// Each letterbox bar's height at full cover, as a share of the screen height.
uniform float bar_height : hint_range(0.0, 0.5) = 0.09;
// Hex panels down the screen's height, and slanted blades across its width.
uniform float hex_rows = 6.0;
uniform float blades = 7.0;

const float SQRT3 = 1.7320508;
// The share of `cover` spent staggering the first panel to the last.
const float SPREAD = 0.6;
// The glowing front's width, in each pattern's own units.
const float EDGE = 0.07;
// The blades lean like the title's italic letters.
const float SLANT = 0.35;

// Distance from the centre of a hexagon whose flat sides (left and right) sit
// at 0.5.
float hex_distance(vec2 p) {
	p = abs(p);
	return max(dot(p, vec2(0.5, 0.5 * SQRT3)), p.x);
}

// On a grid of those hexagons: the offset from the nearest centre (xy) and the
// centre itself (zw).
vec4 hex_cell(vec2 p) {
	vec2 size = vec2(1.0, SQRT3);
	vec2 a = (floor(p / size) + 0.5) * size;
	vec2 b = (floor((p - size * 0.5) / size) + 0.5) * size + size * 0.5;
	vec2 da = p - a;
	vec2 db = p - b;
	return dot(da, da) < dot(db, db) ? vec4(da, a) : vec4(db, b);
}

// How far into its own cover a panel that goes at `order` (0 first, 1 last) is.
float staggered(float amount, float order) {
	return clamp(amount * (1.0 + SPREAD) - order * SPREAD, 0.0, 1.0);
}

// Coverage (x) and front glow (y) of a fill that has reached `front` along a
// coordinate `d`, antialiased over `aa`.
vec2 fill(float d, float front, float aa) {
	float covered = 1.0 - smoothstep(front - aa, front + aa, d);
	float glow = covered * (1.0 - smoothstep(0.0, EDGE, front - d)) * step(0.0001, front);
	return vec2(covered, glow);
}

vec2 coverage(vec2 uv, float aspect, float amount) {
	if (pattern == 0) {
		// Hexes grow from their centres, the top-left first.
		vec2 p = vec2(uv.x * aspect, uv.y) * hex_rows;
		vec4 h = hex_cell(p);
		vec2 centre = h.zw / hex_rows;
		float order = clamp((centre.x / aspect + centre.y) * 0.5, 0.0, 1.0);
		// 0.6 reaches past the hexagon's corners (at 0.577), so no gaps are left.
		return fill(hex_distance(h.xy), staggered(amount, order) * 0.6, fwidth(p.y));
	}
	if (pattern == 1) {
		// Slanted blades, the left first; neighbours fill from opposite ends.
		float across = uv.x * blades + (1.0 - uv.y) * SLANT * blades / aspect;
		float index = floor(across);
		float along = mod(index, 2.0) < 1.0 ? uv.y : 1.0 - uv.y;
		float order = clamp(index / (blades + SLANT * blades / aspect), 0.0, 1.0);
		return fill(along, staggered(amount, order) * 1.02, fwidth(uv.y));
	}
	if (pattern == 2) {
		// A hexagon closing on the centre: the clear part shrinks.
		vec2 p = (uv - 0.5) * vec2(aspect, 1.0);
		float d = hex_distance(p.yx) / (0.5 * max(aspect, 1.0) * 1.2);
		float open = 1.0 - amount;
		float aa = fwidth(d);
		float covered = smoothstep(open - aa, open + aa, d);
		float glow = covered * (1.0 - smoothstep(0.0, EDGE, d - open)) * step(0.0001, open);
		return vec2(covered, glow);
	}
	if (pattern == 3) {
		// Bars from the top and bottom edges.
		return fill(0.5 - abs(uv.y - 0.5), amount * bar_height, fwidth(uv.y));
	}
	return vec2(amount, 0.0);
}

void fragment() {
	float aspect = SCREEN_PIXEL_SIZE.x > 0.0 ? SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x : 1.0;
	vec2 cf;
	if (leaving && pattern != 3 && pattern != 4) {
		// Uncover in the same order: the clear part grows like the cover did.
		vec2 k = coverage(UV, aspect, 1.0 - cover);
		cf = vec2(1.0 - k.x, k.y);
	} else {
		cf = coverage(UV, aspect, cover);
	}
	vec3 rgb = mix(panel_color.rgb, edge_color.rgb, cf.y);
	float alpha = max(cf.x, cf.y) * panel_color.a;
	COLOR = vec4(mix(rgb, vec3(1.0), flash), max(alpha, flash));
}
