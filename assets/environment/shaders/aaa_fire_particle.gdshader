shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

uniform float flame_speed = 2.6;
uniform float intensity = 3.2;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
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
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		v += amp * noise(p);
		p *= 2.04;
		amp *= 0.5;
	}
	return v;
}

varying float v_seed;

void vertex() {
	v_seed = fract(sin(float(INSTANCE_ID) * 12.9898) * 43.7585);
	// Spherical camera-facing billboard preserving per-particle scale and Z-rotation.
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	float ang = INSTANCE_CUSTOM.x;
	float c = cos(ang);
	float s = sin(ang);
	vec3 cam_r = INV_VIEW_MATRIX[0].xyz;
	vec3 cam_u = INV_VIEW_MATRIX[1].xyz;
	vec3 cam_f = INV_VIEW_MATRIX[2].xyz;
	vec3 rot_r = cam_r * c + cam_u * s;
	vec3 rot_u = -cam_r * s + cam_u * c;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		vec4(rot_r * sx, 0.0),
		vec4(rot_u * sy, 0.0),
		vec4(cam_f, 0.0),
		MODEL_MATRIX[3]
	);
}

void fragment() {
	// Teardrop flame envelope with upward-scrolling multi-octave FBM turbulence.
	float seed = v_seed * 17.3;
	float t = TIME * flame_speed + seed;
	vec2 uv = UV;
	float h = 1.0 - uv.y; // 0 = base, 1 = tip

	vec2 n_uv = vec2(uv.x * 3.2 + seed, h * 3.6 - t);
	float turb = fbm(n_uv);
	float turb2 = fbm(n_uv * 1.9 + vec2(3.1, -t * 0.65));

	// Tapered soft flame silhouette (wider near base, wispy licking tip)
	float half_w = mix(0.42, 0.06, pow(h, 0.85));
	float dx = (uv.x - 0.5) + (turb - 0.5) * mix(0.10, 0.34, h);
	float radial = 1.0 - smoothstep(half_w * 0.25, half_w, abs(dx));
	float vertical = smoothstep(0.0, 0.14, h) * (1.0 - smoothstep(0.58, 0.98, h));

	float shape = radial * vertical;
	float erode = smoothstep(0.18, 0.78, shape * 1.35 + turb * 0.45 + turb2 * 0.22 - (1.0 - COLOR.a) * 0.75);
	float alpha = erode * COLOR.a;

	// Blackbody heat ramp: white-hot core -> molten orange -> deep crimson tips
	float heat = clamp(erode * (1.0 - h * 0.68) + (1.0 - h) * 0.28, 0.0, 1.0);
	vec3 col_crimson = vec3(0.65, 0.06, 0.01);
	vec3 col_orange = vec3(1.0, 0.36, 0.03) * 2.5;
	vec3 col_white = vec3(1.0, 0.96, 0.72) * 3.6;
	vec3 final_col = mix(col_crimson, col_orange, smoothstep(0.08, 0.52, heat));
	final_col = mix(final_col, col_white, smoothstep(0.58, 0.95, heat));

	ALBEDO = final_col * (intensity / 2.6);
	ALPHA = clamp(alpha, 0.0, 1.0);
}
