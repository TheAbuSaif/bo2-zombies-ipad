class_name ZombiesGameMode
extends Node3D
## Mode coordinator for the Phase 1 Town Plaza Zombies vertical slice.
## Wires core systems (PoolManager, StaggeredNavController, FPSController, BaseHUD, PauseMenu)
## to Zombies systems (PointsManager, WaveDirector, ZombiesHUD) cleanly without touching core/.

@export var starter_weapon: WeaponData = null
@export var zombie_scene: PackedScene = null
@export var tracer_scene: PackedScene = null
@export var decal_scene: PackedScene = null

@onready var _nav_region: NavigationRegion3D = $NavigationRegion3D
@onready var _player_spawn: Marker3D = $PlayerSpawn
@onready var _spawn_points_root: Node3D = $ZombieSpawns
@onready var _pool_manager: PoolManager = $PoolManager
@onready var _nav_controller: StaggeredNavController = $StaggeredNavController
@onready var _points_manager: PointsManager = $PointsManager
@onready var _wave_director: WaveDirector = $WaveDirector
@onready var _player: FPSController = $Player
@onready var _base_hud: BaseHUD = $BaseHUD
@onready var _zombies_hud: ZombiesHUD = $ZombiesHUD
@onready var _pause_menu: PauseMenu = $PauseMenu

var _match_started: bool = false
var _kills: int = 0
var _headshots: int = 0


func _ready() -> void:
	# Bake NavMesh on startup if scene was not pre-baked in the editor.
	if _nav_region != null and _nav_region.navigation_mesh != null:
		if _nav_region.navigation_mesh.get_polygon_count() == 0:
			_nav_region.bake_navigation_mesh(false)

	# Pre-warm fixed object pools (zero runtime instantiate()/queue_free() churn).
	if zombie_scene != null:
		_pool_manager.register_pool(&"zombie", zombie_scene, WaveDirector.MAX_ACTIVE_ZOMBIES)
	if tracer_scene != null:
		_pool_manager.register_pool(&"tracer_beam", tracer_scene, 32)
	if decal_scene != null:
		_pool_manager.register_pool(&"impact_decal", decal_scene, 48)

	var spawns: Array[Node3D] = []
	for child: Node in _spawn_points_root.get_children():
		if child is Node3D:
			spawns.append(child as Node3D)

	_player.setup_world(_pool_manager)
	_base_hud.bind_player(_player)
	_wave_director.setup(_pool_manager, _nav_controller, _player, spawns)

	# Wire signals.
	_player.input_handler.pointer_lock_changed.connect(_on_pointer_lock_changed)
	_player.input_handler.pause_requested.connect(_on_pause_requested)
	_base_hud.capture_requested.connect(_on_capture_requested)
	_pause_menu.resume_requested.connect(_on_resume_requested)
	_pause_menu.restart_requested.connect(restart_match)
	_zombies_hud.restart_requested.connect(restart_match)

	_points_manager.points_changed.connect(_on_points_changed)
	_wave_director.round_started.connect(_on_round_started)
	_wave_director.zombies_remaining_changed.connect(_on_zombies_remaining_changed)

	EventBus.entity_damaged.connect(_on_entity_damaged)
	EventBus.entity_killed.connect(_on_entity_killed)
	EventBus.player_died.connect(_on_player_died)

	# Prepare initial player & HUD state; wait for first click/Tab before launching Round 1.
	_reset_match_state()
	_base_hud.set_capture_prompt_visible(true)


func _exit_tree() -> void:
	if EventBus.entity_damaged.is_connected(_on_entity_damaged):
		EventBus.entity_damaged.disconnect(_on_entity_damaged)
	if EventBus.entity_killed.is_connected(_on_entity_killed):
		EventBus.entity_killed.disconnect(_on_entity_killed)
	if EventBus.player_died.is_connected(_on_player_died):
		EventBus.player_died.disconnect(_on_player_died)


func _reset_match_state() -> void:
	get_tree().paused = false
	_pause_menu.visible = false
	_match_started = false
	_kills = 0
	_headshots = 0

	_wave_director.reset()
	_pool_manager.release_all()
	_points_manager.reset()
	_zombies_hud.reset_ui()
	_player.reset_player(_player_spawn.global_transform, starter_weapon)


func restart_match() -> void:
	_reset_match_state()
	_match_started = true
	_wave_director.start_match()
	_base_hud.set_capture_prompt_visible(false)
	_player.input_handler.request_capture()


func _on_capture_requested() -> void:
	_player.input_handler.request_capture()


func _on_pointer_lock_changed(locked: bool) -> void:
	if _player.health_component.is_dead:
		_base_hud.set_capture_prompt_visible(false)
		return
	if _pause_menu.visible:
		_base_hud.set_capture_prompt_visible(false)
		return
	_base_hud.set_capture_prompt_visible(not locked)
	if locked and not _match_started:
		_match_started = true
		_wave_director.start_match()


func _on_pause_requested() -> void:
	if _player.health_component.is_dead:
		return
	if _pause_menu.visible:
		_on_resume_requested()
	else:
		_base_hud.set_capture_prompt_visible(false)
		_player.input_handler.release_capture()
		_pause_menu.open_menu()


func _on_resume_requested() -> void:
	_pause_menu.close_menu()
	_player.input_handler.request_capture()


func _on_points_changed(total: int, delta: int, _reason: StringName) -> void:
	_zombies_hud.on_points_changed(total, delta)


func _on_round_started(round_num: int) -> void:
	_zombies_hud.set_round(round_num)


func _on_zombies_remaining_changed(remaining: int) -> void:
	_zombies_hud.set_zombies_remaining(remaining)


func _on_entity_damaged(entity: Node, damage_event: RefCounted) -> void:
	if entity == null or not entity.is_in_group(&"zombies"):
		return
	var ev: DamageEvent = damage_event as DamageEvent
	if ev != null and ev.damage_type == &"bullet":
		_points_manager.add_points(PointsManager.HIT_POINTS, &"hit")


func _on_entity_killed(entity: Node, damage_event: RefCounted) -> void:
	if entity == null or not entity.is_in_group(&"zombies"):
		return
	_kills += 1
	var ev: DamageEvent = damage_event as DamageEvent
	if ev != null:
		if ev.damage_type == &"melee":
			_points_manager.add_points(PointsManager.MELEE_KILL_POINTS, &"melee_kill")
		elif ev.is_headshot:
			_headshots += 1
			_points_manager.add_points(PointsManager.HEADSHOT_KILL_POINTS, &"headshot_kill")
		else:
			_points_manager.add_points(PointsManager.BODY_KILL_POINTS, &"body_kill")
	else:
		_points_manager.add_points(PointsManager.BODY_KILL_POINTS, &"body_kill")
	_wave_director.notify_zombie_killed()


func _on_player_died() -> void:
	_wave_director.stop_match()
	_player.controls_enabled = false
	_player.input_handler.allow_capture = false
	_player.input_handler.release_capture()
	_base_hud.set_capture_prompt_visible(false)
	_zombies_hud.show_game_over(max(_wave_director.current_round, 1), _kills, _headshots)
