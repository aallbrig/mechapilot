// A hexagon lattice for the energy shields (#196): the player's bubble and a
// boss's shield over its hull. Written for this project; it is the usual two
// offset rectangular grids, keeping whichever cell centre is nearer.

// The hexagon cell `p` falls in: xy its offset from the cell's centre (0.5 at
// an edge, see hex_distance), zw the cell's id.
vec4 hex_cell(vec2 p) {
	const vec2 s = vec2(1.0, 1.7320508);
	vec4 centres = floor(vec4(p, p - vec2(0.5, 1.0)) / s.xyxy) + 0.5;
	vec4 offsets = vec4(p - centres.xy * s, p - (centres.zw + 0.5) * s);
	return dot(offsets.xy, offsets.xy) < dot(offsets.zw, offsets.zw)
		? vec4(offsets.xy, centres.xy)
		: vec4(offsets.zw, centres.zw + 0.5);
}

// How far an offset is from its cell's centre: 0.5 on the cell's edge.
float hex_distance(vec2 offset) {
	vec2 a = abs(offset);
	return max(dot(a, vec2(0.5, 0.8660254)), a.x);
}

// A steady random number (0..1) for a cell id.
float hex_random(vec2 id) {
	return fract(sin(dot(id, vec2(12.9898, 78.233))) * 43758.547);
}

// The lattice's lines: 1 on a cell's edge, 0 inside.
float hex_lines(vec4 cell) {
	return smoothstep(0.36, 0.5, hex_distance(cell.xy));
}

// The break: 0 before cell `id` flares, rising to 1 as it flares, and -1 once
// it has dropped out. `progress` runs 0..1 over the break.
float hex_break(vec2 id, float progress) {
	if (progress <= 0.0) {
		return 0.0;
	}
	float moment = hex_random(id) * 0.7;
	if (progress > moment + 0.3) {
		return -1.0;
	}
	return smoothstep(moment, moment + 0.3, progress);
}
