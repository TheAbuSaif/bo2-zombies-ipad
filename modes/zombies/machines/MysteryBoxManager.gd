class_name MysteryBoxManager
extends Node
## Manages all Mystery Box sites on the map, weapon roll weighting/filtering,
## Teddy Bear relocation probability, and Fire Sale override (used in 2C).

signal box_relocated(location_name: String)

const NORMAL_COST: int = 950
const FIRE_SALE_COST: int = 10

@export var box_weapons: Array[WeaponData] = []

var rolls_since_move: int = 0
var has_relocated_once: bool = false
var fire_sale_active: bool = false

var _boxes: Array[MysteryBox] = []
var _active_box: MysteryBox = null
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	add_to_group(&"mystery_box_manager")
	refresh_boxes()


func refresh_boxes() -> void:
	_boxes.clear()
	for node: Node in get_tree().get_nodes_in_group(&"mystery_boxes"):
		if node is MysteryBox:
			_boxes.append(node as MysteryBox)


func reset() -> void:
	refresh_boxes()
	rolls_since_move = 0
	has_relocated_once = false
	fire_sale_active = false
	_active_box = null
	for i: int in _boxes.size():
		var b: MysteryBox = _boxes[i]
		if i == 0:
			_active_box = b
			b.set_box_active(true)
		else:
			b.set_box_active(false)


func get_current_cost() -> int:
	return FIRE_SALE_COST if fire_sale_active else NORMAL_COST


func pick_random_weapon(wm: WeaponManager) -> WeaponData:
	var candidates: Array[WeaponData] = []
	var weights: Array[float] = []
	var total_weight: float = 0.0

	for w: WeaponData in box_weapons:
		if w == null:
			continue
		if wm != null and wm.has_weapon_or_upgrade(w):
			continue
		candidates.append(w)
		var wt: float = 1.0
		if w.weapon_id == &"ray_gun":
			wt = 0.85
		elif w.weapon_id == &"galil" or w.weapon_id == &"hamr" or w.weapon_id == &"python":
			wt = 1.35
		weights.append(wt)
		total_weight += wt

	if candidates.is_empty():
		return box_weapons[0] if not box_weapons.is_empty() else null

	var roll: float = _rng.randf() * total_weight
	var accum: float = 0.0
	for i: int in candidates.size():
		accum += weights[i]
		if roll <= accum:
			return candidates[i]
	return candidates[candidates.size() - 1]


func get_display_weapon_name_random() -> String:
	if box_weapons.is_empty():
		return "???"
	var w: WeaponData = box_weapons[_rng.randi_range(0, box_weapons.size() - 1)]
	return w.display_name if w != null else "???"


func should_trigger_teddy() -> bool:
	if fire_sale_active or _boxes.size() < 2:
		return false
	if rolls_since_move <= 3:
		return false
	if rolls_since_move == 4:
		return _rng.randf() < 0.25
	if rolls_since_move == 5:
		return _rng.randf() < 0.40
	if rolls_since_move == 6:
		return _rng.randf() < 0.65
	return true


func notify_roll_started() -> void:
	rolls_since_move += 1


func relocate_from(current_box: MysteryBox) -> void:
	if _boxes.size() < 2:
		current_box.set_box_active(true)
		return
	var choices: Array[MysteryBox] = []
	for b: MysteryBox in _boxes:
		if b != current_box and is_instance_valid(b):
			choices.append(b)
	if choices.is_empty():
		current_box.set_box_active(true)
		return

	var next_box: MysteryBox = choices[_rng.randi_range(0, choices.size() - 1)]
	current_box.set_box_active(false)
	_active_box = next_box
	next_box.set_box_active(true)
	rolls_since_move = 0
	has_relocated_once = true
	box_relocated.emit(next_box.location_name)


func activate_fire_sale(active: bool) -> void:
	fire_sale_active = active
	for b: MysteryBox in _boxes:
		if not is_instance_valid(b):
			continue
		if active:
			b.set_box_active(true)
		else:
			if b != _active_box and not b.is_busy():
				b.set_box_active(false)
