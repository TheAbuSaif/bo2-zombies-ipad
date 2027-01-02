class_name WeaponManager
extends Node
## Manages player weapon slots (max 2), firing cadence, hitscan & projectile firing,
## staged BO2 reload audio/animations (mag out -> mag in -> bolt rack / shell-by-shell),
## ADS blending, visible cookable M67 Frag grenade viewmodel, Pack-a-Punch camo & harmonic
## laser-pew layer, heavy gunfire camera shake, and Perk modifier hooks.

const MAX_SLOTS: int = 2
const FRAG_FUSE_SEC: float = 4.0
const MAX_FRAGS: int = 4
const START_FRAGS: int = 2
const HANDS_SCENE: PackedScene = preload("res://core/weapons/hands/fps_hands.tscn")
const KNIFE_SCENE: PackedScene = preload("res://core/weapons/viewmodels/vm_combat_knife.tscn")
const FRAG_VM_SCENE: PackedScene = preload("res://core/weapons/viewmodels/vm_frag_grenade.tscn")
const BOTTLE_VM_SCENE: PackedScene = preload("res://core/weapons/viewmodels/vm_perk_bottle.tscn")

static var _pap_camo_mat: ShaderMaterial = null
static var _pap_raygun_mat: ShaderMaterial = null

var slots: Array[Dictionary] = []
var active_slot: int = 0
var ads_alpha: float = 0.0

# Mode-agnostic modifier hooks (used by Perks).
var reload_speed_multiplier: float = 1.0
var fire_rate_multiplier: float = 1.0
var bullets_per_shot: int = 1

# Cookable Frag grenade state.
var frag_count: int = START_FRAGS
var _cooking_frag: bool = false
var _frag_cook_elapsed: float = 0.0
var _frag_duck_alpha: float = 0.0

var _camera: Camera3D = null
var _viewmodel_mount: Node3D = null
var _shooter: Node3D = null
var _pool_manager: PoolManager = null
var _current_vm: WeaponViewmodel = null
var _knife_vm: KnifeViewmodel = null
var _frag_vm: FragViewmodel = null
var _bottle_vm: PerkBottleViewmodel = null
var _recoil := RecoilController.new()

var _fire_cooldown: float = 0.0
var _swap_cooldown: float = 0.0
var _reloading: bool = false
var _shell_reload_active: bool = false
var _reload_timer: float = 0.0
var _reload_duration: float = 1.0
var _reload_mid_sfx_played: bool = false
var _is_ads: bool = false
var _dry_fire_played: bool = false
var _shell_clink_timer: float = 0.0


func setup(camera: Camera3D, viewmodel_mount: Node3D, shooter: Node3D, pool_manager: PoolManager) -> void:
	_camera = camera
	_viewmodel_mount = viewmodel_mount
	_shooter = shooter
	_pool_manager = pool_manager
	if _viewmodel_mount != null:
		if _knife_vm == null and KNIFE_SCENE != null:
			var k_inst: Node = KNIFE_SCENE.instantiate()
			if k_inst is KnifeViewmodel:
				_knife_vm = k_inst as KnifeViewmodel
				_viewmodel_mount.add_child(_knife_vm)
				_knife_vm.visible = false
		if _frag_vm == null and FRAG_VM_SCENE != null:
			var f_inst: Node = FRAG_VM_SCENE.instantiate()
			if f_inst is FragViewmodel:
				_frag_vm = f_inst as FragViewmodel
				_viewmodel_mount.add_child(_frag_vm)
				_frag_vm.visible = false
		if _bottle_vm == null and BOTTLE_VM_SCENE != null:
			var b_inst: Node = BOTTLE_VM_SCENE.instantiate()
			if b_inst is PerkBottleViewmodel:
				_bottle_vm = b_inst as PerkBottleViewmodel
				_viewmodel_mount.add_child(_bottle_vm)
				_bottle_vm.visible = false


func get_recoil_controller() -> RecoilController:
	return _recoil


func is_ads() -> bool:
	return _is_ads and ads_alpha > 0.35


func is_reloading() -> bool:
	return _reloading


func is_drinking() -> bool:
	return _bottle_vm != null and _bottle_vm.is_drinking()


