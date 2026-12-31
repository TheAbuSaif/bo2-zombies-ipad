class_name ZombieAgent
extends BaseAgent
## Pooled BO2 Zombie enemy extending core BaseAgent.
## VisualRig contains clean Head/Torso/Limbs anchors ready for Milestone 2 Mixamo Skeleton3D drop-in.

@export var attack_damage: float = 50.0
@export var attack_range: float = 1.70
@export var attack_windup_sec: float = 0.36
@export var attack_cooldown_sec: float = 1.15
@export var death_duration_sec: float = 1.05

@onready var visual_rig: Node3D = $VisualRig
@onready var _head_hitbox: HitboxComponent = $VisualRig/HeadAnchor/HeadHitbox
@onready var _torso_hitbox: HitboxComponent = $VisualRig/TorsoAnchor/TorsoHitbox
@onready var _limb_hitbox: HitboxComponent = $VisualRig/LimbAnchor/LimbHitbox

var pool_manager: PoolManager = null
var _attack_cooldown: float = 0.0
var _hit_flash_timer: float = 0.0
var _death_timer: float = 0.0
var _anim_phase: float = 0.0
var _base_rig_pos: Vector3 = Vector3.ZERO


func _ready() -> void:
	super._ready()
	add_to_group(&"zombies")
	if visual_rig != null:
		_base_rig_pos = visual_rig.position
	if health_component != null:
		health_component.damaged.connect(_on_damaged)
		health_component.died.connect(_on_died)

	state_machine.register_state(&"chase", _ChaseState.new(), self)
	state_machine.register_state(&"attack", _AttackState.new(), self)
	state_machine.register_state(&"dead", _DeadState.new(), self)


func spawn_zombie(
		spawn_pos: Vector3,
		target: Node3D,
		max_hp: float,
		speed: float,
		p_nav_controller: StaggeredNavController,
		p_pool_manager: PoolManager
) -> void:
	pool_manager = p_pool_manager
	_attack_cooldown = 0.0
	_hit_flash_timer = 0.0
	_death_timer = 0.0
	_anim_phase = randf() * TAU
	_set_hitboxes_enabled(true)
	if visual_rig != null:
		visual_rig.rotation = Vector3.ZERO
		visual_rig.position = _base_rig_pos
	activate_at(spawn_pos, target, max_hp, speed, p_nav_controller)
	state_machine.transition_to(&"chase")


func on_pool_release() -> void:
	super.on_pool_release()
	_set_hitboxes_enabled(false)
	if visual_rig != null:
		visual_rig.rotation = Vector3.ZERO
		visual_rig.position = _base_rig_pos


func _set_hitboxes_enabled(enabled: bool) -> void:
	for hb: HitboxComponent in [_head_hitbox, _torso_hitbox, _limb_hitbox]:
		if hb != null:
			hb.set_deferred(&"monitorable", enabled)


func _physics_process(delta: float) -> void:
	if not is_active:
		return
	if _attack_cooldown > 0.0:
		_attack_cooldown = maxf(_attack_cooldown - delta, 0.0)
	if _hit_flash_timer > 0.0:
		_hit_flash_timer = maxf(_hit_flash_timer - delta, 0.0)
	state_machine.physics_step(delta)


func _update_shambling_bob(delta: float) -> void:
	if visual_rig == null:
		return
	_anim_phase += delta * (2.6 + move_speed * 1.4)
	var bob_y: float = absf(sin(_anim_phase)) * 0.06
	var sway_z: float = sin(_anim_phase * 0.5) * deg_to_rad(3.5 + minf(move_speed, 5.0))
	var lean_x: float = deg_to_rad(-4.0 - minf(move_speed * 2.0, 12.0))
	visual_rig.position = _base_rig_pos + Vector3(0.0, bob_y, 0.0)
	visual_rig.rotation = Vector3(lean_x, 0.0, sway_z)


func _distance_to_target_horiz() -> float:
	if target_node == null or not is_instance_valid(target_node):
		return 999.0
	var d: Vector3 = target_node.global_position - global_position
	d.y = 0.0
	return d.length()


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
	if visual_rig != null and state_machine.current_state_id != &"dead":
		visual_rig.rotation.x += deg_to_rad(6.0)


func _on_died(_event: DamageEvent) -> void:
	if state_machine.current_state_id == &"dead":
		return
	state_machine.transition_to(&"dead")


class _ChaseState extends AIState:
	func physics_update(delta: float) -> void:
		var z: ZombieAgent = agent as ZombieAgent
		if z == null:
			return
		if z.target_node == null or not is_instance_valid(z.target_node):
			return
		if z._attack_cooldown <= 0.0 and z._distance_to_target_horiz() <= z.attack_range:
			state_machine.transition_to(&"attack")
			return
		z.step_navigation_movement(delta)
		z._update_shambling_bob(delta)


class _AttackState extends AIState:
	var _timer: float = 0.0
	var _struck: bool = false

	func enter() -> void:
		_timer = 0.0
		_struck = false

	func physics_update(delta: float) -> void:
		var z: ZombieAgent = agent as ZombieAgent
		if z == null:
			return
		_timer += delta
		# Slow step during windup while facing player.
		z.step_navigation_movement(delta, z.move_speed * 0.25)
		if z.visual_rig != null:
			var lunge: float = sin(clampf(_timer / maxf(z.attack_windup_sec, 0.05), 0.0, 1.0) * PI)
			z.visual_rig.rotation.x = deg_to_rad(-18.0 * lunge)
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
		z._death_timer = z.death_duration_sec
		z._set_hitboxes_enabled(false)
		if z.body_collider != null:
			z.body_collider.set_deferred(&"disabled", true)
		if z.nav_controller != null:
			z.nav_controller.unregister_agent(z)
		AudioManager.play_3d(&"zombie_death", z.global_position, -5.0, randf_range(0.85, 1.15))

	func physics_update(delta: float) -> void:
		var z: ZombieAgent = agent as ZombieAgent
		if z == null:
			return
		z._death_timer -= delta
		if z.visual_rig != null:
			z.visual_rig.rotation.x = lerpf(z.visual_rig.rotation.x, deg_to_rad(86.0), clampf(delta * 8.0, 0.0, 1.0))
			z.visual_rig.position.y = lerpf(z.visual_rig.position.y, -0.35, clampf(delta * 5.0, 0.0, 1.0))
		if z._death_timer <= 0.0:
			if z.pool_manager != null:
				z.pool_manager.release(&"zombie", z)
