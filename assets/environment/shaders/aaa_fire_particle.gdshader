shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

// Photorealistic 4x4 animated fire flipbook (16 frames) with cross-frame interpolation,
// subtle liquid heat-ripple UV distortion, and ACES-safe blackbody emission (no white blowout!).
uniform sampler2D fire_flipbook : source_color, filter_linear_mipmap, repeat_disable;
uniform float anim_fps = 14.0;
uniform float hdr_boost = 1.85;
uniform float distortion_amp = 0.016;
uniform float opacity_scale = 0.92;

varying float v_seed;
varying float v_life;

void vertex() {
	v_seed = fract(sin(float(INSTANCE_ID) * 12.9898 + 0.5) * 43.7585);
	v_life = INSTANCE_CUSTOM.y;

	// Camera-facing billboard preserving per-particle scale and Z-rotation.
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

vec4 sample_cell(float cell_idx, vec2 local_uv) {
	float idx = mod(cell_idx, 16.0);
	float col = mod(idx, 4.0);
	float row = floor(idx / 4.0);
	// Slight inset inside each 256x256 cell prevents mip bleeding across frames.
	vec2 clamped = clamp(local_uv, vec2(0.015), vec2(0.985));
	vec2 atlas_uv = (vec2(col, row) + clamped) * 0.25;
	return texture(fire_flipbook, atlas_uv);
}

void fragment() {
	// Flip X randomly on half of particles for 32x visual variety!
	vec2 uv = UV;
	if (v_seed > 0.5) {
		uv.x = 1.0 - uv.x;
	}

	// Organic rising heat-shimmer distortion stronger near flame tips.
	float height_t = 1.0 - uv.y;
	float wave = sin(uv.y * 10.5 - TIME * 7.5 + v_seed * 25.0) * distortion_amp * height_t;
	uv.x = clamp(uv.x + wave, 0.01, 0.99);

	// Smoothly cross-fade between consecutive frames of the 16-frame flipbook.
	float f_total = TIME * anim_fps + v_seed * 16.0 + v_life * 10.0;
	float f0 = floor(f_total);
	float f1 = f0 + 1.0;
	float blend_t = smoothstep(0.0, 1.0, fract(f_total));

	vec4 s0 = sample_cell(f0, uv);
	vec4 s1 = sample_cell(f1, uv);
	vec4 tex = mix(s0, s1, blend_t);

	// Soft bottom grounding & upper fade so flames never show hard quad edges.
	float edge_fade = smoothstep(0.0, 0.08, uv.x) * smoothstep(1.0, 0.92, uv.x)
		* smoothstep(0.0, 0.08, uv.y) * smoothstep(1.0, 0.88, uv.y);

	// Deepen outer tips slightly toward crimson while keeping hot inner core incandescent amber-gold.
	float luma = max(tex.r, max(tex.g, tex.b));
	vec3 rich_col = tex.rgb;
	rich_col = mix(rich_col * vec3(1.15, 0.52, 0.18), rich_col * vec3(1.08, 0.92, 0.68), smoothstep(0.45, 0.92, luma));

	// Modulate subtle flame flicker without clipping to flat white under ACES.
	float flicker = 0.88 + 0.12 * sin(TIME * 11.0 + v_seed * 31.4);
	ALBEDO = rich_col * hdr_boost * flicker;
	ALPHA = clamp(tex.a * edge_fade * COLOR.a * opacity_scale, 0.0, 1.0);
}
