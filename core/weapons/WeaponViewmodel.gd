class_name WeaponViewmodel
extends Node3D
## AAA first-person weapon viewmodel controller:
## - ADS blending, crisp 120 Hz recoil kick/roll, mouse sway, sprint cant
## - Per-weapon staged BO2 reload animations (live magazine drop & insert, M1911 slide
##   blowback, Olympia 17-bone break-action hinge open, Python cylinder swing-out & spin,
##   Ray Gun pulsing plasma core, Mustang & Sally alternating dual-wield kick!)
## - Feeds live reload state into the attached 49-bone FPSHandsRig
## - Unshadowed crossed-quad star muzzle flash + Pack-a-Punch camo overlay

@onready var muzzle_point: Marker3D = get_node_or_null("MuzzlePoint") as Marker3D
@onready var _flash_mesh: Node3D = get_node_or_null("MuzzlePoint/FlashMesh") as Node3D
@onready var _flash_light: OmniLight3D = get_node_or_null("MuzzlePoint/FlashLight") as OmniLight3D
@onready var muzzle_point_left: Marker3D = get_node_or_null("MuzzlePointLeft") as Marker3D
@onready var _flash_mesh_left: Node3D = get_node_or_null("MuzzlePointLeft/FlashMesh") as Node3D
@onready var _flash_light_left: OmniLight3D = get_node_or_null("MuzzlePointLeft/FlashLight") as OmniLight3D

var _flash_timer: float = 0.0
var _flash_timer_left: float = 0.0
var _use_left_muzzle: bool = false
var _sway_offset: Vector2 = Vector2.ZERO
var _bob_phase: float = 0.0
var _blowback_kick: float = 0.0
var _blowback_kick_left: float = 0.0
var _ray_pulse: float = 0.0

# Auto-discovered separable animated parts inside Sketchfab .glb models.
var _slide_nodes: Array[Dictionary] = []      # {node, rest_pos, is_left}
var _mag_nodes: Array[Dictionary] = []        # {node, rest_pos, rest_rot}
var _cylinder_nodes: Array[Dictionary] = []   # {node, rest_pos, rest_rot}
var _hammer_nodes: Array[Dictionary] = []     # {node, rest_rot}
var _olympia_skel: Skeleton3D = null
var _olympia_barrel_bone: int = -1
var _olympia_lever_bone: int = -1
var _ray_plasma_mats: Array[StandardMaterial3D] = []
var _is_pap: bool = false


func _ready() -> void:
	if _flash_mesh != null:
		_flash_mesh.visible = false
	if _flash_light != null:
		_flash_light.visible = false
	if _flash_mesh_left != null:
		_flash_mesh_left.visible = false
	if _flash_light_left != null:
		_flash_light_left.visible = false

	_disable_shadows_and_discover_parts(self, false, false)


func _disable_shadows_and_discover_parts(node: Node, inside_left_gun: bool, inside_part: bool) -> void:
	var nlow: String = node.name.to_lower()
	if nlow.contains("fpshandsrig"):
		return
	var is_left: bool = inside_left_gun or nlow.contains("leftgun") or nlow.contains("modelleft")

	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	if node is Skeleton3D:
		var sk: Skeleton3D = node as Skeleton3D
		var b_bar: int = sk.find_bone("barrel_01")
		if b_bar >= 0:
			_olympia_skel = sk
			_olympia_barrel_bone = b_bar
			_olympia_lever_bone = sk.find_bone("locking_lever_04")

	var matched_here: bool = false
	if not inside_part and node is Node3D:
		var n3: Node3D = node as Node3D
		if nlow.contains("slide_low") or nlow.contains("slide."):
			_slide_nodes.append({"node": n3, "rest_pos": n3.position, "is_left": is_left})
			matched_here = true
		elif nlow.contains("magazine_low") or nlow.contains("galil_magazine") or nlow == "mp5.003" or nlow == "mp5_003" or nlow == "mp5.003_case_0" or nlow == "mp5_003_case_0":
			_mag_nodes.append({"node": n3, "rest_pos": n3.position, "rest_rot": n3.rotation})
			matched_here = true
		elif nlow.contains("wheel_rot_low"):
			_cylinder_nodes.append({"node": n3, "rest_pos": n3.position, "rest_rot": n3.rotation})
			matched_here = true
		elif nlow.contains("hammer_low"):
			_hammer_nodes.append({"node": n3, "rest_rot": n3.rotation})
			matched_here = true

	if node is MeshInstance3D:
		if nlow.contains("plasma_in_the_middle") or nlow.contains("energy_meter"):
			var mi: MeshInstance3D = node as MeshInstance3D
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color(0.18, 1.0, 0.35, 1.0)
			mat.emission_enabled = true
			mat.emission = Color(0.18, 1.0, 0.36, 1.0)
			mat.emission_energy_multiplier = 3.2
			mat.roughness = 0.2
			mi.set_surface_override_material(0, mat)
			_ray_plasma_mats.append(mat)

	for child: Node in node.get_children():
		_disable_shadows_and_discover_parts(child, is_left, inside_part or matched_here)


