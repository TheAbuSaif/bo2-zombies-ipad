class_name ZombieAgent
extends BaseAgent
## Pooled BO2 Zombie enemy extending core BaseAgent.
## Supports barricade approach/tear/vault flow and drop-in Mixamo Skeleton3D via MixamoRigAdapter.

@export var attack_damage: float = 34.0
@export var attack_range: float = 1.70
@export var attack_windup_sec: float = 0.42
@export var attack_cooldown_sec: float = 1.30
@export var death_duration_sec: float = 1.05
@export var barricade_tear_interval_sec: float = 1.15
@export var vault_duration_sec: float = 0.65

@onready var visual_rig: Node3D = $VisualRig
@onready var rig_adapter: MixamoRigAdapter = $MixamoRigAdapter
@onready var _head_hitbox: HitboxComponent = $VisualRig/HeadAnchor/HeadHitbox
@onready var _torso_hitbox: HitboxComponent = $VisualRig/TorsoAnchor/TorsoHitbox
@onready var _limb_hitbox: HitboxComponent = $VisualRig/LimbAnchor/LimbHitbox

var pool_manager: PoolManager = null
var assigned_barricade: BarricadeWindow = null

var _attack_cooldown: float = 0.0
var _hit_flash_timer: float = 0.0
var _death_timer: float = 0.0
var _claimed_slot_pos: Vector3 = Vector3.ZERO
var _tear_timer: float = 0.0
var _vault_progress: float = 0.0
var _vault_points: Dictionary = {}
var _is_vaulting: bool = false


func _ready() -> void:
	super._ready()
	add_to_group(&"zombies")
	if rig_adapter != null:
		rig_adapter.setup(visual_rig, _head_hitbox, _torso_hitbox, _limb_hitbox)
	if health_component != null:
		health_component.damaged.connect(_on_damaged)
		health_component.died.connect(_on_died)

	state_machine.register_state(&"barricade_approach", _BarricadeApproachState.new(), self)
	state_machine.register_state(&"barricade_tear", _BarricadeTearState.new(), self)
	state_machine.register_state(&"vault", _VaultState.new(), self)
	state_machine.register_state(&"chase", _ChaseState.new(), self)
	state_machine.register_state(&"attack", _AttackState.new(), self)
	state_machine.register_state(&"dead", _DeadState.new(), self)


func spawn_zombie(
		spawn_pos: Vector3,
		target: Node3D,
		max_hp: float,
		speed: float,
		p_nav_controller: StaggeredNavController,
		p_pool_manager: PoolManager,
		p_barricade: BarricadeWindow = null,
		nav_layers_mask: int = 1
) -> void:
	_cleanup_barricade_claims()
	pool_manager = p_pool_manager
	_attack_cooldown = 0.0
	_hit_flash_timer = 0.0
	_death_timer = 0.0
	_tear_timer = 0.0
	_vault_progress = 0.0
	_is_vaulting = false
	_set_hitboxes_enabled(true)
	if nav_agent != null:
		nav_agent.navigation_layers = nav_layers_mask
	if rig_adapter != null:
		rig_adapter.reset_pose()

	if p_barricade != null:
		assigned_barricade = p_barricade
		global_position = p_barricade.get_spawn_position()
		velocity = Vector3.ZERO
		target_node = target
		move_speed = speed
		nav_controller = p_nav_controller
		is_active = true
		if body_collider != null:
			body_collider.disabled = false
		if health_component != null:
			health_component.reset_health(max_hp)
		_claimed_slot_pos = p_barricade.claim_slot(self)
		var to_slot: Vector3 = _claimed_slot_pos - global_position
		to_slot.y = 0.0
		if to_slot.length_squared() > 0.01:
			rotation.y = atan2(-to_slot.x, -to_slot.z)
		state_machine.transition_to(&"barricade_approach")
	else:
		activate_at(spawn_pos, target, max_hp, speed, p_nav_controller)
		state_machine.transition_to(&"chase")


