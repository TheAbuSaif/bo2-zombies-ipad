class_name WaveDirector
extends Node
## Drives round progression and spawns up to 24 simultaneous pooled zombies
## through unlocked ZoneManager barricade windows.

signal round_started(round_num: int)
signal round_completed(round_num: int)
signal zombies_remaining_changed(remaining: int)

const MAX_ACTIVE_ZOMBIES: int = 24

@export var wave_config: WaveConfig = null

var current_round: int = 0
var remaining_to_spawn: int = 0
var alive_count: int = 0
var match_active: bool = false

var _pool_manager: PoolManager = null
var _nav_controller: StaggeredNavController = null
var _target: Node3D = null
var _zone_manager: ZoneManager = null
var _spawn_timer: float = 0.0
var _round_delay_timer: float = 0.0
var _spawn_cursor: int = 0


func setup(
		pool_manager: PoolManager,
		nav_controller: StaggeredNavController,
		target: Node3D,
		zone_manager: ZoneManager
) -> void:
	_pool_manager = pool_manager
	_nav_controller = nav_controller
	_target = target
	_zone_manager = zone_manager
	if wave_config == null:
		wave_config = WaveConfig.new()


func start_match() -> void:
	reset()
	match_active = true
	_start_round(1)


func stop_match() -> void:
	match_active = false


func reset() -> void:
	match_active = false
	current_round = 0
	remaining_to_spawn = 0
	alive_count = 0
	_spawn_timer = 0.0
	_round_delay_timer = 0.0
	if _nav_controller != null:
		_nav_controller.clear_all()
	if _pool_manager != null:
		var zpool: ObjectPool = _pool_manager.get_pool(&"zombie")
		if zpool != null:
			zpool.release_all()
	zombies_remaining_changed.emit(0)


func notify_zombie_killed() -> void:
	if not match_active:
		return
	alive_count = max(alive_count - 1, 0)
	zombies_remaining_changed.emit(remaining_to_spawn + alive_count)
	if remaining_to_spawn <= 0 and alive_count <= 0:
		round_completed.emit(current_round)
		_round_delay_timer = wave_config.between_rounds_delay_sec


func _start_round(round_num: int) -> void:
	current_round = round_num
	remaining_to_spawn = wave_config.get_zombie_count_for_round(round_num)
	alive_count = 0
	_spawn_timer = 0.8
	_round_delay_timer = 0.0
	AudioManager.play_2d(&"round_start", -5.0, 1.0)
	round_started.emit(current_round)
	zombies_remaining_changed.emit(remaining_to_spawn + alive_count)


func _process(delta: float) -> void:
	if not match_active or _pool_manager == null or _target == null:
		return

	if _round_delay_timer > 0.0:
		_round_delay_timer -= delta
		if _round_delay_timer <= 0.0:
			_start_round(current_round + 1)
		return

	var cap: int = min(MAX_ACTIVE_ZOMBIES, wave_config.max_active_zombies)
	if remaining_to_spawn <= 0 or alive_count >= cap:
		return

	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		_try_spawn_one()
		var rate_scale: float = maxf(0.45, 1.0 - float(current_round - 1) * 0.06)
		_spawn_timer = wave_config.spawn_interval_sec * rate_scale


func _try_spawn_one() -> void:
	if _zone_manager == null:
		return
	var barricades: Array[BarricadeWindow] = _zone_manager.get_active_barricades()
	if barricades.is_empty():
		return
	var node: Node = _pool_manager.acquire(&"zombie")
	if node == null or not (node is ZombieAgent):
		return
	var zombie: ZombieAgent = node as ZombieAgent
	var barricade: BarricadeWindow = _pick_barricade(barricades)
	var hp: float = wave_config.get_health_for_round(current_round)
	var spd_range: Vector2 = wave_config.get_speed_range_for_round(current_round)
	var speed: float = randf_range(spd_range.x, spd_range.y)

	zombie.spawn_zombie(
		barricade.get_spawn_position(),
		_target,
		hp,
		speed,
		_nav_controller,
		_pool_manager,
		barricade,
		_zone_manager.unlocked_nav_layers
	)
	remaining_to_spawn -= 1
	alive_count += 1
	zombies_remaining_changed.emit(remaining_to_spawn + alive_count)


func _pick_barricade(barricades: Array[BarricadeWindow]) -> BarricadeWindow:
	var best: BarricadeWindow = barricades[_spawn_cursor % barricades.size()]
	var best_score: float = -9999.0
	var count: int = barricades.size()
	for offset: int in count:
		var idx: int = (_spawn_cursor + offset) % count
		var candidate: BarricadeWindow = barricades[idx]
		var score: float = float(candidate.get_open_slot_count()) * 10.0
		if _target != null:
			var dist: float = candidate.global_position.distance_to(_target.global_position)
			if dist > 8.0 and dist < 26.0:
				score += 5.0
			elif dist <= 5.0:
				score -= 8.0
		if score > best_score:
			best_score = score
			best = candidate
	_spawn_cursor = (_spawn_cursor + 1) % count
	return best
