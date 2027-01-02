class_name FPSController
extends CharacterBody3D
## Mode-agnostic BO2-fidelity first-person controller.
## Shared identically by Phase 1 Zombies and Phase 2 Campaign.

@export var base_walk_speed: float = 5.4
@export var sprint_multiplier: float = 1.50
@export var strafe_penalty: float = 0.88
@export var backpedal_penalty: float = 0.78
@export var ground_accel: float = 16.0
@export var ground_friction: float = 14.0
@export var air_accel: float = 3.2
@export var jump_velocity: float = 6.9
@export var gravity: float = 21.0
@export var interact_range: float = 2.7

@onready var input_handler: InputHandler = $InputHandler
@onready var stance_controller: StanceController = $StanceController
@onready var camera_rig: CameraRig = $CameraRig
@onready var health_component: HealthComponent = $HealthComponent
@onready var weapon_manager: WeaponManager = $WeaponManager
@onready var melee_controller: MeleeController = $MeleeController
@onready var _collider: CollisionShape3D = $CollisionShape3D
@onready var _headroom_cast: ShapeCast3D = $HeadroomCast

var is_sprinting: bool = false
var is_downed: bool = false
var controls_enabled: bool = true

var _sprint_recovery_timer: float = 0.0
var _last_interact_prompt: String = ""
var _active_hold_target: Node3D = null
var _last_look_delta: Vector2 = Vector2.ZERO
var _was_grounded: bool = true
var _prev_vertical_vel: float = 0.0
var _step_dist_accum: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	add_to_group(&"player")
	collision_layer = 2
	collision_mask = 69

	stance_controller.setup(self, _collider, _headroom_cast, camera_rig)
	health_component.damaged.connect(_on_player_damaged)
	EventBus.player_health_changed.emit(health_component.current_health, health_component.max_health)


func setup_world(pool_manager: PoolManager) -> void:
	weapon_manager.setup(camera_rig.camera, camera_rig.viewmodel_mount, self, pool_manager)


func set_downed_state(downed: bool) -> void:
	is_downed = downed
	if downed:
		is_sprinting = false
		_active_hold_target = null
		_set_interact_prompt("")
	stance_controller.set_locked_prone(downed)


func start_drink_animation(liquid_color: Color, duration_sec: float = 2.15) -> void:
	is_sprinting = false
	_active_hold_target = null
	_set_interact_prompt("")
	weapon_manager.start_drink_animation(liquid_color, duration_sec)
	camera_rig.trigger_drink_tilt(duration_sec)


func reset_player(spawn_xform: Transform3D, starter_weapon: WeaponData) -> void:
	global_transform = spawn_xform
	velocity = Vector3.ZERO
	is_sprinting = false
	is_downed = false
	_active_hold_target = null
	_sprint_recovery_timer = 0.0
	_was_grounded = true
	_prev_vertical_vel = 0.0
	_step_dist_accum = 0.0
	controls_enabled = true
	input_handler.allow_capture = true
	input_handler.reset_ads_toggle()
	stance_controller.reset()
	camera_rig.reset()
	health_component.reset_health(health_component.max_health)
	weapon_manager.reset_loadout(starter_weapon)
	_set_interact_prompt("")


func get_crosshair_spread_px() -> float:
	return weapon_manager.get_crosshair_spread_px(Vector2(velocity.x, velocity.z).length(), stance_controller.stance)


func _process(delta: float) -> void:
	if get_tree().paused:
		return

	if controls_enabled and input_handler.is_captured():
		var look_delta: Vector2 = input_handler.consume_look_delta()
		_last_look_delta = look_delta
		var is_ads_now: bool = weapon_manager.is_ads()
		camera_rig.apply_mouse_look(self, look_delta, is_ads_now)
	else:
		_last_look_delta = Vector2.ZERO

	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	var recoil: RecoilController = weapon_manager.get_recoil_controller()
	camera_rig.ads_alpha = weapon_manager.ads_alpha
	camera_rig.ads_fov_multiplier = weapon_manager.get_current_ads_fov_multiplier()
	camera_rig.update_camera(
		delta,
		recoil.pitch_deg,
		recoil.yaw_deg,
		horiz_speed,
		is_on_floor(),
		is_sprinting,
		stance_controller.is_diving(),
		stance_controller.is_dive_sliding()
	)
	weapon_manager.update_visuals(
		delta,
		_last_look_delta,
		horiz_speed,
		is_sprinting,
		melee_controller.get_viewmodel_slash_offset(),
		melee_controller.is_meleeing(),
		melee_controller.get_melee_progress(),
		melee_controller.is_lunging_attack()
	)


