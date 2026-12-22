// Gravel road surface for Road Generator meshes (RoadManager/GravelRoad in ForestHighway).
// Uses the terrain's own gravel texture in world space (same scale as Terrain3D), so the road and the
// gravel painted on the terrain around it read as one surface. The surface breaks up into patches
// where it leaves the highway (start) and wears away towards its end at the lake; the terrain under it
// shows through there. Collision is the road mesh's own and is not affected.
shader_type spatial;
render_mode cull_back, depth_draw_opaque;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_rough_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float uv_scale = 0.22;            // Terrain3D gravel uv_scale
uniform vec3 tint : source_color = vec3(0.86, 0.84, 0.81);
uniform vec3 start_pos;                   // world position where the road leaves the highway
uniform float start_fade = 12.0;          // patchy over this distance from the start
uniform float start_cover = 0.45;
uniform vec3 end_pos;                     // world position of the road's end
uniform float end_fade = 150.0;           // wears away over this distance before the end
uniform float end_cover = 0.4;            // coverage left at the very end

varying vec3 wpos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	return 0.55 * vnoise(p * 0.35) + 0.3 * vnoise(p * 1.1 + 17.0) + 0.15 * vnoise(p * 3.7 + 41.0);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = wpos.xz * uv_scale;
	vec4 a = texture(albedo_tex, uv);
	vec4 nr = texture(normal_rough_tex, uv);
	ALBEDO = a.rgb * tint;
	NORMAL_MAP = nr.rgb;
	NORMAL_MAP_DEPTH = 1.6;
	ROUGHNESS = clamp(nr.a + 0.35, 0.0, 1.0);
	float cover = 1.0;
	cover = min(cover, mix(start_cover, 1.0, smoothstep(0.0, start_fade, distance(wpos.xz, start_pos.xz))));
	cover = min(cover, mix(end_cover, 1.0, smoothstep(0.0, end_fade, distance(wpos.xz, end_pos.xz))));
	ALPHA = 0.5 + cover - fbm(wpos.xz);
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
