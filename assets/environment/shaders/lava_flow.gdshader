shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 crust_color : source_color = vec4(0.06, 0.04, 0.03, 1.0);
uniform vec4 magma_deep : source_color = vec4(0.95, 0.16, 0.02, 1.0);
uniform vec4 magma_hot : source_color = vec4(1.0, 0.72, 0.12, 1.0);
uniform float uv_scale = 0.28;
uniform float scroll_speed = 0.065;
uniform float emission_strength = 3.8;

varying vec3 world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 3; i++) {
		v += a * noise2(p);
		p *= 2.05;
		a *= 0.5;
	}
	return v;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = world_pos.xz * uv_scale;
	vec2 flow_a = uv + vec2(TIME * scroll_speed, TIME * scroll_speed * 0.45);
	vec2 flow_b = uv * 1.45 - vec2(TIME * scroll_speed * 0.65, -TIME * scroll_speed * 0.35);

	float n1 = fbm(flow_a);
	float n2 = fbm(flow_b + vec2(n1 * 1.25, -n1 * 0.9));
	float vein = abs(n2 - 0.5) * 2.0;
	float crack = 1.0 - smoothstep(0.05, 0.36, vein);
	float pulse = 0.88 + 0.12 * sin(TIME * 2.4 + n1 * 6.0);
	float hot = smoothstep(0.45, 0.95, crack) * pulse;

	vec3 magma_col = mix(magma_deep.rgb, magma_hot.rgb, hot);
	ALBEDO = mix(crust_color.rgb, magma_col * 0.25, crack);
	ROUGHNESS = mix(0.92, 0.35, crack);
	METALLIC = 0.0;
	EMISSION = magma_col * (crack * emission_strength * pulse);
}
