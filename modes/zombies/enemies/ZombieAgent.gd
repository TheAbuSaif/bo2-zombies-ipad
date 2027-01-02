class_name ZombieAgent
extends BaseAgent
## Pooled BO2 Zombie enemy extending core BaseAgent.
## Supports barricade approach/tear/vault flow, Explosive Crawlers,
## Lava-Ignited exploding zombies, downed-player respect, and drop-in Mixamo rigs.

const STAND_COLLIDER_HEIGHT: float = 1.78
const CRAWL_COLLIDER_HEIGHT: float = 0.80
const XRAY_SHADER: Shader = preload("res://modes/zombies/enemies/shaders/zombie_xray_outline.gdshader")
static var _xray_mat: ShaderMaterial = null

@export var attack_damage: float = 34.0
@export var attack_range: float = 1.70
@export var attack_windup_sec: float = 0.42
@export var attack_cooldown_sec: float = 1.30
@export var death_duration_sec: float = 1.35
@export var barricade_tear_interval_sec: float = 1.15
@export var vault_duration_sec: float = 0.65

@onready var visual_rig: Node3D = $VisualRig
@onready var rig_adapter: MixamoRigAdapter = $MixamoRigAdapter
@onready var _head_hitbox: HitboxComponent = $VisualRig/HeadAnchor/HeadHitbox
@onready var _torso_hitbox: HitboxComponent = $VisualRig/TorsoAnchor/TorsoHitbox
@onready var _limb_hitbox: HitboxComponent = $VisualRig/LimbAnchor/LimbHitbox
@onready var _fire_aura: Node3D = $VisualRig/TorsoAnchor/FireAura
var _fire_flames: GPUParticles3D = null
var _fire_smoke: GPUParticles3D = null
var _fire_light: OmniLight3D = null

var pool_manager: PoolManager = null
var assigned_barricade: BarricadeWindow = null
var is_crawler: bool = false
var is_ignited: bool = false
var is_xray_highlighted: bool = false

var _attack_cooldown: float = 0.0
var _hit_flash_timer: float = 0.0
var _death_timer: float = 0.0
var _claimed_slot_pos: Vector3 = Vector3.ZERO
var _tear_timer: float = 0.0
var _vault_progress: float = 0.0
var _vault_points: Dictionary = {}
var _is_vaulting: bool = false
var _last_damage_event: DamageEvent = null
var _fire_pulse_phase: float = 0.0
var _groan_timer: float = 4.0


func _ready() -> void:
	super._ready()
	add_to_group(&"zombies")
	if _fire_aura != null:
		_fire_flames = _fire_aura.get_node_or_null("BodyFlames") as GPUParticles3D
		_fire_smoke = _fire_aura.get_node_or_null("BodySmoke") as GPUParticles3D
		_fire_light = _fire_aura.get_node_or_null("FireLight") as OmniLight3D
	if rig_adapter != null:
		rig_adapter.setup(visual_rig, _head_hitbox, _torso_hitbox, _limb_hitbox)
	_set_fire_aura_active(false)
	if health_component != null:
		health_component.damaged.connect(_on_damaged)
		health_component.died.connect(_on_died)

	state_machine.register_state(&"barricade_approach", _BarricadeApproachState.new(), self)
	state_machine.register_state(&"barricade_tear", _BarricadeTearState.new(), self)
	state_machine.register_state(&"vault", _VaultState.new(), self)
	state_machine.register_state(&"chase", _ChaseState.new(), self)
	state_machine.register_state(&"attack", _AttackState.new(), self)
	state_machine.register_state(&"dead", _DeadState.new(), self)


func set_xray_highlight(enabled: bool) -> void:
	if is_xray_highlighted == enabled:
		return
	is_xray_highlighted = enabled
	var overlay: Material = null
	if enabled:
		if _xray_mat == null and XRAY_SHADER != null:
			_xray_mat = ShaderMaterial.new()
			_xray_mat.shader = XRAY_SHADER
		overlay = _xray_mat
	if visual_rig != null:
		_apply_xray_recursive(visual_rig, overlay)


func _apply_xray_recursive(node: Node, overlay: Material) -> void:
	if node is MeshInstance3D:
		var nlow: String = node.name.to_lower()
		if not nlow.contains("eye") and not nlow.contains("fire") and not nlow.contains("smoke"):
			(node as MeshInstance3D).material_overlay = overlay
	for child: Node in node.get_children():
		_apply_xray_recursive(child, overlay)