func start_drink_animation(liquid_color: Color, duration_sec: float = 2.15) -> void:
	cancel_reload()
	if _cooking_frag:
		_cooking_frag = false
		EventBus.frag_cook_changed.emit(false, 0.0)
	_is_ads = false
	ads_alpha = 0.0
	EventBus.weapon_ads_changed.emit(false, 0.0)
	if _bottle_vm != null:
		_bottle_vm.start_drink(liquid_color, duration_sec)


func get_current_weapon() -> WeaponData:
	if slots.is_empty() or active_slot < 0 or active_slot >= slots.size():
		return null
	return slots[active_slot]["data"] as WeaponData


func get_current_move_speed_multiplier() -> float:
	var w: WeaponData = get_current_weapon()
	return w.move_speed_multiplier if w != null else 1.0


func get_current_sprint_to_fire_time() -> float:
	var w: WeaponData = get_current_weapon()
	return w.sprint_to_fire_time if w != null else 0.16


func get_current_ads_fov_multiplier() -> float:
	var w: WeaponData = get_current_weapon()
	return w.ads_fov_multiplier if w != null else 0.84


func get_crosshair_spread_px(horiz_speed: float, stance: int) -> float:
	var w: WeaponData = get_current_weapon()
	if w == null:
		return 10.0
	var stance_scale: float = 1.0
	if stance == StanceController.Stance.CROUCHING:
		stance_scale = 0.78
	elif stance == StanceController.Stance.PRONE:
		stance_scale = 0.62
	var base: float = w.hip_spread_deg * stance_scale + _recoil.spread_bloom_deg + minf(horiz_speed * 0.25, 2.0)
	return clampf(6.0 + base * 5.2, 6.0, 56.0)


func reset_loadout(starter_weapon: WeaponData) -> void:
	slots.clear()
	active_slot = 0
	ads_alpha = 0.0
	reload_speed_multiplier = 1.0
	fire_rate_multiplier = 1.0
	bullets_per_shot = 1
	frag_count = START_FRAGS
	_cooking_frag = false
	_frag_cook_elapsed = 0.0
	_frag_duck_alpha = 0.0
	_fire_cooldown = 0.0
	_swap_cooldown = 0.0
	_reloading = false
	_shell_reload_active = false
	_reload_timer = 0.0
	_reload_mid_sfx_played = false
	_is_ads = false
	_dry_fire_played = false
	_shell_clink_timer = 0.0
	if _bottle_vm != null:
		_bottle_vm.cancel_drink()
	_recoil.reset()

	if starter_weapon != null:
		slots.append({
			"data": starter_weapon,
			"mag": starter_weapon.mag_size,
			"reserve": starter_weapon.start_reserve,
		})
	_rebuild_viewmodel()
	_emit_active_state()
	EventBus.player_frags_changed.emit(frag_count, MAX_FRAGS)
	EventBus.frag_cook_changed.emit(false, 0.0)


func add_frags(amount: int) -> void:
	if amount <= 0:
		return
	frag_count = mini(frag_count + amount, MAX_FRAGS)
	EventBus.player_frags_changed.emit(frag_count, MAX_FRAGS)


func refill_frags() -> void:
	frag_count = MAX_FRAGS
	EventBus.player_frags_changed.emit(frag_count, MAX_FRAGS)


func has_weapon(weapon_id: StringName) -> bool:
	for s: Dictionary in slots:
		var d: WeaponData = s["data"] as WeaponData
		if d != null and d.weapon_id == weapon_id:
			return true
	return false


func has_weapon_or_upgrade(base_data: WeaponData) -> bool:
	if base_data == null:
		return false
	if has_weapon(base_data.weapon_id):
		return true
	if base_data.pap_upgrade_data != null and has_weapon(base_data.pap_upgrade_data.weapon_id):
		return true
	return false


func is_weapon_ammo_full(weapon_id: StringName) -> bool:
	for s: Dictionary in slots:
		var d: WeaponData = s["data"] as WeaponData
		if d != null and d.weapon_id == weapon_id:
			return int(s["mag"]) >= d.mag_size and int(s["reserve"]) >= d.max_reserve
	return false


