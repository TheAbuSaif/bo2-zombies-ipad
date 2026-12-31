class_name HealthComponent
extends Node
## Reusable health component with optional BO2-style delayed health regeneration.

signal damaged(event: DamageEvent, current_hp: float, max_hp: float)
signal health_changed(current_hp: float, max_hp: float)
signal died(event: DamageEvent)

@export var max_health: float = 100.0
@export var regen_enabled: bool = false
@export var regen_delay: float = 4.0
@export var regen_rate: float = 45.0
@export var is_player_health: bool = false
@export var owner_entity: Node = null

var current_health: float = 100.0
var is_dead: bool = false
var _time_since_damage: float = 999.0


func _ready() -> void:
	if owner_entity == null:
		owner_entity = get_parent()
	current_health = max_health


func reset_health(new_max: float = -1.0) -> void:
	if new_max > 0.0:
		max_health = new_max
	current_health = max_health
	is_dead = false
	_time_since_damage = 999.0
	health_changed.emit(current_health, max_health)
	if is_player_health:
		EventBus.player_health_changed.emit(current_health, max_health)


func apply_damage(event: DamageEvent) -> bool:
	if is_dead or event == null or event.amount <= 0.0:
		return false

	current_health = maxf(current_health - event.amount, 0.0)
	_time_since_damage = 0.0

	damaged.emit(event, current_health, max_health)
	health_changed.emit(current_health, max_health)

	if is_player_health:
		var src_pos: Vector3 = event.hit_position
		if event.source is Node3D:
			src_pos = (event.source as Node3D).global_position
		EventBus.player_damaged.emit(event.amount, event.damage_type, src_pos)
		EventBus.player_health_changed.emit(current_health, max_health)
	else:
		EventBus.entity_damaged.emit(owner_entity, event)

	if current_health <= 0.0:
		is_dead = true
		died.emit(event)
		if is_player_health:
			EventBus.player_died.emit()
		else:
			EventBus.entity_killed.emit(owner_entity, event)
		return true

	return false


func _process(delta: float) -> void:
	if not regen_enabled or is_dead or current_health >= max_health:
		return
	_time_since_damage += delta
	if _time_since_damage < regen_delay:
		return
	current_health = minf(current_health + regen_rate * delta, max_health)
	health_changed.emit(current_health, max_health)
	if is_player_health:
		EventBus.player_health_changed.emit(current_health, max_health)
