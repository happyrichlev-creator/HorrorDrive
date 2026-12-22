// Falling leaves around the camera (scripts/falling_leaves.gd). Leaves spawn in a box above the emitter, drift with
// the global wind (veg_wind.gdshaderinc), tumble and sway while they fall, settle flat on the ground plane under the
// camera and fade out at the end of their life. CUSTOM: x = atlas cell, y = phase, z = landed (0/1), w = age (s).
shader_type particles;
render_mode disable_force, disable_velocity;

global uniform vec4 veg_wind;

uniform vec3 extents = vec3(16.0, 3.5, 16.0);
/** Chance of each atlas cell: birch, broadleaf, autumn, pine needles (any scale). */
uniform vec4 species = vec4(1.0, 1.0, 1.0, 1.0);
/** Ground plane under the camera: xyz = normal, w = d (dot(n, p) = d). */
uniform vec4 ground = vec4(0.0, 1.0, 0.0, -10000.0);
uniform float fall_speed = 1.15;
uniform float size = 0.18;

float hash(uint n) {
	n = (n << 13u) ^ n;
	n = n * (n * n * 15731u + 789221u) + 1376312589u;
	return float(n & 0x7fffffffu) / float(0x7fffffff);
}

mat3 rot(vec3 axis, float a) {
	axis = normalize(axis);
	float s = sin(a);
	float c = cos(a);
	float o = 1.0 - c;
	return mat3(vec3(o * axis.x * axis.x + c, o * axis.x * axis.y + axis.z * s, o * axis.z * axis.x - axis.y * s),
		vec3(o * axis.x * axis.y - axis.z * s, o * axis.y * axis.y + c, o * axis.y * axis.z + axis.x * s),
		vec3(o * axis.z * axis.x + axis.y * s, o * axis.y * axis.z - axis.x * s, o * axis.z * axis.z + c));
}

void start() {
	uint seed = NUMBER * 7919u + RANDOM_SEED * 104729u;
	vec3 r = vec3(hash(seed), hash(seed + 1u), hash(seed + 2u));
	vec3 p = EMISSION_TRANSFORM[3].xyz + vec3((r.x * 2.0 - 1.0) * extents.x, (r.y * 2.0 - 1.0) * extents.y, (r.z * 2.0 - 1.0) * extents.z);
	TRANSFORM = mat4(1.0);
	TRANSFORM[3].xyz = p;
	// atlas cell by the species mix around the camera
	float total = species.x + species.y + species.z + species.w;
	float pick = hash(seed + 3u) * max(total, 1e-4);
	float cell = pick < species.x ? 0.0 : (pick < species.x + species.y ? 1.0 : (pick < species.x + species.y + species.z ? 2.0 : 3.0));
	CUSTOM = vec4(cell, hash(seed + 4u) * 6.283, 0.0, 0.0);
	VELOCITY = vec3(0.0);
}

void process() {
	CUSTOM.w += DELTA;
	float t = CUSTOM.w;
	float ph = CUSTOM.y;
	vec3 p = TRANSFORM[3].xyz;
	float sc = size * (0.75 + 0.5 * fract(ph * 3.7)) * (CUSTOM.x > 2.5 ? 1.25 : 1.0);
	mat3 b;
	if (CUSTOM.z < 0.5) {
		vec3 wind = vec3(veg_wind.x, 0.0, veg_wind.y) * veg_wind.z;
		// sway: leaves glide side to side and slow down at the ends of each swing
		float sw = sin(t * 1.6 + ph);
		vec3 v = wind * (0.9 + 0.6 * sin(t * 0.7 + ph * 2.0))
			+ vec3(sw * 0.9, -fall_speed * (0.75 + 0.35 * abs(cos(t * 1.6 + ph))), cos(t * 1.3 + ph) * 0.7);
		if (CUSTOM.x > 2.5) {
			v.y *= 1.6;     // needle bundles drop faster
		}
		p += v * DELTA;
		b = rot(vec3(sin(ph), 0.6, cos(ph)), t * (2.0 + fract(ph) * 2.5) + ph) * rot(vec3(1.0, 0.0, 0.0), sw * 0.9);
		if (dot(ground.xyz, p) < ground.w + 0.015) {
			CUSTOM.z = 1.0;
			p += ground.xyz * (ground.w + 0.015 - dot(ground.xyz, p));
		}
	} else {
		// on the ground: flat, turned by its phase
		b = rot(vec3(0.0, 1.0, 0.0), ph * 3.0) * mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, 0.0, -1.0), vec3(0.0, 1.0, 0.0));
	}
	TRANSFORM = mat4(vec4(b[0] * sc, 0.0), vec4(b[1] * sc, 0.0), vec4(b[2] * sc, 0.0), vec4(p, 1.0));
	COLOR = vec4(1.0, 1.0, 1.0, smoothstep(0.0, 0.6, t) * (1.0 - smoothstep(LIFETIME - 2.0, LIFETIME, t)));
	// fallen far below the camera's ground (off a slope or down a bank): gone
	if (dot(ground.xyz, p) < ground.w - 6.0) {
		ACTIVE = false;
	}
}