func refill_all_ammo() -> void:
	for i: int in slots.size():
		var d: WeaponData = slots[i]["data"] as WeaponData
		if d != null:
			slots[i]["mag"] = d.mag_size
			slots[i]["reserve"] = d.max_reserve
	cancel_reload()
	_emit_active_state()
	refill_frags()


func give_or_refill_weapon(data: WeaponData) -> StringName:
	if data == null:
		return &"invalid"
	for i: int in slots.size():
		var d: WeaponData = slots[i]["data"] as WeaponData
		if d != null and d.weapon_id == data.weapon_id:
			slots[i]["mag"] = d.mag_size
			slots[i]["reserve"] = d.max_reserve
			if i == active_slot:
				cancel_reload()
				EventBus.weapon_reloaded.emit(d.weapon_id, int(slots[i]["mag"]), int(slots[i]["reserve"]))
			return &"refilled"

	give_or_replace_weapon(data)
	return &"purchased"


func give_or_replace_weapon(data: WeaponData) -> void:
	if data == null:
		return
	var new_entry: Dictionary = {
		"data": data,
		"mag": data.mag_size,
		"reserve": data.max_reserve,
	}
	if slots.is_empty():
		slots.append(new_entry)
		active_slot = 0
		cancel_reload()
		_rebuild_viewmodel()
		_emit_active_state()
	elif slots.size() < MAX_SLOTS:
		slots.append(new_entry)
		_switch_to_slot(slots.size() - 1)
	else:
		slots[active_slot] = new_entry
		cancel_reload()
		_rebuild_viewmodel()
		_emit_active_state()


func take_active_weapon() -> Dictionary:
	if slots.is_empty() or active_slot < 0 or active_slot >= slots.size():
		return {}
	cancel_reload()
	var removed: Dictionary = slots[active_slot]
	slots.remove_at(active_slot)
	if slots.is_empty():
		active_slot = 0
		ads_alpha = 0.0
		_is_ads = false
		_rebuild_viewmodel()
		EventBus.weapon_swapped.emit(&"none", "")
		EventBus.weapon_reloaded.emit(&"none", 0, 0)
	else:
		active_slot = clampi(active_slot, 0, slots.size() - 1)
		_swap_cooldown = 0.16
		ads_alpha = 0.0
		_is_ads = false
		_rebuild_viewmodel()
		_emit_active_state()
	return removed


func save_loadout_snapshot() -> Dictionary:
	var saved_slots: Array[Dictionary] = []
	for s: Dictionary in slots:
		saved_slots.append({
			"data": s["data"],
			"mag": int(s["mag"]),
			"reserve": int(s["reserve"]),
		})
	return {
		"slots": saved_slots,
		"active_slot": active_slot,
	}


func restore_loadout_snapshot(snap: Dictionary) -> void:
	if snap.is_empty():
		return
	cancel_reload()
	slots.clear()
	var saved_slots: Array = snap.get("slots", [])
	for s: Variant in saved_slots:
		if s is Dictionary:
			var d: Dictionary = s as Dictionary
			slots.append({
				"data": d["data"],
				"mag": int(d["mag"]),
				"reserve": int(d["reserve"]),
			})
	active_slot = clampi(int(snap.get("active_slot", 0)), 0, max(slots.size() - 1, 0))
	ads_alpha = 0.0
	_is_ads = false
	_recoil.reset()
	_rebuild_viewmodel()
	_emit_active_state()


func equip_temporary_weapon(data: WeaponData) -> void:
	if data == null:
		return
	cancel_reload()
	_cooking_frag = false
	EventBus.frag_cook_changed.emit(false, 0.0)
	slots.clear()
	slots.append({
		"data": data,
		"mag": data.mag_size,
		"reserve": data.max_reserve,
	})
	active_slot = 0
	ads_alpha = 0.0
	_is_ads = false
	_recoil.reset()
	_rebuild_viewmodel()
	_emit_active_state()


func cancel_reload() -> void:
	if _reloading:
		_reloading = false
		_shell_reload_active = false
		_reload_timer = 0.0
		_reload_mid_sfx_played = false
		EventBus.weapon_reload_state_changed.emit(false, 0.0)


