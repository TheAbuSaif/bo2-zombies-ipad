class_name StateMachine
extends Node
## Lightweight typed state machine driving BaseAgent behaviors.

var current_state_id: StringName = &""
var _states: Dictionary = {}
var _current_state: AIState = null


func register_state(state_id: StringName, state: AIState, agent: BaseAgent) -> void:
	state.agent = agent
	state.state_machine = self
	_states[state_id] = state


func transition_to(state_id: StringName) -> void:
	if not _states.has(state_id):
		return
	if _current_state != null:
		_current_state.exit()
	current_state_id = state_id
	_current_state = _states[state_id] as AIState
	if _current_state != null:
		_current_state.enter()


func clear_state() -> void:
	if _current_state != null:
		_current_state.exit()
	_current_state = null
	current_state_id = &""


func physics_step(delta: float) -> void:
	if _current_state != null:
		_current_state.physics_update(delta)
