class_name AIState
extends RefCounted
## Base state for decoupled AI state machines (shared by Zombies and Phase 2 Campaign).

var agent: BaseAgent = null
var state_machine: StateMachine = null


func enter() -> void:
	pass


func exit() -> void:
	pass


func physics_update(_delta: float) -> void:
	pass