func _physics_process(delta: float) -> void:
	if not controls_enabled or health_component.is_dead:
		velocity.x = move_toward(velocity.x, 0.0, ground_friction * delta)
		velocity.z = move_toward(velocity.z, 0.0, ground_friction * delta)
		if not is_on_floor():
			velocity.y -= gravity * delta
		move_and_slide()
		input_handler.consume_physics_triggers()
		return

	var grounded: bool = is_on_floor()
	var is_drinking: bool = weapon_manager.is_drinking()

	# Detect landing dip + fall thud SFX (including 2nd-floor drop-downs!).
	if grounded and not _was_grounded and _prev_vertical_vel < -4.2:
		if not stance_controller.is_diving():
			camera_rig.add_landing_dip(clampf(_prev_vertical_vel * 0.016, -0.18, -0.05))
		var thud_strength: float = clampf((-_prev_vertical_vel - 4.2) / 9.0, 0.0, 1.0)
		AudioManager.play_2d(&"sfx_fall_thud", lerpf(-11.0, -3.5, thud_strength), _rng.randf_range(0.92, 1.08))
		if thud_strength > 0.35:
			camera_rig.add_shake(thud_strength * 0.32)

	# Surface-aware BO2 footsteps synced to ground travel distance.
	if grounded and not stance_controller.is_diving() and not stance_controller.is_dive_sliding():
		var hspeed: float = Vector2(velocity.x, velocity.z).length()
		if hspeed > 0.75:
			_step_dist_accum += hspeed * delta
			var stride: float = 2.65 if is_sprinting else (1.55 if stance_controller.stance != StanceController.Stance.STANDING else 2.15)
			if _step_dist_accum >= stride:
				_step_dist_accum -= stride
				AudioManager.play_footstep(_is_standing_on_wood(), is_sprinting)
		else:
			_step_dist_accum = minf(_step_dist_accum, 0.8)

	# Inform InputHandler before reading stance triggers.
	input_handler.is_sprinting_on_ground = is_sprinting and grounded

	# Handle Jump (always allowed while drinking, plus stands up from crouch/prone if headroom clear).
	if not is_downed and input_handler.jump_just_pressed and grounded and not stance_controller.is_diving() and not stance_controller.is_in_dive_recovery():
		if stance_controller.stance != StanceController.Stance.STANDING:
			stance_controller.try_stand_up()
		else:
			velocity.y = jump_velocity
			grounded = false

	# Handle Dolphin Dive trigger (locked while drinking).
	if not is_downed and not is_drinking and input_handler.dolphin_dive_triggered and is_sprinting and grounded:
		is_sprinting = false
		weapon_manager.cancel_reload()
		var forward_dir: Vector3 = -global_basis.z
		velocity = stance_controller.trigger_dolphin_dive(forward_dir)
		grounded = false

	# Update stance transitions (prevent crouch/prone toggles while drinking).
	if not is_drinking:
		stance_controller.physics_update(delta, grounded, input_handler)

	# Sprint evaluation (BO2 rules: locked while drinking Perk-a-Cola!).
	var wants_sprint: bool = (
		not is_downed
		and not is_drinking
		and input_handler.sprint_held
		and input_handler.move_input.y > 0.35
		and not input_handler.ads_held
		and not weapon_manager.is_reloading()
		and not melee_controller.is_meleeing()
		and not stance_controller.is_diving()
		and not stance_controller.is_in_dive_recovery()
		and grounded
	)
	if wants_sprint and stance_controller.stance != StanceController.Stance.STANDING:
		if not stance_controller.try_stand_up():
			wants_sprint = false

	if wants_sprint:
		is_sprinting = true
		_sprint_recovery_timer = weapon_manager.get_current_sprint_to_fire_time()
	else:
		is_sprinting = false
		if _sprint_recovery_timer > 0.0:
			_sprint_recovery_timer = maxf(_sprint_recovery_timer - delta, 0.0)

	# Movement velocity integration (WASD + Space remain active while drinking!).
	if stance_controller.is_diving():
		velocity.y -= gravity * delta
	elif stance_controller.is_dive_sliding():
		var slide_v: Vector3 = stance_controller.get_dive_slide_velocity()
		velocity.x = slide_v.x
		velocity.z = slide_v.z
		if not grounded:
			velocity.y -= gravity * delta
	elif melee_controller.is_lunging():
		var lunge_v: Vector3 = melee_controller.get_lunge_velocity()
		velocity.x = lunge_v.x
		velocity.z = lunge_v.z
		if not grounded:
			velocity.y -= gravity * delta
	else:
		var move_in: Vector2 = input_handler.move_input
		var wish_dir: Vector3 = (-global_basis.z * move_in.y + global_basis.x * move_in.x)
		wish_dir.y = 0.0
		if wish_dir.length_squared() > 0.001:
			wish_dir = wish_dir.normalized()

		var dir_penalty: float = 1.0
		if move_in.y < -0.1:
			dir_penalty = backpedal_penalty
		elif absf(move_in.x) > 0.25 and move_in.y <= 0.25:
			dir_penalty = strafe_penalty

		var speed_mult: float = (
			stance_controller.get_speed_multiplier()
			* weapon_manager.get_current_move_speed_multiplier()
			* dir_penalty
		)
		var target_speed: float = base_walk_speed * speed_mult
		if is_sprinting:
			target_speed *= sprint_multiplier
		elif weapon_manager.is_ads():
			target_speed *= 0.68

		var target_vel: Vector3 = wish_dir * target_speed
		if grounded:
			var rate: float = ground_accel if wish_dir.length_squared() > 0.01 else ground_friction
			velocity.x = move_toward(velocity.x, target_vel.x, rate * base_walk_speed * delta * 0.65)
			velocity.z = move_toward(velocity.z, target_vel.z, rate * base_walk_speed * delta * 0.65)
		else:
			velocity.x = move_toward(velocity.x, target_vel.x, air_accel * delta)
			velocity.z = move_toward(velocity.z, target_vel.z, air_accel * delta)
			velocity.y -= gravity * delta

	_prev_vertical_vel = velocity.y
	_was_grounded = grounded
	move_and_slide()

	# Weapons, Quick-Knife melee & Interaction (ALL locked while drinking Perk-a-Cola!).
	if is_drinking:
		weapon_manager.physics_update(delta, input_handler, false, false)
		_set_interact_prompt("")
	else:
		var can_act: bool = stance_controller.can_fire_or_reload() and not melee_controller.is_meleeing()
		if not is_downed and input_handler.melee_just_pressed and not stance_controller.is_diving():
			weapon_manager.cancel_reload()
			melee_controller.try_melee(camera_rig.camera, self, input_handler.move_input)
		else:
			var can_fire_now: bool = can_act and not is_sprinting and _sprint_recovery_timer <= 0.0
			weapon_manager.physics_update(delta, input_handler, can_fire_now, can_act)

		# Interact raycast ([F]) + look-away proximity hold repair.
		_update_interaction(delta)

	# Clear latched one-shot triggers after physics consumption.
	input_handler.consume_physics_triggers()


