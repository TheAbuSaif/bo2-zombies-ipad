shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

// Y-billboard photorealistic curb / burning-zombie flame lick sampling the 4x4 fire flipbook.
uniform sampler2D fire_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 tint_color : source_color = vec4(1.0, 0.88, 0.72, 0.94);
uniform float hdr_energy = 1.85;
uniform float sway_speed = 13.0;

varying float v_phase;

void vertex() {
	vec3 world_origin = MODEL_MATRIX[3].xyz;
	v_phase = fract(sin(dot(world_origin.xz, vec2(12.9898, 78.233))) * 43758.5453) * 16.0;
	vec3 to_cam = INV_VIEW_MATRIX[3].xyz - world_origin;
	to_cam.y = 0.0;
	if (length(to_cam) > 0.001) {
		vec3 z_axis = normalize(to_cam);
		vec3 x_axis = normalize(cross(vec3(0.0, 1.0, 0.0), z_axis));
		float sx = length(MODEL_MATRIX[0].xyz);
		float sy = length(MODEL_MATRIX[1].xyz);
		float sz = length(MODEL_MATRIX[2].xyz);
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
			vec4(x_axis * sx, 0.0),
			vec4(0.0, sy, 0.0, 0.0),
			vec4(z_axis * sz, 0.0),
			MODEL_MATRIX[3]
		);
	}
}

vec4 sample_fire_cell(float cell_idx, vec2 uv) {
	float idx = mod(cell_idx, 16.0);
	float col = mod(idx, 4.0);
	float row = floor(idx / 4.0);
	vec2 atlas_uv = (vec2(col, row) + clamp(uv, vec2(0.015), vec2(0.985))) * 0.25;
	return texture(fire_tex, atlas_uv);
}

void fragment() {
	vec2 uv = UV;
	float lift = 1.0 - uv.y;
	uv.x = clamp(uv.x + sin(TIME * 7.2 + v_phase + lift * 8.5) * 0.022 * lift, 0.01, 0.99);

	float f = TIME * sway_speed + v_phase;
	float f0 = floor(f);
	vec4 tex = mix(sample_fire_cell(f0, uv), sample_fire_cell(f0 + 1.0, uv), smoothstep(0.0, 1.0, fract(f)));

	float flicker = 0.88 + 0.12 * sin(TIME * 10.5 + v_phase * 2.1);
	ALBEDO = tex.rgb * tint_color.rgb * hdr_energy * flicker;
	ALPHA = clamp(tex.a * tint_color.a, 0.0, 1.0);
}
