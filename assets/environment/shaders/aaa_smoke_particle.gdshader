shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

// Photorealistic 2x2 billowing volcanic smoke atlas with warm fiery under-lighting.
uniform sampler2D smoke_atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform float max_opacity = 0.44;
uniform float underglow_strength = 0.72;

varying float v_seed;
varying float v_life;

void vertex() {
	v_seed = fract(sin(float(INSTANCE_ID) * 78.233 + 1.3) * 19.19);
	v_life = INSTANCE_CUSTOM.y;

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
	float cell = floor(v_seed * 4.0);
	float col = mod(cell, 2.0);
	float row = floor(cell / 2.0);
	vec2 uv = UV;
	if (fract(v_seed * 7.3) > 0.5) {
		uv.x = 1.0 - uv.x;
	}
	vec2 atlas_uv = (vec2(col, row) + clamp(uv, vec2(0.015), vec2(0.985))) * 0.5;
	vec4 tex = texture(smoke_atlas, atlas_uv);

	// Soft circular edge guard ensures zero visible quad borders at any rotation.
	float rad = 1.0 - smoothstep(0.32, 0.50, length(UV - vec2(0.5)));
	float density = tex.a * rad;

	// Dark charcoal smoke body lit softly from underneath by the fire/lava glow!
	vec3 soot = tex.rgb * vec3(0.24, 0.21, 0.20);
	float belly = smoothstep(0.25, 0.85, UV.y) * (1.0 - smoothstep(0.15, 0.85, v_life));
	vec3 ember_bounce = vec3(0.75, 0.24, 0.05) * underglow_strength * belly * (0.45 + tex.r * 0.8);

	ALBEDO = soot + ember_bounce;
	ALPHA = clamp(density * COLOR.a * max_opacity, 0.0, 1.0);
}
