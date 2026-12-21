// Highway surface for Road Generator meshes (RoadManager/Highway in ForestHighway).
// Asphalt and markings come from the road kit's trim atlas. The atlas's own painted verge (first column) is
// replaced by the terrain's gravel, dry grass and forest floor textures in world space, at Terrain3D's scale:
// the asphalt crumbles at its edge, runs into a thin strip of dusty gravel and grows over into the ground
// next to it. The last centimetres dissolve onto the terrain, which repaint_highway_verge.gd paints to match.
shader_type spatial;
render_mode cull_back, depth_draw_opaque;

uniform sampler2D atlas_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D atlas_orm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D atlas_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_normal_rough : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal_rough : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float gravel_scale = 0.22;
uniform float grass_scale = 0.1;
uniform vec3 gravel_tint : source_color = vec3(0.80, 0.74, 0.66);
uniform vec3 grass_tint : source_color = vec3(0.62, 0.62, 0.62);
uniform vec3 dust : source_color = vec3(0.42, 0.37, 0.30);
uniform float verge_u = 0.096;            // atlas u of the asphalt's edge
uniform float line_u = 0.112;             // atlas u where the white line starts

uniform vec3 mouth;                       // where the gravel road joins: its gravel runs up to the asphalt
uniform float mouth_radius = 9.0;

varying vec3 wpos;

float hash(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x * 7.13);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float u = UV.x;
	vec2 dx = dFdx(UV);
	vec2 dy = dFdy(UV);
	vec2 w = wpos.xz;
	vec2 wx = dFdx(w);
	vec2 wy = dFdy(w);
	bool near_verge = u < 0.13;
	// the asphalt under the painted verge: a clean strip of the same lane
	vec2 auv = vec2(u < line_u ? u + 0.06 : u, UV.y);
	vec3 col = textureGrad(atlas_albedo, auv, dx, dy).rgb;
	vec3 nrm = textureGrad(atlas_normal, auv, dx, dy).rgb;
	float rough = textureGrad(atlas_orm, auv, dx, dy).g;
	float depth = 1.0;
	float alpha = 1.0;
	if (near_verge) {
		float big = vnoise(w * 0.45);
		float mid = vnoise(w * 1.9 + 11.0);
		float fine = vnoise(w * 8.0 + 37.0);
		// crumbled edge, +-15 cm
		float edge = verge_u - 0.004 + (big - 0.5) * 0.012 + (mid - 0.5) * 0.010 + (fine - 0.5) * 0.005;
		vec4 ga = textureGrad(gravel_albedo, w * gravel_scale, wx * gravel_scale, wy * gravel_scale);
		float verge = 1.0 - smoothstep(-0.0012, 0.0012, u - edge + (ga.a - 0.5) * 0.006);
		// sand and dust blown over the asphalt next to it
		float dusty = (1.0 - smoothstep(0.0, 0.03, u - edge)) * (0.25 + 0.5 * mid);
		col = mix(col, dust * (0.7 + 0.5 * fine), dusty * smoothstep(0.25, 0.75, fine) * 0.4);
		if (verge > 0.001) {
			vec4 gn = textureGrad(gravel_normal_rough, w * gravel_scale, wx * gravel_scale, wy * gravel_scale);
			vec4 ta = textureGrad(grass_albedo, w * grass_scale, wx * grass_scale, wy * grass_scale);
			vec4 tn = textureGrad(grass_normal_rough, w * grass_scale, wx * grass_scale, wy * grass_scale);
			float t = clamp((edge - u) / edge, 0.0, 1.0);      // 0 at the asphalt, 1 at the outer edge
			float g = t * 1.55 - 0.32 + (big - 0.5) * 0.9 + (mid - 0.5) * 0.5;
			g = smoothstep(0.35, 0.65, g + (ta.a - ga.a) * 0.35);
			g *= smoothstep(mouth_radius - 2.0, mouth_radius + 3.0, distance(w, mouth.xz) + (mid - 0.5) * 3.0);
			vec3 gravel = mix(ga.rgb * gravel_tint, dust * (0.55 + ga.g), 0.35 * (1.0 - t));
			vec3 vc = mix(gravel, ta.rgb * grass_tint, g);
			col = mix(col, vc, verge);
			nrm = mix(nrm, mix(gn.rgb, tn.rgb, g), verge);
			rough = mix(rough, clamp(mix(gn.a, tn.a, g) + 0.35, 0.0, 1.0), verge);
			depth = mix(1.0, 1.5, verge);
			alpha = 1.0 - smoothstep(0.80, 1.0, t + (mid - 0.5) * 0.18 + (fine - 0.5) * 0.12) * 1.0;
		}
	}
	ALBEDO = col;
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = depth;
	ROUGHNESS = rough;
	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
