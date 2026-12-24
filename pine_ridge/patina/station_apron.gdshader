shader_type spatial;
// The forecourt: one unique 26 x 16 m map that runs out into plain asphalt past its edges,
// so the approaches around it carry on in the same surface. Mapped from the station's origin.
uniform sampler3D noise_volume : repeat_enable, filter_linear_mipmap;
uniform sampler2D apron_texture : source_color, repeat_disable, filter_linear_mipmap_anisotropic;
uniform vec3 origin = vec3(413.0, 20.66, -999.2);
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
	vec2 uv = vec2(ground.x / 26.0 + 0.5, 0.5 - ground.y / 16.0);
	float grit = noise(ground, 165.0);
	float patch_noise = noise(ground, 0.53);
	float haze = noise(ground, 5.0);
	vec2 d = abs(ground);
	float fade = max(ramp(d.x, 11.95, 12.95), ramp(d.y, 7.18, 7.99));
	vec3 plain = mix(vec3(0.044, 0.040, 0.037), vec3(0.127, 0.120, 0.112), ramp(patch_noise + haze * 0.49 + (noise(ground, 34.0) - 0.5) * 0.9, 0.41, 1.08));
	vec3 col = mix(texture(apron_texture, uv).rgb, plain, fade);
	ALBEDO = mix(col, col * mix(vec3(0.076, 0.073, 0.067), vec3(1.0), ramp(grit, 0.29, 0.69)), 0.31);
	ROUGHNESS = clamp(0.52 + grit * 0.49, 0.0, 1.0);
	float h = grit * 0.48 * 0.0045 * (1.0 - smoothstep(1.5, 6.0, length(VERTEX)));
	vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec3 r1 = cross(dy, NORMAL);
	vec3 r2 = cross(NORMAL, dx);
	float det = dot(dx, r1);
	NORMAL = normalize(max(abs(det), 1e-12) * NORMAL - sign(det) * (dFdx(h) * r1 + dFdy(h) * r2));
}
