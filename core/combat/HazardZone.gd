class_name HazardZone
extends Area3D
## Periodic damage-over-time zone (used for Town molten lava cracks and future hazards).
## Uses Physics Layer 6 (bit 32) monitoring Player (bit 2) and EnemyBody (bit 4).
## Ref-counts overlapping player hazards so stepping across adjacent lava cracks
## keeps the BO2 fiery heat-haze screen overlay active smoothly.

signal entity_entered_hazard(entity: Node, hazard_type: StringName)

const ENTRY_GRACE_SEC: float = 0.16

static var _player_hazard_counts: Dictionary = {}

@export var damage_per_tick: float = 20.0
@export var enemy_damage_per_tick: float = 0.0
@export var tick_interval: float = 0.55
@export var damage_type: StringName = &"lava"
@export var affect_players: bool = true
@export var affect_enemies: bool = false

## Maps occupant Node -> seconds remaining until next damage tick.
var _occupants: Dictionary = {}
var _player_inside: bool = false


func _ready() -> void:
	collision_layer = 32
	collision_mask = 6
	monitoring = true
	monitorable = false
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _exit_tree() -> void:
	if _player_inside:
		_player_inside = false
		_decrement_player_hazard_count()


func _increment_player_hazard_count() -> void:
	var c: int = int(_player_hazard_counts.get(damage_type, 0)) + 1
	_player_hazard_counts[damage_type] = c
	if c == 1:
		EventBus.player_hazard_exposure_changed.emit(damage_type, true)


func _decrement_player_hazard_count() -> void:
	var c: int = max(int(_player_hazard_counts.get(damage_type, 0)) - 1, 0)
	_player_hazard_counts[damage_type] = c
	if c == 0:
		EventBus.player_hazard_exposure_changed.emit(damage_type, false)


func _on_body_entered(body: Node3D) -> void:
	if not _is_valid_target(body):
		return
	if not _occupants.has(body):
		_occupants[body] = ENTRY_GRACE_SEC
		entity_entered_hazard.emit(body, damage_type)
		if body.is_in_group(&"player") and not _player_inside:
			_player_inside = true
			_increment_player_hazard_count()
			AudioManager.play_2d(&"sfx_lava_sizzle", -8.0, randf_range(0.95, 1.08))


func _on_body_exited(body: Node3D) -> void:
	_occupants.erase(body)
	if body != null and body.is_in_group(&"player") and _player_inside:
		_player_inside = false
		_decrement_player_hazard_count()


func _is_valid_target(body: Node) -> bool:
	if body == null:
		return false
	if affect_players and body.is_in_group(&"player"):
		return true
	if affect_enemies and body.is_in_group(&"enemies"):
		return true
	return false


func _physics_process(delta: float) -> void:
	if _occupants.is_empty():
		return
	var stale: Array[Node] = []
	for key: Variant in _occupants.keys():
		var body: Node = key as Node
		if body == null or not is_instance_valid(body):
			stale.append(body)
			continue
		var timer: float = float(_occupants[body]) - delta
		if timer <= 0.0:
			_apply_tick(body)
			timer = tick_interval
		_occupants[body] = timer

	for s: Node in stale:
		_occupants.erase(s)


func _apply_tick(body: Node) -> void:
	var is_player: bool = body.is_in_group(&"player")
	var dmg: float = damage_per_tick if is_player else enemy_damage_per_tick
	if dmg <= 0.0:
		return
	var hc: HealthComponent = body.get_node_or_null("HealthComponent") as HealthComponent
	if hc == null or hc.is_dead:
		return
	var ev := DamageEvent.create(dmg, damage_type, self, damage_type)
	if body is Node3D:
		ev.hit_position = (body as Node3D).global_position
	hc.apply_damage(ev)
	if is_player:
		AudioManager.play_2d(&"sfx_lava_sizzle", -5.5, randf_range(0.90, 1.08))
