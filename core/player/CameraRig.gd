class_name CameraRig
extends Node3D
## First-person camera rig handling 1:1 raw mouse look, recoil pitch/yaw overlay,
## ADS FOV zoom, procedural viewbob, landing dip, and damage trauma punch.

@onready var camera: Camera3D = $Camera3D
@onready var viewmodel_mount: Node3D = $Camera3D/ViewmodelMount

var base_eye_height: float = 1.62
var pitch_rad: float = 0.0
var ads_fov_multiplier: float = 0.82
var ads_alpha: float = 0.0

var _bob_phase: float = 0.0
var _punch_pitch_deg: float = 0.0
var _punch_roll_deg: float = 0.0
var _landing_dip: float = 0.0
var _dive_roll_deg: float = 0.0


func _ready() -> void:
	if camera != null:
		camera.fov = GameSettings.fov


func reset() -> void:
	pitch_rad = 0.0
	ads_alpha = 0.0
	_bob_phase = 0.0
	_punch_pitch_deg = 0.0
	_punch_roll_deg = 0.0
	_landing_dip = 0.0
	_dive_roll_deg = 0.0
	position.y = base_eye_height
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
	_landing_dip = clampf(_landing_dip + amount, -0.32, 0.0)


func update_camera(
		delta: float,
		recoil_pitch_deg: float,
		recoil_yaw_deg: float,
		horiz_speed: float,
		is_grounded: bool,
		is_sprinting: bool,
		is_diving: bool
) -> void:
	# Smooth trauma & dive decay.
	var decay: float = clampf(delta * 12.0, 0.0, 1.0)
	_punch_pitch_deg = lerpf(_punch_pitch_deg, 0.0, decay)
	_punch_roll_deg = lerpf(_punch_roll_deg, 0.0, decay)
	_landing_dip = lerpf(_landing_dip, 0.0, clampf(delta * 9.0, 0.0, 1.0))
	var target_dive_roll: float = -3.5 if is_diving else 0.0
	_dive_roll_deg = lerpf(_dive_roll_deg, target_dive_roll, clampf(delta * 8.0, 0.0, 1.0))

	# Subtle procedural viewbob (suppressed while ADS for crisp iron sights).
	var bob_y: float = 0.0
	if is_grounded and not is_diving and horiz_speed > 0.6:
		var freq: float = 11.8 if is_sprinting else 8.6
		_bob_phase += delta * freq
		var amp: float = (0.048 if is_sprinting else 0.026) * (1.0 - ads_alpha * 0.85)
		bob_y = sin(_bob_phase) * amp
	else:
		_bob_phase = lerpf(_bob_phase, 0.0, clampf(delta * 6.0, 0.0, 1.0))

	position.y = base_eye_height + bob_y + _landing_dip
	rotation.x = clampf(
		pitch_rad + deg_to_rad(recoil_pitch_deg + _punch_pitch_deg),
		deg_to_rad(-89.0),
		deg_to_rad(89.0)
	)
	if camera != null:
		camera.rotation.y = deg_to_rad(recoil_yaw_deg)
		camera.rotation.z = deg_to_rad(_punch_roll_deg + _dive_roll_deg)
		var target_fov: float = lerpf(GameSettings.fov, GameSettings.fov * ads_fov_multiplier, ads_alpha)
		camera.fov = target_fov
