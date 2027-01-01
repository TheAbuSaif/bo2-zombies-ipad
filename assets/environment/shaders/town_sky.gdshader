shader_type sky;

uniform vec3 zenith_color : source_color = vec3(0.025, 0.020, 0.024);
uniform vec3 cloud_color : source_color = vec3(0.11, 0.055, 0.032);
uniform vec3 horizon_color : source_color = vec3(0.48, 0.14, 0.035);
uniform vec3 ember_glow : source_color = vec3(0.95, 0.32, 0.06);

float hash21(vec2 p) {
	p = fract(p * vec2(234.12, 567.89));
	p += dot(p, p + 34.56);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float up = clamp(d.y, 0.0, 1.0);
	float horiz = pow(1.0 - up, 3.2);

	vec2 cuv = d.xz / (up + 0.18) * 1.1 + vec2(TIME * 0.012, -TIME * 0.008);
	float smoke = noise2(cuv) * 0.6 + noise2(cuv * 2.3 + vec2(1.7, 3.2)) * 0.4;
	float embers = smoothstep(0.58, 0.92, smoke) * horiz;

	vec3 col = mix(zenith_color, cloud_color, smoke * (0.45 + 0.55 * horiz));
	col = mix(col, horizon_color, horiz * 0.92);
	col += ember_glow * embers * 0.85;

	// Darken beneath horizon
	float below = smoothstep(0.0, -0.18, d.y);
	col = mix(col, vec3(0.04, 0.02, 0.015), below);
	COLOR = col;
}
