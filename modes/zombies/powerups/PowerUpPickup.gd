class_name PowerUpPickup
extends Area3D
## Pooled spinning glowing Power-Up pickup with 25s lifetime and blink warning.

const LIFETIME_SEC: float = 25.0
const BLINK_START_SEC: float = 8.0

@onready var _icon_mesh: MeshInstance3D = $IconMesh
@onready var _label: Label3D = $PickupLabel
@onready var _glow_light: OmniLight3D = $GlowLight

var powerup_type: int = PowerUpData.PowerUpType.MAX_AMMO
var _timer: float = 0.0
var _spin_phase: float = 0.0
var _base_y: float = 0.95
var _active: bool = false
var _pool_manager: PoolManager = null
var _manager: PowerUpManager = null
var _mat := StandardMaterial3D.new()


func _ready() -> void:
	collision_layer = 0
	collision_mask = 2
	monitoring = true
	monitorable = false
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if _icon_mesh != null:
		_icon_mesh.set_surface_override_material(0, _mat)
	body_entered.connect(_on_body_entered)


func spawn_pickup(world_pos: Vector3, type: int, pool_manager: PoolManager, manager: PowerUpManager) -> void:
	powerup_type = type
	_pool_manager = pool_manager
	_manager = manager
	_timer = LIFETIME_SEC
	_spin_phase = 0.0
	_active = true
	_base_y = maxf(world_pos.y, 0.0) + 0.95
	global_position = Vector3(world_pos.x, _base_y, world_pos.z)

	var info: Dictionary = PowerUpData.get_info(type)
	var col: Color = info["color"] as Color
	_mat.albedo_color = col
	if _label != null:
		_label.text = String(info["badge"])
		_label.modulate = col
	if _glow_light != null:
		_glow_light.light_color = col
		_glow_light.visible = true
	if _icon_mesh != null:
		_icon_mesh.visible = true
	visible = true


func on_pool_acquire() -> void:
	_active = true
	set_deferred(&"monitoring", true)


func on_pool_release() -> void:
	_active = false
	set_deferred(&"monitoring", false)
	if _glow_light != null:
		_glow_light.visible = false


func _process(delta: float) -> void:
	if not _active:
		return
	_timer -= delta
	if _timer <= 0.0:
		_release()
		return
	_spin_phase += delta
	if _icon_mesh != null:
		_icon_mesh.rotation.y += delta * 2.4
		global_position.y = _base_y + sin(_spin_phase * 2.8) * 0.12
		if _timer <= BLINK_START_SEC:
			var blink_hz: float = lerpf(4.0, 12.0, 1.0 - (_timer / BLINK_START_SEC))
			var show_now: bool = fmod(_timer * blink_hz, 1.0) > 0.35
			_icon_mesh.visible = show_now
			if _label != null:
				_label.visible = show_now
		else:
			_icon_mesh.visible = true
			if _label != null:
				_label.visible = true


func _on_body_entered(body: Node3D) -> void:
	if not _active or body == null or not body.is_in_group(&"player"):
		return
	_active = false
	if _manager != null:
		_manager.collect_powerup(powerup_type)
	_release()


func _release() -> void:
	_active = false
	if _pool_manager != null:
		_pool_manager.release(&"powerup_pickup", self)
	else:
		visible = false
