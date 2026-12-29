shader_type spatial;
// One continuous world projection for the forecourt and both approaches.
uniform sampler2D asphalt_stone : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D lake_gravel : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler3D noise_volume : repeat_enable, filter_linear_mipmap;
uniform sampler2D apron_texture : source_color, repeat_disable, filter_linear_mipmap_anisotropic;
uniform vec3 origin = vec3(413.0, 20.66, -999.2);
uniform sampler2D gravel_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 gravel_tint : source_color = vec3(0.86, 0.84, 0.81);
uniform sampler2D trim : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D trim_nr : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D road_orm : repeat_enable, filter_linear_mipmap_anisotropic;
uniform bool is_verge = false;
float ink(float dist, float aa) {
    return 1.0-smoothstep(-aa,aa,dist);
}
varying vec2 ground;
const mat3 TILT = mat3(vec3(0.6124, 0.6124, -0.5), vec3(-0.0670, 0.6700, 0.7393), vec3(0.7877, -0.4193, 0.4513));

float noise(vec2 p, float scale) {
	return texture(noise_volume, TILT * vec3(p, 0.37) * (scale / 8.0)).r * 0.8 + 0.1;
}

float ramp(float v, float lo, float hi) {
	return clamp((v - lo) / (hi - lo), 0.0, 1.0);
}

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - origin;
	ground = vec2(w.x, -w.z);
}

