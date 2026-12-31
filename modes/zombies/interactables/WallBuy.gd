class_name WallBuy
extends Interactable
## Chalk-outline BO2 Wall-Buy supporting initial purchase and ammo refill.

@export var weapon_data: WeaponData = null
@export var buy_cost: int = 1000
@export var ammo_cost: int = 500

@onready var _label: Label3D = get_node_or_null("WallLabel") as Label3D


func _ready() -> void:
	super._ready()
	if _label != null and weapon_data != null:
		_label.text = "%s\n%d" % [weapon_data.display_name, buy_cost]


const PAP_AMMO_COST: int = 4500


func get_interact_prompt(actor: Node) -> String:
	if weapon_data == null:
		return ""
	var wm: WeaponManager = actor.get_node_or_null("WeaponManager") as WeaponManager
	if wm != null:
		var pap: WeaponData = weapon_data.pap_upgrade_data
		if pap != null and wm.has_weapon(pap.weapon_id):
			if wm.is_weapon_ammo_full(pap.weapon_id):
				return "%s — Ammo Full" % pap.display_name
			return "Press [F] for Upgraded %s Ammo [Cost: %d]" % [pap.display_name, PAP_AMMO_COST]
		if wm.has_weapon(weapon_data.weapon_id):
			if wm.is_weapon_ammo_full(weapon_data.weapon_id):
				return "%s — Ammo Full" % weapon_data.display_name
			return "Press [F] for %s Ammo [Cost: %d]" % [weapon_data.display_name, ammo_cost]
	return "Press [F] to Buy %s [Cost: %d]" % [weapon_data.display_name, buy_cost]


func interact(actor: Node) -> bool:
	if weapon_data == null:
		return false
	var wm: WeaponManager = actor.get_node_or_null("WeaponManager") as WeaponManager
	var pm: PointsManager = get_tree().get_first_node_in_group(&"points_manager") as PointsManager
	if wm == null or pm == null:
		return false

	var pap: WeaponData = weapon_data.pap_upgrade_data
	if pap != null and wm.has_weapon(pap.weapon_id):
		if wm.is_weapon_ammo_full(pap.weapon_id):
			return false
		if not pm.try_spend(PAP_AMMO_COST, &"pap_ammo_buy"):
			AudioManager.play_2d(&"buy_deny", -5.0, 1.0)
			return false
		wm.give_or_refill_weapon(pap)
		AudioManager.play_2d(&"buy_confirm", -4.0, 1.0)
		return true

	var owned: bool = wm.has_weapon(weapon_data.weapon_id)
	if owned and wm.is_weapon_ammo_full(weapon_data.weapon_id):
		return false

	var cost: int = ammo_cost if owned else buy_cost
	if not pm.try_spend(cost, &"ammo_buy" if owned else &"wall_buy"):
		AudioManager.play_2d(&"buy_deny", -5.0, 1.0)
		return false

	wm.give_or_refill_weapon(weapon_data)
	AudioManager.play_2d(&"buy_confirm", -4.0, 1.0)
	return true