func get_muzzle_global_position(fallback: Vector3, dual_wield: bool = false) -> Vector3:
	if dual_wield and _use_left_muzzle and muzzle_point_left != null:
		return muzzle_point_left.global_position
	if muzzle_point != null:
		return muzzle_point.global_position
	return fallback


func trigger_muzzle_flash(dual_wield: bool = false) -> void:
	var fire_left: bool = dual_wield and _use_left_muzzle and muzzle_point_left != null
	_ray_pulse = 1.0
	if fire_left:
		_flash_timer_left = 0.042
		_blowback_kick_left = 1.0
		if _flash_mesh_left != null:
			_flash_mesh_left.visible = true
			_flash_mesh_left.rotation.z = randf() * TAU
			var sl: float = randf_range(0.85, 1.28)
			_flash_mesh_left.scale = Vector3(sl, sl, sl)
		if _flash_light_left != null:
			_flash_light_left.visible = true
	else:
		_flash_timer = 0.042
		_blowback_kick = 1.0
		if _flash_mesh != null:
			_flash_mesh.visible = true
			_flash_mesh.rotation.z = randf() * TAU
			var s: float = randf_range(0.85, 1.28)
			_flash_mesh.scale = Vector3(s, s, s)
		if _flash_light != null:
			_flash_light.visible = true

	if dual_wield and muzzle_point_left != null:
		_use_left_muzzle = not _use_left_muzzle


func apply_pap_camo(camo_mat: Material) -> void:
	_is_pap = true
	if camo_mat == null:
		return
	for pm: StandardMaterial3D in _ray_plasma_mats:
		# Porter's X2 Ray Gun glows iconic crimson-magenta instead of green!
		pm.albedo_color = Color(1.0, 0.16, 0.24, 1.0)
		pm.emission = Color(1.0, 0.16, 0.24, 1.0)
		pm.emission_energy_multiplier = 4.2
	_apply_camo_recursive(self, camo_mat)


func _apply_camo_recursive(node: Node, camo_mat: Material) -> void:
	var lower: String = node.name.to_lower()
	if lower.contains("hands") or lower.contains("arm") or lower.contains("sleeve") or lower.contains("glove") or lower.contains("knife"):
		return
	if node is MeshInstance3D:
		if not lower.contains("flash") and not lower.contains("sight") and not lower.contains("plasma") and not lower.contains("glass") and not lower.contains("meter") and not lower.contains("grip") and not lower.contains("handle"):
			var mi: MeshInstance3D = node as MeshInstance3D
			mi.material_overlay = null
			mi.material_override = camo_mat
	for child: Node in node.get_children():
		_apply_camo_recursive(child, camo_mat)


