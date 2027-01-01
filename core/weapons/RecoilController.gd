class_name RecoilController
extends RefCounted
## Authentic BO2-style camera & viewmodel recoil with weapon-class directional climb,
## viewmodel roll snap, sustained-fire kick accumulation, and dynamic hipfire bloom.

var pitch_deg: float = 0.0
var yaw_deg: float = 0.0
var vm_kick_z: float = 0.0
var vm_kick_pitch_deg: float = 0.0
var vm_kick_roll_deg: float = 0.0
var spread_bloom_deg: float = 0.0

var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.randomize()


func reset() -> void:
	pitch_deg = 0.0
	yaw_deg = 0.0
	vm_kick_z = 0.0
	vm_kick_pitch_deg = 0.0
	vm_kick_roll_deg = 0.0
	spread_bloom_deg = 0.0


func add_shot_recoil(data: WeaponData, ads_alpha: float) -> void:
	if data == null:
		return
	var ads_scale: float = lerpf(1.0, 0.72, ads_alpha)
	var pitch_jitter: float = _rng.randf_range(0.88, 1.16)
	pitch_deg = minf(pitch_deg + data.recoil_pitch_deg * ads_scale * pitch_jitter, 16.0)

	# Authentic BO2 per-class directional pull (SMGs pull slightly up-right, LMGs oscillate heavily).
	var yaw_bias: float = 0.0
	if data.weapon_class == WeaponData.WeaponClass.SMG:
		yaw_bias = data.recoil_yaw_deg * 0.25
	elif data.weapon_class == WeaponData.WeaponClass.AR:
		yaw_bias = data.recoil_yaw_deg * 0.14
	var yaw_kick: float = (_rng.randf_range(-data.recoil_yaw_deg, data.recoil_yaw_deg) + yaw_bias) * ads_scale
	yaw_deg = clampf(yaw_deg + yaw_kick, -9.0, 9.0)

	vm_kick_z = minf(vm_kick_z + data.viewmodel_kick_z * ads_scale, 0.14)
	vm_kick_pitch_deg = minf(vm_kick_pitch_deg + data.viewmodel_kick_pitch_deg * ads_scale, 18.0)
	vm_kick_roll_deg = clampf(vm_kick_roll_deg + _rng.randf_range(-2.6, 2.6) * ads_scale, -8.0, 8.0)

	var bloom_scale: float = lerpf(1.0, 0.18, ads_alpha)
	spread_bloom_deg = minf(spread_bloom_deg + data.spread_bloom_per_shot_deg * bloom_scale, data.max_spread_bloom_deg)


func step(delta: float, data: WeaponData) -> void:
	var rate: float = data.recoil_recovery_rate if data != null else 10.0
	var alpha: float = 1.0 - exp(-rate * delta)
	pitch_deg = lerpf(pitch_deg, 0.0, alpha)
	yaw_deg = lerpf(yaw_deg, 0.0, alpha)
	var vm_alpha: float = 1.0 - exp(-(rate + 5.0) * delta)
	vm_kick_z = lerpf(vm_kick_z, 0.0, vm_alpha)
	vm_kick_pitch_deg = lerpf(vm_kick_pitch_deg, 0.0, vm_alpha)
	vm_kick_roll_deg = lerpf(vm_kick_roll_deg, 0.0, vm_alpha)
	spread_bloom_deg = maxf(spread_bloom_deg - delta * 6.5, 0.0)