func physics_update(delta: float, input: InputHandler, can_fire: bool, can_act: bool) -> void:
	_recoil.step(delta, get_current_weapon())
	if _fire_cooldown > 0.0:
		_fire_cooldown = maxf(_fire_cooldown - delta, 0.0)
	if _swap_cooldown > 0.0:
		_swap_cooldown = maxf(_swap_cooldown - delta, 0.0)
	if _shell_clink_timer > 0.0:
		_shell_clink_timer -= delta
		if _shell_clink_timer <= 0.0:
			AudioManager.play_2d(&"sfx_shell_clink", -14.5, randf_range(0.90, 1.15))

	# Handle cookable Frag grenade ([G]).
	if _update_frag_grenade(delta, input, can_act):
		return

	# Handle weapon swap (1 / 2 / scroll wheel — allowed while sprinting!).
	if can_act and _swap_cooldown <= 0.0 and slots.size() > 1:
		if input.weapon_slot_requested >= 1 and input.weapon_slot_requested <= slots.size():
			var idx: int = input.weapon_slot_requested - 1
			if idx != active_slot:
				_switch_to_slot(idx)
		elif input.weapon_scroll_dir != 0:
			var next_idx: int = posmod(active_slot + input.weapon_scroll_dir, slots.size())
			_switch_to_slot(next_idx)

	var weapon: WeaponData = get_current_weapon()
	if weapon == null:
		ads_alpha = move_toward(ads_alpha, 0.0, delta * 8.0)
		EventBus.weapon_ads_changed.emit(false, ads_alpha)
		return

	# ADS blending (disabled for dual-wield weapons like Mustang & Sally).
	var want_ads: bool = can_act and input.ads_held and not _reloading and not input.sprint_held and not weapon.is_dual_wield
	_is_ads = want_ads
	var ads_speed: float = 1.0 / maxf(weapon.ads_time, 0.05)
	ads_alpha = move_toward(ads_alpha, 1.0 if want_ads else 0.0, delta * ads_speed)
	EventBus.weapon_ads_changed.emit(_is_ads, ads_alpha)

	var cur_slot: Dictionary = slots[active_slot]
	var mag: int = int(cur_slot["mag"])
	var reserve: int = int(cur_slot["reserve"])

	# Reload progress (supports shell-by-shell shoot-to-interrupt & staged mag-out -> mag-in -> bolt-rack audio!).
	if _reloading:
		if _shell_reload_active and can_fire and input.fire_just_pressed and mag > 0:
			cancel_reload()
		else:
			_reload_timer += delta
			var progress: float = clampf(_reload_timer / maxf(_reload_duration, 0.05), 0.0, 1.0)
			if not _shell_reload_active and not _reload_mid_sfx_played and progress >= 0.54:
				_reload_mid_sfx_played = true
				AudioManager.play_2d(&"sfx_mag_in", -5.5, randf_range(0.95, 1.06))
			EventBus.weapon_reload_state_changed.emit(true, progress)
			if _reload_timer >= _reload_duration:
				if _shell_reload_active:
					_finish_shell_insert(weapon)
				else:
					_finish_reload()
			return

	# Manual reload.
	if can_act and input.reload_just_pressed and mag < weapon.mag_size and reserve > 0:
		_start_reload(weapon)
		return

	# Firing check.
	var trigger: bool = input.fire_held if weapon.fire_mode == WeaponData.FireMode.FULL_AUTO else input.fire_just_pressed
	if not input.fire_held:
		_dry_fire_played = false

	if can_fire and trigger and _fire_cooldown <= 0.0:
		if mag > 0:
			_fire_shot(weapon)
		elif reserve > 0:
			_start_reload(weapon)
		elif not _dry_fire_played:
			_dry_fire_played = true
			AudioManager.play_2d(&"dry_fire", -8.0, randf_range(0.95, 1.05))


