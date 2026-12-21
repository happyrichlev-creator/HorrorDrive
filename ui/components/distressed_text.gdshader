shader_type canvas_item;
// Worn-print look for the logo: knocks small irregular holes and scuffs out of the glyphs.

uniform float wear : hint_range(0.0, 1.0) = 0.3;
uniform float scale = 0.09;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

void fragment() {
	vec2 p = FRAGCOORD.xy * scale;
	float n = noise(p) * 0.55 + noise(p * 3.1) * 0.3 + noise(p * 9.7) * 0.15;
	float scratch = smoothstep(0.985, 1.0, noise(vec2(p.x * 0.3, p.y * 6.0)));
	float hole = smoothstep(wear, wear - 0.06, 1.0 - n);
	COLOR.a *= (1.0 - hole * 0.92) * (1.0 - scratch * 0.8);
	COLOR.rgb *= 0.9 + n * 0.15;
}
