shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

uniform sampler2D fire_tex : source_color, filter_linear;
uniform vec4 tint_color : source_color = vec4(1.0, 0.62, 0.18, 1.0);
uniform float hdr_energy = 3.2;
uniform float sway_speed = 6.5;

void vertex() {
	// Y-axis billboard facing camera horizontally.
	vec3 world_origin = MODEL_MATRIX[3].xyz;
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

void fragment() {
	float phase = TIME * sway_speed + MODEL_MATRIX[3].x * 1.7 + MODEL_MATRIX[3].z * 2.3;
	vec2 uv = UV;
	float lift = 1.0 - uv.y;
	uv.x += sin(phase + lift * 6.0) * 0.065 * lift;
	vec4 tex = texture(fire_tex, clamp(uv, vec2(0.01), vec2(0.99)));
	float flicker = 0.80 + 0.20 * sin(phase * 1.9);
	ALBEDO = tex.rgb * tint_color.rgb * hdr_energy * flicker;
	ALPHA = tex.a * tint_color.a;
}
