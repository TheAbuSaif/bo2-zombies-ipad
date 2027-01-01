class_name HealthComponent
extends Node
## Reusable health component with optional BO2-style delayed health regeneration.

signal damaged(event: DamageEvent, current_hp: float, max_hp: float)
signal health_changed(current_hp: float, max_hp: float)
signal died(event: DamageEvent)
signal regen_started()
signal regen_completed()

@export var max_health: float = 100.0
@export var regen_enabled: bool = false
@export var regen_delay: float = 4.0
@export var regen_rate: float = 45.0
@export var is_player_health: bool = false
@export var hit_invuln_duration: float = 0.0
@export var owner_entity: Node = null

var current_health: float = 100.0
var is_dead: bool = false
var damage_taken_multiplier: float = 1.0
var lethal_intercept: Callable = Callable()
var _time_since_damage: float = 999.0
var _is_regenerating: bool = false
var _hit_invuln_timer: float = 0.0


func _ready() -> void:
	if owner_entity == null:
		owner_entity = get_parent()
	current_health = max_health


func reset_health(new_max: float = -1.0) -> void:
	if new_max > 0.0:
		max_health = new_max
	current_health = max_health
	is_dead = false
	damage_taken_multiplier = 1.0
	_time_since_damage = 999.0
	_is_regenerating = false
	_hit_invuln_timer = 0.0
	health_changed.emit(current_health, max_health)
	if is_player_health:
		EventBus.player_health_changed.emit(current_health, max_health)


func set_max_health(new_max: float, heal_delta: bool = true) -> void:
	if new_max <= 0.0:
		return
	var old_max: float = max_health
	max_health = new_max
	if heal_delta and new_max > old_max:
		current_health = minf(current_health + (new_max - old_max), max_health)
	else:
		current_health = minf(current_health, max_health)
	health_changed.emit(current_health, max_health)
	if is_player_health:
		EventBus.player_health_changed.emit(current_health, max_health)


func apply_damage(event: DamageEvent) -> bool:
	if is_dead or event == null or event.amount <= 0.0:
		return false
	if hit_invuln_duration > 0.0 and _hit_invuln_timer > 0.0:
		return false

	var final_amount: float = event.amount * maxf(damage_taken_multiplier, 0.0)
	current_health = maxf(current_health - final_amount, 0.0)
	_time_since_damage = 0.0
	_is_regenerating = false
	if hit_invuln_duration > 0.0:
		if event.damage_type == &"lava":
			_hit_invuln_timer = minf(hit_invuln_duration, 0.45)
		else:
			_hit_invuln_timer = hit_invuln_duration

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
		if lethal_intercept.is_valid() and bool(lethal_intercept.call(event)):
			current_health = maxf(current_health, 1.0)
			health_changed.emit(current_health, max_health)
			if is_player_health:
				EventBus.player_health_changed.emit(current_health, max_health)
			return false
		is_dead = true
		died.emit(event)
		if is_player_health:
			EventBus.player_died.emit()
		else:
			EventBus.entity_killed.emit(owner_entity, event)
		return true

	return false


func _process(delta: float) -> void:
	if _hit_invuln_timer > 0.0:
		_hit_invuln_timer = maxf(_hit_invuln_timer - delta, 0.0)
	if not regen_enabled or is_dead or current_health >= max_health:
		_is_regenerating = false
		return
	_time_since_damage += delta
	if _time_since_damage < regen_delay:
		return
	if not _is_regenerating:
		_is_regenerating = true
		regen_started.emit()
		if is_player_health:
			EventBus.player_regen_started.emit()
	current_health = minf(current_health + regen_rate * delta, max_health)
	health_changed.emit(current_health, max_health)
	if is_player_health:
		EventBus.player_health_changed.emit(current_health, max_health)
	if current_health >= max_health:
		_is_regenerating = false
		regen_completed.emit()
		if is_player_health:
			EventBus.player_regen_completed.emit()
