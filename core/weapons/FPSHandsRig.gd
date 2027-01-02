class_name FPSHandsRig
extends Node3D
## Visually verified 49-bone skinned tactical gloved FPS arms driven by
## res://assets/weapons/models/fps_arms.glb.
## - True-to-life human scale (0.66x raw glTF) so hands frame pistols & rifles naturally.
## - Analytical 2-bone arm IK + ergonomic per-weapon wrist orientations (right palm flush
##   on grip backstrap; left palm cupped around pistol grip or supinated palm-up cradling
##   rifle/SMG/shotgun handguards cleanly in front of magazines).
## - Inward negative-X finger flexion curl wrapping fingers tightly around grips & triggers.
## - Choreographed BO2 left-hand reload motions (mag grab -> pouch -> slap -> bolt rack).

const ARMS_GLB_PATH: String = "res://assets/weapons/models/fps_arms.glb"

var _arms_root: Node3D = null
var _skel: Skeleton3D = null

var _l_arm: int = -1
var _l_elbow: int = -1
var _l_wrist: int = -1
var _r_arm: int = -1
var _r_elbow: int = -1
var _r_wrist: int = -1

var _r_grip_fingers: Array[int] = []
var _r_index_fingers: Array[int] = []
var _r_thumb_bones: Array[int] = []
var _l_grip_fingers: Array[int] = []
var _l_thumb_bones: Array[int] = []

# Target wrist positions & weapon-space Euler rotations (deg) verified via 3D skinned contact sheet.
var _right_rest_target: Vector3 = Vector3(0.022, -0.072, 0.100)
var _left_rest_target: Vector3 = Vector3(-0.026, -0.090, 0.088)
var _right_wrist_euler_deg: Vector3 = Vector3(14.0, 0.0, 20.0)
var _left_wrist_euler_deg: Vector3 = Vector3(12.0, 18.0, -28.0)
var _left_reload_wrist_deg: Vector3 = Vector3(8.0, 14.0, 18.0)
var _curl_r_deg: float = -38.0
var _curl_l_deg: float = -36.0
var _curl_idx_r_deg: float = -18.0

var _left_mag_target: Vector3 = Vector3(-0.010, -0.112, -0.080)
var _left_rack_target: Vector3 = Vector3(-0.024, 0.008, -0.065)
var _left_pouch_target: Vector3 = Vector3(-0.18, -0.25, 0.05)

var _weapon_id: String = ""
var _is_dual_wield: bool = false
var _is_shell_reload: bool = false
var _is_pistol: bool = false
var _reload_active: bool = false
var _reload_progress: float = 0.0
var _use_custom_targets: bool = false
var _custom_right_target: Vector3 = Vector3(0.022, -0.072, 0.100)
var _custom_left_target: Vector3 = Vector3(-0.026, -0.090, 0.088)
var _custom_right_euler_deg: Vector3 = Vector3(14.0, 0.0, 20.0)
var _custom_left_euler_deg: Vector3 = Vector3(12.0, 18.0, -28.0)

var _right_cur_target: Vector3 = Vector3(0.022, -0.072, 0.100)
var _left_cur_target: Vector3 = Vector3(-0.026, -0.090, 0.088)
var _right_cur_euler_deg: Vector3 = Vector3(14.0, 0.0, 20.0)
var _left_cur_euler_deg: Vector3 = Vector3(12.0, 18.0, -28.0)


func _ready() -> void:
	_spawn_arms_model()


