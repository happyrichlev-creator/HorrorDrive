shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;
// Лужа крови на асфальте: растёт из центра, края рваные.

uniform float grow : hint_range(0.0, 1.0) = 0.0;
uniform vec3 blood_color : source_color = vec3(0.27, 0.003, 0.006);
uniform float seed = 0.0;

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	vec2 q = p * 3.0 + seed;
	float n = noise(q) * 0.55 + noise(q * 2.7) * 0.3 + noise(q * 8.0) * 0.15;
	float r = length(p) + (n - 0.5) * 0.75;
	float pool = 1.0 - smoothstep(grow * 0.72 - 0.05, grow * 0.72, r);
	// Отдельные капли вокруг лужи.
	vec2 g = p * 15.0 + seed;
	vec2 id = floor(g);
	vec2 off = vec2(hash(id), hash(id + 7.3)) * 0.6 + 0.2;
	float drop = 1.0 - smoothstep(0.08, 0.14, length(fract(g) - off) / (0.4 + hash(id + 3.1)));
	drop *= step(0.62, hash(id + 11.7)) * step(length(p), min(grow * 4.0, 0.95));
	float a = max(pool, drop) * step(0.001, grow);
	ALBEDO = blood_color * mix(1.3, 0.75, pool);
	ROUGHNESS = 0.45;
	SPECULAR = 0.13;              // Иначе лужа отражает всё небо.
	ALPHA = a * 0.96;
}
