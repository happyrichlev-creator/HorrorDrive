shader_type sky;
// Equirectangular HDRI sky with an explicit azimuth convention so the DirectionalLight can match it.
// Azimuth phi = atan(x, -z): 0 = north (-Z), 90 = east (+X). Pixel column u = fract(phi/360 + 0.5 + rotation).

uniform sampler2D panorama : source_color, filter_linear, repeat_enable;
uniform float rotation = 0.0;
uniform float exposure = 1.0;
uniform float max_value = 64.0;        // clamp the sun disc so reflections and GI stay sane
uniform vec3 below_horizon : source_color = vec3(0.32, 0.36, 0.40);

void sky() {
	vec3 d = normalize(EYEDIR);
	float u = fract(atan(d.x, -d.z) / TAU + 0.5 + rotation);
	float v = acos(clamp(d.y, -1.0, 1.0)) / PI;
	vec3 c = textureLod(panorama, vec2(u, min(v, 0.499)), 0.0).rgb;
	// the "pure sky" HDRI has no ground: fade to a neutral haze below the horizon
	c = mix(c, below_horizon, smoothstep(0.0, -0.08, d.y));
	COLOR = min(c * exposure, vec3(max_value));
}
