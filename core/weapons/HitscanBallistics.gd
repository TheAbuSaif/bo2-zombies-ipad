class_name HitscanBallistics
extends RefCounted
## Instant hitscan raycast resolver supporting pellets, multi-zombie penetration
## with per-target damage falloff, pooled tracer streaks, and pooled impact decals.

const HITSCAN_MASK: int = 9 ## World (1) | Hitbox (8)


static func fire_hitscan(
		space_state: PhysicsDirectSpaceState3D,
		camera: Camera3D,
		muzzle_pos: Vector3,
		weapon: WeaponData,
		spread_deg: float,
		shooter: Node,
		pool_manager: PoolManager
) -> Dictionary:
	var result: Dictionary = {
		"hit": false,
		"headshot": false,
		"killed": false,
		"total_damage": 0.0,
	}
	if space_state == null or camera == null or weapon == null:
		return result

	var cam_origin: Vector3 = camera.global_position
	var cam_basis: Basis = camera.global_basis
	var cam_forward: Vector3 = -cam_basis.z
	var cam_right: Vector3 = cam_basis.x
	var cam_up: Vector3 = cam_basis.y
	var max_pen: int = max(weapon.max_penetration_targets, 1)
	var pellets: int = max(weapon.pellet_count, 1)

	for p: int in pellets:
		var dir: Vector3 = _apply_cone_spread(cam_forward, cam_right, cam_up, spread_deg)
		var ray_origin: Vector3 = cam_origin
		var remaining_range: float = weapon.max_range
		var cur_damage: float = weapon.damage
		var end_pos: Vector3 = ray_origin + dir * remaining_range
		var excluded_rids: Array[RID] = []
		if shooter is CollisionObject3D:
			excluded_rids.append((shooter as CollisionObject3D).get_rid())

		for pen_idx: int in max_pen:
			if remaining_range <= 0.1 or cur_damage <= 0.5:
				break
			var query := PhysicsRayQueryParameters3D.create(
				ray_origin,
				ray_origin + dir * remaining_range,
				HITSCAN_MASK,
				excluded_rids
			)
			query.collide_with_areas = true
			query.collide_with_bodies = true

			var hit: Dictionary = space_state.intersect_ray(query)
			if hit.is_empty():
				end_pos = ray_origin + dir * remaining_range
				break

			var hit_pos: Vector3 = hit["position"]
			var hit_normal: Vector3 = hit["normal"]
			var collider: Object = hit.get("collider", null)
			end_pos = hit_pos

			if collider is HitboxComponent:
				var hb: HitboxComponent = collider as HitboxComponent
				var ev := DamageEvent.create(cur_damage, &"bullet", shooter, weapon.weapon_id)
				ev.hit_position = hit_pos
				ev.hit_normal = hit_normal
				ev.penetration_index = pen_idx

				var pre_amount: float = ev.amount
				var killed: bool = hb.receive_damage(ev, weapon.headshot_multiplier)
				result["hit"] = true
				if ev.is_headshot:
					result["headshot"] = true
				if killed:
					result["killed"] = true
				result["total_damage"] = float(result["total_damage"]) + maxf(ev.amount, pre_amount)

				# Exclude every hitbox on the struck entity so one ray never double-hits.
				if hb.owner_entity != null and hb.owner_entity.has_method(&"get_hitbox_rids"):
					var rids: Array = hb.owner_entity.call(&"get_hitbox_rids")
					for r: Variant in rids:
						if r is RID:
							excluded_rids.append(r)
				else:
					excluded_rids.append(hb.get_rid())

				var dist_used: float = ray_origin.distance_to(hit_pos)
				remaining_range -= (dist_used + 0.05)
				ray_origin = hit_pos + dir * 0.05
				cur_damage *= weapon.penetration_damage_falloff
			else:
				# Solid world geometry: spawn impact decal and stop bullet.
				_spawn_impact_decal(pool_manager, hit_pos, hit_normal)
				break

		_spawn_tracer(pool_manager, muzzle_pos, end_pos)

	if bool(result["hit"]):
		var is_hs: bool = bool(result["headshot"])
		var is_kill: bool = bool(result["killed"])
		EventBus.hit_confirmed.emit(is_hs, is_kill, float(result["total_damage"]))
		if is_hs and is_kill:
			AudioManager.play_2d(&"sfx_headshot_crunch", -3.5, randf_range(0.95, 1.06))
			AudioManager.play_ui(&"hit_confirm", -6.0, 1.22)
		else:
			AudioManager.play_ui(&"hit_confirm", -7.0, 1.15 if is_hs else randf_range(0.95, 1.05))

	return result


static func _apply_cone_spread(fwd: Vector3, right: Vector3, up: Vector3, spread_deg: float) -> Vector3:
	if spread_deg <= 0.001:
		return fwd
	var rad: float = deg_to_rad(spread_deg)
	var angle: float = randf() * TAU
	var radius: float = sqrt(randf()) * tan(rad)
	var offset: Vector3 = right * (cos(angle) * radius) + up * (sin(angle) * radius)
	return (fwd + offset).normalized()


static func _spawn_tracer(pool_manager: PoolManager, start_pos: Vector3, end_pos: Vector3) -> void:
	if pool_manager == null:
		return
	var node: Node = pool_manager.acquire(&"tracer_beam")
	if node != null and node.has_method(&"setup_beam"):
		node.call(&"setup_beam", start_pos, end_pos, pool_manager)


static func _spawn_impact_decal(pool_manager: PoolManager, pos: Vector3, normal: Vector3) -> void:
	if pool_manager == null:
		return
	var node: Node = pool_manager.acquire(&"impact_decal")
	if node != null and node.has_method(&"setup_decal"):
		node.call(&"setup_decal", pos, normal, pool_manager)
