// Per-plant LOD cross-fade, shared by all vegetation shaders. Every tree fades by its own distance to the player's
// camera (also in the shadow pass), so MultiMesh blocks never pop: the outgoing and the incoming LOD use
// complementary dither patterns over the same distance band.
uniform vec4 lod_range = vec4(-2.0, -1.0, 100000.0, 100001.0);   // fade-in start, end, fade-out start, end (m)

varying flat vec2 lod_fade;      // x = faded in, y = faded out

float lod_distance(vec3 origin, vec3 cam) {
	// +-5 % per tree, so the change does not run through the forest as a visible front
	float h = fract(sin(dot(floor(origin.xz * 4.0), vec2(12.9898, 78.233))) * 43758.5453);
	return distance(origin, cam) * mix(0.95, 1.05, h);
}

// Assign to lod_fade in vertex(), then collapse the plant if lod_gone().
vec2 lod_vertex(vec3 origin, vec3 cam) {
	float d = lod_distance(origin, cam);
	return vec2(smoothstep(lod_range.x, lod_range.y, d), smoothstep(lod_range.z, lod_range.w, d));
}

bool lod_gone(vec2 fade) {
	return fade.x <= 0.0 || fade.y >= 1.0;
}

float lod_dither(vec2 frag) {
	return fract(52.9829189 * fract(dot(floor(frag), vec2(0.06711056, 0.00583715))));
}

bool lod_hidden(vec2 frag) {
	float n = lod_dither(frag);
	return n >= lod_fade.x || n < lod_fade.y;
}