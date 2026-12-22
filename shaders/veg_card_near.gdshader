shader_type spatial;
// Card foliage (see foliage.gdshader) with per-plant LOD cross-fade.
render_mode cull_disabled, diffuse_lambert, specular_schlick_ggx;
#include "res://shaders/veg_lod.gdshaderinc"
#include "res://shaders/veg_wind.gdshaderinc"

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_texture : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform vec4 albedo_tint : source_color = vec4(1.0);
uniform float specular : hint_range(0.0, 1.0) = 0.1;
uniform float translucency : hint_range(0.0, 1.0) = 0.25;
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.5;

void vertex() {
	lod_fade = lod_vertex(MODEL_MATRIX[3].xyz, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
	if (lod_gone(lod_fade)) {
		VERTEX = vec3(0.0);
	} else {
		VERTEX += veg_wind_offset(VERTEX, MODEL_MATRIX[3].xyz, mat3(MODEL_MATRIX), TIME);
	}
}

void fragment() {
	if (lod_hidden(FRAGCOORD.xy)) {
		discard;
	}
	vec4 tex = texture(albedo_texture, UV);
	// keep thin needles and twigs alive in the distance
	float mip = max(0.0, textureQueryLod(albedo_texture, UV).x);
	if (tex.a * (1.0 + mip * 0.25) < alpha_scissor) {
		discard;
	}
	ALBEDO = tex.rgb * albedo_tint.rgb * COLOR.rgb;
	SPECULAR = specular;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ROUGHNESS = texture(roughness_texture, UV).r;
	NORMAL_MAP = texture(normal_texture, UV).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	BACKLIGHT = ALBEDO * translucency;
}