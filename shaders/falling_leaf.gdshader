// One falling leaf (draw pass of falling_leaves_process.gdshader): a quad that picks its cell of the 2 x 2 leaf
// atlas from INSTANCE_CUSTOM.x and fades with COLOR.a by dithering (stays in the opaque pass, no sorting).
shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled, shadows_disabled;

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;

varying flat float cell;
varying float fade;

void vertex() {
	cell = INSTANCE_CUSTOM.x;
	fade = COLOR.a;
}

void fragment() {
	vec2 uv = (vec2(mod(cell, 2.0), floor(cell / 2.0)) + clamp(UV, 0.01, 0.99)) * 0.5;
	vec4 t = texture(atlas, uv);
	float d = fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715))));
	if (t.a < 0.5 || d >= fade) {
		discard;
	}
	// a little muted and darker than the atlas, so the leaves sit in the scene instead of glowing on the asphalt
	ALBEDO = mix(vec3(dot(t.rgb, vec3(0.333))), t.rgb, 0.8) * 0.75;
	ROUGHNESS = 0.85;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	BACKLIGHT = ALBEDO * 0.4;
}
