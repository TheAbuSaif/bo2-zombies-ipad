shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

uniform float smoke_speed = 0.75;
uniform float max_opacity = 0.48;

float hash21(vec2 p) {
	p = fract(p * vec2(234.17, 789.31));
	p += dot(p, p + 31.7);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 3; i++) {
		v += amp * noise(p);
		p *= 2.05;
		amp *= 0.5;
	}
	return v;
}

varying float v_seed;

void vertex() {
	v_seed = fract(sin(float(INSTANCE_ID) * 78.233) * 19.19);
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
	float seed = v_seed * 13.7;
	vec2 centered = UV - vec2(0.5);
	float dist = length(centered);
	float radial = 1.0 - smoothstep(0.14, 0.49, dist);

	float n = fbm(UV * 3.4 + vec2(seed, -TIME * smoke_speed));
	float puff = radial * smoothstep(0.18, 0.76, n + 0.25);

	// Warm underglow from flames/lava below the lower half of the smoke plume
	float underglow = clamp(UV.y * 0.9 - (1.0 - COLOR.a) * 0.5, 0.0, 1.0) * smoothstep(0.25, 0.85, puff);
	vec3 col_soot = vec3(0.06, 0.05, 0.05);
	vec3 col_warm = vec3(0.42, 0.16, 0.05);
	ALBEDO = mix(col_soot, col_warm, underglow * 0.85);
	ALPHA = clamp(puff * COLOR.a * max_opacity, 0.0, 1.0);
}
