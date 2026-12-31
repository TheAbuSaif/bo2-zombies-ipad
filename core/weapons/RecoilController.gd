class_name RecoilController
extends RefCounted
## Procedural BO2-style camera & viewmodel recoil plus dynamic hipfire spread bloom.

var pitch_deg: float = 0.0
var yaw_deg: float = 0.0
var vm_kick_z: float = 0.0
var vm_kick_pitch_deg: float = 0.0
var spread_bloom_deg: float = 0.0

var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.randomize()


func reset() -> void:
	pitch_deg = 0.0
	yaw_deg = 0.0
	vm_kick_z = 0.0
	vm_kick_pitch_deg = 0.0
	spread_bloom_deg = 0.0


func add_shot_recoil(data: WeaponData, ads_alpha: float) -> void:
	if data == null:
		return
	var ads_scale: float = lerpf(1.0, 0.72, ads_alpha)
	pitch_deg = minf(pitch_deg + data.recoil_pitch_deg * ads_scale, 14.0)
	yaw_deg = clampf(yaw_deg + _rng.randf_range(-data.recoil_yaw_deg, data.recoil_yaw_deg) * ads_scale, -8.0, 8.0)
	vm_kick_z = minf(vm_kick_z + data.viewmodel_kick_z * ads_scale, 0.12)
	vm_kick_pitch_deg = minf(vm_kick_pitch_deg + data.viewmodel_kick_pitch_deg * ads_scale, 15.0)
	var bloom_scale: float = lerpf(1.0, 0.20, ads_alpha)
	spread_bloom_deg = minf(spread_bloom_deg + data.spread_bloom_per_shot_deg * bloom_scale, data.max_spread_bloom_deg)


func step(delta: float, data: WeaponData) -> void:
	var rate: float = data.recoil_recovery_rate if data != null else 10.0
	var alpha: float = clampf(delta * rate, 0.0, 1.0)
	pitch_deg = lerpf(pitch_deg, 0.0, alpha)
	yaw_deg = lerpf(yaw_deg, 0.0, alpha)
	vm_kick_z = lerpf(vm_kick_z, 0.0, clampf(delta * (rate + 4.0), 0.0, 1.0))
	vm_kick_pitch_deg = lerpf(vm_kick_pitch_deg, 0.0, clampf(delta * (rate + 4.0), 0.0, 1.0))
	spread_bloom_deg = maxf(spread_bloom_deg - delta * 6.5, 0.0)