func _update_frag_grenade(delta: float, input: InputHandler, can_act: bool) -> bool:
	if not _cooking_frag:
		if can_act and input.frag_just_pressed and frag_count > 0:
			cancel_reload()
			_cooking_frag = true
			_frag_cook_elapsed = 0.0
			frag_count -= 1
			EventBus.player_frags_changed.emit(frag_count, MAX_FRAGS)
			EventBus.frag_cook_changed.emit(true, 0.0)
			AudioManager.play_2d(&"sfx_frag_pin", -3.5, 1.0)
			return true
		return false

	_frag_cook_elapsed += delta
	var progress: float = clampf(_frag_cook_elapsed / FRAG_FUSE_SEC, 0.0, 1.0)
	EventBus.frag_cook_changed.emit(true, progress)

	if _frag_cook_elapsed >= FRAG_FUSE_SEC:
		_cooking_frag = false
		EventBus.frag_cook_changed.emit(false, 0.0)
		if _camera != null:
			ExplosionHelper.detonate(
				_camera.get_world_3d(),
				_camera.global_position,
				FragGrenade.SPLASH_RADIUS,
				FragGrenade.SPLASH_DAMAGE,
				_shooter,
				&"frag_grenade",
				_pool_manager,
				0.28,
				Color(1.0, 0.56, 0.14, 1.0)
			)
		return false

	if input.frag_just_released or not input.frag_held:
		_cooking_frag = false
		EventBus.frag_cook_changed.emit(false, 0.0)
		_throw_frag(maxf(FRAG_FUSE_SEC - _frag_cook_elapsed, 0.15))
		return false

	return true


func _throw_frag(remaining_fuse: float) -> void:
	if _frag_vm != null:
		_frag_vm.trigger_throw_animation()
	if _pool_manager == null or _camera == null:
		return
	var node: Node = _pool_manager.acquire(&"frag_grenade")
	if not (node is FragGrenade):
		return
	var forward: Vector3 = -_camera.global_basis.z
	var origin: Vector3 = _camera.global_position + forward * 0.55 + Vector3(0.0, -0.1, 0.0)
	var vel: Vector3 = forward * 16.5 + Vector3(0.0, 3.6, 0.0)
	(node as FragGrenade).throw_from(origin, vel, remaining_fuse, _shooter, _pool_manager)
	AudioManager.play_2d(&"sfx_knife_swipe", -5.5, 1.18)
	if _shooter != null:
		var rig: Object = _shooter.get("camera_rig")
		if rig != null and rig.has_method(&"add_directional_whip"):
			rig.call(&"add_directional_whip", -1.8, -1.2, 2.0, 0.08)


func update_visuals(
		delta: float,
		look_delta: Vector2,
		move_speed: float,
		is_sprinting: bool,
		melee_xform: Transform3D,
		melee_active: bool = false,
		melee_progress: float = 0.0,
		melee_is_lunge: bool = false
) -> void:
	if _knife_vm != null:
		_knife_vm.update_knife_animation(melee_active, melee_progress, melee_is_lunge)

	if _bottle_vm != null:
		_bottle_vm.update_drink(delta)

	var frag_prog: float = clampf(_frag_cook_elapsed / FRAG_FUSE_SEC, 0.0, 1.0) if _cooking_frag else 0.0
	if _frag_vm != null:
		_frag_vm.update_frag_visual(delta, _cooking_frag, frag_prog)

	# Duck active firearm smoothly while cooking/throwing M67 Frag OR drinking Perk-a-Cola!
	var busy_other: bool = _cooking_frag or (_frag_vm != null and _frag_vm.visible) or is_drinking()
	_frag_duck_alpha = lerpf(_frag_duck_alpha, 1.0 if busy_other else 0.0, 1.0 - exp(-16.0 * delta))

	if _current_vm == null:
		return
	var reload_prog: float = 0.0
	if _reloading and _reload_duration > 0.0:
		reload_prog = clampf(_reload_timer / _reload_duration, 0.0, 1.0)

	var combined_xform: Transform3D = melee_xform
	if _frag_duck_alpha > 0.005:
		var frag_duck := Transform3D.IDENTITY
		frag_duck = frag_duck.rotated(Vector3.RIGHT, deg_to_rad(-38.0 * _frag_duck_alpha))
		frag_duck.origin = Vector3(-0.08 * _frag_duck_alpha, -0.42 * _frag_duck_alpha, 0.08 * _frag_duck_alpha)
		combined_xform = combined_xform * frag_duck

	_current_vm.update_pose(
		delta,
		get_current_weapon(),
		ads_alpha,
		_recoil,
		look_delta,
		move_speed,
		is_sprinting,
		_reloading,
		reload_prog,
		combined_xform
	)


