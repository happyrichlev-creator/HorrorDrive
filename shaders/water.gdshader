shader_type spatial;
// Lake / river water: clear turquoise shallows, deeper teal-green body, screen-space reflections
// (falls back to a sky gradient), animated ripples and refraction. Forward+ only.
render_mode blend_mix, depth_draw_always, cull_back, ambient_light_disabled, specular_schlick_ggx;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D ripple_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D ripple_b : hint_normal, filter_linear_mipmap, repeat_enable;

group_uniforms colour;
uniform vec3 deep_color : source_color = vec3(0.015, 0.30, 0.26);
uniform vec3 absorption = vec3(0.55, 0.14, 0.17);   // per metre: red fades first -> turquoise
uniform float scatter = 0.5;                         // how much of the deep colour fills in
uniform float shore_fade = 0.25;                     // metres of soft edge at the waterline

group_uniforms waves;
uniform float ripple_scale_a = 0.035;
uniform float ripple_scale_b = 0.09;
uniform vec2 ripple_speed_a = vec2(0.012, 0.006);
uniform vec2 ripple_speed_b = vec2(-0.008, 0.014);
uniform float ripple_strength : hint_range(0.0, 1.0) = 0.35;
uniform float refraction : hint_range(0.0, 0.1) = 0.025;

group_uniforms reflection;
uniform vec3 sky_zenith : source_color = vec3(0.22, 0.42, 0.68);
uniform vec3 sky_horizon : source_color = vec3(0.52, 0.66, 0.78);
uniform float reflection_strength : hint_range(0.0, 1.0) = 0.7;
uniform int ssr_steps = 40;
uniform float ssr_start_step = 0.6;
uniform float ssr_growth = 1.09;

void fragment() {
	vec3 wpos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 na = texture(ripple_a, wpos.xz * ripple_scale_a + TIME * ripple_speed_a).rgb;
	vec3 nb = texture(ripple_b, wpos.xz * ripple_scale_b + TIME * ripple_speed_b).rgb;
	vec3 nt = normalize((na + nb) - 1.0);                 // tangent-space blend
	nt.xy *= ripple_strength;
	nt = normalize(nt);
	vec3 n_view = normalize(TANGENT * nt.x + BINORMAL * nt.y + NORMAL * nt.z);
	NORMAL_MAP = vec3(nt.xy * 0.5 + 0.5, 1.0);

	// thickness of water behind this pixel (metres along the view ray)
	float d0 = texture(depth_tex, SCREEN_UV).r;
	vec4 s0 = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d0, 1.0);
	vec3 scene0 = s0.xyz / s0.w;
	float thick = max(0.0, length(scene0) - length(VERTEX));

	// refraction, rejected where the offset lands on something in front of the water
	vec2 ruv = SCREEN_UV + n_view.xz * refraction * clamp(thick, 0.0, 2.0);
	float d1 = texture(depth_tex, ruv).r;
	vec4 s1 = INV_PROJECTION_MATRIX * vec4(ruv * 2.0 - 1.0, d1, 1.0);
	if (-(s1.z / s1.w) < -VERTEX.z) {
		ruv = SCREEN_UV;
	} else {
		thick = max(0.0, length(s1.xyz / s1.w) - length(VERTEX));
	}
	vec3 below = textureLod(screen_tex, ruv, 0.0).rgb;

	// vertical water depth ~ thickness * how steeply we look down
	vec3 vdir_world = normalize(wpos - CAMERA_POSITION_WORLD);
	float depth_m = thick * clamp(-vdir_world.y, 0.08, 1.0);
	vec3 trans = exp(-absorption * thick);               // light path through the water
	vec3 body = deep_color * (1.0 - exp(-scatter * depth_m));
	vec3 under = below * trans + body;

	// screen-space reflection (view space march)
	vec3 V = normalize(-VERTEX);
	vec3 R = normalize(reflect(-V, n_view));
	vec3 refl_world = (INV_VIEW_MATRIX * vec4(R, 0.0)).xyz;
	vec3 refl = mix(sky_horizon, sky_zenith, pow(clamp(refl_world.y, 0.0, 1.0), 0.5));
	vec3 p = VERTEX;
	float stp = ssr_start_step;
	float hit = 0.0;
	vec2 huv = vec2(0.0);
	for (int i = 0; i < ssr_steps; i++) {
		p += R * stp;
		stp *= ssr_growth;
		vec4 c = PROJECTION_MATRIX * vec4(p, 1.0);
		vec2 uv = c.xy / c.w * 0.5 + 0.5;
		if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0 || p.z > 0.0) {
			break;
		}
		float ds = texture(depth_tex, uv).r;
		vec4 sp = INV_PROJECTION_MATRIX * vec4(uv * 2.0 - 1.0, ds, 1.0);
		float scene_z = sp.z / sp.w;
		float diff = scene_z - p.z;                       // > 0: ray is behind the surface
		if (diff > 0.0 && diff < stp * 2.5 + 0.5) {
			hit = 1.0;
			huv = uv;
			break;
		}
	}
	if (hit > 0.5) {
		vec2 edge = smoothstep(vec2(0.0), vec2(0.08), huv) * smoothstep(vec2(1.0), vec2(0.92), huv);
		refl = mix(refl, textureLod(screen_tex, huv, 0.0).rgb, edge.x * edge.y);
	}

	float fres = 0.02 + 0.98 * pow(1.0 - clamp(dot(n_view, V), 0.0, 1.0), 5.0);
	vec3 col = mix(under, refl, fres * reflection_strength);

	ALBEDO = vec3(0.0);
	EMISSION = col;
	ROUGHNESS = 0.03;
	SPECULAR = 0.5;
	METALLIC = 0.0;
	ALPHA = clamp(thick / shore_fade, 0.0, 1.0);
}
