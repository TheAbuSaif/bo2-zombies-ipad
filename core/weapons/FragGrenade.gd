class_name FragGrenade
extends Node3D
## Pooled cookable BO2 Frag grenade with swept-ray bounce physics and pulsing beacon.

const GRAVITY: float = 18.5
const RESTITUTION: float = 0.45
const GROUND_DAMPING: float = 0.78
const SPLASH_RADIUS: float = 4.6
const SPLASH_DAMAGE: float = 650.0
const SELF_DAMAGE_SCALE: float = 0.08

@onready var _beacon: MeshInstance3D = get_node_or_null("Beacon") as MeshInstance3D

var _velocity: Vector3 = Vector3.ZERO
var _fuse_timer: float = 4.0
var _shooter: Node = null
var _pool_manager: PoolManager = null
var _active: bool = false
var _spin_phase: float = 0.0


func throw_from(
		origin: Vector3,
		velocity: Vector3,
		remaining_fuse: float,
		shooter: Node,
		pool_manager: PoolManager
) -> void:
	global_position = origin
	_velocity = velocity
	_fuse_timer = maxf(remaining_fuse, 0.05)
	_shooter = shooter
	_pool_manager = pool_manager
	_active = true
	_spin_phase = 0.0
	if _beacon != null:
		_beacon.visible = false


func on_pool_acquire() -> void:
	_active = true
	_spin_phase = 0.0


func on_pool_release() -> void:
	_active = false
	_velocity = Vector3.ZERO
	_shooter = null
	if _beacon != null:
		_beacon.visible = false


func _physics_process(delta: float) -> void:
	if not _active:
		return
	_fuse_timer -= delta
	if _fuse_timer <= 0.0:
		_detonate()
		return

	if _beacon != null:
		if _fuse_timer <= 1.2:
			_beacon.visible = fmod(_fuse_timer, 0.18) < 0.09
		else:
			_beacon.visible = false

	_velocity.y -= GRAVITY * delta
	var cur_pos: Vector3 = global_position
	var next_pos: Vector3 = cur_pos + _velocity * delta
	var move_vec: Vector3 = next_pos - cur_pos

	if move_vec.length_squared() > 0.00001:
		var world: World3D = get_world_3d()
		if world != null:
			var space_state: PhysicsDirectSpaceState3D = world.direct_space_state
			var query := PhysicsRayQueryParameters3D.create(cur_pos, next_pos + move_vec.normalized() * 0.08, 5) # World 1 | EnemyBody 4
			query.collide_with_bodies = true
			query.collide_with_areas = false
			var hit: Dictionary = space_state.intersect_ray(query)
			if not hit.is_empty():
				var n: Vector3 = hit["normal"]
				var hit_pos: Vector3 = hit["position"]
				global_position = hit_pos + n * 0.10
				if _velocity.length() > 1.8:
					AudioManager.play_3d(&"frag_bounce", global_position, -8.0, randf_range(0.9, 1.15), 22.0)
				_velocity = _velocity.bounce(n) * RESTITUTION
				if n.y > 0.65:
					_velocity.x *= GROUND_DAMPING
					_velocity.z *= GROUND_DAMPING
					if absf(_velocity.y) < 0.8:
						_velocity.y = 0.0
				return

	global_position = next_pos
	if _velocity.length_squared() > 0.25:
		_spin_phase += delta * 10.0
		rotation = Vector3(_spin_phase, _spin_phase * 0.6, 0.0)


func _detonate() -> void:
	if not _active:
		return
	_active = false
	ExplosionHelper.detonate(
		get_world_3d(),
		global_position,
		SPLASH_RADIUS,
		SPLASH_DAMAGE,
		_shooter,
		&"frag_grenade",
		_pool_manager,
		SELF_DAMAGE_SCALE,
		Color(1.0, 0.56, 0.14, 1.0)
	)
	if _pool_manager != null:
		_pool_manager.release(&"frag_grenade", self)
	else:
		visible = false
