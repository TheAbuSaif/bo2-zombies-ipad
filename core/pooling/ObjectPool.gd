class_name ObjectPool
extends Node
## Fixed-capacity pre-warmed object pool for zero runtime instantiate()/queue_free() churn.
## Pooled scenes may optionally implement on_pool_acquire() and on_pool_release().

var _inactive: Array[Node] = []
var _active: Array[Node] = []
var _capacity: int = 0
var _pool_key: StringName = &""


func initialize(pool_key: StringName, scene: PackedScene, capacity: int, container: Node = null) -> void:
	_pool_key = pool_key
	_capacity = capacity
	var parent_node: Node = container if container != null else self
	for i: int in capacity:
		var inst: Node = scene.instantiate()
		inst.name = "%s_%02d" % [String(pool_key), i]
		parent_node.add_child(inst)
		_deactivate_node(inst)
		_inactive.append(inst)


func acquire() -> Node:
	if _inactive.is_empty():
		return null
	var node: Node = _inactive.pop_back()
	node.process_mode = Node.PROCESS_MODE_INHERIT
	node.set_process(true)
	node.set_physics_process(true)
	if node is Node3D:
		(node as Node3D).visible = true
	elif node is CanvasItem:
		(node as CanvasItem).visible = true
	_active.append(node)
	if node.has_method(&"on_pool_acquire"):
		node.call(&"on_pool_acquire")
	return node


func release(node: Node) -> void:
	if node == null:
		return
	var idx: int = _active.find(node)
	if idx == -1:
		return
	_active.remove_at(idx)
	if node.has_method(&"on_pool_release"):
		node.call(&"on_pool_release")
	_deactivate_node(node)
	_inactive.append(node)


func release_all() -> void:
	while not _active.is_empty():
		release(_active[_active.size() - 1])


func get_active_count() -> int:
	return _active.size()


func get_capacity() -> int:
	return _capacity


func get_active_nodes() -> Array[Node]:
	return _active.duplicate()


func _deactivate_node(node: Node) -> void:
	if node is Node3D:
		(node as Node3D).visible = false
	elif node is CanvasItem:
		(node as CanvasItem).visible = false
	node.set_process(false)
	node.set_physics_process(false)
	node.process_mode = Node.PROCESS_MODE_DISABLED
