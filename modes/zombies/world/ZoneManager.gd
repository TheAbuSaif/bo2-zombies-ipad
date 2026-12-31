class_name ZoneManager
extends Node
## Tracks unlocked Town Plaza zones, NavMesh layer bitmasks, active barricades,
## and global Power switch state for zero-hitch O(1) door/zone unlocking.

signal zone_unlocked(zone_id: StringName, nav_layers_mask: int)
signal power_state_changed(is_on: bool)

const ZONE_NAV_BITS: Dictionary = {
	&"plaza": 1,
	&"diner": 2,
	&"bank": 4,
	&"power_room": 8,
}

var unlocked_nav_layers: int = 1
var power_is_on: bool = false

var _unlocked_zones: Dictionary = { &"plaza": true }
var _barricades: Array[BarricadeWindow] = []


func _ready() -> void:
	add_to_group(&"zone_manager")
	refresh_barricades()


func refresh_barricades() -> void:
	_barricades.clear()
	for node: Node in get_tree().get_nodes_in_group(&"barricade_windows"):
		if node is BarricadeWindow:
			_barricades.append(node as BarricadeWindow)


func register_barricade(barricade: BarricadeWindow) -> void:
	if barricade != null and not _barricades.has(barricade):
		_barricades.append(barricade)


func reset() -> void:
	_unlocked_zones = { &"plaza": true }
	unlocked_nav_layers = int(ZONE_NAV_BITS[&"plaza"])
	power_is_on = false
	refresh_barricades()

	for door: Node in get_tree().get_nodes_in_group(&"buyable_doors"):
		if door.has_method(&"reset_door"):
			door.call(&"reset_door")
	for barricade: BarricadeWindow in _barricades:
		if is_instance_valid(barricade):
			barricade.reset_barricade()
	for sw: Node in get_tree().get_nodes_in_group(&"power_switches"):
		if sw.has_method(&"reset_switch"):
			sw.call(&"reset_switch")


func is_zone_unlocked(zone_id: StringName) -> bool:
	return bool(_unlocked_zones.get(zone_id, false))


func unlock_zone(zone_id: StringName) -> void:
	if is_zone_unlocked(zone_id):
		return
	_unlocked_zones[zone_id] = true
	unlocked_nav_layers |= int(ZONE_NAV_BITS.get(zone_id, 0))
	for node: Node in get_tree().get_nodes_in_group(&"zombies"):
		var nav_agent: NavigationAgent3D = node.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
		if nav_agent != null:
			nav_agent.navigation_layers = unlocked_nav_layers
	zone_unlocked.emit(zone_id, unlocked_nav_layers)


func set_power_on(enabled: bool) -> void:
	if power_is_on == enabled:
		return
	power_is_on = enabled
	power_state_changed.emit(enabled)


func get_active_barricades() -> Array[BarricadeWindow]:
	if _barricades.is_empty():
		refresh_barricades()
	var active: Array[BarricadeWindow] = []
	for b: BarricadeWindow in _barricades:
		if is_instance_valid(b) and is_zone_unlocked(b.zone_id):
			active.append(b)
	return active
