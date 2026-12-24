shader_type spatial;
// Painted steel and painted concrete: chipped edges, rust, runs of rain.
#include "station_common.gdshaderinc"
uniform vec3 base_color;
uniform vec3 shade_color;
uniform vec3 win_lo;
uniform vec3 win_hi;
uniform float swatch_mix = 0.17;
uniform float wear = 0.1;
uniform float edge_width = 0.015;
uniform float foot = 0.0;
uniform float streak = 0.0;
uniform float stone = 0.0;
uniform float bolts = 0.0;

void vertex() {
	READ_PART;
}

void fragment() {
	vec3 p = part_pos + part_random * vec3(15.8, 24.3, 18.7);
	float medium = noise(p, 4.0);
	float detail = noise(p, 46.0);
	float fine = noise(p, 315.0);
	vec3 paint = mix(base_color, shade_color, ramp(medium + detail * 0.35, 0.34, 0.97));
	paint = mix(paint, swatch(p, medium, vec3(0.57, 0.57, 0.53), win_lo, win_hi), swatch_mix);
	paint = mix(paint, paint * mix(vec3(0.292, 0.275, 0.25), vec3(1.0, 0.991, 0.939), fine), 0.17);
	float field = detail * 0.55 + medium * 0.24 + fine * 0.21 + (noise(p, 113.0) - 0.5) * 0.355;
	if (bolts > 0.5) {
		float dx = abs(part_pos.x) - 0.345 + (detail - 0.5) * 0.021;
		float dy = part_pos.z;
		float below = max(ramp(dy, 0.265, 0.445) * ramp(dy, 0.475, 0.455), ramp(dy, 0.132, 0.115));
		float drip = below * ramp(abs(dx), 0.019, 0.001);
		paint = mix(paint, vec3(0.250, 0.082, 0.025), drip * 0.62);
		field += drip * 0.125;
	}
	float score = field + edges(edge_width) * 0.204 + foot * ramp(part_height, 0.22, 0.0);
	float chips = ramp(score, 0.84 - wear, 0.885 - wear);
	float under = ramp(score, 0.818 - wear, 0.851 - wear);
	vec3 exposed;
	float metal = 0.0;
	if (stone < 0.5) {
		if (wear > 0.14)
			under = max(under, ramp(noise(p, 90.0), 0.67, 0.762) * ramp(medium, 0.445, 0.611));
		vec3 rust = mix(vec3(0.060, 0.027, 0.017), vec3(0.429, 0.127, 0.028), ramp(detail + fine * 0.4, 0.53, 0.91));
		vec3 bare = mix(vec3(0.067, 0.058, 0.053), vec3(0.371, 0.323, 0.242), ramp(fine, 0.27, 0.68));
		exposed = mix(bare, rust, ramp(medium, 0.38, 0.59));
		if (streak > 0.0) {
			float line = ramp(noise(p * vec3(1.0, 1.0, 0.061), 96.0), 0.581, 0.721) * ramp(medium, 0.395, 0.591);
			paint = mix(paint, vec3(0.223, 0.053, 0.016), streak * line);
		}
		paint = mix(paint, vec3(0.133, 0.055, 0.026), under * 0.69);
		metal = 0.025 + chips * 0.38;
	} else {
		exposed = mix(vec3(0.120, 0.100, 0.084), vec3(0.497, 0.434, 0.347), ramp(fine, 0.31, 0.69));
	}
	ALBEDO = mix(paint, exposed, chips);
	ROUGHNESS = 0.32 + detail * 0.26 + chips * 0.27;
	METALLIC = metal;
	NORMAL = bump(NORMAL, VERTEX, (fine * 0.18 - chips * 0.85) * 0.33 * 0.0016);
}
