shader_type canvas_item;
// Analog overlay: animated film grain, soft vignette, faint flicker and a slow tape line.
// Cheap enough to sit on top of every screen (single full-rect pass, no screen read).

uniform float intensity : hint_range(0.0, 1.0) = 0.5;
uniform float grain_amount : hint_range(0.0, 0.3) = 0.09;
uniform float vignette : hint_range(0.0, 1.5) = 0.85;
uniform float flicker : hint_range(0.0, 0.1) = 0.018;
uniform vec4 tint : source_color = vec4(0.06, 0.04, 0.02, 1.0);

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 uv = UV;
	vec2 px = FRAGCOORD.xy;
	float t = floor(TIME * 24.0);
	float g = hash(px + vec2(t * 37.1, t * 91.7)) - 0.5;
	// vignette
	vec2 c = uv - 0.5;
	c.x *= 1.25;
	float v = smoothstep(0.25, 0.95, length(c) * 1.15) * vignette;
	// flicker + rolling tape band
	float fl = (hash(vec2(t, 3.1)) - 0.5) * flicker;
	float band = smoothstep(0.0, 0.015, abs(fract(uv.y - TIME * 0.035) - 0.5) - 0.48);
	float dark = clamp(v + fl + (1.0 - band) * 0.03 * intensity, 0.0, 1.0);
	// grain: lighten/darken around mid grey, scaled by intensity
	float grain_alpha = abs(g) * grain_amount * 2.0 * (0.4 + intensity);
	vec3 grain_col = g > 0.0 ? vec3(0.9, 0.85, 0.75) : vec3(0.0);
	vec3 col = mix(tint.rgb, grain_col, grain_alpha / max(grain_alpha + dark, 0.0001));
	COLOR = vec4(col, clamp(dark + grain_alpha, 0.0, 1.0));
}
