class_name ProjectileBase
extends Node3D
## Pooled swept-raycast explosive projectile for Ray Gun plasma bolts
## and Pack-a-Punched Mustang & Sally rounds (zero tunneling at 120 FPS).

@export var pool_key: StringName = &"ray_gun_bolt"
@export var fx_color: Color = Color(0.25, 1.0, 0.38, 1.0)
@export var max_lifetime_sec: float = 3.5

var _velocity: Vector3 = Vector3.ZERO
var _gravity: float = 0.0
var _splash_radius: float = 3.2
var _splash_damage: float = 1000.0
var _self_damage_scale: float = 0.12
var _shooter: Node = null
var _shooter_rid: RID = RID()
var _weapon_id: StringName = &""
var _pool_manager: PoolManager = null
var _lifetime: float = 0.0
var _active: bool = false


func launch(
		origin: Vector3,
		direction: Vector3,
		speed: float,
		gravity: float,
		splash_radius: float,
		splash_damage: float,
		self_damage_scale: float,
		shooter: Node,
		weapon_id: StringName,
		pool_manager: PoolManager
) -> void:
	global_position = origin
	var dir: Vector3 = direction.normalized() if direction.length_squared() > 0.0001 else Vector3.FORWARD
	_velocity = dir * speed
	_gravity = gravity
	_splash_radius = splash_radius
	_splash_damage = splash_damage
	_self_damage_scale = self_damage_scale
	_shooter = shooter
	_shooter_rid = (shooter as CollisionObject3D).get_rid() if shooter is CollisionObject3D else RID()
	_weapon_id = weapon_id
	_pool_manager = pool_manager
	_lifetime = max_lifetime_sec
	_active = true
	var up_vec: Vector3 = Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	look_at(origin + dir, up_vec)


func on_pool_acquire() -> void:
	_active = true
	_lifetime = max_lifetime_sec


func on_pool_release() -> void:
	_active = false
	_velocity = Vector3.ZERO
	_shooter = null
	_shooter_rid = RID()


func _physics_process(delta: float) -> void:
	if not _active:
		return
	_lifetime -= delta
	if _lifetime <= 0.0:
		_detonate_at(global_position)
		return

	_velocity.y -= _gravity * delta
	var cur_pos: Vector3 = global_position
	var next_pos: Vector3 = cur_pos + _velocity * delta

	var world: World3D = get_world_3d()
	if world != null:
		var space_state: PhysicsDirectSpaceState3D = world.direct_space_state
		var query := PhysicsRayQueryParameters3D.create(cur_pos, next_pos, 13) # World 1 | EnemyBody 4 | Hitbox 8
		query.collide_with_bodies = true
		query.collide_with_areas = true
		if _shooter_rid.is_valid():
			query.exclude = [_shooter_rid]
		var hit: Dictionary = space_state.intersect_ray(query)
		if not hit.is_empty():
			var hit_pos: Vector3 = hit["position"]
			var hit_normal: Vector3 = hit["normal"]
			_detonate_at(hit_pos + hit_normal * 0.08)
			return

	global_position = next_pos


func _detonate_at(pos: Vector3) -> void:
	if not _active:
		return
	_active = false
	ExplosionHelper.detonate(
		get_world_3d(),
		pos,
		_splash_radius,
		_splash_damage,
		_shooter,
		_weapon_id,
		_pool_manager,
		_self_damage_scale,
		fx_color
	)
	if _pool_manager != null:
		_pool_manager.release(pool_key, self)
	else:
		visible = false
