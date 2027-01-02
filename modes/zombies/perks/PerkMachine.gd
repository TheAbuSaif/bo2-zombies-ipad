class_name PerkMachine
extends Interactable
## BO2 Perk-a-Cola vending machine interactable.
## Respects requires_power (Quick Revive works immediately in solo before Power ON)
## and vanishes once max_purchases_per_match is exhausted.

const PERK_SIGN_TEXTURES: Dictionary = {
	&"juggernog": preload("res://assets/environment/textures/perk_juggernog.png"),
	&"speed_cola": preload("res://assets/environment/textures/perk_speed_cola.png"),
	&"double_tap_ii": preload("res://assets/environment/textures/perk_double_tap.png"),
	&"quick_revive": preload("res://assets/environment/textures/perk_quick_revive.png"),
}

@export var perk_data: PerkData = null

@onready var _body_mesh: MeshInstance3D = $CabinetMesh
@onready var _sign_mesh: MeshInstance3D = $SignMesh
@onready var _sign_graphic: MeshInstance3D = $SignGraphic
@onready var _label: Label3D = $MachineLabel
@onready var _body_collider: CollisionShape3D = $CabinetBody/CollisionShape3D
@onready var _spill_light: OmniLight3D = $SpillLight
@onready var _bottles: Array[MeshInstance3D] = [$Bottle0, $Bottle1, $Bottle2]

var _mat_cabinet := StandardMaterial3D.new()
var _mat_sign := StandardMaterial3D.new()
var _mat_graphic := StandardMaterial3D.new()
var _mat_bottle := StandardMaterial3D.new()


func _ready() -> void:
	super._ready()
	add_to_group(&"perk_machines")
	_mat_cabinet.roughness = 0.48
	_mat_cabinet.metallic = 0.42
	_mat_sign.emission_enabled = true
	_mat_bottle.emission_enabled = true
	_mat_graphic.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_graphic.roughness = 0.28
	_mat_graphic.emission_enabled = true
	_mat_graphic.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY

	var zm: ZoneManager = get_tree().get_first_node_in_group(&"zone_manager") as ZoneManager
	if zm != null and not zm.power_state_changed.is_connected(_on_power_changed):
		zm.power_state_changed.connect(_on_power_changed)
	var pm: PerkManager = _get_perk_manager()
	if pm != null and not pm.machine_exhausted.is_connected(_on_machine_exhausted):
		pm.machine_exhausted.connect(_on_machine_exhausted)

	_refresh_visuals()


func reset_machine() -> void:
	visible = true
	if _body_collider != null:
		_body_collider.set_deferred(&"disabled", false)
	set_deferred(&"monitorable", true)
	_refresh_visuals()


func _on_power_changed(_is_on: bool) -> void:
	_refresh_visuals()


func _on_machine_exhausted(perk: PerkData) -> void:
	if perk_data != null and perk == perk_data:
		_refresh_visuals()


func _is_powered() -> bool:
	if perk_data == null:
		return false
	if not perk_data.requires_power:
		return true
	var zm: ZoneManager = get_tree().get_first_node_in_group(&"zone_manager") as ZoneManager
	return zm != null and zm.power_is_on


func get_interact_prompt(_actor: Node) -> String:
	if perk_data == null:
		return ""
	var mgr: PerkManager = _get_perk_manager()
	if mgr != null and mgr.is_machine_exhausted(perk_data):
		return ""
	if not _is_powered():
		return "%s — Requires Power" % perk_data.display_name
	if mgr != null and mgr.has_perk(perk_data.perk_id):
		return "Already Own %s" % perk_data.display_name
	return "Press [F] to Buy %s [Cost: %d]" % [perk_data.display_name, perk_data.cost]


func interact(_actor: Node) -> bool:
	if perk_data == null:
		return false
	var mgr: PerkManager = _get_perk_manager()
	var pm: PointsManager = get_tree().get_first_node_in_group(&"points_manager") as PointsManager
	if mgr == null or pm == null:
		return false
	if not _is_powered() or mgr.has_perk(perk_data.perk_id) or mgr.is_machine_exhausted(perk_data):
		AudioManager.play_2d(&"buy_deny", -5.0, 1.0)
		return false
	var bought: bool = mgr.try_buy_perk(perk_data, pm, global_position)
	if bought:
		_refresh_visuals()
	return bought


func _refresh_visuals() -> void:
	if perk_data == null:
		return
	var mgr: PerkManager = _get_perk_manager()
	var exhausted: bool = mgr != null and mgr.is_machine_exhausted(perk_data)
	visible = not exhausted
	if _body_collider != null:
		_body_collider.set_deferred(&"disabled", exhausted)
	set_deferred(&"monitorable", not exhausted)
	if exhausted:
		if _spill_light != null:
			_spill_light.visible = false
		return

	var powered: bool = _is_powered()
	var col: Color = perk_data.badge_color
	_mat_cabinet.albedo_color = col * (0.58 if powered else 0.24)
	_mat_sign.albedo_color = col if powered else Color(0.18, 0.18, 0.20, 1)
	_mat_sign.emission = col
	_mat_sign.emission_energy_multiplier = 0.85 if powered else 0.08
	_mat_bottle.albedo_color = col if powered else Color(0.18, 0.18, 0.20, 1)
	_mat_bottle.emission = col
	_mat_bottle.emission_energy_multiplier = 3.2 if powered else 0.18
	if _body_mesh != null:
		_body_mesh.set_surface_override_material(0, _mat_cabinet)
	if _sign_mesh != null:
		_sign_mesh.set_surface_override_material(0, _mat_sign)
	var sign_tex: Texture2D = PERK_SIGN_TEXTURES.get(perk_data.perk_id, null)
	if _sign_graphic != null:
		if sign_tex != null:
			_sign_graphic.visible = true
			_mat_graphic.albedo_texture = sign_tex
			_mat_graphic.emission_texture = sign_tex
			_mat_graphic.albedo_color = Color.WHITE if powered else Color(0.32, 0.32, 0.36, 1.0)
			_mat_graphic.emission = Color.WHITE
			_mat_graphic.emission_energy_multiplier = 2.4 if powered else 0.12
			_sign_graphic.set_surface_override_material(0, _mat_graphic)
		else:
			_sign_graphic.visible = false
	for b: MeshInstance3D in _bottles:
		if b != null:
			b.set_surface_override_material(0, _mat_bottle)
	if _spill_light != null:
		_spill_light.visible = true
		_spill_light.light_color = col
		_spill_light.light_energy = 2.6 if powered else 0.18
	if _label != null:
		if not powered:
			_label.text = "%s\n(POWER OFF)" % perk_data.display_name.to_upper()
			_label.modulate = Color(0.75, 0.72, 0.72, 1)
		else:
			var left: int = mgr.get_purchases_remaining(perk_data) if mgr != null else -1
			if left >= 0:
				_label.text = "%s\n%d (%d LEFT)" % [perk_data.display_name.to_upper(), perk_data.cost, left]
			else:
				_label.text = "%s\n%d" % [perk_data.display_name.to_upper(), perk_data.cost]
			_label.modulate = Color(1.0, 0.96, 0.88, 1)


func _get_perk_manager() -> PerkManager:
	return get_tree().get_first_node_in_group(&"perk_manager") as PerkManager
