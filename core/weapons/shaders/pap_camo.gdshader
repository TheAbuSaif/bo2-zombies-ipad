shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Authentic Call of Duty: Black Ops 2 Pack-a-Punch full metallic PBR weapon skin!
// Uses object-space triplanar projection so engraved silver baroque filigree & circuit etching
// wraps seamlessly with uniform scale across every Sketchfab weapon mesh (zero UV stretching!).
// Supports both standard BO2 TranZit engraved gunmetal/silver camo AND Porter's X2 Cobalt Blue Ray Gun!
uniform sampler2D skin_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D skin_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D skin_emissive : source_color, filter_linear_mipmap, repeat_enable;
uniform float triplanar_scale = 5.2;
uniform float metallic_val = 0.88;
uniform float roughness_val = 0.24;
uniform float emission_strength = 1.45;
uniform vec4 tint_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 emissive_tint : source_color = vec4(1.0, 0.92, 0.80, 1.0);

varying vec3 v_obj_pos;
varying vec3 v_obj_nrm;

void vertex() {
	// Convert local mesh vertices to real-world meters regardless of Sketchfab GLB import scale
	// (e.g., MP5 0.0009x vs Ray Gun 0.15x vs M1911 1.07x), while keeping pattern bolted to the gun!
	vec3 world_scale = vec3(
		length(MODEL_MATRIX[0].xyz),
		length(MODEL_MATRIX[1].xyz),
		length(MODEL_MATRIX[2].xyz)
	);
	v_obj_pos = VERTEX * world_scale;
	v_obj_nrm = normalize(NORMAL);
}

vec3 sample_triplanar(sampler2D tex, vec3 p, vec3 w) {
	vec3 x = texture(tex, p.zy * triplanar_scale).rgb;
	vec3 y = texture(tex, p.xz * triplanar_scale).rgb;
	vec3 z = texture(tex, p.xy * triplanar_scale).rgb;
	return x * w.x + y * w.y + z * w.z;
}

void fragment() {
	vec3 bw = pow(abs(normalize(v_obj_nrm)), vec3(4.0));
	bw /= max(bw.x + bw.y + bw.z, 0.0001);

	vec3 alb = sample_triplanar(skin_albedo, v_obj_pos, bw) * tint_color.rgb;
	vec3 nrm = sample_triplanar(skin_normal, v_obj_pos, bw);
	vec3 em = sample_triplanar(skin_emissive, v_obj_pos, bw);

	// Raised silver filigree & cobalt alloy gleams crisply while dark etched recesses stay matte.
	float luma = dot(alb, vec3(0.299, 0.587, 0.114));
	float groove_mask = clamp(1.0 - luma * 1.65, 0.0, 1.0);

	// Gentle living energy breath along the fine etched circuit traces ONLY.
	float pulse = 0.80 + 0.20 * sin(TIME * 2.6 + (v_obj_pos.x + v_obj_pos.z) * 18.0);

	ALBEDO = alb;
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = 0.85;
	METALLIC = mix(metallic_val, metallic_val * 0.48, groove_mask);
	ROUGHNESS = clamp(roughness_val + groove_mask * 0.34, 0.12, 0.85);
	EMISSION = em * emissive_tint.rgb * emission_strength * pulse;
}
