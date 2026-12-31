class_name PowerSwitch
extends Interactable
## Free-to-flip Town power switch activating interior lighting, Perk machines,
## and Pack-a-Punch via ZoneManager.

signal power_activated()

@export var powered_light_paths: Array[NodePath] = []

@onready var _lever_pivot: Node3D = $LeverPivot
@onready var _status_light: MeshInstance3D = $StatusLight
@onready var _label: Label3D = $StatusLabel

var is_on: bool = false
var _lights: Array[OmniLight3D] = []
var _mat_off := StandardMaterial3D.new()
var _mat_on := StandardMaterial3D.new()


func _ready() -> void:
	super._ready()
	add_to_group(&"power_switches")

	_mat_off.albedo_color = Color(0.95, 0.16, 0.12, 1)
	_mat_off.emission_enabled = true
	_mat_off.emission = Color(1.0, 0.18, 0.12, 1)
	_mat_off.emission_energy_multiplier = 2.0

	_mat_on.albedo_color = Color(0.18, 1.0, 0.34, 1)
	_mat_on.emission_enabled = true
	_mat_on.emission = Color(0.22, 1.0, 0.42, 1)
	_mat_on.emission_energy_multiplier = 2.6

	_lights.clear()
	for p: NodePath in powered_light_paths:
		var n: Node = get_node_or_null(p)
		if n is OmniLight3D:
			_lights.append(n as OmniLight3D)

	_apply_state_visuals()


func get_interact_prompt(_actor: Node) -> String:
	if is_on:
		return ""
	return "Press [F] to Turn On Power"


func interact(_actor: Node) -> bool:
	if is_on:
		return false
	is_on = true
	_apply_state_visuals()
	var zm: ZoneManager = get_tree().get_first_node_in_group(&"zone_manager") as ZoneManager
	if zm != null:
		zm.set_power_on(true)
	AudioManager.play_2d(&"power_on", -3.0, 1.0)
	power_activated.emit()
	return true


func reset_switch() -> void:
	is_on = false
	_apply_state_visuals()


func _apply_state_visuals() -> void:
	if _lever_pivot != null:
		_lever_pivot.rotation.x = deg_to_rad(35.0 if is_on else -35.0)
	if _status_light != null:
		_status_light.set_surface_override_material(0, _mat_on if is_on else _mat_off)
	if _label != null:
		_label.text = "POWER\nON" if is_on else "POWER\nOFF"
		_label.modulate = Color(0.32, 1.0, 0.48, 1) if is_on else Color(1.0, 0.42, 0.34, 1)
	for l: OmniLight3D in _lights:
		if not is_instance_valid(l):
			continue
		if is_on:
			l.light_color = Color(1.0, 0.94, 0.80, 1)
			l.light_energy = 1.9
		else:
			l.light_color = Color(0.95, 0.28, 0.16, 1)
			l.light_energy = 0.28
