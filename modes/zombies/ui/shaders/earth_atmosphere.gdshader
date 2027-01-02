shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, unshaded;

// Razor-thin orbital atmospheric limb scattering around the shattered Earth globe.
// Completely transparent across the planet center so continents & lava rifts stay razor-sharp!
uniform vec4 rim_inner_color : source_color = vec4(0.18, 0.45, 0.92, 1.0);
uniform vec4 rim_ember_color : source_color = vec4(1.0, 0.34, 0.06, 1.0);
uniform float rim_power = 4.2;
uniform float intensity = 1.35;

void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	float fresnel = pow(clamp(1.0 - max(dot(n, v), 0.0), 0.0, 1.0), rim_power);
	// Warm volcanic glow on the sun/crater side (-X/+Y), cool deep-space blue on the shadow limb (+X/-Y).
	float warm_side = smoothstep(-0.35, 0.55, -n.x * 0.75 + n.y * 0.35);
	vec3 col = mix(rim_inner_color.rgb, rim_ember_color.rgb, warm_side);
	ALBEDO = col * intensity;
	ALPHA = clamp(fresnel * 0.92, 0.0, 1.0);
}
