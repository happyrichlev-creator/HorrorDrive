shader_type canvas_item;
// Кровь, стекающая по стеклу: 16 кадров 4x4 из видео с альфа-каналом.

uniform sampler2D frames : source_color, filter_linear, repeat_disable;
uniform float amount : hint_range(0.0, 1.0) = 0.0;    // Непрозрачность.
uniform float reveal : hint_range(0.0, 1.0) = 0.0;    // Сверху вниз.
uniform float frame : hint_range(0.0, 15.0) = 0.0;
uniform float clear_center : hint_range(0.0, 1.0) = 0.55;

vec4 cell(vec2 uv, float i) {
	uv = clamp(uv, vec2(0.002), vec2(0.998));
	return texture(frames, (uv + vec2(mod(i, 4.0), floor(i / 4.0))) / 4.0);
}

void fragment() {
	vec2 uv = vec2(UV.x * 0.78 + 0.16, UV.y);         // Обрезать пустые поля кадра.
	float f0 = floor(frame);
	vec4 b = mix(cell(uv, f0), cell(uv, min(f0 + 1.0, 15.0)), fract(frame));
	float wave = sin(UV.x * 23.0) * 0.05 + sin(UV.x * 61.0) * 0.03;
	float shown = 1.0 - smoothstep(reveal * 1.3 - 0.12, reveal * 1.3, UV.y + wave + 0.1);
	float hole = 1.0 - clear_center * (1.0 - smoothstep(0.12, 0.62, length((UV - 0.5) * vec2(1.25, 1.0))));
	COLOR = vec4(b.rgb * vec3(0.75, 0.35, 0.35), b.a * amount * shown * hole);
}
