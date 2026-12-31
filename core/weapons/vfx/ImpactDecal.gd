extends Node3D
## Pooled bullet impact mark oriented flush to static world surface normals.

const LIFETIME_SEC: float = 6.0

var _timer: float = 0.0
var _pool_manager: PoolManager = null


func setup_decal(pos: Vector3, normal: Vector3, pool_manager: PoolManager) -> void:
	_pool_manager = pool_manager
	_timer = LIFETIME_SEC
	var n: Vector3 = normal.normalized()
	if n.length_squared() < 0.01:
		n = Vector3.UP
	global_position = pos + n * 0.008
	var up_ref: Vector3 = Vector3.UP if absf(n.dot(Vector3.UP)) < 0.96 else Vector3.FORWARD
	look_at(global_position + n, up_ref)


func on_pool_acquire() -> void:
	_timer = LIFETIME_SEC


func on_pool_release() -> void:
	_timer = 0.0


func _process(delta: float) -> void:
	_timer -= delta
	if _timer <= 0.0:
		if _pool_manager != null:
			_pool_manager.release(&"impact_decal", self)
		else:
			visible = false
			set_process(false)
