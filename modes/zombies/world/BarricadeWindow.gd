class_name BarricadeWindow
extends Interactable
## Rebuildable 6-plank BO2 window barricade.
## Local -Z is exterior (zombie spawn/tear side); local +Z is interior (player side).

const MAX_PLANKS: int = 6
const BASE_REPAIR_TIME: float = 0.85

@export var zone_id: StringName = &"plaza"
@export var initial_planks: int = 6

@onready var _planks_root: Node3D = $Planks
@onready var _spawn_point: Marker3D = $SpawnPoint
@onready var _queue_point: Marker3D = $QueuePoint
@onready var _slot_markers: Array[Marker3D] = [
	$Slot0,
	$Slot1,
	$Slot2,
]
@onready var _vault_start: Marker3D = $VaultStart
@onready var _vault_apex: Marker3D = $VaultApex
@onready var _vault_land: Marker3D = $VaultLand

var planks_remaining: int = MAX_PLANKS
var repair_speed_multiplier: float = 1.0

var _plank_meshes: Array[MeshInstance3D] = []
var _slot_owners: Array[Node] = [null, null, null]
var _vaulting_zombies: Array[Node] = []
var _repair_progress: float = 0.0


func _ready() -> void:
	super._ready()
	add_to_group(&"barricade_windows")
	add_to_group(&"proximity_hold_interactables")
	_plank_meshes.clear()
	if _planks_root != null:
		for child: Node in _planks_root.get_children():
			if child is MeshInstance3D:
				_plank_meshes.append(child as MeshInstance3D)
	reset_barricade()


func can_proximity_interact(actor: Node) -> bool:
	if planks_remaining >= MAX_PLANKS or not (actor is Node3D):
		return false
	var local_pos: Vector3 = to_local((actor as Node3D).global_position)
	if local_pos.z < -0.20 or absf(local_pos.y) > 1.6:
		return false
	return Vector2(local_pos.x, local_pos.z).length() <= 2.75


func reset_barricade() -> void:
	planks_remaining = clampi(initial_planks, 0, MAX_PLANKS)
	_slot_owners = [null, null, null]
	_vaulting_zombies.clear()
	_repair_progress = 0.0
	_update_plank_visuals()


func _update_plank_visuals() -> void:
	for i: int in _plank_meshes.size():
		_plank_meshes[i].visible = i < planks_remaining


func get_spawn_position() -> Vector3:
	if _spawn_point != null:
		return _spawn_point.global_position
	return global_position - global_basis.z * 3.8


func get_open_slot_count() -> int:
	var open: int = 0
	for i: int in _slot_owners.size():
		var owner_node: Node = _slot_owners[i]
		if owner_node == null or not is_instance_valid(owner_node):
			_slot_owners[i] = null
			open += 1
	return open


func claim_slot(zombie: Node) -> Vector3:
	# Return existing slot if already claimed.
	for i: int in _slot_owners.size():
		if _slot_owners[i] == zombie:
			return _slot_markers[i].global_position
	# Claim first free slot.
	for i: int in _slot_owners.size():
		var owner_node: Node = _slot_owners[i]
		if owner_node == null or not is_instance_valid(owner_node):
			_slot_owners[i] = zombie
			return _slot_markers[i].global_position
	if _queue_point != null:
		return _queue_point.global_position
	return global_position - global_basis.z * 2.35


func release_slot(zombie: Node) -> void:
	for i: int in _slot_owners.size():
		if _slot_owners[i] == zombie:
			_slot_owners[i] = null


func notify_vault_started(zombie: Node) -> void:
	release_slot(zombie)
	if zombie != null and not _vaulting_zombies.has(zombie):
		_vaulting_zombies.append(zombie)


func notify_vault_finished(zombie: Node) -> void:
	_vaulting_zombies.erase(zombie)


func get_vault_points() -> Dictionary:
	return {
		"start": _vault_start.global_position if _vault_start != null else global_position - global_basis.z * 1.05,
		"apex": _vault_apex.global_position if _vault_apex != null else global_position + Vector3(0.0, 1.05, 0.0),
		"land": _vault_land.global_position if _vault_land != null else global_position + global_basis.z * 1.25,
	}


func tear_one_plank() -> bool:
	if planks_remaining <= 0:
		return false
	planks_remaining -= 1
	_repair_progress = 0.0
	_update_plank_visuals()
	AudioManager.play_3d(&"plank_tear", global_position, -3.0, randf_range(0.92, 1.08))
	return true


func rebuild_all_planks() -> void:
	planks_remaining = MAX_PLANKS
	_repair_progress = 0.0
	_update_plank_visuals()


func _has_active_vaulters() -> bool:
	for i: int in range(_vaulting_zombies.size() - 1, -1, -1):
		if not is_instance_valid(_vaulting_zombies[i]):
			_vaulting_zombies.remove_at(i)
	return not _vaulting_zombies.is_empty()


func get_interact_prompt(_actor: Node) -> String:
	if planks_remaining >= MAX_PLANKS:
		return ""
	if _has_active_vaulters():
		return "Barrier Blocked"
	return "Hold [F] to Rebuild Barrier (%d/%d)" % [planks_remaining, MAX_PLANKS]


func interact_hold(_actor: Node, delta: float) -> bool:
	if planks_remaining >= MAX_PLANKS or _has_active_vaulters():
		_repair_progress = 0.0
		return false
	_repair_progress += delta * maxf(repair_speed_multiplier, 0.1)
	if _repair_progress >= BASE_REPAIR_TIME:
		_repair_progress -= BASE_REPAIR_TIME
		planks_remaining = mini(planks_remaining + 1, MAX_PLANKS)
		_update_plank_visuals()
		AudioManager.play_3d(&"plank_repair", global_position, -4.0, randf_range(0.94, 1.06))
		var pm: PointsManager = get_tree().get_first_node_in_group(&"points_manager") as PointsManager
		if pm != null:
			pm.try_award_repair_points()
		return true
	return false