func _fire_shot(weapon: WeaponData) -> void:
	var cur_slot: Dictionary = slots[active_slot]
	var new_mag: int = int(cur_slot["mag"]) - 1
	cur_slot["mag"] = new_mag
	var eff_rpm: float = maxf(weapon.rpm * maxf(fire_rate_multiplier, 0.25), 30.0)
	_fire_cooldown = 60.0 / eff_rpm

	var spread: float = lerpf(weapon.hip_spread_deg, weapon.ads_spread_deg, ads_alpha) + _recoil.spread_bloom_deg
	var muzzle_pos: Vector3 = _camera.global_position
	if _current_vm != null:
		muzzle_pos = _current_vm.get_muzzle_global_position(muzzle_pos, weapon.is_dual_wield)
		_current_vm.trigger_muzzle_flash(weapon.is_dual_wield)

	if weapon.is_projectile and _camera != null and _pool_manager != null and not weapon.projectile_pool_key.is_empty():
		var proj_node: Node = _pool_manager.acquire(weapon.projectile_pool_key)
		if proj_node is ProjectileBase:
			var forward: Vector3 = -_camera.global_basis.z
			var origin: Vector3 = _camera.global_position + forward * 0.45
			(proj_node as ProjectileBase).launch(
				origin,
				forward,
				weapon.projectile_speed,
				weapon.projectile_gravity,
				weapon.splash_radius,
				weapon.splash_damage,
				weapon.self_damage_scale,
				_shooter,
				weapon.weapon_id,
				_pool_manager
			)
	elif not weapon.is_projectile and _camera != null:
		var shot_count: int = maxi(bullets_per_shot, 1)
		for _s: int in shot_count:
			HitscanBallistics.fire_hitscan(
				_camera.get_world_3d().direct_space_state,
				_camera,
				muzzle_pos,
				weapon,
				spread,
				_shooter,
				_pool_manager
			)

	_recoil.add_shot_recoil(weapon, ads_alpha)

	# Heavy BO2 weapon firing camera shake (Olympia, Python, HAMR, Mustang & Sally, etc.).
	var gun_shake: float = 0.045
	match weapon.weapon_class:
		WeaponData.WeaponClass.SHOTGUN:
			gun_shake = 0.25
		WeaponData.WeaponClass.LMG:
			gun_shake = 0.11
		WeaponData.WeaponClass.AR:
			gun_shake = 0.08
		WeaponData.WeaponClass.PISTOL:
			var wid_l: String = String(weapon.weapon_id).to_lower()
			if wid_l.contains("python") or wid_l.contains("cobra"):
				gun_shake = 0.20
			elif weapon.is_dual_wield:
				gun_shake = 0.19
			else:
				gun_shake = 0.06
		WeaponData.WeaponClass.WONDER:
			gun_shake = 0.09
	EventBus.camera_shake_requested.emit(gun_shake * lerpf(1.0, 0.7, ads_alpha), Vector3.ZERO, 0.0)

	# Primary weapon gunshot + simultaneous Pack-a-Punch harmonic laser-pew layer!
	var sfx: Variant = weapon.fire_sfx_stream if weapon.fire_sfx_stream != null else weapon.fire_sfx_key
	var pitch: float = randf_range(1.0 - weapon.fire_pitch_jitter, 1.0 + weapon.fire_pitch_jitter)
	AudioManager.play_2d(sfx, weapon.fire_volume_db, pitch)
	if weapon.is_pack_a_punched:
		AudioManager.play_2d(&"sfx_pap_layer", weapon.fire_volume_db - 2.5, randf_range(0.95, 1.07))

	# Subtle brass casing clink on automatic/semi-auto ballistic firearms.
	if not weapon.is_projectile and not weapon.shell_by_shell_reload and _shell_clink_timer <= 0.0:
		_shell_clink_timer = randf_range(0.28, 0.42)

	EventBus.weapon_fired.emit(weapon.weapon_id, new_mag, int(cur_slot["reserve"]))

	if new_mag == 0 and int(cur_slot["reserve"]) > 0:
		_start_reload(weapon)


