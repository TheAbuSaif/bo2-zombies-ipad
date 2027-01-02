shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// AAA Black Ops 2 / 3 Dynamic HDR Shattered Earth Shader (Metal / Mobile optimized):
// - 2048x1024 photorealistic night continents + Sobel topographic normal relief
// - Dynamic animated flowing/surging HDR molten magma fissures & Hanford WA caldera (blooms cleanly under ACES)
// - Procedural swirling high-altitude volcanic ash & storm clouds dynamically underlit by the glowing lava rifts
// - Specular ocean sheen vs. rugged matte continental basalt
uniform sampler2D earth_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D earth_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D earth_emission : source_color, filter_linear_mipmap, repeat_enable;

uniform float normal_depth = 1.65;
uniform float lava_hdr_energy = 4.6;
uniform float lava_flow_speed = 0.022;
uniform float cloud_opacity = 0.42;
uniform float cloud_speed = 0.0065;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = rot * p * 2.04 + vec2(17.1, 31.7);
		a *= 0.5;
	}
	return v;
}

void fragment() {
	vec2 uv = UV;
	vec3 alb = texture(earth_albedo, uv).rgb;
	vec3 nrm = texture(earth_normal, uv).rgb;
	vec3 em_tex = texture(earth_emission, uv).rgb;

	// Separate deep ocean from land continents for crisp space specular glints
	float em_luma = max(em_tex.r, max(em_tex.g, em_tex.b));
	float land_luma = dot(alb, vec3(0.299, 0.587, 0.114));
	float ocean_mask = smoothstep(0.095, 0.025, land_luma) * (1.0 - smoothstep(0.02, 0.12, em_luma));

	// Dynamic flowing & pulsing HDR molten convection inside the tectonic lava fissures!
	vec2 flow_uv1 = vec2(uv.x * 26.0 + TIME * lava_flow_speed, uv.y * 13.0 - TIME * lava_flow_speed * 0.65);
	vec2 flow_uv2 = vec2(uv.x * 52.0 - TIME * lava_flow_speed * 1.35, uv.y * 26.0 + TIME * lava_flow_speed * 0.9);
	float turb = fbm(flow_uv1) * 0.65 + vnoise(flow_uv2) * 0.35;
	float global_breath = 0.86 + 0.14 * sin(TIME * 1.65 + uv.x * 12.566);
	float surge = mix(0.62, 1.55, smoothstep(0.24, 0.82, turb)) * global_breath;

	// Shift hottest magma cores toward incandescent HDR white-gold while edges burn fiery crimson-orange
	vec3 hot_core = mix(em_tex, vec3(1.0, 0.86, 0.52), clamp(em_luma * turb * 0.72, 0.0, 0.78));
	vec3 lava_hdr = hot_core * lava_hdr_energy * surge;

	// Dynamic drifting high-altitude volcanic ash & storm clouds (wrap-safe spherical longitude UV)
	vec2 c_uv = vec2(fract(uv.x + TIME * cloud_speed), uv.y);
	float c1 = fbm(c_uv * vec2(12.0, 6.0) + vec2(0.0, TIME * 0.008));
	float c2 = fbm(c_uv * vec2(24.0, 12.0) - vec2(TIME * 0.015, 0.0));
	float cloud = smoothstep(0.46, 0.82, c1 * 0.72 + c2 * 0.28) * cloud_opacity;
	// Fade clouds softly near poles to prevent pinch artifacts
	float pole_fade = smoothstep(0.02, 0.12, uv.y) * smoothstep(0.98, 0.88, uv.y);
	cloud *= pole_fade;

	// Sample blurred neighborhood lava glow so drifting ash clouds ignite from underneath in fiery orange!
	vec3 under_glow = (
		texture(earth_emission, uv + vec2(0.006, 0.004)).rgb
		+ texture(earth_emission, uv + vec2(-0.006, -0.004)).rgb
		+ texture(earth_emission, uv + vec2(0.004, -0.006)).rgb
		+ texture(earth_emission, uv + vec2(-0.004, 0.006)).rgb
	) * 0.25;
	vec3 cloud_albedo = mix(vec3(0.24, 0.28, 0.36), vec3(0.55, 0.32, 0.22), clamp(length(under_glow) * 2.5, 0.0, 1.0));
	vec3 cloud_underlit = under_glow * cloud * 2.4;

	// Subtle cool orbital ocean tint + cloud blend
	vec3 base_col = mix(alb, alb * vec3(0.68, 0.84, 1.18) + vec3(0.008, 0.018, 0.036), ocean_mask);
	ALBEDO = mix(base_col, cloud_albedo, cloud * 0.72);
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = mix(normal_depth, 0.35, max(ocean_mask * 0.85, cloud));
	METALLIC = mix(0.06, 0.22, ocean_mask);
	ROUGHNESS = mix(0.84, 0.26, ocean_mask * (1.0 - cloud));
	EMISSION = lava_hdr * (1.0 - cloud * 0.32) + cloud_underlit;
}
