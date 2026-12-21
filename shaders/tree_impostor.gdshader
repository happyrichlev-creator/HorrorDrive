// Distant forest: one upright quad per tree, turned to the camera. The atlas holds every norwood_env tree (columns)
// photographed from 8 sides (rows); the side is chosen from the tree's own rotation, so the outline matches
// the 3D tree it replaces. Made by scripts/tools/bake_tree_impostors.gd.
shader_type spatial;
render_mode cull_disabled, world_vertex_coords, specular_disabled, shadows_disabled;
#include "res://shaders/veg_lod.gdshaderinc"

global uniform vec4 veg_wind;    // see veg_wind.gdshaderinc

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 sizes[8];
uniform vec3 tint : source_color = vec3(0.9);

varying flat vec3 cell;          // column, side, next side
varying flat float side_mix;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 cam = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	lod_fade = lod_vertex(origin, cam);
	if (lod_gone(lod_fade)) {
		VERTEX = origin;
	} else {
		float s = length(MODEL_MATRIX[1].xyz);
		int kind = int(INSTANCE_CUSTOM.x + 0.5);
		vec3 to_cam = cam - origin;
		to_cam.y = 0.0;
		to_cam = normalize(to_cam + vec3(1e-4, 0.0, 0.0));
		vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), to_cam));
		float a = atan(dot(to_cam, normalize(MODEL_MATRIX[0].xyz)), dot(to_cam, normalize(MODEL_MATRIX[2].xyz)));
		float f = fract(a / TAU + 1.0) * 8.0;
		cell = vec3(float(kind), mod(floor(f), 8.0), mod(floor(f) + 1.0, 8.0));
		side_mix = smoothstep(0.3, 0.7, fract(f));
		VERTEX = origin + right * ((UV.x - 0.5) * sizes[kind].x * s) + vec3(0.0, (1.0 - UV.y) * sizes[kind].y * s, 0.0);
		// slow sway of the crown, matching the gust wave of veg_wind.gdshaderinc
		vec3 wdir = vec3(veg_wind.x, 0.0, veg_wind.y);
		float g = TIME * 0.55 - dot(origin.xz, wdir.xz) * 0.045;
		float top = (1.0 - UV.y) * (1.0 - UV.y);
		VERTEX += wdir * (top * sizes[kind].y * s * 0.014 * veg_wind.z * (0.55 + 0.3 * sin(g) + 0.15 * sin(g * 2.3 + 1.7))
			* (0.65 + 0.35 * sin(TIME * 1.25 + origin.x * 0.7)));
		NORMAL = normalize(to_cam * 0.7 + vec3(0.0, 0.6, 0.0) + right * ((UV.x - 0.5) * 1.2));
	}
}

void fragment() {
	if (lod_hidden(FRAGCOORD.xy)) {
		discard;
	}
	float side = lod_dither(FRAGCOORD.yx + 7.0) < side_mix ? cell.z : cell.y;
	vec2 uv = (vec2(cell.x, side) + clamp(UV, 0.006, 0.994)) / 8.0;
	vec2 px = UV / 8.0;
	vec4 t = textureGrad(atlas, uv, dFdx(px), dFdy(px));
	float mip = max(0.0, textureQueryLod(atlas, px).x);
	if (t.a * (1.0 + mip * 0.3) < 0.45) {
		discard;
	}
	ALBEDO = t.rgb * tint;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ROUGHNESS = 1.0;
	BACKLIGHT = ALBEDO * 0.25;
}