func _start_reload(weapon: WeaponData) -> void:
	_reloading = true
	_reload_timer = 0.0
	_reload_mid_sfx_played = false
	var speed_mult: float = maxf(reload_speed_multiplier, 0.25)
	if weapon.shell_by_shell_reload:
		_shell_reload_active = true
		_reload_duration = maxf(weapon.shell_reload_time / speed_mult, 0.15)
		AudioManager.play_2d(&"sfx_weapon_swap", -8.0, randf_range(0.92, 1.04))
	else:
		_shell_reload_active = false
		_reload_duration = maxf(weapon.reload_time / speed_mult, 0.2)
		AudioManager.play_2d(&"sfx_mag_out", -6.0, randf_range(0.95, 1.05))
	EventBus.weapon_reload_state_changed.emit(true, 0.0)


func _finish_shell_insert(weapon: WeaponData) -> void:
	var cur_slot: Dictionary = slots[active_slot]
	var mag: int = int(cur_slot["mag"])
	var reserve: int = int(cur_slot["reserve"])
	if mag < weapon.mag_size and reserve > 0:
		cur_slot["mag"] = mag + 1
		cur_slot["reserve"] = reserve - 1
		AudioManager.play_2d(&"sfx_shell_load", -5.5, randf_range(0.94, 1.08))
		EventBus.weapon_reloaded.emit(weapon.weapon_id, int(cur_slot["mag"]), int(cur_slot["reserve"]))
	if int(cur_slot["mag"]) < weapon.mag_size and int(cur_slot["reserve"]) > 0:
		_reload_timer = 0.0
		_reload_duration = maxf(weapon.shell_reload_time / maxf(reload_speed_multiplier, 0.25), 0.15)
	else:
		_reloading = false
		_shell_reload_active = false
		_reload_timer = 0.0
		AudioManager.play_2d(&"sfx_bolt_rack", -5.5, 1.0)
		EventBus.weapon_reload_state_changed.emit(false, 0.0)


func _finish_reload() -> void:
	var weapon: WeaponData = get_current_weapon()
	if weapon == null:
		_reloading = false
		return
	var cur_slot: Dictionary = slots[active_slot]
	var mag: int = int(cur_slot["mag"])
	var reserve: int = int(cur_slot["reserve"])
	var needed: int = weapon.mag_size - mag
	var taken: int = min(needed, reserve)
	cur_slot["mag"] = mag + taken
	cur_slot["reserve"] = reserve - taken
	_reloading = false
	_shell_reload_active = false
	_reload_timer = 0.0
	_reload_mid_sfx_played = false
	AudioManager.play_2d(&"sfx_bolt_rack", -5.5, randf_range(0.96, 1.05))
	EventBus.weapon_reload_state_changed.emit(false, 0.0)
	EventBus.weapon_reloaded.emit(weapon.weapon_id, int(cur_slot["mag"]), int(cur_slot["reserve"]))


func _switch_to_slot(idx: int) -> void:
	cancel_reload()
	active_slot = idx
	_swap_cooldown = 0.24
	_fire_cooldown = 0.20
	ads_alpha = 0.0
	_is_ads = false
	_recoil.reset()
	_rebuild_viewmodel()
	AudioManager.play_2d(&"sfx_weapon_swap", -6.5, randf_range(0.95, 1.06))
	_emit_active_state()


func _rebuild_viewmodel() -> void:
	if _current_vm != null:
		_current_vm.queue_free()
		_current_vm = null
	var weapon: WeaponData = get_current_weapon()
	if weapon == null or weapon.viewmodel_scene == null or _viewmodel_mount == null:
		return
	var inst: Node = weapon.viewmodel_scene.instantiate()
	if inst is WeaponViewmodel:
		_current_vm = inst as WeaponViewmodel
		_viewmodel_mount.add_child(_current_vm)
		_current_vm.position = weapon.hip_offset + Vector3(0.0, -0.18, 0.05)
		if HANDS_SCENE != null:
			var h_inst: Node = HANDS_SCENE.instantiate()
			if h_inst is FPSHandsRig:
				h_inst.name = "FPSHandsRig"
				_current_vm.add_child(h_inst)
				(h_inst as FPSHandsRig).configure_for_weapon(weapon)
		if weapon.is_pack_a_punched:
			var wid_l: String = String(weapon.weapon_id).to_lower()
			var is_raygun: bool = wid_l.contains("ray_gun") or wid_l.contains("porters")
			var pap_mat: ShaderMaterial = _get_or_create_pap_material(is_raygun)
			if pap_mat != null:
				_current_vm.apply_pap_camo(pap_mat)
	else:
		inst.queue_free()