void fragment() {
	vec2 uv = vec2(ground.x / 32.0 + 0.5, 0.5 - ground.y / 28.0);
	float grit = noise(ground,153.0);
	float coarse = noise(ground,55.0);
	float fine = noise(ground,385.0);
	float haze = noise(ground,6.0);
	float patch_noise = noise(ground,0.42);
	vec2 d = abs(ground);
	float fade = max(ramp(d.x,12.4,15.95),ramp(d.y,9.0,13.95));
	vec3 base = mix(vec3(0.030,0.029,0.030),vec3(0.067,0.065,0.069),ramp(patch_noise+haze*0.49,0.41,1.08));
	vec2 jitter = vec2(coarse-0.5,grit-0.5)*vec2(0.00196,0.00319);
	vec3 body = mix(texture(apron_texture,uv+jitter).rgb,base,fade);
	float v = grit*0.58+fine*0.29+coarse*0.13;
	vec3 aggregate = body*mix(0.28,1.0,ramp(v,0.389,0.609));
	float stone = ramp(v,0.551,0.686)*ramp(body.r,0.012,0.046);
	vec3 surface = mix(aggregate,mix(vec3(0.235),vec3(0.505),grit),stone*0.47);
	float cuts = ramp(body.r+(grit-0.5)*0.038,0.023,0.014);
	vec2 xz = vec2(ground.x, -ground.y);
	vec3 chip = texture(asphalt_stone, xz/3.2).rgb;
	vec3 stone_detail = texture(asphalt_stone, mat2(vec2(0.8,0.6),vec2(-0.6,0.8))*xz/4.61).rgb;
	float grain = dot(mix(chip,stone_detail,smoothstep(0.24,0.78,patch_noise)),vec3(0.33333));
	vec3 asphalt = mix(surface,vec3(0.003),cuts*0.78) * clamp(0.78 + grain * 24.0,0.79,2.7);
	    // Continue the map's gravel in the same world coordinates all the way to the turnout.
    vec2 gravel_uv = (xz+origin.xz)*0.22;
    vec4 gravel_tex = texture(lake_gravel,gravel_uv);
    vec4 gravel_nr = texture(gravel_normal,gravel_uv);
    vec3 gravel = gravel_tex.rgb*gravel_tint;
    float grit_mask = (patch_noise-0.5)*1.3+(haze-0.5)*0.8+(gravel_tex.a-0.5)*0.65+(grain-0.035)*2.5;
    float lake = dot(xz-vec2(-10.2,10.5),vec2(-0.76,0.65));
    float transition = smoothstep(-1.68,2.7,lake+grit_mask);
    float edge_fade = is_verge ? UV2.x : 0.0;
    float shoulder = smoothstep(0.015,0.68,edge_fade+grit_mask*min(edge_fade,0.3));
    transition = max(transition,shoulder);
    // Tangent and inward distance to the curving highway at the station mouth.
    vec2 offset = xz-vec2(13.25,15.46);
    float s = dot(offset,vec2(0.358,-0.934));
    float q = dot(offset,vec2(-0.934,-0.358))+0.00496*s*s-0.0077*s+0.009;
    // Match the UVs of the adjoining lane, turning back into unpainted trim at its edge.
    float road = (1.0-smoothstep(0.08,3.8,q+grit_mask*0.68))*(1.0-smoothstep(8.35,9.3,abs(s)));
    vec2 highway_uv = vec2(0.623-abs(q+0.406)/(28.0+max(0.0,q)*5.5),2.1794+0.0725*s-0.0007*s*(q+0.35));
    vec3 pavement = texture(trim,highway_uv).rgb;
    vec3 road_normal = texture(trim_nr,highway_uv).rgb;
    asphalt = mix(asphalt,pavement,road);
    // Follow the orientation of the atlas tangent across the edge.
    vec2 lane = normalize(vec2(0.358+0.009*s,-0.934+0.0035*s));
    vec2 transverse = vec2(lane.y,-lane.x);
    road_normal.xy = mat2(transverse,lane)*(road_normal.xy-0.5)+0.5;
    ALBEDO = mix(asphalt,gravel,transition);
    ROUGHNESS = mix(mix(0.62+grit*0.29,texture(road_orm,highway_uv).g,road),clamp(gravel_nr.a+0.35,0.0,1.0),transition);
    SPECULAR = mix(0.21-cuts*0.15,0.5,max(transition,road));
    NORMAL_MAP = mix(mix(vec3(0.5,0.5,1.0),road_normal,road),gravel_nr.rgb,transition);
    NORMAL_MAP_DEPTH = mix(1.0,1.6,transition);
    float aa = clamp(fwidth(q)+fwidth(s),0.005,0.18)*0.48;
    if (q<9.0 && abs(s)<8.6 && !is_verge) {
        // Worn paint, one lane each way. The hatched island is flush with the road.
        float t = s-0.18*q;
        float side = abs(t);
        float end_q = clamp(q,1.52,6.17);
        float island = length(vec2(t,q-end_q))-0.63;
        float stripe = abs(fract((q-0.65*side)/0.91)-0.5)*0.91;
        float gold = max(ink(abs(island)-0.065,aa),ink(max(island+0.125,stripe-0.088),aa));
        float turn = min(q-1.64,0.0);
        float lateral_edge = abs(s-0.18*max(q,1.64));
        float bend = length(vec2(min(lateral_edge-6.42,0.0),turn))-1.91;
        float edge_width = 6.42;
        float white = ink(max(abs(bend)-0.058,max(lateral_edge-edge_width,q-6.46)),aa);
        // Keep a dashed section in the highway edge stripe at the entrance.
        float dash = abs(fract((s+0.4)/1.44)-0.5)*1.44;
        float mark = max(abs(q+0.27)-0.055,min(dash-0.369,6.39-lateral_edge));
        white = max(white,ink(mark,aa));
        float local = t>0.0 ? q-3.54 : 3.76-q;
        float lateral = abs(side-2.56);
        float stem = max(lateral-0.145,abs(local+0.6)-0.96);
        float head = max(max(local-1.6,0.15-local),lateral-0.49*(1.60-local));
        white = max(white,ink(min(stem,head),aa));
        float wear = clamp(0.79+(haze-0.5)*0.67+(coarse-0.5)*1.3-(grain-0.025)*5.8-cuts*0.6,0.18,0.98);
        ALBEDO = mix(ALBEDO,vec3(0.515,0.31,0.059),gold*wear);
        ALBEDO = mix(ALBEDO,vec3(0.49,0.47,0.425),white*wear);
        ROUGHNESS = mix(ROUGHNESS,0.77,max(white,gold)*wear);
    }
    // Ragged fade at the outer verge and on the overlap inside the highway shoulder.
    float limit = 0.77+0.22*grit_mask+0.07*(haze-0.5);
    float grain_edge = (haze-0.5)*0.20+(gravel_tex.a-0.5)*0.09+(grain-0.03)*0.6;
    ALPHA = min(0.5+limit-edge_fade,0.5+max(q+0.59+grain_edge,abs(s)-8.6));
    ALPHA_SCISSOR_THRESHOLD = 0.5;
    float h = (v*1.29-cuts*0.47)*0.00242*(1.0-smoothstep(1.5,6.0,length(VERTEX)))*(1.0-transition);

    vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec3 r1 = cross(dy, NORMAL);
	vec3 r2 = cross(NORMAL, dx);
	float det = dot(dx, r1);
	NORMAL = normalize(max(abs(det), 1e-12) * NORMAL - sign(det) * (dFdx(h) * r1 + dFdy(h) * r2));
}
