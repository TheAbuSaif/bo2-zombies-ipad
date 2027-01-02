shader_type sky;

// Deep-space BO2 Zombies orbital lobby backdrop with crisp twinkling starfield
// and a faint moody volcanic-amber / midnight-indigo cosmic nebula wash.
float hash31(vec3 p) {
	p = fract(p * vec3(443.897, 441.423, 437.195));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}

float star_layer(vec3 dir, float scale, float threshold) {
	vec3 p = dir * scale;
	vec3 id = floor(p);
	vec3 f = fract(p) - 0.5;
	float h = hash31(id);
	if (h < threshold) {
		return 0.0;
	}
	vec3 jitter = vec3(hash31(id + 1.1), hash31(id + 2.3), hash31(id + 3.7)) - 0.5;
	float d = length(f - jitter * 0.45);
	float twinkle = 0.72 + 0.28 * sin(TIME * (1.2 + fract(h * 17.0) * 3.0) + h * 62.0);
	return smoothstep(0.11, 0.015, d) * twinkle * ((h - threshold) / (1.0 - threshold));
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	// Very dark obsidian deep space with subtle cosmic dust band
	float band = exp(-abs(dir.y * 2.4 + dir.x * 0.7) * 2.2);
	vec3 base_col = vec3(0.005, 0.006, 0.011);
	base_col += vec3(0.022, 0.010, 0.006) * band * smoothstep(-0.6, 0.5, -dir.x);
	base_col += vec3(0.006, 0.014, 0.032) * band * smoothstep(-0.5, 0.6, dir.x);

	float s1 = star_layer(dir, 95.0, 0.984);
	float s2 = star_layer(dir, 185.0, 0.990) * 0.65;
	vec3 star_tint = mix(vec3(0.82, 0.90, 1.0), vec3(1.0, 0.86, 0.70), hash31(floor(dir * 95.0) + 9.0));
	COLOR = base_col + star_tint * (s1 * 1.15 + s2 * 0.85);
}
