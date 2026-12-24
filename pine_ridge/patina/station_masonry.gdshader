shader_type spatial;
// Green painted block wall, worn down to the block low on the wall.
#include "station_common.gdshaderinc"

void vertex() {
	READ_PART;
}

void fragment() {
	vec3 p = part_pos + part_random * vec3(15.8, 24.3, 18.7);
	float medium = noise(p, 4.0);
	float detail = noise(p, 46.0);
	float fine = noise(p, 315.0);
	float loss = ramp(detail * 0.52 + medium * 0.31 + fine * 0.17 + ramp(part_height, 0.24, 0.0) * 0.107, 0.634, 0.707);
	vec3 paint = mix(vec3(0.034, 0.060, 0.034), vec3(0.082, 0.112, 0.058), ramp(medium + detail * 0.27, 0.33, 0.94));
	ALBEDO = mix(paint, mix(vec3(0.242, 0.198, 0.136), vec3(0.497, 0.440, 0.323), fine), loss);
	ROUGHNESS = 0.83;
	NORMAL = bump(NORMAL, VERTEX, (fine + detail) * 0.38 * 0.0024);
}
