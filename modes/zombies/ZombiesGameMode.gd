class_name ZombiesGameMode
extends Node3D
## Mode coordinator for the Phase 1 Town Plaza Zombies vertical slice.
## Wires core systems (PoolManager, StaggeredNavController, FPSController, BaseHUD, PauseMenu)
## to Zombies systems (PointsManager, WaveDirector, ZombiesHUD) cleanly without touching core/.

@export var starter_weapon: WeaponData = null
@export var zombie_scene: PackedScene = null
@export var tracer_scene: PackedScene = null
@export var decal_scene: PackedScene = null
@export var ray_gun_bolt_scene: PackedScene = null
@export var mustang_grenade_scene: PackedScene = null
@export var frag_grenade_scene: PackedScene = null
@export var explosion_vfx_scene: PackedScene = null
@export var powerup_pickup_scene: PackedScene = null

@onready var _nav_zones: Node3D = $NavZones
@onready var _player_spawn: Marker3D = $PlayerSpawn
@onready var _zone_manager: ZoneManager = $ZoneManager
@onready var _box_manager: MysteryBoxManager = $MysteryBoxManager
@onready var _perk_manager: PerkManager = $PerkManager
@onready var _powerup_manager: PowerUpManager = $PowerUpManager
@onready var _pack_a_punch: PackAPunch = $Interactables/PackAPunch
@onready var _lava_hazards: Node3D = $LavaHazards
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
	# Bake per-zone NavMeshes on startup if not pre-baked in the editor.
	if _nav_zones != null:
		for child: Node in _nav_zones.get_children():
			if child is NavigationRegion3D:
				var region: NavigationRegion3D = child as NavigationRegion3D
				if region.navigation_mesh != null and region.navigation_mesh.get_polygon_count() == 0:
					region.bake_navigation_mesh(false)

	# Pre-warm fixed object pools (zero runtime instantiate()/queue_free() churn).
	if zombie_scene != null:
		_pool_manager.register_pool(&"zombie", zombie_scene, WaveDirector.MAX_ACTIVE_ZOMBIES)
	if tracer_scene != null:
		_pool_manager.register_pool(&"tracer_beam", tracer_scene, 32)
	if decal_scene != null:
		_pool_manager.register_pool(&"impact_decal", decal_scene, 48)
	if ray_gun_bolt_scene != null:
		_pool_manager.register_pool(&"ray_gun_bolt", ray_gun_bolt_scene, 16)
	if mustang_grenade_scene != null:
		_pool_manager.register_pool(&"mustang_grenade", mustang_grenade_scene, 16)
	if frag_grenade_scene != null:
		_pool_manager.register_pool(&"frag_grenade", frag_grenade_scene, 8)
	if explosion_vfx_scene != null:
		_pool_manager.register_pool(&"explosion_vfx", explosion_vfx_scene, 12)
	if powerup_pickup_scene != null:
		_pool_manager.register_pool(&"powerup_pickup", powerup_pickup_scene, 6)

	_player.setup_world(_pool_manager)
	_base_hud.bind_player(_player)
	_zone_manager.refresh_barricades()
	_wave_director.setup(_pool_manager, _nav_controller, _player, _zone_manager)
	_perk_manager.setup(_player, _wave_director)
	_powerup_manager.setup(_pool_manager, _player, _points_manager, _wave_director, _box_manager)

	# Wire signals.
	_player.input_handler.pointer_lock_changed.connect(_on_pointer_lock_changed)
	_player.input_handler.pause_requested.connect(_on_pause_requested)
	_base_hud.capture_requested.connect(_on_capture_requested)
	_pause_menu.resume_requested.connect(_on_resume_requested)
	_pause_menu.restart_requested.connect(restart_match)
	_pause_menu.main_menu_requested.connect(_on_main_menu_requested)
	_zombies_hud.restart_requested.connect(restart_match)

	_points_manager.points_changed.connect(_on_points_changed)
	_zone_manager.zone_unlocked.connect(_on_zone_unlocked)
	for door_node: Node in get_tree().get_nodes_in_group(&"buyable_doors"):
		if door_node is BuyableDoor:
			(door_node as BuyableDoor).door_opened.connect(_on_door_opened)
	_zone_manager.power_state_changed.connect(_on_power_state_changed)
	_box_manager.box_relocated.connect(_on_box_relocated)
	_pack_a_punch.weapon_upgraded.connect(_on_weapon_upgraded)
	_perk_manager.perks_changed.connect(_on_perks_changed)
	_perk_manager.revive_state_changed.connect(_on_revive_state_changed)
	_perk_manager.perk_purchased.connect(_on_perk_purchased)
	_powerup_manager.powerup_collected.connect(_on_powerup_collected)
	_powerup_manager.nuke_triggered.connect(_on_nuke_triggered)
	_powerup_manager.active_timers_changed.connect(_on_powerup_timers_changed)
	if _lava_hazards != null:
		for child: Node in _lava_hazards.get_children():
			if child is HazardZone:
				(child as HazardZone).entity_entered_hazard.connect(_on_lava_entity_entered)
	_wave_director.round_started.connect(_on_round_started)
	_wave_director.round_completed.connect(_on_round_completed)
	_wave_director.zombies_remaining_changed.connect(_on_zombies_remaining_changed)

	EventBus.entity_damaged.connect(_on_entity_damaged)
	EventBus.entity_killed.connect(_on_entity_killed)
	EventBus.player_died.connect(_on_player_died)

	# Start Town volcanic crackling fire & eerie wind ambient loop.
	AudioManager.start_ambience("res://assets/audio/ambience/town_volcanic_loop.ogg", -11.0)

	# Prepare initial player & HUD state; wait for first click/Tab before launching Round 1.
	_reset_match_state()
	_base_hud.set_capture_prompt_visible(true)


