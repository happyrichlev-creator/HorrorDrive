shader_type spatial;
// Metals, rubber, concrete, plaster, shingles and glaze: two tones, a paint sample and fine grain.
#include "station_common.gdshaderinc"
uniform vec3 dark_color;
uniform vec3 light_color;
uniform vec4 tone = vec4(0.4, 1.0, 0.38, 0.99);
uniform vec3 win_lo;
uniform vec3 win_hi;
uniform vec3 swatch_scale = vec3(0.92);
uniform float swatch_mix = 0.25;
uniform float metal = 0.0;
uniform vec2 rough = vec2(0.5, 0.24);
uniform vec3 relief = vec3(1.0, 0.22, 0.0001);

void vertex() {
	READ_PART;
}

void fragment() {
	vec3 p = part_pos + part_random * vec3(15.8, 24.3, 18.7);
	float medium = noise(p, 4.0);
	float detail = noise(p, 46.0);
	float fine = noise(p, 315.0);
	vec3 col = mix(dark_color, light_color, ramp(medium * tone.x + detail * tone.y, tone.z, tone.w));
	ALBEDO = mix(col, swatch(p, medium, swatch_scale, win_lo, win_hi), swatch_mix);
	ROUGHNESS = clamp(rough.x + rough.y * detail, 0.0, 1.0);
	METALLIC = metal;
	NORMAL = bump(NORMAL, VERTEX, (fine * relief.x + detail * relief.y) * relief.z);
}