func _set_fire_aura_active(active: bool) -> void:
	if _fire_aura != null:
		_fire_aura.visible = active
	if _fire_flames != null:
		_fire_flames.emitting = active
		if active:
			_fire_flames.restart()
	if _fire_smoke != null:
		_fire_smoke.emitting = active
		if active:
			_fire_smoke.restart()
	if _fire_light != null:
		_fire_light.visible = active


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
	set_xray_highlight(false)
	pool_manager = p_pool_manager
	is_crawler = false
	is_ignited = false
	_last_damage_event = null
	_attack_cooldown = 0.0
	_hit_flash_timer = 0.0
	_death_timer = 0.0
	_tear_timer = 0.0
	_vault_progress = 0.0
	_is_vaulting = false
	_groan_timer = randf_range(1.2, 5.0)
	_restore_standing_collider()
	_set_fire_aura_active(false)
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
		reset_stuck_tracker()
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
	set_xray_highlight(false)
	super.on_pool_release()
	is_crawler = false
	is_ignited = false
	_last_damage_event = null
	_restore_standing_collider()
	_set_fire_aura_active(false)
	if health_component != null:
		health_component.damage_taken_multiplier = 1.0
	_set_hitboxes_enabled(false)
	_is_vaulting = false
	if rig_adapter != null:
		rig_adapter.reset_pose()


func become_crawler() -> void:
	if is_crawler or not is_active or _is_vaulting or state_machine.current_state_id == &"dead":
		return
	is_crawler = true
	move_speed = randf_range(0.92, 1.15)
	if body_collider != null and body_collider.shape is CapsuleShape3D:
		(body_collider.shape as CapsuleShape3D).height = CRAWL_COLLIDER_HEIGHT
		body_collider.position.y = CRAWL_COLLIDER_HEIGHT * 0.5
	if rig_adapter != null:
		rig_adapter.play_state(&"crawl")


func ignite_from_lava() -> void:
	if is_ignited or not is_active or state_machine.current_state_id == &"dead":
		return
	is_ignited = true
	_fire_pulse_phase = randf() * TAU
	_set_fire_aura_active(true)
	AudioManager.play_3d(&"sfx_lava_sizzle", global_position, -9.0, randf_range(0.9, 1.15), 18.0)


func _restore_standing_collider() -> void:
	if body_collider != null and body_collider.shape is CapsuleShape3D:
		(body_collider.shape as CapsuleShape3D).height = STAND_COLLIDER_HEIGHT
		body_collider.position.y = STAND_COLLIDER_HEIGHT * 0.5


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
	if is_crawler:
		return &"crawl"
	if move_speed < 2.0:
		return &"walk"
	if move_speed < 3.4:
		return &"shamble"
	return &"run"


func _is_target_downed() -> bool:
	return target_node != null and is_instance_valid(target_node) and bool(target_node.get("is_downed"))


func _physics_process(delta: float) -> void:
	if not is_active:
		return
	if _attack_cooldown > 0.0:
		_attack_cooldown = maxf(_attack_cooldown - delta, 0.0)
	if _hit_flash_timer > 0.0:
		_hit_flash_timer = maxf(_hit_flash_timer - delta, 0.0)
	if is_ignited and _fire_light != null:
		_fire_pulse_phase += delta * 14.0
		_fire_light.light_energy = 1.65 + sin(_fire_pulse_phase) * 0.45 + cos(_fire_pulse_phase * 2.3) * 0.25
	if state_machine.current_state_id != &"dead":
		_groan_timer -= delta
		if _groan_timer <= 0.0:
			_groan_timer = randf_range(3.8, 8.8)
			if _distance_to_target_horiz() <= 32.0:
				AudioManager.play_zombie_vocal(&"groan", global_position, -2.5)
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
	if target_node == null or not is_instance_valid(target_node) or _is_target_downed():
		return
	if _distance_to_target_horiz() > attack_range + 0.55:
		return
	var target_hc: HealthComponent = target_node.get_node_or_null("HealthComponent") as HealthComponent
	if target_hc == null or target_hc.is_dead:
		return
	var ev := DamageEvent.create(attack_damage, &"zombie_melee", self, &"zombie")
	ev.hit_position = target_node.global_position
	target_hc.apply_damage(ev)


func _on_damaged(event: DamageEvent, cur: float, _max: float) -> void:
	_last_damage_event = event
	_hit_flash_timer = 0.08
	if not is_crawler and cur > 0.0 and not _is_vaulting and event != null and event.damage_type == &"explosive":
		become_crawler()
	elif rig_adapter != null and state_machine.current_state_id != &"dead":
		rig_adapter.apply_hit_flinch()


func _on_died(event: DamageEvent) -> void:
	if event != null:
		_last_damage_event = event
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
		if z != null:
			z.reset_stuck_tracker()
			if z.rig_adapter != null:
				z.rig_adapter.play_state(z._get_locomotion_clip())

	func physics_update(delta: float) -> void:
		var z: ZombieAgent = agent as ZombieAgent
		if z == null:
			return
		if z.target_node == null or not is_instance_valid(z.target_node):
			return
		var y_diff: float = absf(z.target_node.global_position.y - z.global_position.y)
		if z._is_target_downed():
			var d: float = z._distance_to_target_horiz()
			if d <= 2.8 and y_diff <= 1.85:
				z.velocity.x = 0.0
				z.velocity.z = 0.0
				z._face_world_pos(z.target_node.global_position, delta)
				if z.rig_adapter != null:
					z.rig_adapter.update_pose(delta, 0.2)
				return
		elif z._attack_cooldown <= 0.0 and z._distance_to_target_horiz() <= z.attack_range and y_diff <= 1.85:
			state_machine.transition_to(&"attack")
			return

		# Smart multi-floor descent guidance & anti-softlock recovery for 2nd-floor / Back-Alley stragglers.
		var override_goal := Vector3.INF
		var stuck_sec: float = z.get_stuck_duration()
		if z.global_position.y > 2.6 and z.target_node.global_position.y < 1.8 and stuck_sec >= 1.6:
			override_goal = z._get_nearest_upper_exit(z.global_position)
		if stuck_sec >= 7.5 and z.global_position.distance_to(z.target_node.global_position) > 9.0:
			z._try_relocate_if_trapped()
			return

		z.step_navigation_movement(delta, -1.0, z._compute_horde_separation(), override_goal)
		if z.rig_adapter != null:
			z.rig_adapter.update_pose(delta, z.move_speed)


