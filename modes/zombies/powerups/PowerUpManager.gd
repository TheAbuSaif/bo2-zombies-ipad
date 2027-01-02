class_name PowerUpManager
extends Node
## Manages 5+1 Power-Up drop RNG (shuffle-bag, max 4/round, Fire Sale unlocked after Box moves),
## timed active buffs (Insta-Kill, Double Points, Fire Sale), and instant effects.

signal powerup_collected(type: int, display_name: String, color: Color)
signal nuke_triggered()
signal active_timers_changed(timers: Dictionary)

const MAX_DROPS_PER_ROUND: int = 4
const BASE_DROP_CHANCE: float = 0.085
const PITY_BONUS_PER_KILL: float = 0.015

var _pool_manager: PoolManager = null
var _player: FPSController = null
var _points_manager: PointsManager = null
var _wave_director: WaveDirector = null
var _box_manager: MysteryBoxManager = null

var _drops_this_round: int = 0
var _kills_since_drop: int = 0
var _bag: Array[int] = []
var _active_timers: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	add_to_group(&"powerup_manager")


func setup(
		pool_manager: PoolManager,
		player: FPSController,
		points_manager: PointsManager,
		wave_director: WaveDirector,
		box_manager: MysteryBoxManager
) -> void:
	_pool_manager = pool_manager
	_player = player
	_points_manager = points_manager
	_wave_director = wave_director
	_box_manager = box_manager


func reset() -> void:
	_drops_this_round = 0
	_kills_since_drop = 0
	_bag.clear()
	_active_timers.clear()
	_sync_buff_states()
	active_timers_changed.emit(_active_timers)


func on_round_started(_round_num: int) -> void:
	_drops_this_round = 0


func is_insta_kill_active() -> bool:
	return float(_active_timers.get(PowerUpData.PowerUpType.INSTA_KILL, 0.0)) > 0.0


func on_zombie_killed(world_pos: Vector3, is_nuke_kill: bool = false) -> void:
	if is_nuke_kill or _pool_manager == null or _drops_this_round >= MAX_DROPS_PER_ROUND:
		return
	_kills_since_drop += 1
	var chance: float = BASE_DROP_CHANCE + float(_kills_since_drop) * PITY_BONUS_PER_KILL
	if _rng.randf() > chance:
		return

	var pickup_node: Node = _pool_manager.acquire(&"powerup_pickup")
	if not (pickup_node is PowerUpPickup):
		return
	var drop_type: int = _draw_from_bag()
	(pickup_node as PowerUpPickup).spawn_pickup(world_pos, drop_type, _pool_manager, self)
	_drops_this_round += 1
	_kills_since_drop = 0
	AudioManager.play_3d(&"powerup_spawn", world_pos, -4.5, 1.0, 28.0)


func collect_powerup(type: int) -> void:
	var info: Dictionary = PowerUpData.get_info(type)
	var duration: float = float(info["duration"])
	AudioManager.play_2d(&"sfx_powerup_pickup", -3.0, 1.0)
	powerup_collected.emit(type, String(info["name"]), info["color"] as Color)

	match type:
		PowerUpData.PowerUpType.MAX_AMMO:
			AudioManager.play_announcer(&"max_ammo", -0.5, 0.16)
			if _player != null and _player.weapon_manager != null:
				_player.weapon_manager.refill_all_ammo()

		PowerUpData.PowerUpType.INSTA_KILL:
			AudioManager.play_announcer(&"insta_kill", -0.5, 0.16)
			_active_timers[PowerUpData.PowerUpType.INSTA_KILL] = duration
			_sync_buff_states()
			active_timers_changed.emit(_active_timers)

		PowerUpData.PowerUpType.DOUBLE_POINTS:
			AudioManager.play_announcer(&"double_points", -0.5, 0.16)
			_active_timers[PowerUpData.PowerUpType.DOUBLE_POINTS] = duration
			_sync_buff_states()
			active_timers_changed.emit(_active_timers)

		PowerUpData.PowerUpType.FIRE_SALE:
			AudioManager.play_announcer(&"fire_sale", -0.5, 0.16)
			_active_timers[PowerUpData.PowerUpType.FIRE_SALE] = duration
			_sync_buff_states()
			active_timers_changed.emit(_active_timers)

		PowerUpData.PowerUpType.CARPENTER:
			AudioManager.play_announcer(&"carpenter", -0.5, 0.16)
			for node: Node in get_tree().get_nodes_in_group(&"barricade_windows"):
				if node is BarricadeWindow:
					(node as BarricadeWindow).rebuild_all_planks()
			if _points_manager != null:
				_points_manager.add_points(200, &"carpenter")

		PowerUpData.PowerUpType.NUKE:
			AudioManager.play_2d(&"sfx_nuke_boom", -1.5, 1.0)
			AudioManager.play_announcer(&"nuke", -0.5, 0.22)
			EventBus.camera_shake_requested.emit(0.95, Vector3.ZERO, 0.0)
			nuke_triggered.emit()
			if _points_manager != null:
				_points_manager.add_points(400, &"nuke")
			if _wave_director != null:
				for z: ZombieAgent in _wave_director.get_active_zombies():
					if z.health_component != null and not z.health_component.is_dead:
						var ev := DamageEvent.create(999999.0, &"nuke", self, &"nuke")
						z.health_component.apply_damage(ev)


func _draw_from_bag() -> int:
	if _bag.is_empty():
		_bag = [
			PowerUpData.PowerUpType.MAX_AMMO,
			PowerUpData.PowerUpType.INSTA_KILL,
			PowerUpData.PowerUpType.DOUBLE_POINTS,
			PowerUpData.PowerUpType.NUKE,
			PowerUpData.PowerUpType.CARPENTER,
		]
		if _box_manager != null and _box_manager.has_relocated_once:
			_bag.append(PowerUpData.PowerUpType.FIRE_SALE)
		_bag.shuffle()
	return _bag.pop_back()


func _process(delta: float) -> void:
	if _active_timers.is_empty():
		return
	var expired: Array[int] = []
	for key: Variant in _active_timers.keys():
		var t: float = float(_active_timers[key]) - delta
		if t <= 0.0:
			expired.append(int(key))
		else:
			_active_timers[key] = t
	for k: int in expired:
		_active_timers.erase(k)
	_sync_buff_states()
	active_timers_changed.emit(_active_timers)


func _sync_buff_states() -> void:
	var insta: bool = is_insta_kill_active()
	if _wave_director != null:
		_wave_director.insta_kill_active = insta
		for z: ZombieAgent in _wave_director.get_active_zombies():
			if z.health_component != null:
				z.health_component.damage_taken_multiplier = 1000.0 if insta else 1.0

	if _points_manager != null:
		var dbl: bool = float(_active_timers.get(PowerUpData.PowerUpType.DOUBLE_POINTS, 0.0)) > 0.0
		_points_manager.points_multiplier = 2 if dbl else 1

	if _box_manager != null:
		var sale: bool = float(_active_timers.get(PowerUpData.PowerUpType.FIRE_SALE, 0.0)) > 0.0
		if _box_manager.fire_sale_active != sale:
			_box_manager.activate_fire_sale(sale)
