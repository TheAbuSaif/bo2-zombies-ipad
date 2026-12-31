class_name HitboxComponent
extends Area3D
## Zone-based Area3D hitbox forwarding multiplied damage to a HealthComponent.
## Uses Physics Layer 4 (bit 8) so hitscan raycasts can target bones/zones directly.

enum HitZone { HEAD, TORSO, LIMB }

@export var zone: HitZone = HitZone.TORSO
@export var damage_multiplier: float = 1.0
@export var health_component: HealthComponent = null
@export var owner_entity: Node = null


func _ready() -> void:
	collision_layer = 8
	collision_mask = 0
	monitoring = false
	monitorable = true
	if owner_entity == null and health_component != null:
		owner_entity = health_component.owner_entity


func get_zone_name() -> StringName:
	match zone:
		HitZone.HEAD:
			return &"head"
		HitZone.LIMB:
			return &"limb"
		_:
			return &"torso"


func receive_damage(event: DamageEvent, weapon_headshot_mult: float = 1.0) -> bool:
	if health_component == null or health_component.is_dead or event == null:
		return false
	event.hit_zone = get_zone_name()
	if zone == HitZone.HEAD:
		event.is_headshot = true
		event.amount *= weapon_headshot_mult
	else:
		event.is_headshot = false
		event.amount *= damage_multiplier
	return health_component.apply_damage(event)
