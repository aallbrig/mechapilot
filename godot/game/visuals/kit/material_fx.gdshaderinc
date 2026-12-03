// What every baked model piece can do on top of its look, per instance, so the
// shared materials stay one each and no effect swaps a material (#196):
//  - fx_flash: the white hit flash, 0..1, faded over a few frames by the
//    model's owner (Enemy, Boss, PlayerMech) instead of a material swap.
//  - fx_dissolve: the kill dissolve, 0 (whole) to 1 (gone). Value noise on the
//    piece's position around its own origin eats the model away, and a thin
//    emissive band burns along the edge, bright enough to bloom through the
//    Environment's glow. Discarded fragments cost no blending.
// flash_scale is set once for every piece from the player's settings (reduced
// motion keeps a tint instead of a white strobe). Written for this project;
// the technique (a noise threshold with an emissive edge band) is the usual
// one, adapted to meshes that carry no UVs.

instance uniform float fx_flash : hint_range(0.0, 1.0) = 0.0;
instance uniform float fx_dissolve : hint_range(0.0, 1.0) = 0.0;
uniform float flash_scale : hint_range(0.0, 1.0) = 1.0;
uniform vec3 burn_color : source_color = vec3(1.0, 0.55, 0.15);
// The burn band's width, in noise units (0..1).
uniform float burn_width : hint_range(0.0, 0.5) = 0.14;
uniform float burn_energy : hint_range(0.0, 8.0) = 3.0;
// Noise cells per world unit: about two per enemy length.
uniform float dissolve_frequency : hint_range(0.1, 8.0) = 1.6;

// The fragment's place around the piece's origin, in world units, so the
// noise neither swims as the model moves nor depends on how a rig is scaled.
varying vec3 fx_place;

float fx_hash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float fx_value_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(
			mix(fx_hash(i), fx_hash(i + vec3(1.0, 0.0, 0.0)), u.x),
			mix(fx_hash(i + vec3(0.0, 1.0, 0.0)), fx_hash(i + vec3(1.0, 1.0, 0.0)), u.x),
			u.y),
		mix(
			mix(fx_hash(i + vec3(0.0, 0.0, 1.0)), fx_hash(i + vec3(1.0, 0.0, 1.0)), u.x),
			mix(fx_hash(i + vec3(0.0, 1.0, 1.0)), fx_hash(i + vec3(1.0, 1.0, 1.0)), u.x),
			u.y),
		u.z);
}

// Where a vertex sits around the piece's origin. Assign it to fx_place in
// vertex(): fx_place = fx_place_of(VERTEX, MODEL_MATRIX);
vec3 fx_place_of(vec3 vertex, mat4 model_matrix) {
	return (model_matrix * vec4(vertex, 1.0)).xyz - model_matrix[3].xyz;
}

// Call from fragment(): discards what the dissolve has eaten and returns how
// much of the burn edge this fragment is (0 none, 1 the hot edge).
float fx_burn() {
	if (fx_dissolve <= 0.0) {
		return 0.0;
	}
	vec3 p = fx_place * dissolve_frequency;
	float n = fx_value_noise(p) * 0.65 + fx_value_noise(p * 2.7 + vec3(7.1)) * 0.35;
	float cut = fx_dissolve * (1.0 + burn_width) - burn_width;
	if (n < cut) {
		discard;
	}
	return 1.0 - smoothstep(cut, cut + burn_width, n);
}

// The hit flash's strength now, settings applied.
float fx_flash_amount() {
	return clamp(fx_flash, 0.0, 1.0) * flash_scale;
}
