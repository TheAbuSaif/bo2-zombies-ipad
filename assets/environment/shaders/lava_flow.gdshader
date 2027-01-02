shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

// AAA Black Ops 2 Town volcanic basalt & boiling magma floor shader:
// - Seamless 1024x1024 PBR obsidian crust + high-relief normal map + glowing magma fissure veins
// - Dual-layer slow crust drift + opposing hot sub-crust magma convection surge
// - Organic jagged rock-fracture perimeter dissolution (zero rectangular or circular box edges!)
uniform sampler2D lava_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D lava_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D lava_mask : filter_linear_mipmap, repeat_enable; // R=heat, G=incandescent_core, B=crust_height

uniform vec4 crust_tint : source_color = vec4(0.55, 0.50, 0.48, 1.0);
uniform vec4 magma_deep : source_color = vec4(0.88, 0.08, 0.01, 1.0);
uniform vec4 magma_mid : source_color = vec4(1.0, 0.34, 0.03, 1.0);
uniform vec4 magma_hot : source_color = vec4(1.0, 0.84, 0.24, 1.0);

uniform float uv_scale = 0.24;
uniform float crust_drift = 0.010;
uniform float magma_flow = 0.052;
uniform float normal_strength = 1.65;
uniform float emission_strength = 2.75;
uniform float edge_softness = 0.26;

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 w_uv = v_world_pos.xz * uv_scale;

	// Layer 1: heavy cooled obsidian/basalt crust plates drifting imperceptibly slowly.
	vec2 crust_uv = w_uv + vec2(TIME * crust_drift, TIME * crust_drift * 0.45);
	// Subtle heat-wave ripple warping only the glowing fissures.
	float wobble_x = sin(w_uv.y * 5.2 + TIME * 1.65) * 0.014;
	float wobble_y = cos(w_uv.x * 4.8 - TIME * 1.40) * 0.014;

	vec3 alb_base = texture(lava_albedo, crust_uv).rgb;
	vec3 msk_base = texture(lava_mask, crust_uv).rgb; // R=heat, G=core, B=height
	vec3 nrm_base = texture(lava_normal, crust_uv).rgb;

	// Layer 2: opposing deeper boiling magma current seen through the fractured fissures!
	vec2 flow_uv = w_uv * 1.38 + vec2(-TIME * magma_flow + wobble_x, TIME * magma_flow * 0.62 + wobble_y);
	vec3 msk_flow = texture(lava_mask, flow_uv).rgb;

	// Secondary fine basalt micro-detail & secondary pulse wave across the street pit.
	vec2 detail_uv = w_uv * 2.15 + vec2(TIME * 0.018, -TIME * 0.014);
	float msk_detail = texture(lava_mask, detail_uv).r;

	// Organic jagged fracture dissolution along UV perimeter so lava melts seamlessly into Town asphalt!
	vec2 d_edge = min(UV, vec2(1.0) - UV);
	float min_edge = min(d_edge.x, d_edge.y);
	// Perturb perimeter cleanly with multi-scale basalt crust height so edges follow jagged rock cracks!
	float jagged = (msk_base.b * 0.58 + msk_flow.b * 0.42) - 0.38;
	float edge_mask = smoothstep(0.01, edge_softness, min_edge + jagged * edge_softness * 0.92);

	// Outer scorched cooling border: magma cools into dark crimson hairline embers near perimeter!
	float edge_cool = smoothstep(0.02, edge_softness * 1.25, min_edge + jagged * edge_softness * 0.65);

	// Combine primary crust cracks with live scrolling under-crust convection surges.
	float surge = 0.68 + 0.32 * sin(TIME * 1.9 + msk_flow.r * 5.2 + w_uv.x * 1.7 - w_uv.y * 1.3);
	float heat = clamp(msk_base.r * (0.78 + msk_flow.r * 0.62) + msk_base.r * msk_detail * 0.25, 0.0, 1.0);
	heat *= mix(0.28, 1.0, edge_cool);

	// Narrow incandescent hot fissure centers (prevents flat yellow blowout!).
	float hot_core = clamp(msk_base.g * (0.72 + msk_flow.r * 0.55) * surge, 0.0, 1.0) * edge_cool;

	// Physically calibrated blackbody volcanic magma ramp: dark basalt -> blood red -> fiery orange -> hot gold core.
	vec3 magma_col = mix(magma_deep.rgb, magma_mid.rgb, smoothstep(0.12, 0.58, heat));
	magma_col = mix(magma_col, magma_hot.rgb, smoothstep(0.32, 0.88, hot_core));

	// Cooled rocky basalt plates stay dark charred charcoal-obsidian and react to dynamic lights/muzzle flashes!
	vec3 basalt_col = alb_base * crust_tint.rgb * (1.0 - heat * 0.85);
	ALBEDO = mix(basalt_col, magma_col * 0.22, smoothstep(0.15, 0.75, heat));
	NORMAL_MAP = nrm_base;
	NORMAL_MAP_DEPTH = normal_strength * (1.0 - hot_core * 0.65);
	ROUGHNESS = mix(0.94, 0.24, smoothstep(0.20, 0.80, heat));
	METALLIC = 0.04;

	float glow_factor = smoothstep(0.08, 0.92, heat) * (0.65 + hot_core * 0.85) * surge;
	EMISSION = magma_col * glow_factor * emission_strength;
	ALPHA = clamp(edge_mask, 0.0, 1.0);
}
