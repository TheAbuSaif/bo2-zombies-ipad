class_name ExplosionHelper
extends RefCounted
## Mode-agnostic radial explosive splash solver with world occlusion rays,
## distance falloff, capped self-damage, pooled VFX, and hit confirmation.


static func detonate(
		world: World3D,
		origin: Vector3,
		radius: float,
		max_damage: float,
		shooter: Node,
		weapon_id: StringName,
		pool_manager: PoolManager,
		self_damage_scale: float = 0.12,
		fx_color: Color = Color(1.0, 0.52, 0.14, 1.0),
		max_player_damage: float = 28.0
) -> Dictionary:
	var result: Dictionary = {
		"hit": false,
		"killed": false,
		"total_damage": 0.0,
	}
	if pool_manager != null:
		var vfx_node: Node = pool_manager.acquire(&"explosion_vfx")
		if vfx_node is ExplosionVFX:
			(vfx_node as ExplosionVFX).play_at(origin, radius, fx_color, pool_manager)
	var wid_lower: String = String(weapon_id).to_lower()
	if wid_lower.contains("ray_gun"):
		AudioManager.play_3d(&"sfx_raygun_splash", origin, -2.5, randf_range(0.92, 1.08), 40.0)
		EventBus.camera_shake_requested.emit(0.45, origin, 14.0)
	elif wid_lower.contains("lava"):
		AudioManager.play_3d(&"sfx_frag_explode", origin, -3.5, randf_range(0.82, 0.96), 42.0)
		EventBus.camera_shake_requested.emit(0.62, origin, 16.0)
	else:
		AudioManager.play_3d(&"sfx_frag_explode", origin, -1.8, randf_range(0.88, 1.10), 48.0)
		EventBus.camera_shake_requested.emit(0.85, origin, 22.0)

	if world == null:
		return result
	var space_state: PhysicsDirectSpaceState3D = world.direct_space_state
	if space_state == null:
		return result

	var sphere := SphereShape3D.new()
	sphere.radius = maxf(radius, 0.5)
	var shape_query := PhysicsShapeQueryParameters3D.new()
	shape_query.shape = sphere
	shape_query.transform = Transform3D(Basis.IDENTITY, origin)
	shape_query.collision_mask = 6 # Player (2) | EnemyBody (4)
	shape_query.collide_with_bodies = true
	shape_query.collide_with_areas = false

	var hits: Array[Dictionary] = space_state.intersect_shape(shape_query, 32)
	var visited: Array[Node] = []
	var enemy_hit: bool = false
	var enemy_killed: bool = false
	var total_enemy_damage: float = 0.0

	for h: Dictionary in hits:
		var col: Object = h.get("collider", null)
		if not (col is Node3D):
			continue
		var body: Node3D = col as Node3D
		if visited.has(body):
			continue
		visited.append(body)

		var hc: HealthComponent = body.get_node_or_null("HealthComponent") as HealthComponent
		if hc == null or hc.is_dead:
			continue

		# World occlusion check so explosions do not clip through solid walls.
		var target_center: Vector3 = body.global_position + Vector3(0.0, 0.9, 0.0)
		var occ_query := PhysicsRayQueryParameters3D.create(origin + Vector3(0.0, 0.2, 0.0), target_center, 1)
		occ_query.collide_with_bodies = true
		occ_query.collide_with_areas = false
		if not space_state.intersect_ray(occ_query).is_empty():
			continue

		var dist: float = origin.distance_to(target_center)
		var falloff: float = lerpf(1.0, 0.30, clampf(dist / maxf(radius, 0.1), 0.0, 1.0))
		var dmg: float = max_damage * falloff
		var is_player_body: bool = body.is_in_group(&"player")
		if body == shooter:
			dmg = minf(dmg * self_damage_scale, max_player_damage)
		elif is_player_body:
			dmg = minf(dmg, max_player_damage)

		var ev := DamageEvent.create(dmg, &"explosive", shooter, weapon_id)
		ev.hit_position = target_center
		var killed: bool = hc.apply_damage(ev)

		if body != shooter and not is_player_body:
			enemy_hit = true
			if killed:
				enemy_killed = true
			total_enemy_damage += dmg

	result["hit"] = enemy_hit
	result["killed"] = enemy_killed
	result["total_damage"] = total_enemy_damage
	if enemy_hit:
		EventBus.hit_confirmed.emit(false, enemy_killed, total_enemy_damage)
	return result
