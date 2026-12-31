class_name PoolManager
extends Node
## Manages named fixed-capacity ObjectPool instances for agents, VFX, projectiles, and decals.

var _pools: Dictionary = {}


func register_pool(pool_key: StringName, scene: PackedScene, capacity: int, container: Node = null) -> ObjectPool:
	if _pools.has(pool_key):
		return _pools[pool_key] as ObjectPool
	var pool := ObjectPool.new()
	pool.name = "Pool_%s" % String(pool_key)
	add_child(pool)
	var target_container: Node = container
	if target_container == null:
		target_container = Node3D.new()
		target_container.name = "Container_%s" % String(pool_key)
		add_child(target_container)
	pool.initialize(pool_key, scene, capacity, target_container)
	_pools[pool_key] = pool
	return pool


func get_pool(pool_key: StringName) -> ObjectPool:
	if _pools.has(pool_key):
		return _pools[pool_key] as ObjectPool
	return null


func acquire(pool_key: StringName) -> Node:
	var pool: ObjectPool = get_pool(pool_key)
	if pool == null:
		return null
	return pool.acquire()


func release(pool_key: StringName, node: Node) -> void:
	var pool: ObjectPool = get_pool(pool_key)
	if pool != null:
		pool.release(node)


func release_all() -> void:
	for key: Variant in _pools.keys():
		var pool: ObjectPool = _pools[key] as ObjectPool
		if pool != null:
			pool.release_all()