func _get_or_create_pap_material(is_raygun: bool) -> ShaderMaterial:
	if is_raygun and _pap_raygun_mat != null:
		return _pap_raygun_mat
	if not is_raygun and _pap_camo_mat != null:
		return _pap_camo_mat
	if not ResourceLoader.exists("res://core/weapons/shaders/pap_camo.gdshader"):
		return null
	var sh: Shader = load("res://core/weapons/shaders/pap_camo.gdshader") as Shader
	if sh == null:
		return null

	var mat := ShaderMaterial.new()
	mat.shader = sh
	if is_raygun:
		# Authentic BO2 Porter's X2 Ray Gun: deep cobalt-sapphire blue & black metallic chassis
		# with glowing electric-cyan etched circuit traces (paired with crimson-magenta plasma core!).
		var alb: Texture2D = load("res://assets/weapons/textures/pap_raygun_blue_albedo.png") as Texture2D
		var nrm: Texture2D = load("res://assets/weapons/textures/pap_raygun_blue_normal.png") as Texture2D
		var em: Texture2D = load("res://assets/weapons/textures/pap_raygun_blue_emissive.png") as Texture2D
		if alb != null:
			mat.set_shader_parameter(&"skin_albedo", alb)
		if nrm != null:
			mat.set_shader_parameter(&"skin_normal", nrm)
		if em != null:
			mat.set_shader_parameter(&"skin_emissive", em)
		mat.set_shader_parameter(&"triplanar_scale", 3.6)
		mat.set_shader_parameter(&"metallic_val", 0.84)
		mat.set_shader_parameter(&"roughness_val", 0.22)
		mat.set_shader_parameter(&"emission_strength", 1.35)
		mat.set_shader_parameter(&"tint_color", Color(1.0, 1.0, 1.0, 1.0))
		mat.set_shader_parameter(&"emissive_tint", Color(0.35, 0.82, 1.0, 1.0))
		_pap_raygun_mat = mat
		return _pap_raygun_mat
	else:
		# Authentic BO2 TranZit/Town Pack-a-Punch: engraved silver/gunmetal baroque circuit filigree
		# with subtle glowing orange/cyan circuit micro-traces.
		var alb: Texture2D = load("res://assets/weapons/textures/pap_bo2_albedo.png") as Texture2D
		var nrm: Texture2D = load("res://assets/weapons/textures/pap_bo2_normal.png") as Texture2D
		var em: Texture2D = load("res://assets/weapons/textures/pap_bo2_emissive.png") as Texture2D
		if alb != null:
			mat.set_shader_parameter(&"skin_albedo", alb)
		if nrm != null:
			mat.set_shader_parameter(&"skin_normal", nrm)
		if em != null:
			mat.set_shader_parameter(&"skin_emissive", em)
		mat.set_shader_parameter(&"triplanar_scale", 5.2)
		mat.set_shader_parameter(&"metallic_val", 0.88)
		mat.set_shader_parameter(&"roughness_val", 0.24)
		mat.set_shader_parameter(&"emission_strength", 1.45)
		mat.set_shader_parameter(&"tint_color", Color(1.0, 1.0, 1.0, 1.0))
		mat.set_shader_parameter(&"emissive_tint", Color(1.0, 0.90, 0.78, 1.0))
		_pap_camo_mat = mat
		return _pap_camo_mat


func _emit_active_state() -> void:
	var weapon: WeaponData = get_current_weapon()
	if weapon == null:
		return
	var cur_slot: Dictionary = slots[active_slot]
	EventBus.weapon_swapped.emit(weapon.weapon_id, weapon.display_name)
	EventBus.weapon_reloaded.emit(weapon.weapon_id, int(cur_slot["mag"]), int(cur_slot["reserve"]))
