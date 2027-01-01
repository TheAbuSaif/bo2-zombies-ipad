class_name PowerUpPickup
extends Area3D
## Pooled spinning golden BO2 3D Power-Up pickup with emerald glow aura,
## 25s lifetime, and blink warning during the final 8 seconds.

const LIFETIME_SEC: float = 25.0
const BLINK_START_SEC: float = 8.0

@onready var _model_root: Node3D = $ModelRoot
@onready var _aura_particles: GPUParticles3D = $AuraParticles
@onready var _glow_light: OmniLight3D = $GlowLight
@onready var _models: Dictionary = {
	PowerUpData.PowerUpType.MAX_AMMO: $ModelRoot/ModelMaxAmmo,
	PowerUpData.PowerUpType.INSTA_KILL: $ModelRoot/ModelInstaKill,
	PowerUpData.PowerUpType.DOUBLE_POINTS: $ModelRoot/ModelDoublePoints,
	PowerUpData.PowerUpType.NUKE: $ModelRoot/ModelNuke,
	PowerUpData.PowerUpType.CARPENTER: $ModelRoot/ModelCarpenter,
	PowerUpData.PowerUpType.FIRE_SALE: $ModelRoot/ModelFireSale,
}

var powerup_type: int = PowerUpData.PowerUpType.MAX_AMMO
var _timer: float = 0.0
var _spin_phase: float = 0.0
var _base_y: float = 0.95
var _active: bool = false
var _pool_manager: PoolManager = null
var _manager: PowerUpManager = null
var _hum_player: AudioStreamPlayer3D = null


func _ready() -> void:
	collision_layer = 0
	collision_mask = 2
	monitoring = true
	monitorable = false
	body_entered.connect(_on_body_entered)
	_hum_player = AudioStreamPlayer3D.new()
	_hum_player.name = "HumBeacon3D"
	_hum_player.bus = &"SFX"
	_hum_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	_hum_player.unit_size = 4.5
	_hum_player.max_distance = 24.0
	_hum_player.volume_db = -8.5
	add_child(_hum_player)


func spawn_pickup(world_pos: Vector3, type: int, pool_manager: PoolManager, manager: PowerUpManager) -> void:
	powerup_type = type
	_pool_manager = pool_manager
	_manager = manager
	_timer = LIFETIME_SEC
	_spin_phase = 0.0
	_active = true
	_base_y = maxf(world_pos.y, 0.0) + 0.95
	global_position = Vector3(world_pos.x, _base_y, world_pos.z)

	for key: Variant in _models.keys():
		var m: Node3D = _models[key] as Node3D
		if m != null:
			m.visible = (int(key) == type)

	if _model_root != null:
		_model_root.visible = true
		_model_root.rotation = Vector3.ZERO
	if _aura_particles != null:
		_aura_particles.emitting = true
		_aura_particles.restart()
	if _glow_light != null:
		_glow_light.light_color = Color(0.32, 1.0, 0.44, 1.0)
		_glow_light.visible = true
	if _hum_player != null:
		var hum_stream: AudioStream = AudioManager.get_stream(&"sfx_powerup_hum")
		if hum_stream != null:
			_hum_player.stream = hum_stream
			_hum_player.play()
	visible = true


func on_pool_acquire() -> void:
	_active = true
	set_deferred(&"monitoring", true)


func on_pool_release() -> void:
	_active = false
	set_deferred(&"monitoring", false)
	if _aura_particles != null:
		_aura_particles.emitting = false
	if _glow_light != null:
		_glow_light.visible = false
	if _hum_player != null:
		_hum_player.stop()


func _process(delta: float) -> void:
	if not _active:
		return
	_timer -= delta
	if _timer <= 0.0:
		_release()
		return
	_spin_phase += delta
	if _model_root != null:
		_model_root.rotation.y += delta * 2.2
		global_position.y = _base_y + sin(_spin_phase * 2.6) * 0.14
		if _timer <= BLINK_START_SEC:
			var blink_hz: float = lerpf(4.0, 12.0, 1.0 - (_timer / BLINK_START_SEC))
			var show_now: bool = fmod(_timer * blink_hz, 1.0) > 0.35
			_model_root.visible = show_now
		else:
			_model_root.visible = true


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