func _spawn_arms_model() -> void:
	if not ResourceLoader.exists(ARMS_GLB_PATH):
		return
	var res: Resource = ResourceLoader.load(ARMS_GLB_PATH)
	if not (res is PackedScene):
		return
	var inst: Node = (res as PackedScene).instantiate()
	if not (inst is Node3D):
		return
	_arms_root = inst as Node3D
	_arms_root.name = "SketchfabFPSArms"
	# Rotate Y=180 so hands point -Z forward (L on -X, R on +X).
	# Raw fps_arms.glb is ~1.45x human hand size; 0.66x matches authentic BO2 soldier proportions
	# and gives comfortable elbow bend on both pistols and long rifles.
	_arms_root.position = Vector3(0.0, -0.080, 0.100)
	_arms_root.rotation_degrees = Vector3(0.0, 180.0, 0.0)
	_arms_root.scale = Vector3(0.66, 0.66, 0.66)
	add_child(_arms_root)

	_disable_shadows_recursive(_arms_root)
	_skel = _find_skeleton_recursive(_arms_root)
	if _skel != null:
		_l_arm = _skel.find_bone("L_arm_01")
		_l_elbow = _skel.find_bone("L_elbow_02")
		_l_wrist = _skel.find_bone("L_wrist_03")
		_r_arm = _skel.find_bone("R_arm_024")
		_r_elbow = _skel.find_bone("R_elbow_025")
		_r_wrist = _skel.find_bone("R_wrist_026")
		_cache_finger_bones()
		_apply_grip_finger_curl()