func _update_interaction(delta: float) -> void:
	if is_downed:
		_active_hold_target = null
		_set_interact_prompt("")
		return
	if camera_rig.camera == null or get_world_3d() == null:
		return

	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var origin: Vector3 = camera_rig.camera.global_position
	var forward: Vector3 = -camera_rig.camera.global_basis.z
	var query := PhysicsRayQueryParameters3D.create(origin, origin + forward * interact_range, 17)
	query.collide_with_areas = true
	query.collide_with_bodies = true
	query.exclude = [get_rid()]

	var hit: Dictionary = space_state.intersect_ray(query)
	var ray_target: Object = null
	var ray_prompt: String = ""
	if not hit.is_empty():
		var col: Object = hit.get("collider", null)
		if col != null and col.has_method(&"get_interact_prompt"):
			ray_target = col
			ray_prompt = String(col.call(&"get_interact_prompt", self))

	# Continue holding an active repair target even when looking away, while nearby.
	if input_handler.interact_held and _active_hold_target != null and is_instance_valid(_active_hold_target):
		if global_position.distance_to(_active_hold_target.global_position) <= 3.05:
			var hold_prompt: String = String(_active_hold_target.call(&"get_interact_prompt", self))
			if not hold_prompt.is_empty():
				_set_interact_prompt(hold_prompt)
				_active_hold_target.call(&"interact_hold", self, delta)
				return
		_active_hold_target = null
	elif not input_handler.interact_held:
		_active_hold_target = null

	if ray_target != null:
		_set_interact_prompt(ray_prompt)
		if input_handler.interact_just_pressed and ray_target.has_method(&"interact"):
			ray_target.call(&"interact", self)
		if input_handler.interact_held and ray_target.has_method(&"interact_hold") and not ray_prompt.is_empty():
			if ray_target is Node3D and (ray_target as Node3D).is_in_group(&"proximity_hold_interactables"):
				_active_hold_target = ray_target as Node3D
			ray_target.call(&"interact_hold", self, delta)
		return

	# Proximity hold fallback (e.g., repairing a nearby barricade while looking sideways/back).
	var prox_target: Node3D = _find_nearest_proximity_hold_target()
	if prox_target != null:
		var prox_prompt: String = String(prox_target.call(&"get_interact_prompt", self))
		_set_interact_prompt(prox_prompt)
		if input_handler.interact_held and not prox_prompt.is_empty():
			_active_hold_target = prox_target
			prox_target.call(&"interact_hold", self, delta)
		return

	_set_interact_prompt("")


