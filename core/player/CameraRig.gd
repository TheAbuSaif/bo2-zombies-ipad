class_name CameraRig
extends Node3D
## First-person BO2 camera rig handling 1:1 raw mouse look, recoil pitch/yaw overlay,
## ADS FOV zoom, procedural viewbob, landing dip, dramatic trauma-based camera shake
## (explosions, Nukes, lava zombies, zombie swipes, heavy gunfire), directional
## knife-slash camera whip, and 120 Hz Dolphin Dive eye-height smoothing.

@onready var camera: Camera3D = $Camera3D
@onready var viewmodel_mount: Node3D = $Camera3D/ViewmodelMount

var base_eye_height: float = 1.62
var target_eye_height: float = 1.62
var eye_lerp_speed: float = 12.5
var pitch_rad: float = 0.0
var ads_fov_multiplier: float = 0.82
var ads_alpha: float = 0.0

var _current_eye_height: float = 1.62
var _bob_phase: float = 0.0
var _bob_weight: float = 0.0
var _punch_pitch_deg: float = 0.0
var _punch_yaw_deg: float = 0.0
var _punch_roll_deg: float = 0.0
var _landing_dip: float = 0.0
var _dive_roll_deg: float = 0.0
var _dive_pitch_deg: float = 0.0

# Trauma-based BO2 camera shake state (trauma^2 drives amplitude).
var _trauma: float = 0.0
var _shake_time: float = 0.0

# Perk-a-Cola head-tilt-back drinking camera overlay.
var _drink_elapsed: float = 0.0
var _drink_duration: float = 0.0
var _drink_pitch_deg: float = 0.0
var _drink_roll_deg: float = 0.0


func _ready() -> void:
	if camera != null:
		camera.fov = GameSettings.fov
	_current_eye_height = base_eye_height
	target_eye_height = base_eye_height
	if not EventBus.camera_shake_requested.is_connected(_on_camera_shake_requested):
		EventBus.camera_shake_requested.connect(_on_camera_shake_requested)


func _exit_tree() -> void:
	if EventBus.camera_shake_requested.is_connected(_on_camera_shake_requested):
		EventBus.camera_shake_requested.disconnect(_on_camera_shake_requested)


func reset() -> void:
	pitch_rad = 0.0
	ads_alpha = 0.0
	base_eye_height = 1.62
	target_eye_height = 1.62
	_current_eye_height = 1.62
	eye_lerp_speed = 12.5
	_bob_phase = 0.0
	_bob_weight = 0.0
	_punch_pitch_deg = 0.0
	_punch_yaw_deg = 0.0
	_punch_roll_deg = 0.0
	_landing_dip = 0.0
	_dive_roll_deg = 0.0
	_dive_pitch_deg = 0.0
	_trauma = 0.0
	_shake_time = 0.0
	_drink_elapsed = 0.0
	_drink_duration = 0.0
	_drink_pitch_deg = 0.0
	_drink_roll_deg = 0.0
	position.y = _current_eye_height
	rotation = Vector3.ZERO
	if camera != null:
		camera.position = Vector3.ZERO
		camera.rotation = Vector3.ZERO
		camera.fov = GameSettings.fov


func trigger_drink_tilt(duration_sec: float = 2.15) -> void:
	_drink_elapsed = 0.0
	_drink_duration = maxf(duration_sec, 0.8)


func apply_mouse_look(body: Node3D, delta_mouse: Vector2, is_ads: bool) -> void:
	if delta_mouse == Vector2.ZERO:
		return
	var sens: float = GameSettings.mouse_sensitivity
	if is_ads:
		sens *= GameSettings.ads_sensitivity_multiplier
	body.rotate_y(-delta_mouse.x * sens)
	pitch_rad = clampf(pitch_rad - delta_mouse.y * sens, deg_to_rad(-88.0), deg_to_rad(88.0))


func add_trauma_punch(pitch_deg: float, roll_deg: float, shake_trauma: float = 0.25) -> void:
	_punch_pitch_deg = clampf(_punch_pitch_deg + pitch_deg, -14.0, 14.0)
	_punch_roll_deg = clampf(_punch_roll_deg + roll_deg, -16.0, 16.0)
	if shake_trauma > 0.0:
		add_shake(shake_trauma)


func add_directional_whip(pitch_deg: float, yaw_deg: float, roll_deg: float, shake_trauma: float = 0.14) -> void:
	_punch_pitch_deg = clampf(_punch_pitch_deg + pitch_deg, -14.0, 14.0)
	_punch_yaw_deg = clampf(_punch_yaw_deg + yaw_deg, -14.0, 14.0)
	_punch_roll_deg = clampf(_punch_roll_deg + roll_deg, -16.0, 16.0)
	if shake_trauma > 0.0:
		add_shake(shake_trauma)


func add_shake(amount: float) -> void:
	_trauma = clampf(_trauma + maxf(amount, 0.0), 0.0, 1.0)


func add_landing_dip(amount: float) -> void:
	_landing_dip = clampf(_landing_dip + amount, -0.28, 0.0)


func _on_camera_shake_requested(trauma: float, origin: Vector3, max_radius: float) -> void:
	if max_radius <= 0.0 or camera == null:
		add_shake(trauma)
		return
	var dist: float = camera.global_position.distance_to(origin)
	if dist >= max_radius:
		return
	var falloff: float = 1.0 - (dist / max_radius)
	add_shake(trauma * falloff * falloff)


