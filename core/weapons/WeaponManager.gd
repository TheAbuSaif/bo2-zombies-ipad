class_name WeaponManager
extends Node
## Manages player weapon slots (max 2), firing cadence, hitscan resolution,
## reloads, ADS blending, wall-buy pickups/refills, and viewmodel instantiation.

const MAX_SLOTS: int = 2

var slots: Array[Dictionary] = []
var active_slot: int = 0
var ads_alpha: float = 0.0

var _camera: Camera3D = null
var _viewmodel_mount: Node3D = null
var _shooter: Node3D = null
var _pool_manager: PoolManager = null
var _current_vm: WeaponViewmodel = null
var _recoil := RecoilController.new()

var _fire_cooldown: float = 0.0
var _swap_cooldown: float = 0.0
var _reloading: bool = false
var _reload_timer: float = 0.0
var _reload_duration: float = 1.0
var _is_ads: bool = false
var _dry_fire_played: bool = false


func setup(camera: Camera3D, viewmodel_mount: Node3D, shooter: Node3D, pool_manager: PoolManager) -> void:
	_camera = camera
	_viewmodel_mount = viewmodel_mount
	_shooter = shooter
	_pool_manager = pool_manager


func get_recoil_controller() -> RecoilController:
	return _recoil


func is_ads() -> bool:
	return _is_ads and ads_alpha > 0.35


func is_reloading() -> bool:
	return _reloading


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
	_fire_cooldown = 0.0
	_swap_cooldown = 0.0
	_reloading = false
	_reload_timer = 0.0
	_is_ads = false
	_dry_fire_played = false
	_recoil.reset()

	if starter_weapon != null:
		slots.append({
			"data": starter_weapon,
			"mag": starter_weapon.mag_size,
			"reserve": starter_weapon.start_reserve,
		})
	_rebuild_viewmodel()
	_emit_active_state()


func has_weapon(weapon_id: StringName) -> bool:
	for s: Dictionary in slots:
		var d: WeaponData = s["data"] as WeaponData
		if d != null and d.weapon_id == weapon_id:
			return true
	return false


func is_weapon_ammo_full(weapon_id: StringName) -> bool:
	for s: Dictionary in slots:
		var d: WeaponData = s["data"] as WeaponData
		if d != null and d.weapon_id == weapon_id:
			return int(s["mag"]) >= d.mag_size and int(s["reserve"]) >= d.max_reserve
	return false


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

	var new_entry: Dictionary = {
		"data": data,
		"mag": data.mag_size,
		"reserve": data.max_reserve,
	}
	if slots.size() < MAX_SLOTS:
		slots.append(new_entry)
		_switch_to_slot(slots.size() - 1)
	else:
		slots[active_slot] = new_entry
		cancel_reload()
		_rebuild_viewmodel()
		_emit_active_state()
	return &"purchased"


func cancel_reload() -> void:
	if _reloading:
		_reloading = false
		_reload_timer = 0.0
		EventBus.weapon_reload_state_changed.emit(false, 0.0)


func physics_update(delta: float, input: InputHandler, can_fire: bool, can_act: bool) -> void:
	_recoil.step(delta, get_current_weapon())
	if _fire_cooldown > 0.0:
		_fire_cooldown = maxf(_fire_cooldown - delta, 0.0)
	if _swap_cooldown > 0.0:
		_swap_cooldown = maxf(_swap_cooldown - delta, 0.0)

	# Handle weapon swap (1 / 2 / scroll wheel).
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
		return

	# ADS blending.
	var want_ads: bool = can_act and input.ads_held and not _reloading and not input.sprint_held
	_is_ads = want_ads
	var ads_speed: float = 1.0 / maxf(weapon.ads_time, 0.05)
	ads_alpha = move_toward(ads_alpha, 1.0 if want_ads else 0.0, delta * ads_speed)
	EventBus.weapon_ads_changed.emit(_is_ads, ads_alpha)

	# Reload progress.
	if _reloading:
		_reload_timer += delta
		var progress: float = clampf(_reload_timer / maxf(_reload_duration, 0.05), 0.0, 1.0)
		EventBus.weapon_reload_state_changed.emit(true, progress)
		if _reload_timer >= _reload_duration:
			_finish_reload()
		return

	var cur_slot: Dictionary = slots[active_slot]
	var mag: int = int(cur_slot["mag"])
	var reserve: int = int(cur_slot["reserve"])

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


func update_visuals(
		delta: float,
		look_delta: Vector2,
		move_speed: float,
		is_sprinting: bool,
		melee_xform: Transform3D
) -> void:
	if _current_vm == null:
		return
	var reload_prog: float = 0.0
	if _reloading and _reload_duration > 0.0:
		reload_prog = clampf(_reload_timer / _reload_duration, 0.0, 1.0)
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
		melee_xform
	)


func _fire_shot(weapon: WeaponData) -> void:
	var cur_slot: Dictionary = slots[active_slot]
	var new_mag: int = int(cur_slot["mag"]) - 1
	cur_slot["mag"] = new_mag
	_fire_cooldown = 60.0 / maxf(weapon.rpm, 30.0)

	var spread: float = lerpf(weapon.hip_spread_deg, weapon.ads_spread_deg, ads_alpha) + _recoil.spread_bloom_deg
	var muzzle_pos: Vector3 = _camera.global_position
	if _current_vm != null:
		muzzle_pos = _current_vm.get_muzzle_global_position(muzzle_pos)
		_current_vm.trigger_muzzle_flash()

	if not weapon.is_projectile and _camera != null:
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

	var sfx: Variant = weapon.fire_sfx_stream if weapon.fire_sfx_stream != null else weapon.fire_sfx_key
	var pitch: float = randf_range(1.0 - weapon.fire_pitch_jitter, 1.0 + weapon.fire_pitch_jitter)
	AudioManager.play_2d(sfx, weapon.fire_volume_db, pitch)
	EventBus.weapon_fired.emit(weapon.weapon_id, new_mag, int(cur_slot["reserve"]))

	if new_mag == 0 and int(cur_slot["reserve"]) > 0:
		_start_reload(weapon)


func _start_reload(weapon: WeaponData) -> void:
	_reloading = true
	_reload_timer = 0.0
	_reload_duration = weapon.reload_time
	AudioManager.play_2d(&"reload_start", -7.0, randf_range(0.95, 1.05))
	EventBus.weapon_reload_state_changed.emit(true, 0.0)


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
	_reload_timer = 0.0
	AudioManager.play_2d(&"reload_done", -6.0, 1.0)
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
		_current_vm.position = weapon.hip_offset
	else:
		inst.queue_free()


func _emit_active_state() -> void:
	var weapon: WeaponData = get_current_weapon()
	if weapon == null:
		return
	var cur_slot: Dictionary = slots[active_slot]
	EventBus.weapon_swapped.emit(weapon.weapon_id, weapon.display_name)
	EventBus.weapon_reloaded.emit(weapon.weapon_id, int(cur_slot["mag"]), int(cur_slot["reserve"]))
