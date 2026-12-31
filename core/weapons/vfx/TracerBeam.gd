extends Node3D
## Pooled glowing tracer beam rendered between muzzle and bullet impact point.

const LIFETIME_SEC: float = 0.055

var _timer: float = 0.0
var _pool_manager: PoolManager = null


func setup_beam(start_pos: Vector3, end_pos: Vector3, pool_manager: PoolManager) -> void:
	_pool_manager = pool_manager
	_timer = LIFETIME_SEC
	var diff: Vector3 = end_pos - start_pos
	var dist: float = diff.length()
	if dist < 0.15:
		_release()
		return
	var mid: Vector3 = start_pos + diff * 0.5
	global_position = mid
	var up_vec: Vector3 = Vector3.UP if absf(diff.normalized().dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	look_at(end_pos, up_vec)
	scale = Vector3(1.0, 1.0, dist)


func on_pool_acquire() -> void:
	_timer = LIFETIME_SEC


func on_pool_release() -> void:
	_timer = 0.0
	scale = Vector3.ONE


func _process(delta: float) -> void:
	_timer -= delta
	if _timer <= 0.0:
		_release()


func _release() -> void:
	if _pool_manager != null:
		_pool_manager.release(&"tracer_beam", self)
	else:
		visible = false
		set_process(false)