func update_camera(
		delta: float,
		recoil_pitch_deg: float,
		recoil_yaw_deg: float,
		horiz_speed: float,
		is_grounded: bool,
		is_sprinting: bool,
		is_diving: bool,
		is_dive_sliding: bool = false
) -> void:
	# Frame-rate-independent exponential smoothing (butter-smooth at 120 Hz ProMotion).
	var eye_t: float = 1.0 - exp(-eye_lerp_speed * delta)
	_current_eye_height = lerpf(_current_eye_height, target_eye_height, eye_t)
	base_eye_height = _current_eye_height

	var decay: float = 1.0 - exp(-12.5 * delta)
	_punch_pitch_deg = lerpf(_punch_pitch_deg, 0.0, decay)
	_punch_yaw_deg = lerpf(_punch_yaw_deg, 0.0, 1.0 - exp(-14.0 * delta))
	_punch_roll_deg = lerpf(_punch_roll_deg, 0.0, decay)
	_landing_dip = lerpf(_landing_dip, 0.0, 1.0 - exp(-10.0 * delta))

	# Trauma shake decay and multi-frequency BO2 shake displacement.
	var shake_pitch: float = 0.0
	var shake_yaw: float = 0.0
	var shake_roll: float = 0.0
	var shake_pos := Vector3.ZERO
	if _trauma > 0.001:
		_shake_time += delta * 34.0
		var s: float = _trauma * _trauma
		shake_pitch = (sin(_shake_time * 1.13) * 0.65 + cos(_shake_time * 2.41) * 0.35) * 4.8 * s
		shake_yaw = (cos(_shake_time * 0.97 + 1.2) * 0.62 + sin(_shake_time * 2.17) * 0.38) * 4.2 * s
		shake_roll = (sin(_shake_time * 1.37 + 2.4) * 0.70 + cos(_shake_time * 2.83) * 0.30) * 6.5 * s
		shake_pos.x = sin(_shake_time * 1.71) * 0.042 * s
		shake_pos.y = cos(_shake_time * 1.49 + 0.7) * 0.042 * s
		_trauma = maxf(_trauma - delta * 1.65, 0.0)
	else:
		_trauma = 0.0

	var target_dive_roll: float = -3.0 if is_diving else (-1.2 if is_dive_sliding else 0.0)
	_dive_roll_deg = lerpf(_dive_roll_deg, target_dive_roll, 1.0 - exp(-9.0 * delta))

	var target_dive_pitch: float = 4.5 if is_diving else (-2.0 if is_dive_sliding else 0.0)
	_dive_pitch_deg = lerpf(_dive_pitch_deg, target_dive_pitch, 1.0 - exp(-9.5 * delta))

	# Smooth head-tilt-back while chugging a Perk-a-Cola bottle (+16.5 deg upward pitch).
	var target_drink_pitch: float = 0.0
	var target_drink_roll: float = 0.0
	if _drink_duration > 0.0:
		_drink_elapsed += delta
		var dp: float = _drink_elapsed / _drink_duration
		if dp >= 1.0:
			_drink_duration = 0.0
			_drink_elapsed = 0.0
		elif dp >= 0.28 and dp <= 0.88:
			var tilt_in: float = smoothstep(0.28, 0.46, dp)
			var tilt_out: float = 1.0 - smoothstep(0.74, 0.88, dp)
			var tilt_w: float = tilt_in * tilt_out
			var gulp_nod: float = sin(dp * PI * 8.0) * 1.1 * tilt_w
			target_drink_pitch = 16.5 * tilt_w + gulp_nod
			target_drink_roll = 2.6 * tilt_w
	_drink_pitch_deg = lerpf(_drink_pitch_deg, target_drink_pitch, 1.0 - exp(-10.0 * delta))
	_drink_roll_deg = lerpf(_drink_roll_deg, target_drink_roll, 1.0 - exp(-10.0 * delta))

	# Smoothly blend viewbob weight so dive/recovery never pops viewbob on/off in 1 frame.
	var want_bob: float = 1.0 if (is_grounded and not is_diving and not is_dive_sliding and horiz_speed > 0.6) else 0.0
	_bob_weight = lerpf(_bob_weight, want_bob, 1.0 - exp(-9.0 * delta))
	var bob_y: float = 0.0
	var bob_roll: float = 0.0
	if _bob_weight > 0.005:
		var freq: float = 12.2 if is_sprinting else 8.8
		_bob_phase += delta * freq
		var amp: float = (0.048 if is_sprinting else 0.026) * (1.0 - ads_alpha * 0.85)
		bob_y = sin(_bob_phase) * amp * _bob_weight
		bob_roll = cos(_bob_phase * 0.5) * (0.95 if is_sprinting else 0.35) * (1.0 - ads_alpha * 0.9) * _bob_weight
	else:
		_bob_phase = lerpf(_bob_phase, 0.0, 1.0 - exp(-6.0 * delta))

	position.y = _current_eye_height + bob_y + _landing_dip
	rotation.x = clampf(
		pitch_rad + deg_to_rad(recoil_pitch_deg + _punch_pitch_deg + _dive_pitch_deg + _drink_pitch_deg + shake_pitch),
		deg_to_rad(-89.0),
		deg_to_rad(89.0)
	)
	if camera != null:
		camera.position = shake_pos
		camera.rotation.y = deg_to_rad(recoil_yaw_deg + _punch_yaw_deg + shake_yaw)
		camera.rotation.z = deg_to_rad(_punch_roll_deg + _dive_roll_deg + _drink_roll_deg + bob_roll + shake_roll)
		var target_fov: float = lerpf(GameSettings.fov, GameSettings.fov * ads_fov_multiplier, ads_alpha)
		camera.fov = target_fov
