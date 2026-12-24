// Shared by the Pine Ridge surface shaders: the station's paint, rust and wear recipes, worked out
// from object space so nothing needs a baked texture. Mesh data (see scripts/tools/build_pine_ridge.gd):
//   CUSTOM0.xyz  object space of the source part (z up), CUSTOM0.w height within the part 0..1
//   CUSTOM1.xy   position on the panel, CUSTOM1.zw half the panel's size (finds the worn edges)
//   COLOR.r      random number per part
uniform sampler3D noise_volume : repeat_enable, filter_linear_mipmap;
uniform sampler2D swatch_texture : source_color, repeat_enable, filter_linear_mipmap_anisotropic;

varying vec3 part_pos;
varying float part_height;
varying vec4 panel;
varying flat float part_random;

// The part data, handed over in vertex().
#define READ_PART part_pos = CUSTOM0.xyz; part_height = CUSTOM0.w; panel = CUSTOM1; part_random = COLOR.r

// Tilted off the axes, so a wall never lines up with the tiling of the volume.
const mat3 TILT = mat3(vec3(0.6124, 0.6124, -0.5), vec3(-0.0670, 0.6700, 0.7393), vec3(0.7877, -0.4193, 0.4513));

float noise(vec3 p, float scale) {
	return texture(noise_volume, TILT * p * (scale / 8.0)).r * 0.8 + 0.1;
}

float ramp(float v, float lo, float hi) {
	return clamp((v - lo) / (hi - lo), 0.0, 1.0);
}

// Worn towards the edges of the panel.
float edges(float width) {
	vec2 d = panel.zw - abs(panel.xy);
	return ramp(min(d.x, d.y), width, 0.0);
}

// Mirrored box projection of a paint sample.
vec3 swatch(vec3 p, float medium, vec3 scale, vec3 lo, vec3 hi) {
	vec3 n = abs(cross(dFdx(part_pos), dFdy(part_pos)));
	vec3 v = (p + medium * vec3(0.083, 0.076, 0.058)) * scale;
	vec3 q = abs(fract(v) - 0.5) * 2.0 * (hi - lo) + lo;
	vec2 uv = q.xy;
	vec2 du = dFdx(v.xy);
	vec2 dv = dFdy(v.xy);
	if (n.x > n.y && n.x > n.z) {
		uv = q.yz;
		du = dFdx(v.yz);
		dv = dFdy(v.yz);
	} else if (n.y > n.z) {
		uv = q.xz;
		du = dFdx(v.xz);
		dv = dFdy(v.xz);
	}
	return textureGrad(swatch_texture, uv, du, dv).rgb;
}

// Bump from a height in metres, faded out where it would only shimmer.
vec3 bump(vec3 n, vec3 pos, float h) {
	h *= 1.0 - smoothstep(2.0, 7.0, length(pos));
	vec3 dx = dFdx(pos);
	vec3 dy = dFdy(pos);
	vec3 r1 = cross(dy, n);
	vec3 r2 = cross(n, dx);
	float det = dot(dx, r1);
	vec3 g = sign(det) * (dFdx(h) * r1 + dFdy(h) * r2);
	return normalize(max(abs(det), 1e-12) * n - g);
}
