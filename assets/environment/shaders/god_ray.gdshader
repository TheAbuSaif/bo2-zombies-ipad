shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

uniform vec4 ray_color : source_color = vec4(1.0, 0.52, 0.16, 1.0);
uniform float opacity = 0.16;
uniform float rim_power = 1.8;

void fragment() {
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge = pow(clamp(ndv, 0.0, 1.0), rim_power);
	float vfade = smoothstep(0.0, 0.18, UV.y) * smoothstep(1.0, 0.05, UV.y);
	float flicker = 0.92 + 0.08 * sin(TIME * 2.1 + NODE_POSITION_WORLD.x);
	float alpha = edge * vfade * opacity * flicker;
	ALBEDO = ray_color.rgb * (1.25 * alpha);
	ALPHA = alpha;
}
