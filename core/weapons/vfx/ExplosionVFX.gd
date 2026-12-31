class_name ExplosionVFX
extends Node3D
## Pooled lightweight explosion flash + shockwave ring + unshadowed OmniLight3D.

const LIFETIME_SEC: float = 0.36

@onready var _core: MeshInstance3D = $Core
@onready var _ring: MeshInstance3D = $Ring
@onready var _light: OmniLight3D = $FlashLight

var _timer: float = 0.0
var _target_radius: float = 3.0
var _pool_manager: PoolManager = null
var _core_mat := StandardMaterial3D.new()
var _ring_mat := StandardMaterial3D.new()


func _ready() -> void:
	_core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_core_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if _core != null:
		_core.set_surface_override_material(0, _core_mat)
	if _ring != null:
		_ring.set_surface_override_material(0, _ring_mat)


func play_at(world_pos: Vector3, radius: float, color: Color, pool_manager: PoolManager) -> void:
	_pool_manager = pool_manager
	_target_radius = maxf(radius, 0.8)
	_timer = LIFETIME_SEC
	global_position = world_pos
	_core_mat.albedo_color = Color(color.r, color.g, color.b, 0.92)
	_ring_mat.albedo_color = Color(color.r, color.g, color.b, 0.78)
	if _light != null:
		_light.light_color = color
		_light.omni_range = _target_radius * 2.4
		_light.light_energy = 3.6
		_light.visible = true
	if _core != null:
		_core.scale = Vector3.ONE * 0.25
	if _ring != null:
		_ring.scale = Vector3.ONE * 0.2


func on_pool_acquire() -> void:
	_timer = LIFETIME_SEC


func on_pool_release() -> void:
	_timer = 0.0
	if _light != null:
		_light.visible = false


func _process(delta: float) -> void:
	_timer -= delta
	if _timer <= 0.0:
		if _pool_manager != null:
			_pool_manager.release(&"explosion_vfx", self)
		else:
			visible = false
		return
	var u: float = 1.0 - clampf(_timer / LIFETIME_SEC, 0.0, 1.0)
	var ease_out: float = 1.0 - pow(1.0 - u, 2.5)
	var alpha: float = clampf(1.0 - u, 0.0, 1.0)
	if _core != null:
		var s: float = lerpf(0.25, _target_radius * 0.65, ease_out)
		_core.scale = Vector3(s, s, s)
		_core_mat.albedo_color.a = alpha * 0.85
	if _ring != null:
		var rs: float = lerpf(0.25, _target_radius * 1.15, ease_out)
		_ring.scale = Vector3(rs, 0.35, rs)
		_ring_mat.albedo_color.a = alpha * 0.75
	if _light != null:
		_light.light_energy = alpha * 3.6
