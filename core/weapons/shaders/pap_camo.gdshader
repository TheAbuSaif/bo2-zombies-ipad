shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

// Authentic Call of Duty: Black Ops 2 Pack-a-Punch etching & pulsing cyber-circuit camo.
uniform vec4 circuit_color : source_color = vec4(0.14, 0.82, 1.0, 1.0);
uniform vec4 ember_color : source_color = vec4(1.0, 0.46, 0.08, 1.0);
uniform vec4 metal_base : source_color = vec4(0.08, 0.10, 0.13, 1.0);
uniform float scroll_speed = 0.48;
uniform float line_density = 14.0;
uniform float overlay_alpha = 0.62;
uniform float emission_strength = 2.4;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 uv = UV * line_density;
	vec2 cell = floor(uv);
	vec2 f = fract(uv) - 0.5;
	float h = hash21(cell);

	// Etched circuit-trace geometric linework (BO2 TranZit/Town PaP aesthetic).
	float d = (h > 0.5) ? abs(f.x + f.y) : abs(f.x - f.y);
	float trace = smoothstep(0.11, 0.03, abs(d - 0.25));
	float node_dot = smoothstep(0.12, 0.05, length(f)) * step(0.62, h);

	// Sweeping plasma wave pulses running down the barrel & receiver.
	float pulse1 = pow(0.5 + 0.5 * sin(UV.x * 9.0 + UV.y * 5.0 - TIME * 3.6), 3.0);
	float pulse2 = pow(0.5 + 0.5 * sin((UV.x - UV.y) * 12.0 + TIME * 2.4), 4.0);
	float pattern = clamp(trace * 0.9 + node_dot * 1.1, 0.0, 1.0);

	vec3 glow_tint = mix(circuit_color.rgb, ember_color.rgb, clamp(pulse2 * 0.85, 0.0, 1.0));
	float energy = pattern * (0.45 + pulse1 * 1.15) + pulse2 * 0.28;

	ALBEDO = mix(metal_base.rgb, glow_tint * 0.72, pattern);
	METALLIC = 0.92;
	ROUGHNESS = mix(0.24, 0.12, pattern);
	EMISSION = glow_tint * energy * emission_strength;
	ALPHA = clamp(overlay_alpha * (0.48 + pattern * 0.52), 0.0, 0.88);
}
