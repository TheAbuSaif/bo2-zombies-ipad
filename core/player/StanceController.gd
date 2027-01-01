class_name StanceController
extends Node
## Manages BO2 player stances: Standing, Crouching, Prone, and Dolphin Dive.
## Smoothly transitions collision capsule height, eye height, and ceiling clearance checks.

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
const DIVE_LAND_RECOVERY_SEC: float = 0.30
const HEIGHT_LERP_SPEED: float = 13.0

var stance: Stance = Stance.STANDING
var is_locked_prone: bool = false
var _body: CharacterBody3D = null
var _collider: CollisionShape3D = null
var _capsule: CapsuleShape3D = null
var _headroom_cast: ShapeCast3D = null
var _camera_rig: CameraRig = null
var _dive_recovery_timer: float = 0.0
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
	_dive_air_started = false
	if _capsule != null:
		_capsule.height = HEIGHT_STANDING
		_collider.position.y = HEIGHT_STANDING * 0.5
	if _camera_rig != null:
		_camera_rig.base_eye_height = EYE_STANDING
	_emit_stance()


func set_locked_prone(locked: bool) -> void:
	is_locked_prone = locked
	if locked:
		stance = Stance.PRONE
		_dive_recovery_timer = 0.0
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
	if _camera_rig != null:
		_camera_rig.add_trauma_punch(5.5, 4.0)
	AudioManager.play_2d(&"melee_swing", -5.0, 0.85)
	_emit_stance()
	var dir: Vector3 = Vector3(forward_dir.x, 0.0, forward_dir.z).normalized()
	return dir * DIVE_FORWARD_SPEED + Vector3.UP * DIVE_UP_VELOCITY


func try_stand_up() -> bool:
	if is_locked_prone:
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

	if is_locked_prone:
		stance = Stance.PRONE
	elif stance == Stance.DOLPHIN_DIVE:
		if not is_on_floor:
			_dive_air_started = true
		elif _dive_air_started:
			# Landed from Dolphin Dive -> BO2 belly flop into Prone.
			stance = Stance.PRONE
			_dive_air_started = false
			_dive_recovery_timer = DIVE_LAND_RECOVERY_SEC
			if _camera_rig != null:
				_camera_rig.add_trauma_punch(-9.0, 2.5)
				_camera_rig.add_landing_dip(-0.18)
			AudioManager.play_2d(&"player_hurt", -12.0, 0.65)
			_emit_stance()
	else:
		if input.prone_toggled:
			if stance == Stance.PRONE:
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
			elif stance == Stance.PRONE:
				if can_stand_to(HEIGHT_CROUCH):
					stance = Stance.CROUCHING
					_emit_stance()

	# Smoothly lerp capsule & eye height.
	var target_h: float = _target_height()
	var target_eye: float = _target_eye_height()
	var alpha: float = clampf(delta * HEIGHT_LERP_SPEED, 0.0, 1.0)
	if _capsule != null and _collider != null:
		_capsule.height = lerpf(_capsule.height, target_h, alpha)
		_collider.position.y = _capsule.height * 0.5
	if _camera_rig != null:
		_camera_rig.base_eye_height = lerpf(_camera_rig.base_eye_height, target_eye, alpha)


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