func _exit_tree() -> void:
	AudioManager.stop_all_music()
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
	_zone_manager.reset()
	_box_manager.reset()
	_pack_a_punch.reset_machine()
	_points_manager.reset()
	_perk_manager.reset()
	_powerup_manager.reset()
	_zombies_hud.reset_ui()
	_player.reset_player(_player_spawn.global_transform, starter_weapon)
	_rebake_navmesh_async()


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


func _on_main_menu_requested() -> void:
	get_tree().paused = false
	_player.input_handler.allow_capture = false
	_player.input_handler.release_capture()
	AudioManager.stop_all_music()
	if ResourceLoader.exists("res://modes/zombies/ui/start_screen.tscn"):
		get_tree().change_scene_to_file("res://modes/zombies/ui/start_screen.tscn")


func _on_points_changed(total: int, delta: int, _reason: StringName) -> void:
	_zombies_hud.on_points_changed(total, delta)


func _on_zone_unlocked(zone_id: StringName, _nav_layers_mask: int) -> void:
	var label: String = String(zone_id).replace("_", " ").to_upper()
	_zombies_hud.show_banner("%s UNLOCKED" % label, Color(1.0, 0.86, 0.36, 1.0), 2.2)


func _on_door_opened(_door: BuyableDoor) -> void:
	_rebake_navmesh_async()


func _rebake_navmesh_async() -> void:
	if _nav_zones == null:
		return
	for child: Node in _nav_zones.get_children():
		if child is NavigationRegion3D:
			var region: NavigationRegion3D = child as NavigationRegion3D
			if region.navigation_mesh != null and not region.is_baking():
				region.bake_navigation_mesh(true)


func _on_power_state_changed(is_on: bool) -> void:
	if is_on:
		_zombies_hud.show_banner("POWER ACTIVATED", Color(0.38, 1.0, 0.56, 1.0), 3.0)


func _on_box_relocated(location_name: String) -> void:
	_zombies_hud.show_banner("MYSTERY BOX MOVED TO %s" % location_name.to_upper(), Color(0.42, 0.90, 1.0, 1.0), 2.8)


func _on_weapon_upgraded(display_name: String) -> void:
	_zombies_hud.show_banner("UPGRADED: %s" % display_name.to_upper(), Color(0.32, 1.0, 0.92, 1.0), 2.6)


func _on_perks_changed(owned: Array[PerkData]) -> void:
	_zombies_hud.update_perks(owned)


func _on_revive_state_changed(is_downed: bool, progress: float) -> void:
	_zombies_hud.update_revive_state(is_downed, progress)


func _on_perk_purchased(perk: PerkData) -> void:
	if perk != null:
		_zombies_hud.show_banner("%s!" % perk.display_name.to_upper(), perk.badge_color, 2.0)


func _on_powerup_collected(_type: int, display_name: String, color: Color) -> void:
	_zombies_hud.show_banner(display_name, color, 2.2)


func _on_nuke_triggered() -> void:
	_zombies_hud.trigger_nuke_flash()


func _on_powerup_timers_changed(timers: Dictionary) -> void:
	_zombies_hud.update_powerup_timers(timers)


func _on_lava_entity_entered(entity: Node, _hazard_type: StringName) -> void:
	if entity is ZombieAgent:
		(entity as ZombieAgent).ignite_from_lava()


func _on_round_started(round_num: int) -> void:
	_points_manager.on_round_started(round_num)
	_powerup_manager.on_round_started(round_num)
	if round_num == 1:
		_zombies_hud.play_round_one_intro()
	else:
		_zombies_hud.set_round(round_num)
	if round_num > 1:
		_player.weapon_manager.add_frags(2)


func _on_round_completed(_round_num: int) -> void:
	AudioManager.play_music(&"round_end", -3.0, false)


func _on_zombies_remaining_changed(remaining: int) -> void:
	_zombies_hud.set_zombies_remaining(remaining)


func _on_entity_damaged(entity: Node, damage_event: RefCounted) -> void:
	if entity == null or not entity.is_in_group(&"zombies"):
		return
	var ev: DamageEvent = damage_event as DamageEvent
	if ev != null and (ev.damage_type == &"bullet" or ev.damage_type == &"explosive"):
		_points_manager.add_points(PointsManager.HIT_POINTS, &"hit")


func _on_entity_killed(entity: Node, damage_event: RefCounted) -> void:
	if entity == null or not entity.is_in_group(&"zombies"):
		return
	_kills += 1
	var ev: DamageEvent = damage_event as DamageEvent
	var is_nuke_kill: bool = ev != null and ev.damage_type == &"nuke"
	if not is_nuke_kill:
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
		if entity is Node3D:
			_powerup_manager.on_zombie_killed((entity as Node3D).global_position, false)
	_wave_director.notify_zombie_killed()


func _on_player_died() -> void:
	_wave_director.stop_match()
	_player.controls_enabled = false
	_player.input_handler.allow_capture = false
	_player.input_handler.release_capture()
	_base_hud.set_capture_prompt_visible(false)
	AudioManager.play_music(&"game_over", -2.5, false)
	_zombies_hud.show_game_over(max(_wave_director.current_round, 1), _kills, _headshots)