func on_pool_release() -> void:
	_cleanup_barricade_claims()
	super.on_pool_release()
	_set_hitboxes_enabled(false)
	_is_vaulting = false
	if rig_adapter != null:
		rig_adapter.reset_pose()


func _cleanup_barricade_claims() -> void:
	if assigned_barricade != null and is_instance_valid(assigned_barricade):
		assigned_barricade.release_slot(self)
		assigned_barricade.notify_vault_finished(self)
	assigned_barricade = null
	_is_vaulting = false


func _set_hitboxes_enabled(enabled: bool) -> void:
	for hb: HitboxComponent in [_head_hitbox, _torso_hitbox, _limb_hitbox]:
		if hb != null:
			hb.set_deferred(&"monitorable", enabled)


func _get_locomotion_clip() -> StringName:
	if move_speed < 2.7:
		return &"walk"
	if move_speed < 4.1:
		return &"shamble"
	return &"run"


func _physics_process(delta: float) -> void:
	if not is_active:
		return
	if _attack_cooldown > 0.0:
		_attack_cooldown = maxf(_attack_cooldown - delta, 0.0)
	if _hit_flash_timer > 0.0:
		_hit_flash_timer = maxf(_hit_flash_timer - delta, 0.0)
	state_machine.physics_step(delta)


func _distance_to_target_horiz() -> float:
	if target_node == null or not is_instance_valid(target_node):
		return 999.0
	var d: Vector3 = target_node.global_position - global_position
	d.y = 0.0
	return d.length()


func _step_direct_toward(world_pos: Vector3, delta: float, speed_override: float = -1.0) -> float:
	var speed: float = speed_override if speed_override >= 0.0 else move_speed
	var to_pos: Vector3 = world_pos - global_position
	to_pos.y = 0.0
	var dist: float = to_pos.length()
	var dir := Vector3.ZERO
	if dist > 0.05:
		dir = to_pos / dist
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	if not is_on_floor():
		velocity.y -= gravity * delta
	elif velocity.y < 0.0:
		velocity.y = -0.5
	if dir.length_squared() > 0.01:
		var target_yaw: float = atan2(-dir.x, -dir.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, clampf(delta * turn_speed, 0.0, 1.0))
	move_and_slide()
	return dist


func _face_world_pos(world_pos: Vector3, delta: float) -> void:
	var to_pos: Vector3 = world_pos - global_position
	to_pos.y = 0.0
	if to_pos.length_squared() > 0.001:
		var target_yaw: float = atan2(-to_pos.x, -to_pos.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, clampf(delta * turn_speed, 0.0, 1.0))


func _compute_horde_separation() -> Vector3:
	const SEP_RADIUS: float = 0.78
	const SEP_RADIUS_SQ: float = SEP_RADIUS * SEP_RADIUS
	const MAX_SEP_SPEED: float = 1.9
	var push := Vector3.ZERO
	var my_pos: Vector3 = global_position
	for node: Node in get_tree().get_nodes_in_group(&"zombies"):
		if node == self or not (node is ZombieAgent):
			continue
		var peer: ZombieAgent = node as ZombieAgent
		if not peer.is_active or peer._is_vaulting or peer.state_machine.current_state_id == &"dead":
			continue
		var diff: Vector3 = my_pos - peer.global_position
		diff.y = 0.0
		var dist_sq: float = diff.length_squared()
		if dist_sq > 0.0001 and dist_sq < SEP_RADIUS_SQ:
			var dist: float = sqrt(dist_sq)
			var strength: float = (SEP_RADIUS - dist) / SEP_RADIUS
			push += (diff / dist) * (strength * MAX_SEP_SPEED)
	if push.length() > MAX_SEP_SPEED:
		push = push.normalized() * MAX_SEP_SPEED
	return push


