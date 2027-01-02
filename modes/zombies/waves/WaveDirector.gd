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
var _round_elapsed: float = 0.0
var _time_since_last_kill: float = 0.0
var _straggler_glow_active: bool = false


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
	_round_elapsed = 0.0
	_time_since_last_kill = 0.0
	_straggler_glow_active = false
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
	_time_since_last_kill = 0.0
	zombies_remaining_changed.emit(remaining_to_spawn + alive_count)
	if remaining_to_spawn <= 0 and alive_count <= 0:
		_straggler_glow_active = false
		round_completed.emit(current_round)
		_round_delay_timer = wave_config.between_rounds_delay_sec


func _start_round(round_num: int) -> void:
	current_round = round_num
	remaining_to_spawn = wave_config.get_zombie_count_for_round(round_num)
	alive_count = 0
	_spawn_timer = 0.8
	_round_delay_timer = 0.0
	_round_elapsed = 0.0
	_time_since_last_kill = 0.0
	_straggler_glow_active = false
	AudioManager.play_2d(&"round_start", -5.0, 1.0)
	round_started.emit(current_round)
	zombies_remaining_changed.emit(remaining_to_spawn + alive_count)


func _get_highlight_zombie_threshold(round_num: int) -> int:
	if round_num <= 3:
		return 1
	if round_num <= 7:
		return 2
	if round_num <= 12:
		return 3
	return 4


func _get_highlight_idle_sec(round_num: int) -> float:
	if round_num <= 3:
		return 20.0
	if round_num <= 7:
		return 28.0
	if round_num <= 12:
		return 36.0
	return 45.0


func _get_highlight_round_cap_sec(round_num: int) -> float:
	if round_num <= 3:
		return 45.0
	if round_num <= 7:
		return 75.0
	if round_num <= 12:
		return 110.0
	return 145.0


func _process(delta: float) -> void:
	if not match_active or _pool_manager == null or _target == null:
		return

	if _round_delay_timer > 0.0:
		_round_delay_timer -= delta
		if _round_delay_timer <= 0.0:
			_start_round(current_round + 1)
		return

	_round_elapsed += delta
	_time_since_last_kill += delta

	# Round-scaled straggler tracker: reveal remaining zombies through walls with a glowing X-ray outline!
	if remaining_to_spawn <= 0 and alive_count > 0:
		var max_z: int = _get_highlight_zombie_threshold(current_round)
		if alive_count <= max_z:
			var timed_out: bool = (
				_time_since_last_kill >= _get_highlight_idle_sec(current_round)
				or _round_elapsed >= _get_highlight_round_cap_sec(current_round)
			)
			if timed_out:
				if not _straggler_glow_active:
					_straggler_glow_active = true
				for z: ZombieAgent in get_active_zombies():
					z.set_xray_highlight(true)

	var cap: int = min(MAX_ACTIVE_ZOMBIES, wave_config.max_active_zombies)
	if remaining_to_spawn <= 0 or alive_count >= cap:
		return

	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		_try_spawn_one()
		var rate_scale: float = maxf(0.45, 1.0 - float(current_round - 1) * 0.06)
		_spawn_timer = wave_config.spawn_interval_sec * rate_scale


var insta_kill_active: bool = false


func get_active_zombies() -> Array[ZombieAgent]:
	var result: Array[ZombieAgent] = []
	for node: Node in get_tree().get_nodes_in_group(&"zombies"):
		if node is ZombieAgent:
			var z: ZombieAgent = node as ZombieAgent
			if z.is_active and z.state_machine.current_state_id != &"dead":
				result.append(z)
	return result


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
	var speed: float = wave_config.roll_speed_for_round(current_round)

	zombie.spawn_zombie(
		barricade.get_spawn_position(),
		_target,
		hp,
		speed,
		_nav_controller,
		_pool_manager,
		barricade,
		1
	)
	if zombie.health_component != null:
		zombie.health_component.damage_taken_multiplier = 1000.0 if insta_kill_active else 1.0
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
			if dist > 8.0 and dist < 36.0:
				score += 5.0
			elif dist <= 5.0:
				score -= 8.0
		if score > best_score:
			best_score = score
			best = candidate
	_spawn_cursor = (_spawn_cursor + 1) % count
	return best
