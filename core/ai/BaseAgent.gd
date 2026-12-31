class_name BaseAgent
extends CharacterBody3D
## Mode-agnostic AI agent base shared by Phase 1 Zombies and Phase 2 Campaign enemies.
## Handles pooling lifecycle, hitbox RID caching (for bullet penetration deduplication),
## gravity, and NavMesh steering with direct-steer fallback.

@export var gravity: float = 22.0
@export var turn_speed: float = 8.5

@onready var nav_agent: NavigationAgent3D = $NavigationAgent3D
@onready var health_component: HealthComponent = $HealthComponent
@onready var state_machine: StateMachine = $StateMachine
@onready var body_collider: CollisionShape3D = $CollisionShape3D

var target_node: Node3D = null
var move_speed: float = 2.4
var nav_controller: StaggeredNavController = null
var is_active: bool = false

var _hitbox_rids: Array[RID] = []


func _ready() -> void:
	add_to_group(&"enemies")
	collision_layer = 4
	collision_mask = 3
	_cache_hitbox_rids(self)


func _cache_hitbox_rids(node: Node) -> void:
	if node is HitboxComponent:
		_hitbox_rids.append((node as HitboxComponent).get_rid())
	for child: Node in node.get_children():
		_cache_hitbox_rids(child)


func get_hitbox_rids() -> Array[RID]:
	return _hitbox_rids


func activate_at(spawn_pos: Vector3, target: Node3D, max_hp: float, speed: float, p_nav_controller: StaggeredNavController) -> void:
	global_position = spawn_pos
	velocity = Vector3.ZERO
	target_node = target
	move_speed = speed
	nav_controller = p_nav_controller
	is_active = true
	if body_collider != null:
		body_collider.disabled = false
	if health_component != null:
		health_component.reset_health(max_hp)
	if nav_controller != null:
		nav_controller.register_agent(self)
	recompute_nav_target()


func on_pool_acquire() -> void:
	is_active = true
	velocity = Vector3.ZERO
	if body_collider != null:
		body_collider.disabled = false


func on_pool_release() -> void:
	is_active = false
	velocity = Vector3.ZERO
	target_node = null
	if nav_controller != null:
		nav_controller.unregister_agent(self)
	if state_machine != null:
		state_machine.clear_state()
	if body_collider != null:
		body_collider.disabled = true


func recompute_nav_target() -> void:
	if not is_active or target_node == null or not is_instance_valid(target_node) or nav_agent == null:
		return
	nav_agent.target_position = target_node.global_position


func step_navigation_movement(delta: float, speed_override: float = -1.0, extra_horiz_vel: Vector3 = Vector3.ZERO) -> void:
	var speed: float = speed_override if speed_override >= 0.0 else move_speed
	var desired_dir := Vector3.ZERO

	if target_node != null and is_instance_valid(target_node) and speed > 0.0:
		var nav_map: RID = nav_agent.get_navigation_map() if nav_agent != null else RID()
		var use_nav: bool = nav_agent != null and nav_map.is_valid() and NavigationServer3D.map_get_iteration_id(nav_map) > 0
		var steer_pos: Vector3 = target_node.global_position
		if use_nav and not nav_agent.is_navigation_finished():
			steer_pos = nav_agent.get_next_path_position()
		var to_steer: Vector3 = steer_pos - global_position
		to_steer.y = 0.0
		if to_steer.length_squared() > 0.01:
			desired_dir = to_steer.normalized()

	var combined_horiz := desired_dir * speed + Vector3(extra_horiz_vel.x, 0.0, extra_horiz_vel.z)
	var max_horiz_speed: float = maxf(speed * 1.15, speed + 0.5)
	if combined_horiz.length() > max_horiz_speed:
		combined_horiz = combined_horiz.normalized() * max_horiz_speed

	velocity.x = combined_horiz.x
	velocity.z = combined_horiz.z
	velocity.y = minf(velocity.y, 0.0)
	if not is_on_floor():
		velocity.y -= gravity * delta
	elif velocity.y < 0.0:
		velocity.y = -0.5

	if desired_dir.length_squared() > 0.01:
		var target_yaw: float = atan2(-desired_dir.x, -desired_dir.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, clampf(delta * turn_speed, 0.0, 1.0))

	move_and_slide()
	velocity.y = minf(velocity.y, 0.0)
