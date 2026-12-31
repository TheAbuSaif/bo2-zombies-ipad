class_name Interactable
extends Area3D
## Base class for Zombies-mode interactive prompts (Wall-Buys, Doors, Perks, Box, PaP).
## Uses Physics Layer 5 (bit 16) queried by FPSController's [F] interact raycast.


func _ready() -> void:
	collision_layer = 16
	collision_mask = 0
	monitoring = false
	monitorable = true


func get_interact_prompt(_actor: Node) -> String:
	return ""


func interact(_actor: Node) -> bool:
	return false


func interact_hold(_actor: Node, _delta: float) -> bool:
	return false
