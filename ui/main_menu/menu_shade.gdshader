shader_type canvas_item;
// Darkens the corners the UI sits on (menu top-right, logo bottom-left) and cools the sky,
// so text stays readable over the live 3D shot without a visible box.

uniform float strength : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec2 uv = UV;
	float menu = smoothstep(0.55, 1.0, uv.x) * smoothstep(0.75, 0.0, uv.y) * 0.55;
	float logo = smoothstep(0.6, 0.0, uv.x) * smoothstep(0.35, 1.0, uv.y) * 0.7;
	float top = smoothstep(0.35, 0.0, uv.y) * 0.35;
	float bottom = smoothstep(0.7, 1.0, uv.y) * 0.35;
	float a = clamp(max(max(menu, logo), max(top, bottom)), 0.0, 0.85) * strength;
	COLOR = vec4(0.012, 0.012, 0.018, a);
}
