class_name MeleeController
extends Node
## BO2 Quick-Knife controller:
##   - Moving forward/neutral with an enemy in ~2.25m reticle cone -> forward lunge knife.
##   - Moving backward -> stationary slash (prevents accidental lunge into zombie trains).

const MELEE_DAMAGE: float = 150.0
const LUNGE_RANGE: float = 2.25
const SLASH_RANGE: float = 1.65
const LUNGE_CONE_COS: float = 0.84
const SLASH_CONE_COS: float = 0.72
const LUNGE_SPEED: float = 11.5
const LUNGE_STOP_DIST: float = 0.95
const LUNGE_DURATION: float = 0.14
const HIT_TIMING_SEC: float = 0.075
const MELEE_DURATION: float = 0.44

var _active: bool = false
var _elapsed: float = 0.0
var _hit_applied: bool = false
var _lunge_timer: float = 0.0
var _lunge_velocity: Vector3 = Vector3.ZERO
var _camera: Camera3D = null
var _shooter: Node3D = null
var _target_hitbox: HitboxComponent = null
var _is_lunging_attack: bool = false


func is_meleeing() -> bool:
	return _active


func is_lunging() -> bool:
	return _active and _lunge_timer > 0.0


func is_lunging_attack() -> bool:
	return _active and _is_lunging_attack


func get_melee_progress() -> float:
	if not _active:
		return 0.0
	return clampf(_elapsed / MELEE_DURATION, 0.0, 1.0)


func get_lunge_velocity() -> Vector3:
	return _lunge_velocity


func get_viewmodel_slash_offset() -> Transform3D:
	if not _active:
		return Transform3D.IDENTITY
	var u: float = clampf(_elapsed / MELEE_DURATION, 0.0, 1.0)
	var duck: float = sin(u * PI)
	var xform := Transform3D.IDENTITY
	xform = xform.rotated(Vector3.UP, deg_to_rad(22.0 * duck))
	xform = xform.rotated(Vector3.RIGHT, deg_to_rad(-34.0 * duck))
	xform.origin = Vector3(-0.18 * duck, -0.32 * duck, 0.08 * duck)
	return xform


func try_melee(camera: Camera3D, shooter: Node3D, move_input: Vector2) -> bool:
	if _active or camera == null or shooter == null:
		return false

	_active = true
	_elapsed = 0.0
	_hit_applied = false
	_camera = camera
	_shooter = shooter
	_lunge_timer = 0.0
	_lunge_velocity = Vector3.ZERO
	_is_lunging_attack = false
	_target_hitbox = null

	var can_lunge: bool = move_input.y >= -0.1
	if can_lunge:
		var candidate: HitboxComponent = _find_cone_target(camera, shooter, LUNGE_RANGE, LUNGE_CONE_COS)
		if candidate != null:
			_target_hitbox = candidate
			var to_target: Vector3 = candidate.global_position - shooter.global_position
			to_target.y = 0.0
			var dist: float = to_target.length()
			if dist > LUNGE_STOP_DIST:
				var dir: Vector3 = to_target / dist
				_lunge_velocity = dir * LUNGE_SPEED
				_lunge_timer = minf((dist - LUNGE_STOP_DIST) / LUNGE_SPEED, LUNGE_DURATION)
				_is_lunging_attack = true

	AudioManager.play_2d(&"melee_swing", -3.0, randf_range(0.95, 1.08))
	return true


func _physics_process(delta: float) -> void:
	if not _active:
		return

	_elapsed += delta
	if _lunge_timer > 0.0:
		_lunge_timer = maxf(_lunge_timer - delta, 0.0)
		if _lunge_timer <= 0.0:
			_lunge_velocity = Vector3.ZERO

	if not _hit_applied and _elapsed >= HIT_TIMING_SEC:
		_hit_applied = true
		_resolve_melee_hit()

	if _elapsed >= MELEE_DURATION:
		_active = false
		_lunge_timer = 0.0
		_lunge_velocity = Vector3.ZERO
		_target_hitbox = null


func _resolve_melee_hit() -> void:
	if _camera == null or _shooter == null:
		return
	var hb: HitboxComponent = _target_hitbox
	if hb == null or not is_instance_valid(hb) or hb.health_component == null or hb.health_component.is_dead:
		hb = _find_cone_target(_camera, _shooter, SLASH_RANGE, SLASH_CONE_COS)
	elif hb.global_position.distance_to(_camera.global_position) > LUNGE_RANGE + 0.6:
		hb = _find_cone_target(_camera, _shooter, SLASH_RANGE, SLASH_CONE_COS)

	if hb == null:
		return

	var ev := DamageEvent.create(MELEE_DAMAGE, &"melee", _shooter, &"knife")
	ev.hit_position = hb.global_position
	var killed: bool = hb.receive_damage(ev, 1.0)
	EventBus.hit_confirmed.emit(false, killed, ev.amount)
	if _shooter != null:
		var rig: Object = _shooter.get("camera_rig")
		if rig != null and rig.has_method(&"add_trauma_punch"):
			rig.call(&"add_trauma_punch", -2.2, 3.0)
	AudioManager.play_2d(&"melee_hit", -2.5, randf_range(0.94, 1.06))


func _find_cone_target(camera: Camera3D, shooter: Node3D, max_dist: float, min_cos: float) -> HitboxComponent:
	var origin: Vector3 = camera.global_position
	var fwd: Vector3 = -camera.global_basis.z
	var space_state: PhysicsDirectSpaceState3D = camera.get_world_3d().direct_space_state
	var shape := SphereShape3D.new()
	shape.radius = max_dist
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = shape
	params.transform = Transform3D(Basis.IDENTITY, origin)
	params.collision_mask = 8 # Hitbox layer
	params.collide_with_areas = true
	params.collide_with_bodies = false

	var hits: Array[Dictionary] = space_state.intersect_shape(params, 24)
	var best_hb: HitboxComponent = null
	var best_score: float = -1.0

	for entry: Dictionary in hits:
		var collider: Object = entry.get("collider", null)
		if not (collider is HitboxComponent):
			continue
		var hb: HitboxComponent = collider as HitboxComponent
		if hb.health_component == null or hb.health_component.is_dead:
			continue
		if hb.owner_entity == shooter:
			continue
		var to_hb: Vector3 = hb.global_position - origin
		var dist: float = to_hb.length()
		if dist <= 0.001 or dist > max_dist:
			continue
		var dot: float = fwd.dot(to_hb / dist)
		if dot < min_cos:
			continue

		# Verify unobstructed line of sight against World (layer 1).
		var los := PhysicsRayQueryParameters3D.create(origin, hb.global_position, 1)
		los.collide_with_areas = false
		los.collide_with_bodies = true
		if not space_state.intersect_ray(los).is_empty():
			continue

		var score: float = dot - dist * 0.05
		if score > best_score:
			best_score = score
			best_hb = hb

	return best_hb
