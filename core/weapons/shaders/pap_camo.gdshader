shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform vec4 color_a : source_color = vec4(0.12, 0.78, 1.0, 1.0);
uniform vec4 color_b : source_color = vec4(1.0, 0.56, 0.14, 1.0);
uniform float scroll_speed = 0.42;
uniform float line_density = 18.0;
uniform float overlay_alpha = 0.42;
uniform float emission_strength = 1.65;

void fragment() {
	vec2 uv = UV * line_density;
	uv.x += TIME * scroll_speed;
	uv.y += TIME * (scroll_speed * 0.65);

	vec2 grid = abs(fract(uv - 0.5) - 0.5) / max(fwidth(uv), vec2(0.02));
	float line = 1.0 - min(min(grid.x, grid.y), 1.0);

	float wave = 0.5 + 0.5 * sin(UV.x * 10.0 - TIME * 2.8 + UV.y * 8.0);
	float diag = smoothstep(0.68, 0.96, sin((UV.x + UV.y) * 14.0 - TIME * 3.4));
	vec3 tint = mix(color_a.rgb, color_b.rgb, wave);
	float energy = clamp(line * 0.85 + diag * 0.55, 0.0, 1.0);

	ALBEDO = tint * 0.6;
	METALLIC = 0.85;
	ROUGHNESS = 0.22;
	EMISSION = tint * (energy * emission_strength + 0.18);
	ALPHA = clamp((energy * 0.75 + 0.25) * overlay_alpha, 0.0, 0.85);
}
