class_name HazardZone
extends Area3D
## Periodic damage-over-time zone (used for Town molten lava cracks and future hazards).
## Uses Physics Layer 6 (bit 32) monitoring Player (bit 2) and EnemyBody (bit 4).

signal entity_entered_hazard(entity: Node, hazard_type: StringName)

const ENTRY_GRACE_SEC: float = 0.16

@export var damage_per_tick: float = 20.0
@export var enemy_damage_per_tick: float = 0.0
@export var tick_interval: float = 0.55
@export var damage_type: StringName = &"lava"
@export var affect_players: bool = true
@export var affect_enemies: bool = false

## Maps occupant Node -> seconds remaining until next damage tick.
var _occupants: Dictionary = {}


func _ready() -> void:
	collision_layer = 32
	collision_mask = 6
	monitoring = true
	monitorable = false
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _on_body_entered(body: Node3D) -> void:
	if not _is_valid_target(body):
		return
	if not _occupants.has(body):
		_occupants[body] = ENTRY_GRACE_SEC
		entity_entered_hazard.emit(body, damage_type)


func _on_body_exited(body: Node3D) -> void:
	_occupants.erase(body)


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
		AudioManager.play_2d(&"lava_sizzle", -6.0, randf_range(0.92, 1.08))