class _AttackState extends AIState:
	var _timer: float = 0.0
	var _struck: bool = false

	func enter() -> void:
		_timer = 0.0
		_struck = false
		var z: ZombieAgent = agent as ZombieAgent
		if z != null:
			if z.rig_adapter != null and not z.is_crawler:
				z.rig_adapter.play_state(&"swipe")
			AudioManager.play_zombie_vocal(&"attack", z.global_position, -1.0)

	func physics_update(delta: float) -> void:
		var z: ZombieAgent = agent as ZombieAgent
		if z == null:
			return
		if z._is_target_downed():
			state_machine.transition_to(&"chase")
			return
		_timer += delta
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
		z.set_xray_highlight(false)
		if z.is_ignited:
			var ev: DamageEvent = z._last_damage_event
			var suppress_explosion: bool = ev != null and (ev.is_headshot or ev.damage_type == &"nuke")
			if not suppress_explosion:
				ExplosionHelper.detonate(
					z.get_world_3d(),
					z.global_position + Vector3(0.0, 0.9, 0.0),
					2.7,
					110.0,
					z,
					&"lava_zombie",
					z.pool_manager,
					0.0,
					Color(1.0, 0.36, 0.06, 1.0),
					24.0
				)
			z.is_ignited = false
		z._set_fire_aura_active(false)
		z._death_timer = z.death_duration_sec
		z._set_hitboxes_enabled(false)
		if z.body_collider != null:
			z.body_collider.set_deferred(&"disabled", true)
		if z.nav_controller != null:
			z.nav_controller.unregister_agent(z)
		if z.rig_adapter != null:
			var is_hs: bool = z._last_damage_event != null and z._last_damage_event.is_headshot
			z.rig_adapter.play_death(z.is_crawler, is_hs)
		AudioManager.play_zombie_vocal(&"death", z.global_position, -1.5)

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


func _get_nearest_upper_exit(pos: Vector3) -> Vector3:
	# Exact 2nd-floor stair-tops and balcony drop-down ledges across Power, Diner, and Bank.
	var exits: Array[Vector3] = [
		Vector3(21.6, 4.0, -3.2),  # Power staircase descent
		Vector3(17.8, 4.0, 7.5),   # Power balcony drop-down into Plaza
		Vector3(-21.6, 4.0, -3.2), # Diner staircase descent
		Vector3(-17.8, 4.0, 7.5),  # Diner balcony drop-down into Plaza
		Vector3(9.9, 4.0, -20.8),  # Bank staircase descent
		Vector3(-4.5, 4.0, -17.0), # Bank balcony drop-down into Plaza
	]
	var best: Vector3 = exits[0]
	var best_d: float = 9999.0
	for pt: Vector3 in exits:
		var d: float = pos.distance_to(pt)
		if d < best_d:
			best_d = d
			best = pt
	return best


func _try_relocate_if_trapped() -> void:
	var zm: ZoneManager = get_tree().get_first_node_in_group(&"zone_manager") as ZoneManager
	if zm == null or target_node == null or not is_instance_valid(target_node):
		reset_stuck_tracker()
		return
	var active_wins: Array[BarricadeWindow] = zm.get_active_barricades()
	if active_wins.is_empty():
		reset_stuck_tracker()
		return
	# Prefer a ground-floor window within 10..34m of the player so the zombie rejoins the fight immediately.
	var best_win: BarricadeWindow = active_wins[0]
	var best_score: float = -9999.0
	for w: BarricadeWindow in active_wins:
		var d: float = w.global_position.distance_to(target_node.global_position)
		var sc: float = 0.0
		if w.global_position.y < 1.5:
			sc += 20.0
		if d >= 9.0 and d <= 34.0:
			sc += 15.0 - absf(d - 18.0) * 0.4
		else:
			sc -= absf(d - 18.0) * 0.5
		if sc > best_score:
			best_score = sc
			best_win = w
	_cleanup_barricade_claims()
	assigned_barricade = best_win
	global_position = best_win.get_spawn_position()
	velocity = Vector3.ZERO
	reset_stuck_tracker()
	if nav_controller != null:
		nav_controller.unregister_agent(self)
	_claimed_slot_pos = best_win.claim_slot(self)
	state_machine.transition_to(&"barricade_approach")
