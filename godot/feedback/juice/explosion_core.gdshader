// An explosion's core flash: a camera-facing disc, white-hot at the centre and
// tinted toward its rim, drawn ABOVE the Environment's glow_hdr_threshold (1.0)
// so the glow pass blooms it. Original work for Mecha Fighter: the billboard is
// the standard Godot spatial-shader billboard (the manual's "Spatial shaders"
// page); no third-party shader code is used.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

// The rim's colour (the blast colour), how bright the centre is (above 1 it
// blooms) and how much of it is left (1 at the flash, 0 when it is gone).
uniform vec4 tint : source_color = vec4(1.0, 0.7, 0.3, 1.0);
uniform float intensity = 3.0;
uniform float fade = 1.0;

void vertex() {
	// Face the camera, keeping the node's scale.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float disc = 1.0 - smoothstep(0.0, 1.0, r);
	float hot = exp(-r * r * 9.0);
	vec3 col = mix(tint.rgb, vec3(1.0, 0.97, 0.9), hot);
	ALBEDO = col * intensity * fade * (disc * 0.6 + hot);
	ALPHA = clamp(disc * fade, 0.0, 1.0);
}
