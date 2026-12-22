shader_type canvas_item;
// Pause backdrop: soft blur of the frozen game frame, desaturated and darkened,
// heavier on the left where the menu sits.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float amount : hint_range(0.0, 1.0) = 1.0;
uniform float blur_lod = 2.2;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 c = textureLod(screen_tex, uv, blur_lod * amount).rgb;
	// cheap 4-tap on top of the mip for a smoother result
	vec2 px = SCREEN_PIXEL_SIZE * 3.0;
	c += textureLod(screen_tex, uv + vec2(px.x, 0.0), blur_lod * amount).rgb;
	c += textureLod(screen_tex, uv - vec2(px.x, 0.0), blur_lod * amount).rgb;
	c += textureLod(screen_tex, uv + vec2(0.0, px.y), blur_lod * amount).rgb;
	c += textureLod(screen_tex, uv - vec2(0.0, px.y), blur_lod * amount).rgb;
	c /= 5.0;
	float grey = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(c, vec3(grey), 0.45 * amount);
	float side = mix(0.28, 0.62, smoothstep(0.75, 0.0, UV.x));
	c *= mix(1.0, 1.0 - side, amount);
	c = mix(c, c * vec3(1.02, 0.96, 0.88), amount);   // faint warm cast
	COLOR = vec4(c, 1.0);
}