func _disable_shadows_recursive(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c: Node in node.get_children():
		_disable_shadows_recursive(c)


func _find_skeleton_recursive(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for c: Node in node.get_children():
		var found: Skeleton3D = _find_skeleton_recursive(c)
		if found != null:
			return found
	return null


func _cache_finger_bones() -> void:
	_r_grip_fingers.clear()
	_r_index_fingers.clear()
	_r_thumb_bones.clear()
	_l_grip_fingers.clear()
	_l_thumb_bones.clear()
	if _skel == null:
		return
	for i: int in _skel.get_bone_count():
		var bn: String = _skel.get_bone_name(i)
		if bn.begins_with("R_middle") or bn.begins_with("R_ring") or bn.begins_with("R_pink"):
			_r_grip_fingers.append(i)
		elif bn.begins_with("R_point"):
			_r_index_fingers.append(i)
		elif bn.begins_with("R_thumb2") or bn.begins_with("R_thumb3"):
			_r_thumb_bones.append(i)
		elif bn.begins_with("L_middle") or bn.begins_with("L_ring") or bn.begins_with("L_pink") or bn.begins_with("L_point"):
			_l_grip_fingers.append(i)
		elif bn.begins_with("L_thumb2") or bn.begins_with("L_thumb3"):
			_l_thumb_bones.append(i)


func _apply_grip_finger_curl() -> void:
	if _skel == null:
		return
	# In fps_arms.glb, local -X rotation flexes (curls) fingers tightly INWARD toward the palm!
	var q_curl_r := Quaternion(Vector3.RIGHT, deg_to_rad(_curl_r_deg))
	var q_idx_r := Quaternion(Vector3.RIGHT, deg_to_rad(_curl_idx_r_deg))
	var q_thumb_r := Quaternion(Vector3.RIGHT, deg_to_rad(-18.0))
	var q_curl_l := Quaternion(Vector3.RIGHT, deg_to_rad(_curl_l_deg))
	var q_thumb_l := Quaternion(Vector3.RIGHT, deg_to_rad(-14.0))

	for b: int in _r_grip_fingers:
		_skel.set_bone_pose_rotation(b, _skel.get_bone_rest(b).basis.get_rotation_quaternion() * q_curl_r)
	for b: int in _r_index_fingers:
		_skel.set_bone_pose_rotation(b, _skel.get_bone_rest(b).basis.get_rotation_quaternion() * q_idx_r)
	for b: int in _r_thumb_bones:
		_skel.set_bone_pose_rotation(b, _skel.get_bone_rest(b).basis.get_rotation_quaternion() * q_thumb_r)
	for b: int in _l_grip_fingers:
		_skel.set_bone_pose_rotation(b, _skel.get_bone_rest(b).basis.get_rotation_quaternion() * q_curl_l)
	for b: int in _l_thumb_bones:
		_skel.set_bone_pose_rotation(b, _skel.get_bone_rest(b).basis.get_rotation_quaternion() * q_thumb_l)


func configure_for_weapon(data: WeaponData) -> void:
	if data == null:
		return
	_weapon_id = String(data.weapon_id).to_lower()
	_is_dual_wield = data.is_dual_wield
	_is_shell_reload = data.shell_by_shell_reload
	_is_pistol = (
		_weapon_id.contains("m1911")
		or _weapon_id.contains("python")
		or _weapon_id.contains("cobra")
		or _weapon_id.contains("ray_gun")
	)

	if _is_dual_wield:
		# Mustang & Sally Akimbo: symmetric left & right grips at X = +-0.18!
		_right_rest_target = Vector3(0.202, -0.072, 0.100)
		_left_rest_target = Vector3(-0.202, -0.072, 0.100)
		_right_wrist_euler_deg = Vector3(14.0, 0.0, 20.0)
		_left_wrist_euler_deg = Vector3(14.0, 0.0, -20.0)
		_curl_r_deg = -38.0
		_curl_l_deg = -38.0
		_curl_idx_r_deg = -18.0
		_left_mag_target = Vector3(-0.202, -0.24, 0.10)
		_left_rack_target = Vector3(-0.202, -0.072, 0.100)
	elif _weapon_id.contains("python") or _weapon_id.contains("cobra"):
		_right_rest_target = Vector3(0.022, -0.070, 0.088)
		_left_rest_target = Vector3(-0.026, -0.086, 0.076)
		_right_wrist_euler_deg = Vector3(14.0, 0.0, 20.0)
		_left_wrist_euler_deg = Vector3(12.0, 18.0, -28.0)
		_curl_r_deg = -38.0
		_curl_l_deg = -36.0
		_curl_idx_r_deg = -18.0
		_left_mag_target = Vector3(-0.032, -0.042, -0.055)
		_left_rack_target = Vector3(-0.026, -0.086, 0.076)
	elif _weapon_id.contains("ray_gun"):
		_right_rest_target = Vector3(0.022, -0.084, 0.082)
		_left_rest_target = Vector3(-0.028, -0.098, 0.070)
		_right_wrist_euler_deg = Vector3(14.0, 0.0, 20.0)
		_left_wrist_euler_deg = Vector3(12.0, 18.0, -28.0)
		_curl_r_deg = -38.0
		_curl_l_deg = -36.0
		_curl_idx_r_deg = -18.0
		_left_mag_target = Vector3(-0.022, -0.025, -0.070)
		_left_rack_target = Vector3(-0.028, -0.098, 0.070)
	elif _is_pistol:
		# M1911: right hand flush on beavertail, left hand cupped cleanly underneath/around right fingers!
		_right_rest_target = Vector3(0.022, -0.072, 0.100)
		_left_rest_target = Vector3(-0.026, -0.090, 0.088)
		_right_wrist_euler_deg = Vector3(14.0, 0.0, 20.0)
		_left_wrist_euler_deg = Vector3(12.0, 18.0, -28.0)
		_curl_r_deg = -38.0
		_curl_l_deg = -36.0
		_curl_idx_r_deg = -18.0
		_left_mag_target = Vector3(-0.010, -0.112, 0.015)
		_left_rack_target = Vector3(-0.016, 0.010, -0.045)
	elif _weapon_id.contains("mp5") or _weapon_id.contains("kollider"):
		# MP5: left palm supinated (+78 deg) cleanly cradling ribbed forend IN FRONT of curved mag!
		_right_rest_target = Vector3(0.022, -0.076, 0.088)
		_left_rest_target = Vector3(-0.002, -0.068, -0.140)
		_right_wrist_euler_deg = Vector3(14.0, 0.0, 20.0)
		_left_wrist_euler_deg = Vector3(12.0, -16.0, 78.0)
		_curl_r_deg = -38.0
		_curl_l_deg = -34.0
		_curl_idx_r_deg = -18.0
		_left_mag_target = Vector3(-0.010, -0.125, -0.085)
		_left_rack_target = Vector3(-0.030, 0.020, -0.155)
	elif _weapon_id.contains("galil") or _weapon_id.contains("lamentation"):
		_right_rest_target = Vector3(0.022, -0.082, 0.088)
		_left_rest_target = Vector3(0.000, -0.066, -0.200)
		_right_wrist_euler_deg = Vector3(14.0, 0.0, 20.0)
		_left_wrist_euler_deg = Vector3(10.0, -16.0, 80.0)
		_curl_r_deg = -38.0
		_curl_l_deg = -34.0
		_curl_idx_r_deg = -18.0
		_left_mag_target = Vector3(-0.010, -0.140, -0.115)
		_left_rack_target = Vector3(0.022, 0.014, -0.095)
	elif _weapon_id.contains("hamr") or _weapon_id.contains("hmr"):
		_right_rest_target = Vector3(0.024, -0.086, 0.115)
		_left_rest_target = Vector3(-0.004, -0.074, -0.200)
		_right_wrist_euler_deg = Vector3(14.0, 0.0, 20.0)
		_left_wrist_euler_deg = Vector3(10.0, -16.0, 76.0)
		_curl_r_deg = -38.0
		_curl_l_deg = -32.0
		_curl_idx_r_deg = -18.0
		_left_mag_target = Vector3(-0.012, -0.150, -0.110)
		_left_rack_target = Vector3(-0.032, 0.018, -0.130)
	elif _weapon_id.contains("olympia") or _weapon_id.contains("hades"):
		# Olympia: tucked 1.4cm lower so top sighting rib & bead sight remain 100% unobstructed!
		_right_rest_target = Vector3(0.020, -0.070, 0.132)
		_left_rest_target = Vector3(0.004, -0.062, -0.200)
		_right_wrist_euler_deg = Vector3(12.0, 0.0, 20.0)
		_left_wrist_euler_deg = Vector3(10.0, -14.0, 74.0)
		_curl_r_deg = -36.0
		_curl_l_deg = -36.0
		_curl_idx_r_deg = -16.0
		_left_mag_target = Vector3(-0.016, -0.022, -0.135)
		_left_rack_target = Vector3(0.004, -0.062, -0.200)
	else:
		# M14 / Mnesia & standard rifles
		_right_rest_target = Vector3(0.022, -0.074, 0.118)
		_left_rest_target = Vector3(0.002, -0.056, -0.195)
		_right_wrist_euler_deg = Vector3(12.0, 0.0, 20.0)
		_left_wrist_euler_deg = Vector3(10.0, -14.0, 82.0)
		_curl_r_deg = -36.0
		_curl_l_deg = -34.0
		_curl_idx_r_deg = -16.0
		_left_mag_target = Vector3(-0.010, -0.130, -0.105)
		_left_rack_target = Vector3(0.020, 0.014, -0.095)

	_right_cur_target = _right_rest_target
	_left_cur_target = _left_rest_target
	_right_cur_euler_deg = _right_wrist_euler_deg
	_left_cur_euler_deg = _left_wrist_euler_deg
	_apply_grip_finger_curl()


func update_reload_state(delta: float, is_reloading: bool, reload_progress: float) -> void:
	_use_custom_targets = false
	_reload_active = is_reloading
	_reload_progress = clampf(reload_progress, 0.0, 1.0)
	_solve_both_arms(delta)


func set_custom_targets(
		delta: float,
		right_target: Vector3,
		left_target: Vector3,
		right_euler_deg: Vector3 = Vector3(14.0, 0.0, 20.0),
		left_euler_deg: Vector3 = Vector3(12.0, 14.0, -18.0)
) -> void:
	_use_custom_targets = true
	_reload_active = false
	_custom_right_target = right_target
	_custom_left_target = left_target
	_custom_right_euler_deg = right_euler_deg
	_custom_left_euler_deg = left_euler_deg
	_solve_both_arms(delta)


func _process(delta: float) -> void:
	if _skel == null:
		return
	if not _reload_active and not _use_custom_targets:
		_solve_both_arms(delta)


func _solve_both_arms(delta: float) -> void:
	if _skel == null or _l_arm < 0 or _r_arm < 0:
		return

	var target_r: Vector3 = _custom_right_target if _use_custom_targets else _right_rest_target
	var target_l: Vector3 = _custom_left_target if _use_custom_targets else _left_rest_target
	var euler_r: Vector3 = _custom_right_euler_deg if _use_custom_targets else _right_wrist_euler_deg
	var euler_l: Vector3 = _custom_left_euler_deg if _use_custom_targets else _left_wrist_euler_deg

	if not _use_custom_targets and _reload_active:
		var p: float = _reload_progress
		if _is_dual_wield:
			var dip: float = sin(p * PI)
			target_r = _right_rest_target + Vector3(0.04 * dip, -0.19 * dip, 0.04 * dip)
			target_l = _left_rest_target + Vector3(-0.04 * dip, -0.19 * dip, 0.04 * dip)
		elif _is_shell_reload:
			var blend_r: float = sin(p * PI)
			euler_l = _left_wrist_euler_deg.lerp(_left_reload_wrist_deg, blend_r)
			if p < 0.45:
				target_l = _left_rest_target.lerp(_left_pouch_target, smoothstep(0.0, 0.45, p))
			elif p < 0.85:
				target_l = _left_pouch_target.lerp(_left_mag_target, smoothstep(0.45, 0.85, p))
			else:
				target_l = _left_mag_target.lerp(_left_rest_target, smoothstep(0.85, 1.0, p))
		else:
			var blend_r: float = sin(p * PI)
			euler_l = _left_wrist_euler_deg.lerp(_left_reload_wrist_deg, blend_r)
			if p < 0.20:
				target_l = _left_rest_target.lerp(_left_mag_target, smoothstep(0.0, 0.20, p))
			elif p < 0.44:
				target_l = _left_mag_target.lerp(_left_pouch_target, smoothstep(0.20, 0.44, p))
			elif p < 0.64:
				target_l = _left_pouch_target.lerp(_left_mag_target, smoothstep(0.44, 0.64, p))
			elif p < 0.82:
				target_l = _left_mag_target.lerp(_left_rack_target, smoothstep(0.64, 0.82, p))
			else:
				target_l = _left_rack_target.lerp(_left_rest_target, smoothstep(0.82, 1.0, p))

	var smooth: float = 1.0 - exp(-24.0 * maxf(delta, 0.004))
	_right_cur_target = _right_cur_target.lerp(target_r, smooth)
	_left_cur_target = _left_cur_target.lerp(target_l, smooth)
	_right_cur_euler_deg = _right_cur_euler_deg.lerp(euler_r, smooth)
	_left_cur_euler_deg = _left_cur_euler_deg.lerp(euler_l, smooth)

	var skel_inv: Transform3D = _skel.global_transform.affine_inverse()
	var target_r_sk: Vector3 = skel_inv * to_global(_right_cur_target)
	var target_l_sk: Vector3 = skel_inv * to_global(_left_cur_target)

	_solve_two_bone_ik(_r_arm, _r_elbow, _r_wrist, target_r_sk, Vector3(-0.78, -0.62, -0.10), _right_cur_euler_deg)
	_solve_two_bone_ik(_l_arm, _l_elbow, _l_wrist, target_l_sk, Vector3(0.78, -0.62, -0.10), _left_cur_euler_deg)


func _solve_two_bone_ik(
		shoulder_idx: int,
		elbow_idx: int,
		wrist_idx: int,
		target_sk: Vector3,
		pole_dir_sk: Vector3,
		wrist_euler_vm_deg: Vector3
) -> void:
	var rest_s_g: Transform3D = _skel.get_bone_global_rest(shoulder_idx)
	var rest_e_g: Transform3D = _skel.get_bone_global_rest(elbow_idx)
	var rest_w_g: Transform3D = _skel.get_bone_global_rest(wrist_idx)

	var a_pos: Vector3 = rest_s_g.origin
	var b_rest: Vector3 = rest_e_g.origin
	var c_rest: Vector3 = rest_w_g.origin

	var upper_vec_rest: Vector3 = b_rest - a_pos
	var lower_vec_rest: Vector3 = c_rest - b_rest
	var len1: float = upper_vec_rest.length()
	var len2: float = lower_vec_rest.length()
	if len1 < 0.001 or len2 < 0.001:
		return

	var to_target: Vector3 = target_sk - a_pos
	var dist_raw: float = to_target.length()
	if dist_raw < 0.001:
		return
	var d: float = clampf(dist_raw, absf(len1 - len2) + (len1 + len2) * 0.02, (len1 + len2) * 0.992)
	var d_hat: Vector3 = to_target / dist_raw

	var pole_perp: Vector3 = pole_dir_sk - d_hat * pole_dir_sk.dot(d_hat)
	if pole_perp.length_squared() < 0.0001:
		pole_perp = Vector3(0.0, -1.0, 0.0) - d_hat * (-d_hat.y)
	pole_perp = pole_perp.normalized()

	var cos_alpha: float = clampf((len1 * len1 + d * d - len2 * len2) / (2.0 * len1 * d), -1.0, 1.0)
	var sin_alpha: float = sqrt(maxf(0.0, 1.0 - cos_alpha * cos_alpha))
	var b_solved: Vector3 = a_pos + d_hat * (len1 * cos_alpha) + pole_perp * (len1 * sin_alpha)
	var c_solved: Vector3 = a_pos + d_hat * d

	var parent_s: int = _skel.get_bone_parent(shoulder_idx)
	var parent_s_basis: Basis = _skel.get_bone_global_pose(parent_s).basis.orthonormalized() if parent_s >= 0 else Basis.IDENTITY

	# 1. Shoulder swing
	var rest_u_dir: Vector3 = upper_vec_rest.normalized()
	var solved_u_dir: Vector3 = (b_solved - a_pos).normalized()
	var q_swing_s: Quaternion = _quat_from_to(rest_u_dir, solved_u_dir)
	var solved_s_g_basis: Basis = (Basis(q_swing_s) * rest_s_g.basis).orthonormalized()
	var local_s_basis: Basis = (parent_s_basis.inverse() * solved_s_g_basis).orthonormalized()
	_skel.set_bone_pose_rotation(shoulder_idx, local_s_basis.get_rotation_quaternion())

	# 2. Elbow swing
	var rest_e_in_s: Basis = (rest_s_g.basis.inverse() * rest_e_g.basis).orthonormalized()
	var pre_e_g_basis: Basis = (solved_s_g_basis * rest_e_in_s).orthonormalized()
	var pre_l_dir: Vector3 = (Basis(q_swing_s) * lower_vec_rest.normalized()).normalized()
	var solved_l_dir: Vector3 = (c_solved - b_solved).normalized()
	var q_swing_e: Quaternion = _quat_from_to(pre_l_dir, solved_l_dir)
	var solved_e_g_basis: Basis = (Basis(q_swing_e) * pre_e_g_basis).orthonormalized()
	var local_e_basis: Basis = (solved_s_g_basis.inverse() * solved_e_g_basis).orthonormalized()
	_skel.set_bone_pose_rotation(elbow_idx, local_e_basis.get_rotation_quaternion())

	# 3. Ergonomic weapon-space wrist roll/pitch/yaw converted cleanly into Y=180 Skeleton3D space!
	var r_vm: Basis = Basis.from_euler(Vector3(
		deg_to_rad(wrist_euler_vm_deg.x),
		deg_to_rad(wrist_euler_vm_deg.y),
		deg_to_rad(wrist_euler_vm_deg.z)
	))
	var ry180: Basis = Basis.from_euler(Vector3(0.0, PI, 0.0))
	var r_sk: Basis = ry180 * r_vm * ry180
	var target_w_g_basis: Basis = (r_sk * rest_w_g.basis).orthonormalized()
	var local_w_basis: Basis = (solved_e_g_basis.inverse() * target_w_g_basis).orthonormalized()
	_skel.set_bone_pose_rotation(wrist_idx, local_w_basis.get_rotation_quaternion())


func _quat_from_to(from_dir: Vector3, to_dir: Vector3) -> Quaternion:
	var a: Vector3 = from_dir.normalized()
	var b: Vector3 = to_dir.normalized()
	var dot: float = clampf(a.dot(b), -1.0, 1.0)
	if dot > 0.9999:
		return Quaternion.IDENTITY
	if dot < -0.9999:
		var ortho: Vector3 = a.cross(Vector3.UP)
		if ortho.length_squared() < 0.001:
			ortho = a.cross(Vector3.RIGHT)
		return Quaternion(ortho.normalized(), PI)
	var axis: Vector3 = a.cross(b).normalized()
	return Quaternion(axis, acos(dot))
