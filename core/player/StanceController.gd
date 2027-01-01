class_name StanceController
extends Node
## Manages BO2 player stances: Standing, Crouching, Prone, and Dolphin Dive.
## Hands off target eye height to CameraRig for buttery-smooth 120 Hz smoothing,
## and adds an authentic brief belly-slide skid with recovery stand-lock.

enum Stance { STANDING, CROUCHING, PRONE, DOLPHIN_DIVE }

const HEIGHT_STANDING: float = 1.80
const HEIGHT_CROUCH: float = 1.20
const HEIGHT_PRONE: float = 0.65
const HEIGHT_DIVE: float = 0.75

const EYE_STANDING: float = 1.62
const EYE_CROUCH: float = 1.02
const EYE_PRONE: float = 0.42
const EYE_DIVE: float = 0.62

const SPEED_STANDING: float = 1.00
const SPEED_CROUCH: float = 0.60
const SPEED_PRONE: float = 0.32

const DIVE_FORWARD_SPEED: float = 9.4
const DIVE_UP_VELOCITY: float = 4.6
const DIVE_SLIDE_SEC: float = 0.24
const DIVE_SLIDE_SPEED: float = 4.2
const DIVE_STAND_LOCK_SEC: float = 0.34
const HEIGHT_LERP_RATE: float = 10.0

var stance: Stance = Stance.STANDING
var is_locked_prone: bool = false
var _body: CharacterBody3D = null
var _collider: CollisionShape3D = null
var _capsule: CapsuleShape3D = null
var _headroom_cast: ShapeCast3D = null
var _camera_rig: CameraRig = null
var _dive_recovery_timer: float = 0.0
var _dive_slide_timer: float = 0.0
var _dive_slide_vel: Vector3 = Vector3.ZERO
var _last_dive_dir: Vector3 = Vector3.FORWARD
var _dive_air_started: bool = false


func setup(body: CharacterBody3D, collider: CollisionShape3D, headroom_cast: ShapeCast3D, camera_rig: CameraRig) -> void:
	_body = body
	_collider = collider
	_capsule = collider.shape as CapsuleShape3D
	_headroom_cast = headroom_cast
	_camera_rig = camera_rig
	_emit_stance()


func reset() -> void:
	stance = Stance.STANDING
	is_locked_prone = false
	_dive_recovery_timer = 0.0
	_dive_slide_timer = 0.0
	_dive_slide_vel = Vector3.ZERO
	_dive_air_started = false
	if _capsule != null:
		_capsule.height = HEIGHT_STANDING
		_collider.position.y = HEIGHT_STANDING * 0.5
	if _camera_rig != null:
		_camera_rig.target_eye_height = EYE_STANDING
		_camera_rig.base_eye_height = EYE_STANDING
	_emit_stance()


func set_locked_prone(locked: bool) -> void:
	is_locked_prone = locked
	if locked:
		stance = Stance.PRONE
		_dive_recovery_timer = 0.0
		_dive_slide_timer = 0.0
		_dive_slide_vel = Vector3.ZERO
		_dive_air_started = false
		_emit_stance()
	else:
		if not try_stand_up():
			stance = Stance.CROUCHING if can_stand_to(HEIGHT_CROUCH) else Stance.PRONE
			_emit_stance()


func get_speed_multiplier() -> float:
	match stance:
		Stance.CROUCHING:
			return SPEED_CROUCH
		Stance.PRONE:
			return SPEED_PRONE
		Stance.DOLPHIN_DIVE:
			return 1.0
		_:
			return SPEED_STANDING


func is_diving() -> bool:
	return stance == Stance.DOLPHIN_DIVE


func is_in_dive_recovery() -> bool:
	return _dive_recovery_timer > 0.0


func is_dive_sliding() -> bool:
	return _dive_slide_timer > 0.0


func get_dive_slide_velocity() -> Vector3:
	return _dive_slide_vel


func can_fire_or_reload() -> bool:
	return stance != Stance.DOLPHIN_DIVE and _dive_recovery_timer <= 0.0


func get_stance_name() -> StringName:
	match stance:
		Stance.CROUCHING:
			return &"CROUCH"
		Stance.PRONE:
			return &"PRONE"
		Stance.DOLPHIN_DIVE:
			return &"DIVE"
		_:
			return &"STAND"


func can_stand_to(target_height: float) -> bool:
	if _headroom_cast == null or _capsule == null:
		return true
	if target_height <= _capsule.height + 0.02:
		return true
	var start_y: float = _capsule.radius + 0.05
	var end_y: float = target_height - _capsule.radius
	_headroom_cast.position = Vector3(0.0, start_y, 0.0)
	_headroom_cast.target_position = Vector3(0.0, maxf(end_y - start_y, 0.05), 0.0)
	_headroom_cast.force_shapecast_update()
	return not _headroom_cast.is_colliding()