func update_pose(
		delta: float,
		data: WeaponData,
		ads_alpha: float,
		recoil: RecoilController,
		look_delta: Vector2,
		move_speed: float,
		is_sprinting: bool,
		is_reloading: bool,
		reload_progress: float,
		melee_xform: Transform3D
) -> void:
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0:
			if _flash_mesh != null:
				_flash_mesh.visible = false
			if _flash_light != null:
				_flash_light.visible = false
	if _flash_timer_left > 0.0:
		_flash_timer_left -= delta
		if _flash_timer_left <= 0.0:
			if _flash_mesh_left != null:
				_flash_mesh_left.visible = false
			if _flash_light_left != null:
				_flash_light_left.visible = false

	_blowback_kick = lerpf(_blowback_kick, 0.0, 1.0 - exp(-24.0 * delta))
	_blowback_kick_left = lerpf(_blowback_kick_left, 0.0, 1.0 - exp(-24.0 * delta))
	_ray_pulse = lerpf(_ray_pulse, 0.0, 1.0 - exp(-12.0 * delta))

	if data == null:
		return

	# Animate real separable weapon parts (slides, mags, Olympia break-action, Python cylinder, Ray Gun core).
	_animate_weapon_parts(data, is_reloading, reload_progress)

	# Drive 49-bone tactical gloved arms IK & reload hand choreography.
	var hands: FPSHandsRig = get_node_or_null("FPSHandsRig") as FPSHandsRig
	if hands != null:
		hands.update_reload_state(delta, is_reloading, reload_progress)

	# Mouse sway (heavily damped while ADS).
	var sway_scale: float = lerpf(0.00058, 0.00008, ads_alpha)
	var target_sway := Vector2(
		clampf(-look_delta.x * sway_scale, -0.028, 0.028),
		clampf(look_delta.y * sway_scale, -0.022, 0.022)
	)
	_sway_offset = _sway_offset.lerp(target_sway, 1.0 - exp(-14.0 * delta))

	# Walk/sprint viewmodel bob.
	var bob := Vector3.ZERO
	if move_speed > 0.6:
		_bob_phase += delta * (12.4 if is_sprinting else 8.0)
		var amp: float = (0.017 if is_sprinting else 0.0085) * (1.0 - ads_alpha * 0.85)
		bob.x = cos(_bob_phase * 0.5) * amp
		bob.y = absf(sin(_bob_phase * 0.5)) * amp * 0.82
	else:
		_bob_phase = lerpf(_bob_phase, 0.0, 1.0 - exp(-6.0 * delta))

	var base_pos: Vector3 = data.hip_offset.lerp(data.ads_offset, ads_alpha)
	base_pos.x += _sway_offset.x + bob.x
	base_pos.y += _sway_offset.y - bob.y
	base_pos.z += recoil.vm_kick_z

	var rot_deg := Vector3(recoil.vm_kick_pitch_deg, 0.0, recoil.vm_kick_roll_deg)

	# Sprint cant across chest (iconic BO2 diagonal weapon tuck).
	if is_sprinting:
		if data.is_dual_wield:
			base_pos += Vector3(0.0, -0.055, 0.03)
			rot_deg += Vector3(-22.0, 0.0, 0.0)
		else:
			base_pos += Vector3(-0.075, -0.052, 0.035)
			rot_deg += Vector3(-16.0, 34.0, -18.0)

	# Authentic per-archetype BO2 reload weapon tilt & snap choreography!
	if is_reloading:
		var p: float = clampf(reload_progress, 0.0, 1.0)
		var wid: String = String(data.weapon_id).to_lower()
		if data.is_dual_wield:
			var dip: float = sin(p * PI)
			base_pos += Vector3(0.0, -0.22 * dip, 0.05 * dip)
			rot_deg += Vector3(-42.0 * dip, 0.0, 0.0)
		elif wid.contains("olympia") or wid.contains("hades"):
			# Pitch double-barrel down-left so the broken-open breech faces the player cleanly!
			var open_c: float = sin(p * PI)
			var shell_jolt: float = sin(clampf((p - 0.52) / 0.24, 0.0, 1.0) * PI)
			base_pos += Vector3(-0.025 * open_c, -0.065 * open_c + 0.015 * shell_jolt, 0.04 * open_c)
			rot_deg += Vector3(-22.0 * open_c, 16.0 * open_c, -26.0 * open_c)
		elif wid.contains("python") or wid.contains("cobra"):
			# Cant revolver right so the swung-out cylinder is clearly visible on the left!
			var swing_c: float = sin(p * PI)
			base_pos += Vector3(0.02 * swing_c, -0.05 * swing_c, 0.035 * swing_c)
			rot_deg += Vector3(14.0 * swing_c, -12.0 * swing_c, -38.0 * swing_c)
		else:
			# Staged mag-fed BO2 reload: cant weapon -> mag slap jolt at 55% -> bolt-rack snap at 82%!
			var cant: float = sin(p * PI)
			var mag_slap: float = sin(clampf((p - 0.52) / 0.14, 0.0, 1.0) * PI)
			var bolt_snap: float = sin(clampf((p - 0.76) / 0.16, 0.0, 1.0) * PI)
			base_pos += Vector3(
				0.025 * cant - 0.012 * bolt_snap,
				-0.085 * cant + 0.024 * mag_slap - 0.010 * bolt_snap,
				0.035 * cant + 0.022 * bolt_snap
			)
			rot_deg += Vector3(
				16.0 * cant + 6.5 * mag_slap - 8.0 * bolt_snap,
				-14.0 * cant,
				-34.0 * cant + 8.0 * bolt_snap
			)

	var base_basis: Basis = Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z)))
	var target_xform := Transform3D(base_basis, base_pos) * melee_xform

	var lerp_t: float = 1.0 - exp(-28.0 * delta)
	position = position.lerp(target_xform.origin, lerp_t)
	basis = basis.orthonormalized().slerp(target_xform.basis.orthonormalized(), lerp_t)


func _offset_in_parent_space(n: Node3D, vm_offset: Vector3) -> Vector3:
	var parent_3d: Node3D = n.get_parent() as Node3D
	if parent_3d == null or not is_inside_tree():
		return vm_offset
	var world_delta: Vector3 = global_transform.basis * vm_offset
	return parent_3d.global_transform.basis.inverse() * world_delta


