shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// High-resolution volcanic basalt rock shader for sculpted orbital crust asteroids.
// Triplanar object-space projection prevents UV seams on any Sketchfab asteroid mesh
// and animates slowly breathing molten magma micro-veins deep inside the rock fractures.
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_emissive : source_color, filter_linear_mipmap, repeat_enable;

uniform float triplanar_scale = 2.4;
uniform float emission_strength = 3.2;
uniform float roughness_val = 0.86;

varying vec3 v_local_pos;
varying vec3 v_local_nrm;

void vertex() {
	vec3 wscale = vec3(
		length(MODEL_MATRIX[0].xyz),
		length(MODEL_MATRIX[1].xyz),
		length(MODEL_MATRIX[2].xyz)
	);
	v_local_pos = VERTEX * wscale;
	v_local_nrm = normalize(NORMAL);
}

vec3 sample_tri(sampler2D tex, vec3 p, vec3 w) {
	return texture(tex, p.zy * triplanar_scale).rgb * w.x
		+ texture(tex, p.xz * triplanar_scale).rgb * w.y
		+ texture(tex, p.xy * triplanar_scale).rgb * w.z;
}

void fragment() {
	vec3 bw = pow(abs(normalize(v_local_nrm)), vec3(4.0));
	bw /= max(bw.x + bw.y + bw.z, 0.0001);

	vec3 alb = sample_tri(rock_albedo, v_local_pos, bw);
	vec3 nrm = sample_tri(rock_normal, v_local_pos, bw);
	vec3 em = sample_tri(rock_emissive, v_local_pos, bw);

	float pulse = 0.72 + 0.28 * sin(TIME * 2.1 + (v_local_pos.x - v_local_pos.z) * 5.0);

	ALBEDO = alb * 0.88;
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = 1.45;
	METALLIC = 0.10;
	ROUGHNESS = roughness_val;
	EMISSION = em * emission_strength * pulse;
}