func trigger_dolphin_dive(forward_dir: Vector3) -> Vector3:
	stance = Stance.DOLPHIN_DIVE
	_dive_air_started = false
	_dive_recovery_timer = 0.0
	_dive_slide_timer = 0.0
	_dive_slide_vel = Vector3.ZERO
	var dir: Vector3 = Vector3(forward_dir.x, 0.0, forward_dir.z).normalized()
	if dir.length_squared() < 0.001:
		dir = Vector3.FORWARD
	_last_dive_dir = dir
	if _camera_rig != null:
		_camera_rig.add_trauma_punch(2.8, 2.2)
	AudioManager.play_2d(&"melee_swing", -5.0, 0.85)
	_emit_stance()
	return dir * DIVE_FORWARD_SPEED + Vector3.UP * DIVE_UP_VELOCITY


func try_stand_up() -> bool:
	if is_locked_prone or _dive_recovery_timer > 0.0:
		return false
	if stance == Stance.STANDING:
		return true
	if stance == Stance.DOLPHIN_DIVE:
		return false
	if not can_stand_to(HEIGHT_STANDING):
		return false
	stance = Stance.STANDING
	_emit_stance()
	return true


func physics_update(delta: float, is_on_floor: bool, input: InputHandler) -> void:
	if _dive_recovery_timer > 0.0:
		_dive_recovery_timer = maxf(_dive_recovery_timer - delta, 0.0)
	if _dive_slide_timer > 0.0:
		_dive_slide_timer = maxf(_dive_slide_timer - delta, 0.0)
		var slide_ratio: float = _dive_slide_timer / DIVE_SLIDE_SEC
		_dive_slide_vel = _last_dive_dir * (DIVE_SLIDE_SPEED * slide_ratio * slide_ratio)
	else:
		_dive_slide_vel = Vector3.ZERO

	if is_locked_prone:
		stance = Stance.PRONE
	elif stance == Stance.DOLPHIN_DIVE:
		if not is_on_floor:
			_dive_air_started = true
		elif _dive_air_started:
			# Landed from Dolphin Dive -> smooth BO2 belly-slide skid into Prone.
			stance = Stance.PRONE
			_dive_air_started = false
			_dive_recovery_timer = DIVE_STAND_LOCK_SEC
			_dive_slide_timer = DIVE_SLIDE_SEC
			_dive_slide_vel = _last_dive_dir * DIVE_SLIDE_SPEED
			if _camera_rig != null:
				_camera_rig.add_trauma_punch(-3.2, 1.2)
				_camera_rig.add_landing_dip(-0.07)
			AudioManager.play_2d(&"player_hurt", -12.0, 0.65)
			_emit_stance()
	else:
		if input.prone_toggled:
			if stance == Stance.PRONE:
				if _dive_recovery_timer <= 0.0:
					if can_stand_to(HEIGHT_STANDING):
						stance = Stance.STANDING
						_emit_stance()
					elif can_stand_to(HEIGHT_CROUCH):
						stance = Stance.CROUCHING
						_emit_stance()
			else:
				stance = Stance.PRONE
				_emit_stance()
		elif input.crouch_tapped:
			if stance == Stance.STANDING:
				stance = Stance.CROUCHING
				_emit_stance()
			elif stance == Stance.CROUCHING:
				if can_stand_to(HEIGHT_STANDING):
					stance = Stance.STANDING
					_emit_stance()
			elif stance == Stance.PRONE and _dive_recovery_timer <= 0.0:
				if can_stand_to(HEIGHT_CROUCH):
					stance = Stance.CROUCHING
					_emit_stance()

	# Smoothly lerp collision capsule height in physics, and delegate eye-height
	# smoothing to CameraRig._process() for silky 120 Hz ProMotion motion.
	var target_h: float = _target_height()
	var target_eye: float = _target_eye_height()
	var cap_alpha: float = 1.0 - exp(-HEIGHT_LERP_RATE * delta)
	if _capsule != null and _collider != null:
		_capsule.height = lerpf(_capsule.height, target_h, cap_alpha)
		_collider.position.y = _capsule.height * 0.5
	if _camera_rig != null:
		_camera_rig.target_eye_height = target_eye
		_camera_rig.eye_lerp_speed = 9.5 if _dive_recovery_timer > 0.0 else 12.5


func _target_height() -> float:
	match stance:
		Stance.CROUCHING:
			return HEIGHT_CROUCH
		Stance.PRONE:
			return HEIGHT_PRONE
		Stance.DOLPHIN_DIVE:
			return HEIGHT_DIVE
		_:
			return HEIGHT_STANDING


func _target_eye_height() -> float:
	match stance:
		Stance.CROUCHING:
			return EYE_CROUCH
		Stance.PRONE:
			return EYE_PRONE
		Stance.DOLPHIN_DIVE:
			return EYE_DIVE
		_:
			return EYE_STANDING


func _emit_stance() -> void:
	EventBus.player_stance_changed.emit(get_stance_name())
