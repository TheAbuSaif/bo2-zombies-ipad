class_name PerkManager
extends Node
## Manages Core 4 BO2 Perk-a-Colas (Juggernog, Quick Revive solo self-revive,
## Speed Cola, Double Tap II) strictly via core/ modifier hooks.

signal perks_changed(owned: Array[PerkData])
signal revive_state_changed(is_downed: bool, progress: float)
signal perk_purchased(perk: PerkData)
signal machine_exhausted(perk: PerkData)

const BASE_MAX_HP: float = 100.0
const JUGG_MAX_HP: float = 170.0 # Exact 5-hit down at 34 dmg/hit
const SELF_REVIVE_DURATION_SEC: float = 8.0

@export var downed_pistol_data: WeaponData = null
@export var downed_pap_pistol_data: WeaponData = null

var _player: FPSController = null
var _wave_director: WaveDirector = null
var _owned_perks: Array[PerkData] = []
var _purchase_counts: Dictionary = {}

var _is_downed: bool = false
var _revive_timer: float = 0.0
var _saved_loadout: Dictionary = {}


func _ready() -> void:
	add_to_group(&"perk_manager")


func setup(player: FPSController, wave_director: WaveDirector) -> void:
	_player = player
	_wave_director = wave_director
	if _player != null and _player.health_component != null:
		_player.health_component.lethal_intercept = _on_lethal_intercept


func reset() -> void:
	_owned_perks.clear()
	_purchase_counts.clear()
	_is_downed = false
	_revive_timer = 0.0
	_saved_loadout.clear()
	_apply_perk_effects()
	if _player != null:
		_player.set_downed_state(false)
		if _player.health_component != null:
			_player.health_component.set_max_health(BASE_MAX_HP, false)
	for node: Node in get_tree().get_nodes_in_group(&"perk_machines"):
		if node.has_method(&"reset_machine"):
			node.call(&"reset_machine")
	perks_changed.emit(_owned_perks)
	revive_state_changed.emit(false, 0.0)


func has_perk(perk_id: StringName) -> bool:
	for p: PerkData in _owned_perks:
		if p != null and p.perk_id == perk_id:
			return true
	return false


func is_machine_exhausted(perk: PerkData) -> bool:
	if perk == null or perk.max_purchases_per_match <= 0:
		return false
	return int(_purchase_counts.get(perk.perk_id, 0)) >= perk.max_purchases_per_match


func get_purchases_remaining(perk: PerkData) -> int:
	if perk == null or perk.max_purchases_per_match <= 0:
		return -1
	return maxi(perk.max_purchases_per_match - int(_purchase_counts.get(perk.perk_id, 0)), 0)


func try_buy_perk(perk: PerkData, pm: PointsManager, machine_pos: Vector3 = Vector3.ZERO) -> bool:
	if perk == null or pm == null or _is_downed:
		return false
	if _player != null and _player.weapon_manager != null and _player.weapon_manager.is_drinking():
		return false
	if has_perk(perk.perk_id) or is_machine_exhausted(perk):
		return false
	if not pm.try_spend(perk.cost, &"perk_buy"):
		AudioManager.play_2d(&"buy_deny", -5.0, 1.0)
		return false

	_owned_perks.append(perk)
	_purchase_counts[perk.perk_id] = int(_purchase_counts.get(perk.perk_id, 0)) + 1
	_apply_perk_effects()
	if _player != null:
		_player.start_drink_animation(perk.badge_color, 2.15)
	AudioManager.play_2d(&"sfx_perk_drink", -2.5, 1.0)
	if machine_pos != Vector3.ZERO:
		AudioManager.play_music_3d(perk.jingle_sfx_key, machine_pos, -1.5, 32.0)
	else:
		AudioManager.play_music(perk.jingle_sfx_key, -3.0, true)
	perk_purchased.emit(perk)
	perks_changed.emit(_owned_perks)
	if is_machine_exhausted(perk):
		machine_exhausted.emit(perk)
	return true


func _apply_perk_effects() -> void:
	if _player != null:
		if _player.health_component != null:
			var target_hp: float = JUGG_MAX_HP if has_perk(&"juggernog") else BASE_MAX_HP
			_player.health_component.set_max_health(target_hp, has_perk(&"juggernog"))
		if _player.weapon_manager != null:
			var has_speed: bool = has_perk(&"speed_cola")
			var has_dtap: bool = has_perk(&"double_tap_ii")
			_player.weapon_manager.reload_speed_multiplier = 2.0 if has_speed else 1.0
			_player.weapon_manager.fire_rate_multiplier = 1.33 if has_dtap else 1.0
			_player.weapon_manager.bullets_per_shot = 2 if has_dtap else 1

	var repair_mult: float = 1.6 if has_perk(&"speed_cola") else 1.0
	for node: Node in get_tree().get_nodes_in_group(&"barricade_windows"):
		if node is BarricadeWindow:
			(node as BarricadeWindow).repair_speed_multiplier = repair_mult


func _on_lethal_intercept(_event: DamageEvent) -> bool:
	if _is_downed:
		return true
	if not has_perk(&"quick_revive"):
		return false

	# Enter Quick Revive solo self-revive state.
	_is_downed = true
	_revive_timer = SELF_REVIVE_DURATION_SEC
	var had_pap_pistol: bool = false
	if _player != null and _player.weapon_manager != null:
		had_pap_pistol = _player.weapon_manager.has_weapon(&"mustang_and_sally")
		_saved_loadout = _player.weapon_manager.save_loadout_snapshot()
		var downed_gun: WeaponData = downed_pap_pistol_data if (had_pap_pistol and downed_pap_pistol_data != null) else downed_pistol_data
		if downed_gun != null:
			_player.weapon_manager.equip_temporary_weapon(downed_gun)

	# Lose all owned perks on down (classic BO2 behavior).
	_owned_perks.clear()
	_apply_perk_effects()
	perks_changed.emit(_owned_perks)

	if _player != null:
		_player.set_downed_state(true)
	AudioManager.play_2d(&"player_down", -3.0, 1.0)
	revive_state_changed.emit(true, 0.0)
	return true


func _process(delta: float) -> void:
	if not _is_downed:
		return
	_revive_timer -= delta
	var progress: float = 1.0 - clampf(_revive_timer / SELF_REVIVE_DURATION_SEC, 0.0, 1.0)
	revive_state_changed.emit(true, progress)
	if _revive_timer <= 0.0:
		_finish_self_revive()


func _finish_self_revive() -> void:
	_is_downed = false
	if _player != null:
		_player.set_downed_state(false)
		if _player.health_component != null:
			_player.health_component.reset_health(BASE_MAX_HP)
		if _player.weapon_manager != null:
			_player.weapon_manager.restore_loadout_snapshot(_saved_loadout)
		_saved_loadout.clear()

		# Brief knockback push so reviving player has room to escape.
		if _wave_director != null:
			for z: ZombieAgent in _wave_director.get_active_zombies():
				var diff: Vector3 = z.global_position - _player.global_position
				diff.y = 0.0
				var dist: float = diff.length()
				if dist < 4.8:
					var push_dir: Vector3 = diff.normalized() if dist > 0.05 else Vector3.FORWARD
					z.global_position += push_dir * (4.8 - dist)

	AudioManager.play_2d(&"player_revive", -3.0, 1.0)
	revive_state_changed.emit(false, 1.0)
