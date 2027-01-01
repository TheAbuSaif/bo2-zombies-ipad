shader_type canvas_item;
// Authentic BO2 Town Lava Screen FX:
// Rising heat-haze UV shimmer, warm multi-tap blur, and glowing molten orange/red
// fiery perimeter distortion when standing on or crossing lava fissures.
// Zero cost when ColorRect.visible = false (intensity <= 0.001).

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
uniform float intensity : hint_range(0.0, 1.0) = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 centered = uv - vec2(0.5);
	float dist = length(centered * vec2(1.18, 1.0));
	float edge = smoothstep(0.18, 0.78, dist);

	// Animated rising volcanic heat-haze distortion.
	float t = TIME;
	float n1 = vnoise(vec2(uv.x * 11.0, uv.y * 8.0 - t * 2.6));
	float n2 = vnoise(vec2(uv.x * 23.0 + 4.1, uv.y * 17.0 - t * 4.4));
	float wave_x = (n1 - 0.5) * 0.018 + sin(uv.y * 28.0 - t * 7.5) * 0.004;
	float wave_y = (n2 - 0.5) * 0.015;
	vec2 heat_uv = clamp(uv + vec2(wave_x, wave_y) * intensity * (0.45 + edge * 0.9), vec2(0.002), vec2(0.998));

	// Fast 5-tap blur (stronger near edges, subtle soft haze at center like BO2 lava!).
	float blur_r = (0.0032 + edge * 0.0052) * intensity;
	vec3 col = texture(screen_texture, heat_uv).rgb * 0.36;
	col += texture(screen_texture, heat_uv + vec2(blur_r, blur_r * 0.7)).rgb * 0.16;
	col += texture(screen_texture, heat_uv + vec2(-blur_r, blur_r * 0.7)).rgb * 0.16;
	col += texture(screen_texture, heat_uv + vec2(blur_r, -blur_r * 0.7)).rgb * 0.16;
	col += texture(screen_texture, heat_uv + vec2(-blur_r, -blur_r * 0.7)).rgb * 0.16;

	// Fiery BO2 orange/red volcanic screen wash + scorching ember-flicker rim.
	float flicker = 0.85 + 0.15 * sin(t * 15.0 + n1 * 6.0);
	vec3 lava_tint = mix(vec3(1.0, 0.38, 0.06), vec3(0.92, 0.10, 0.02), edge);
	float wash = intensity * (0.19 + edge * 0.44) * flicker;
	vec3 tinted = mix(col, col * vec3(1.22, 0.72, 0.42) + lava_tint * 0.58, clamp(wash, 0.0, 0.82));

	// Subtle glowing volcanic embers licking up from bottom edge.
	float ember_band = smoothstep(0.55, 1.0, uv.y) * smoothstep(0.62, 0.92, n2) * intensity;
	tinted += vec3(1.0, 0.44, 0.08) * ember_band * 0.65;

	COLOR = vec4(tinted, clamp(intensity * 1.15, 0.0, 1.0));
}
