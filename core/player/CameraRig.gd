class_name CameraRig
extends Node3D
## First-person camera rig handling 1:1 raw mouse look, recoil pitch/yaw overlay,
## ADS FOV zoom, procedural viewbob, landing dip, damage trauma punch, and
## frame-rate-independent 120 Hz eye-height smoothing for Dolphin Dive/stance changes.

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
var _punch_roll_deg: float = 0.0
var _landing_dip: float = 0.0
var _dive_roll_deg: float = 0.0
var _dive_pitch_deg: float = 0.0


func _ready() -> void:
	if camera != null:
		camera.fov = GameSettings.fov
	_current_eye_height = base_eye_height
	target_eye_height = base_eye_height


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
	_punch_roll_deg = 0.0
	_landing_dip = 0.0
	_dive_roll_deg = 0.0
	_dive_pitch_deg = 0.0
	position.y = _current_eye_height
	rotation = Vector3.ZERO
	if camera != null:
		camera.rotation = Vector3.ZERO
		camera.fov = GameSettings.fov


func apply_mouse_look(body: Node3D, delta_mouse: Vector2, is_ads: bool) -> void:
	if delta_mouse == Vector2.ZERO:
		return
	var sens: float = GameSettings.mouse_sensitivity
	if is_ads:
		sens *= GameSettings.ads_sensitivity_multiplier
	body.rotate_y(-delta_mouse.x * sens)
	pitch_rad = clampf(pitch_rad - delta_mouse.y * sens, deg_to_rad(-88.0), deg_to_rad(88.0))


func add_trauma_punch(pitch_deg: float, roll_deg: float) -> void:
	_punch_pitch_deg += pitch_deg
	_punch_roll_deg += roll_deg


func add_landing_dip(amount: float) -> void:
	_landing_dip = clampf(_landing_dip + amount, -0.26, 0.0)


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

	var decay: float = 1.0 - exp(-12.0 * delta)
	_punch_pitch_deg = lerpf(_punch_pitch_deg, 0.0, decay)
	_punch_roll_deg = lerpf(_punch_roll_deg, 0.0, decay)
	_landing_dip = lerpf(_landing_dip, 0.0, 1.0 - exp(-10.0 * delta))

	var target_dive_roll: float = -3.0 if is_diving else (-1.2 if is_dive_sliding else 0.0)
	_dive_roll_deg = lerpf(_dive_roll_deg, target_dive_roll, 1.0 - exp(-9.0 * delta))

	var target_dive_pitch: float = 4.5 if is_diving else (-2.0 if is_dive_sliding else 0.0)
	_dive_pitch_deg = lerpf(_dive_pitch_deg, target_dive_pitch, 1.0 - exp(-9.5 * delta))

	# Smoothly blend viewbob weight so dive/recovery never pops viewbob on/off in 1 frame.
	var want_bob: float = 1.0 if (is_grounded and not is_diving and not is_dive_sliding and horiz_speed > 0.6) else 0.0
	_bob_weight = lerpf(_bob_weight, want_bob, 1.0 - exp(-9.0 * delta))
	var bob_y: float = 0.0
	if _bob_weight > 0.005:
		var freq: float = 11.8 if is_sprinting else 8.6
		_bob_phase += delta * freq
		var amp: float = (0.044 if is_sprinting else 0.024) * (1.0 - ads_alpha * 0.85)
		bob_y = sin(_bob_phase) * amp * _bob_weight
	else:
		_bob_phase = lerpf(_bob_phase, 0.0, 1.0 - exp(-6.0 * delta))

	position.y = _current_eye_height + bob_y + _landing_dip
	rotation.x = clampf(
		pitch_rad + deg_to_rad(recoil_pitch_deg + _punch_pitch_deg + _dive_pitch_deg),
		deg_to_rad(-89.0),
		deg_to_rad(89.0)
	)
	if camera != null:
		camera.rotation.y = deg_to_rad(recoil_yaw_deg)
		camera.rotation.z = deg_to_rad(_punch_roll_deg + _dive_roll_deg)
		var target_fov: float = lerpf(GameSettings.fov, GameSettings.fov * ads_fov_multiplier, ads_alpha)
		camera.fov = target_fov
