class_name WeaponViewmodel
extends Node3D
## Drives first-person weapon viewmodel ADS blending, recoil kick, mouse sway,
## sprint cant, reload tilt, melee slash offset, dual-wield muzzle alternation,
## unshadowed muzzle flash, and optional Pack-a-Punch camo shader overlay.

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


func _ready() -> void:
	if _flash_mesh != null:
		_flash_mesh.visible = false
	if _flash_light != null:
		_flash_light.visible = false
	if _flash_mesh_left != null:
		_flash_mesh_left.visible = false
	if _flash_light_left != null:
		_flash_light_left.visible = false


func get_muzzle_global_position(fallback: Vector3, dual_wield: bool = false) -> Vector3:
	if dual_wield and _use_left_muzzle and muzzle_point_left != null:
		return muzzle_point_left.global_position
	if muzzle_point != null:
		return muzzle_point.global_position
	return fallback


func trigger_muzzle_flash(dual_wield: bool = false) -> void:
	var fire_left: bool = dual_wield and _use_left_muzzle and muzzle_point_left != null
	if fire_left:
		_flash_timer_left = 0.045
		if _flash_mesh_left != null:
			_flash_mesh_left.visible = true
			_flash_mesh_left.rotation.z = randf() * TAU
			var sl: float = randf_range(0.85, 1.25)
			_flash_mesh_left.scale = Vector3(sl, sl, sl)
		if _flash_light_left != null:
			_flash_light_left.visible = true
	else:
		_flash_timer = 0.045
		if _flash_mesh != null:
			_flash_mesh.visible = true
			_flash_mesh.rotation.z = randf() * TAU
			var s: float = randf_range(0.85, 1.25)
			_flash_mesh.scale = Vector3(s, s, s)
		if _flash_light != null:
			_flash_light.visible = true

	if dual_wield and muzzle_point_left != null:
		_use_left_muzzle = not _use_left_muzzle


func apply_pap_camo(camo_mat: Material) -> void:
	if camo_mat == null:
		return
	_apply_camo_recursive(self, camo_mat)


func _apply_camo_recursive(node: Node, camo_mat: Material) -> void:
	var lower: String = node.name.to_lower()
	if lower.contains("hands") or lower.contains("arm") or lower.contains("sleeve") or lower.contains("glove") or lower.contains("knife"):
		return
	if node is MeshInstance3D:
		if not lower.contains("flash") and not lower.contains("sight") and not lower.contains("ring_glow"):
			(node as MeshInstance3D).material_overlay = camo_mat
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

	if data == null:
		return

	# Mouse sway (heavily damped while ADS).
	var sway_scale: float = lerpf(0.00055, 0.00008, ads_alpha)
	var target_sway := Vector2(
		clampf(-look_delta.x * sway_scale, -0.028, 0.028),
		clampf(look_delta.y * sway_scale, -0.022, 0.022)
	)
	_sway_offset = _sway_offset.lerp(target_sway, clampf(delta * 14.0, 0.0, 1.0))

	# Walk/sprint viewmodel bob.
	var bob := Vector3.ZERO
	if move_speed > 0.6:
		_bob_phase += delta * (12.0 if is_sprinting else 7.8)
		var amp: float = (0.016 if is_sprinting else 0.008) * (1.0 - ads_alpha * 0.85)
		bob.x = cos(_bob_phase * 0.5) * amp
		bob.y = absf(sin(_bob_phase * 0.5)) * amp * 0.8
	else:
		_bob_phase = lerpf(_bob_phase, 0.0, clampf(delta * 6.0, 0.0, 1.0))

	var base_pos: Vector3 = data.hip_offset.lerp(data.ads_offset, ads_alpha)
	base_pos.x += _sway_offset.x + bob.x
	base_pos.y += _sway_offset.y - bob.y
	base_pos.z += recoil.vm_kick_z

	var rot_deg := Vector3(recoil.vm_kick_pitch_deg, 0.0, 0.0)

	# Sprint cant across chest.
	if is_sprinting:
		base_pos += Vector3(-0.07, -0.05, 0.03)
		rot_deg += Vector3(-14.0, 32.0, -16.0)

	# Smooth reload dip/roll animation.
	if is_reloading:
		var reload_curve: float = sin(clampf(reload_progress, 0.0, 1.0) * PI)
		base_pos += Vector3(0.02 * reload_curve, -0.14 * reload_curve, 0.04 * reload_curve)
		rot_deg += Vector3(-28.0 * reload_curve, 12.0 * reload_curve, 24.0 * reload_curve)

	var base_basis: Basis = Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z)))
	var target_xform := Transform3D(base_basis, base_pos) * melee_xform

	position = position.lerp(target_xform.origin, clampf(delta * 26.0, 0.0, 1.0))
	basis = basis.orthonormalized().slerp(target_xform.basis.orthonormalized(), clampf(delta * 26.0, 0.0, 1.0))
