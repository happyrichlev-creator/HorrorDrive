// Wind for the vegetation shaders (vertex shader only, no textures, no extra passes; runs in the shadow pass too,
// so shadows move with the plants). Three layers, all derived from the vertex position in the plant's own space:
//  - sway:    the whole plant leans and rocks with the wind, growing with the square of the height;
//  - branch:  parts far from the trunk axis bob on their own, with a phase that changes smoothly along the
//             branch, so a branch, its twigs and its leaves move together;
//  - flutter: small fast shiver of leaf cards (foliage materials only).
// Gusts roll through the forest as a wave along the wind direction. Settings drive the global "veg_wind".
// The per-material values are written by scripts/tools/setup_vegetation_wind.gd.

/** xy = wind direction (world x, z), z = strength (0 = calm, 1 = breezy), w = leaf flutter on/off (1/0). */
global uniform vec4 veg_wind;

uniform float wind_height = 12.0;   // plant height (model space, m): where the sway reaches full size
uniform float wind_sway = 0.0;      // lean of the top, in plant heights, at strength 1
uniform float wind_branch = 0.0;    // branch bob amplitude (m) at the tips
uniform float wind_reach = 3.0;     // distance from the trunk axis (m) where branches move fully
uniform float wind_flutter = 0.0;   // leaf shiver amplitude (m)
uniform float wind_speed = 1.0;     // time scale (grass is quicker than trees)

vec3 veg_wind_offset(vec3 v, vec3 origin, mat3 basis, float time) {
	float strength = veg_wind.z;
	if (strength <= 0.0 || wind_sway + wind_branch + wind_flutter <= 0.0) {
		return vec3(0.0);
	}
	vec3 wdir = vec3(veg_wind.x, 0.0, veg_wind.y);
	// world wind direction in the plant's own space (basis = rotation * uniform scale, maybe tilted)
	vec3 ldir = normalize(transpose(basis) * wdir + vec3(1e-5));
	float t = time * wind_speed;
	float seed = fract(sin(dot(origin.xz, vec2(12.9898, 78.233))) * 43758.5453);
	// gust wave travelling downwind through the forest
	float g = t * 0.55 - dot(origin.xz, wdir.xz) * 0.045;
	float gust = 0.55 + 0.3 * sin(g) + 0.15 * sin(g * 2.3 + 1.7);
	float s = strength * gust;

	float h = max(v.y, 0.0) / wind_height;
	// lean downwind plus a rocking motion, a little sideways too
	float rock = 0.65 + 0.35 * sin(t * 1.25 + seed * 6.283);
	vec3 side = cross(ldir, vec3(0.0, 1.0, 0.0));
	vec3 off = (ldir * rock + side * 0.22 * sin(t * 0.9 + seed * 11.0)) * (h * h * wind_sway * wind_height * s);

	float r = length(v.xz);
	float bw = clamp(r / wind_reach, 0.0, 1.0) * smoothstep(0.05, 0.35, h);
	if (wind_branch > 0.0) {
		float ph = dot(v, vec3(0.45, 0.3, 0.45)) + seed * 6.283;
		float bob = sin(t * 2.1 + ph) * 0.65 + sin(t * 3.4 + ph * 1.6) * 0.35;
		off += (vec3(0.0, 0.55, 0.0) + ldir * 0.45) * (bob * bw * bw * wind_branch * s);
	}
	if (wind_flutter > 0.0 && veg_wind.w > 0.5) {
		float ph = dot(v, vec3(3.7, 2.9, 3.3));
		off += vec3(sin(t * 7.3 + ph), sin(t * 8.9 + ph * 1.3), sin(t * 6.7 + ph * 0.7)) * (wind_flutter * s * max(bw, h));
	}
	// keep the plant's height about the same while it leans
	off.y -= dot(off.xz, off.xz) * 0.5 / max(v.y, 0.5);
	return off;
}