func _try_deal_attack_damage() -> void:
	if target_node == null or not is_instance_valid(target_node):
		return
	if _distance_to_target_horiz() > attack_range + 0.55:
		return
	var target_hc: HealthComponent = target_node.get_node_or_null("HealthComponent") as HealthComponent
	if target_hc == null or target_hc.is_dead:
		return
	var ev := DamageEvent.create(attack_damage, &"zombie_melee", self, &"zombie")
	ev.hit_position = target_node.global_position
	target_hc.apply_damage(ev)
	AudioManager.play_3d(&"zombie_attack", global_position, -4.0, randf_range(0.9, 1.1))


func _on_damaged(_event: DamageEvent, _cur: float, _max: float) -> void:
	_hit_flash_timer = 0.08
	if rig_adapter != null and state_machine.current_state_id != &"dead":
		rig_adapter.apply_hit_flinch()


func _on_died(_event: DamageEvent) -> void:
	if state_machine.current_state_id == &"dead":
		return
	state_machine.transition_to(&"dead")


class _BarricadeApproachState extends AIState:
	func enter() -> void:
		var z: ZombieAgent = agent as ZombieAgent
		if z != null and z.rig_adapter != null:
			z.rig_adapter.play_state(z._get_locomotion_clip())

	func physics_update(delta: float) -> void:
		var z: ZombieAgent = agent as ZombieAgent
		if z == null:
			return
		if z.assigned_barricade == null or not is_instance_valid(z.assigned_barricade):
			if z.nav_controller != null:
				z.nav_controller.register_agent(z)
			state_machine.transition_to(&"chase")
			return
		# Re-attempt claiming an open window slot if currently waiting at QueuePoint.
		z._claimed_slot_pos = z.assigned_barricade.claim_slot(z)
		var dist: float = z._step_direct_toward(z._claimed_slot_pos, delta)
		if z.rig_adapter != null:
			z.rig_adapter.update_pose(delta, z.move_speed)
		if dist <= 0.48:
			if z.assigned_barricade.planks_remaining > 0:
				state_machine.transition_to(&"barricade_tear")
			else:
				state_machine.transition_to(&"vault")


class _BarricadeTearState extends AIState:
	func enter() -> void:
		var z: ZombieAgent = agent as ZombieAgent
		if z == null:
			return
		z._tear_timer = 0.45
		z.velocity = Vector3.ZERO
		if z.rig_adapter != null:
			z.rig_adapter.play_state(&"barricade_tear")

	func physics_update(delta: float) -> void:
		var z: ZombieAgent = agent as ZombieAgent
		if z == null:
			return
		if z.assigned_barricade == null or not is_instance_valid(z.assigned_barricade):
			if z.nav_controller != null:
				z.nav_controller.register_agent(z)
			state_machine.transition_to(&"chase")
			return
		if z.assigned_barricade.planks_remaining <= 0:
			state_machine.transition_to(&"vault")
			return

		z.velocity.x = 0.0
		z.velocity.z = 0.0
		if not z.is_on_floor():
			z.velocity.y -= z.gravity * delta
		z._face_world_pos(z.assigned_barricade.global_position, delta)
		if z.rig_adapter != null:
			z.rig_adapter.update_pose(delta, z.move_speed)

		z._tear_timer -= delta
		if z._tear_timer <= 0.0:
			z.assigned_barricade.tear_one_plank()
			z._tear_timer = z.barricade_tear_interval_sec
			if z.assigned_barricade.planks_remaining <= 0:
				state_machine.transition_to(&"vault")