func _animate_weapon_parts(_data: WeaponData, is_reloading: bool, reload_progress: float) -> void:
	# 1. Pistol slide blowback on shot + slide rack at end of reload.
	for entry: Dictionary in _slide_nodes:
		var n: Node3D = entry["node"] as Node3D
		if n == null:
			continue
		var rest_p: Vector3 = entry["rest_pos"] as Vector3
		var is_l: bool = bool(entry["is_left"])
		var kick: float = _blowback_kick_left if is_l else _blowback_kick
		var rack: float = 0.0
		if is_reloading and reload_progress >= 0.74 and reload_progress <= 0.92:
			rack = sin(((reload_progress - 0.74) / 0.18) * PI)
		n.position = rest_p + _offset_in_parent_space(n, Vector3(0.0, 0.0, maxf(kick, rack) * 0.032))

	# 2. Separable magazines (M1911, Galil, MP5): visibly drop out & slap back into magwell!
	for entry: Dictionary in _mag_nodes:
		var n: Node3D = entry["node"] as Node3D
		if n == null:
			continue
		var rest_p: Vector3 = entry["rest_pos"] as Vector3
		if not is_reloading:
			n.position = rest_p
			n.visible = true
		else:
			var p: float = reload_progress
			if p < 0.18:
				n.position = rest_p
				n.visible = true
			elif p < 0.42:
				var u: float = smoothstep(0.18, 0.42, p)
				n.position = rest_p + _offset_in_parent_space(n, Vector3(0.0, -0.22 * u, 0.02 * u))
				n.visible = true
			elif p < 0.48:
				n.visible = false
			elif p < 0.64:
				var u2: float = 1.0 - smoothstep(0.48, 0.64, p)
				n.position = rest_p + _offset_in_parent_space(n, Vector3(0.0, -0.22 * u2, 0.02 * u2))
				n.visible = true
			else:
				n.position = rest_p
				n.visible = true

	# 3. Revolver cylinder swing-out & spin (Colt Python / Cobra) + hammer cock.
	for entry: Dictionary in _cylinder_nodes:
		var n: Node3D = entry["node"] as Node3D
		if n == null:
			continue
		var rest_p: Vector3 = entry["rest_pos"] as Vector3
		var rest_r: Vector3 = entry["rest_rot"] as Vector3
		if is_reloading:
			var swing: float = sin(clampf(reload_progress, 0.0, 1.0) * PI)
			n.position = rest_p + _offset_in_parent_space(n, Vector3(-0.038 * swing, -0.012 * swing, 0.0))
			n.rotation = rest_r + Vector3(0.0, 0.0, deg_to_rad(32.0 * swing + reload_progress * 180.0))
		else:
			n.position = rest_p
			n.rotation = rest_r

	for entry: Dictionary in _hammer_nodes:
		var n: Node3D = entry["node"] as Node3D
		if n == null:
			continue
		var rest_r: Vector3 = entry["rest_rot"] as Vector3
		n.rotation = rest_r + Vector3(deg_to_rad(-38.0 * _blowback_kick), 0.0, 0.0)

	# 4. Olympia 17-bone break-action barrel hinge open on reload!
	if _olympia_skel != null and _olympia_barrel_bone >= 0:
		var open_amt: float = sin(clampf(reload_progress, 0.0, 1.0) * PI) if is_reloading else 0.0
		var rest_b: Basis = _olympia_skel.get_bone_rest(_olympia_barrel_bone).basis
		var hinge_q: Quaternion = Quaternion(Vector3.RIGHT, deg_to_rad(42.0 * open_amt))
		_olympia_skel.set_bone_pose_rotation(_olympia_barrel_bone, rest_b.get_rotation_quaternion() * hinge_q)
		if _olympia_lever_bone >= 0:
			var rest_l: Basis = _olympia_skel.get_bone_rest(_olympia_lever_bone).basis
			_olympia_skel.set_bone_pose_rotation(_olympia_lever_bone, rest_l.get_rotation_quaternion() * Quaternion(Vector3.UP, deg_to_rad(28.0 * open_amt)))

	# 5. Ray Gun plasma core glow surge on firing!
	if not _ray_plasma_mats.is_empty():
		var base_e: float = 4.0 if _is_pap else 3.0
		var pulse: float = base_e + sin(Time.get_ticks_msec() * 0.008) * 0.65 + _ray_pulse * 4.5
		for pm: StandardMaterial3D in _ray_plasma_mats:
			pm.emission_energy_multiplier = pulse
