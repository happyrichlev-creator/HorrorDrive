// Card foliage for the Norwood env pack.
// The cards carry normals that point out of the crown on purpose. Godot flips the normal on the
// back of double-sided surfaces, which left half of the cards dark; this shader undoes that flip.
shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_schlick_ggx, alpha_to_coverage;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_texture : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo_tint : source_color = vec4(1.0);
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
/** Kept low: higher values turn the crowns white against the sun. */
uniform float specular : hint_range(0.0, 1.0) = 0.1;
/** Light that passes through the leaves when lit from behind. */
uniform float translucency : hint_range(0.0, 1.0) = 0.25;
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.5;

void fragment() {
	vec4 tex = texture(albedo_texture, UV);
	ALBEDO = tex.rgb * albedo_tint.rgb * COLOR.rgb; // vertex colour: crown depth and leaf variation
	// keep thin needles and twigs alive in the distance
	float mip = max(0.0, textureQueryLod(albedo_texture, UV).x);
	ALPHA = clamp(tex.a * (1.0 + mip * 0.25), 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(albedo_texture, 0));
	ROUGHNESS = texture(roughness_texture, UV).r;
	SPECULAR = specular;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	NORMAL_MAP = texture(normal_texture, UV).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	BACKLIGHT = ALBEDO * translucency;
}
