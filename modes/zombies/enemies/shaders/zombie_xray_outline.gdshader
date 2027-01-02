shader_type spatial;
render_mode unshaded, depth_test_disabled, cull_back, blend_add;

// Through-walls pulsing X-ray Fresnel silhouette for remaining end-of-round zombies.
// Lets the player locate stragglers anywhere on the map without obscuring them up close.
uniform vec4 rim_color_a : source_color = vec4(1.0, 0.22, 0.06, 1.0);
uniform vec4 rim_color_b : source_color = vec4(1.0, 0.68, 0.14, 1.0);
uniform float rim_power = 2.1;
uniform float pulse_speed = 3.6;
uniform float intensity = 1.75;

void fragment() {
	float ndotv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, rim_power);
	float pulse = 0.72 + 0.28 * sin(TIME * pulse_speed);
	vec3 col = mix(rim_color_a.rgb, rim_color_b.rgb, clamp(fresnel * 1.2, 0.0, 1.0));
	// Faint inner ghost fill + vivid rim outline so the zombie's exact silhouette reads through any wall.
	float alpha = clamp(0.14 + fresnel * 0.92, 0.0, 1.0) * pulse;
	ALBEDO = col * intensity * pulse;
	ALPHA = alpha;
}
