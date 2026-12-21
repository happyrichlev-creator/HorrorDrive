shader_type canvas_item;
// Красная винетка: 0 = чистый экран, 1 = экран полностью залит.
// Края рисует сам шейдер, брызги добавляются из текстуры.

uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform vec3 blood_color : source_color = vec3(0.34, 0.008, 0.012);
uniform vec3 deep_color : source_color = vec3(0.13, 0.0, 0.005);
uniform sampler2D splatter : filter_linear_mipmap, repeat_disable;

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
	vec2 c = UV - 0.5;
	float d = length(c * vec2(1.0, 0.9)) * 1.5;        // 0 в центре, около 1 в углах.
	float n = noise(UV * vec2(9.0, 5.0)) * 0.6 + noise(UV * vec2(31.0, 18.0)) * 0.4;
	float a = clamp(amount, 0.0, 1.0);
	float edge = mix(1.25, -0.7, a);                  // Граница ползёт к центру.
	float body = smoothstep(edge, edge + 0.6, d + (n - 0.5) * 0.28);
	float spots = texture(splatter, UV).a * smoothstep(0.05, 0.5, a);
	spots = smoothstep(0.25, 0.8, spots);
	float cover = max(body, spots * 0.9);
	vec3 col = mix(blood_color, deep_color, clamp(body * d * 0.9 + a * a * 0.1, 0.0, 1.0));
	COLOR = vec4(col, cover * step(0.001, amount));
}
