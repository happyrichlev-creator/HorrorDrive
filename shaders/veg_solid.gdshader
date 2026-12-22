shader_type spatial;
// Bark, twigs and rocks (opaque) with per-plant LOD cross-fade.
#include "res://shaders/veg_lod.gdshaderinc"
#include "res://shaders/veg_wind.gdshaderinc"

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_texture : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo_tint : source_color = vec4(1.0);
uniform float use_vertex_color = 1.0;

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
	ALBEDO = texture(albedo_texture, UV).rgb * albedo_tint.rgb * mix(vec3(1.0), COLOR.rgb, use_vertex_color);
	ROUGHNESS = texture(roughness_texture, UV).g;
	NORMAL_MAP = texture(normal_texture, UV).rgb;
}