class _VaultState extends AIState:
	func enter() -> void:
		var z: ZombieAgent = agent as ZombieAgent
		if z == null:
			return
		if z.assigned_barricade == null or not is_instance_valid(z.assigned_barricade):
			state_machine.transition_to(&"chase")
			return
		z._is_vaulting = true
		z._vault_progress = 0.0
		z._vault_points = z.assigned_barricade.get_vault_points()
		z._vault_points["start"] = z.global_position
		z.assigned_barricade.notify_vault_started(z)
		if z.body_collider != null:
			z.body_collider.set_deferred(&"disabled", true)
		if z.rig_adapter != null:
			z.rig_adapter.play_state(z._get_locomotion_clip())

	func physics_update(delta: float) -> void:
		var z: ZombieAgent = agent as ZombieAgent
		if z == null:
			return
		var duration: float = maxf(z.vault_duration_sec, 0.25)
		z._vault_progress = minf(z._vault_progress + delta / duration, 1.0)
		var t: float = z._vault_progress
		var inv: float = 1.0 - t
		var p0: Vector3 = z._vault_points.get("start", z.global_position) as Vector3
		var p1: Vector3 = z._vault_points.get("apex", z.global_position) as Vector3
		var p2: Vector3 = z._vault_points.get("land", z.global_position) as Vector3
		z.global_position = p0 * (inv * inv) + p1 * (2.0 * inv * t) + p2 * (t * t)
		z._face_world_pos(p2, delta)
		if z.rig_adapter != null:
			z.rig_adapter.update_pose(delta, z.move_speed)

		if t >= 1.0:
			z._is_vaulting = false
			if z.body_collider != null:
				z.body_collider.set_deferred(&"disabled", false)
			if z.assigned_barricade != null and is_instance_valid(z.assigned_barricade):
				z.assigned_barricade.notify_vault_finished(z)
			z.assigned_barricade = null
			if z.nav_controller != null:
				z.nav_controller.register_agent(z)
			z.recompute_nav_target()
			state_machine.transition_to(&"chase")


class _ChaseState extends AIState:
	func enter() -> void:
		var z: ZombieAgent = agent as ZombieAgent
		if z != null and z.rig_adapter != null:
			z.rig_adapter.play_state(z._get_locomotion_clip())

	func physics_update(delta: float) -> void:
		var z: ZombieAgent = agent as ZombieAgent
		if z == null:
			return
		if z.target_node == null or not is_instance_valid(z.target_node):
			return
		if z._attack_cooldown <= 0.0 and z._distance_to_target_horiz() <= z.attack_range:
			state_machine.transition_to(&"attack")
			return
		z.step_navigation_movement(delta, -1.0, z._compute_horde_separation())
		if z.rig_adapter != null:
			z.rig_adapter.update_pose(delta, z.move_speed)


class _AttackState extends AIState:
	var _timer: float = 0.0
	var _struck: bool = false

	func enter() -> void:
		_timer = 0.0
		_struck = false
		var z: ZombieAgent = agent as ZombieAgent
		if z != null and z.rig_adapter != null:
			z.rig_adapter.play_state(&"swipe")

	func physics_update(delta: float) -> void:
		var z: ZombieAgent = agent as ZombieAgent
		if z == null:
			return
		_timer += delta
		# Slow step during windup while facing player.
		z.step_navigation_movement(delta, z.move_speed * 0.25, z._compute_horde_separation() * 0.35)
		if z.rig_adapter != null:
			z.rig_adapter.update_pose(delta, z.move_speed)
		if not _struck and _timer >= z.attack_windup_sec:
			_struck = true
			z._try_deal_attack_damage()
		if _timer >= z.attack_windup_sec + 0.25:
			z._attack_cooldown = z.attack_cooldown_sec
			state_machine.transition_to(&"chase")


class _DeadState extends AIState:
	func enter() -> void:
		var z: ZombieAgent = agent as ZombieAgent
		if z == null:
			return
		z._cleanup_barricade_claims()
		z._death_timer = z.death_duration_sec
		z._set_hitboxes_enabled(false)
		if z.body_collider != null:
			z.body_collider.set_deferred(&"disabled", true)
		if z.nav_controller != null:
			z.nav_controller.unregister_agent(z)
		if z.rig_adapter != null:
			z.rig_adapter.play_state(&"death")
		AudioManager.play_3d(&"zombie_death", z.global_position, -5.0, randf_range(0.85, 1.15))

	func physics_update(delta: float) -> void:
		var z: ZombieAgent = agent as ZombieAgent
		if z == null:
			return
		z._death_timer -= delta
		if z.rig_adapter != null:
			z.rig_adapter.update_pose(delta, z.move_speed)
		if z._death_timer <= 0.0:
			if z.pool_manager != null:
				z.pool_manager.release(&"zombie", z)