func _find_nearest_proximity_hold_target() -> Node3D:
	var best: Node3D = null
	var best_dist: float = 999.0
	for node: Node in get_tree().get_nodes_in_group(&"proximity_hold_interactables"):
		if not (node is Node3D):
			continue
		var n3: Node3D = node as Node3D
		if not n3.has_method(&"can_proximity_interact") or not bool(n3.call(&"can_proximity_interact", self)):
			continue
		var d: float = global_position.distance_to(n3.global_position)
		if d < best_dist:
			best_dist = d
			best = n3
	return best


func _set_interact_prompt(prompt: String) -> void:
	if prompt != _last_interact_prompt:
		_last_interact_prompt = prompt
		EventBus.interact_prompt_changed.emit(prompt)


func _is_standing_on_wood() -> bool:
	if global_position.y > 2.2:
		return true
	if get_world_3d() == null:
		return false
	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var origin: Vector3 = global_position + Vector3(0.0, 0.25, 0.0)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + Vector3(0.0, -0.75, 0.0), 1)
	query.collide_with_bodies = true
	query.collide_with_areas = false
	query.exclude = [get_rid()]
	var hit: Dictionary = space_state.intersect_ray(query)
	if hit.is_empty():
		return false
	var col: Object = hit.get("collider", null)
	if col is Node:
		var n: String = (col as Node).name.to_lower()
		if n.contains("wood") or n.contains("stair") or n.contains("balcony") or n.contains("floor2") or n.contains("plank") or n.contains("diner") or n.contains("porch"):
			return true
	return false


func _on_player_damaged(event: DamageEvent, _cur_hp: float, _max_hp: float) -> void:
	var roll_sign: float = -1.0 if _rng.randf() < 0.5 else 1.0
	if event.damage_type == &"lava":
		camera_rig.add_trauma_punch(2.0, roll_sign * 1.8, 0.22)
		AudioManager.play_2d(&"sfx_lava_sizzle", -5.5, _rng.randf_range(0.90, 1.12))
		AudioManager.play_2d(&"player_hurt", -3.0, _rng.randf_range(0.92, 1.08))
	elif event.damage_type == &"explosive":
		camera_rig.add_trauma_punch(5.5, roll_sign * 6.2, 0.58)
		AudioManager.play_2d(&"player_hurt", -0.5, _rng.randf_range(0.88, 1.02))
	else:
		camera_rig.add_trauma_punch(5.2, roll_sign * 6.4, 0.48)
		AudioManager.play_2d(&"player_hurt", -0.5, _rng.randf_range(0.93, 1.07))
