class_name StaggeredNavController
extends Node
## Caps NavMesh target repathing to 4-6 active agents per physics tick (round-robin)
## so 24 active BO2 zombies consume < 1 ms CPU on iPad Pro M1.

@export var repaths_per_frame: int = 5

var _agents: Array[BaseAgent] = []
var _cursor: int = 0


func register_agent(agent: BaseAgent) -> void:
	if agent != null and not _agents.has(agent):
		_agents.append(agent)


func unregister_agent(agent: BaseAgent) -> void:
	var idx: int = _agents.find(agent)
	if idx != -1:
		_agents.remove_at(idx)
		if _cursor >= _agents.size():
			_cursor = 0


func clear_all() -> void:
	_agents.clear()
	_cursor = 0


func _physics_process(_delta: float) -> void:
	var count: int = _agents.size()
	if count == 0:
		return
	var budget: int = min(repaths_per_frame, count)
	var processed: int = 0
	var attempts: int = 0
	while processed < budget and attempts < count:
		if _cursor >= _agents.size():
			_cursor = 0
		var agent: BaseAgent = _agents[_cursor]
		_cursor += 1
		attempts += 1
		if agent == null or not is_instance_valid(agent) or not agent.visible:
			continue
		agent.recompute_nav_target()
		processed += 1
