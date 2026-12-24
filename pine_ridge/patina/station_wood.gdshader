shader_type spatial;
// Painted boards and trim, flaking along the grain and the edges.
#include "station_common.gdshaderinc"
uniform float horizontal = 0.0;
uniform float white = 0.0;

void vertex() {
	READ_PART;
}

void fragment() {
	vec3 p = part_pos + part_random * vec3(15.8, 24.3, 18.7);
	float medium = noise(p, 4.0);
	float detail = noise(p, 46.0);
	float fine = noise(p, 315.0);
	vec3 along = horizontal > 0.5 ? (vec3(panel.xy, 0.0) + part_random * vec3(13.0, 24.0, 16.0)) * vec3(0.71, 17.0, 1.0) : p * vec3(18.0, 18.0, 0.65);
	float grain = noise(along, 7.0);
	float k = ramp(grain, 0.29, 0.72);
	vec3 pigment;
	vec3 sample_color;
	if (white > 0.5) {
		pigment = mix(vec3(0.680, 0.565, 0.407), vec3(0.847, 0.761, 0.597), k);
		sample_color = swatch(p, medium, vec3(1.0, 1.0, 0.31), vec3(0.28, 0.28, 0.14), vec3(0.327, 0.327, 0.87));
	} else {
		pigment = mix(vec3(0.020, 0.047, 0.031), vec3(0.061, 0.105, 0.056), k);
		sample_color = swatch(p, medium, vec3(0.72, 0.72, 0.32), vec3(0.72, 0.72, 0.14), vec3(0.88, 0.88, 0.87));
	}
	float v = grain * 0.49 + medium * 0.25 + detail * 0.26 + edges(0.012) * 0.234;
	v += ramp(part_height, 0.22, 0.0) * (white > 0.5 && horizontal < 0.5 ? 0.129 : 0.012);
	vec3 paint = mix(pigment, sample_color, white > 0.5 ? 0.16 : 0.018);
	float chip = ramp(v, 0.664, 0.727);
	ALBEDO = mix(paint, mix(vec3(0.178, 0.120, 0.067), vec3(0.468, 0.328, 0.175), ramp(grain, 0.44, 0.73)), chip);
	ROUGHNESS = clamp(0.5 + detail * 0.35, 0.0, 1.0);
	NORMAL = bump(NORMAL, VERTEX, (grain + fine * 0.26 - chip * 0.53) * 0.35 * 0.0016);
}
