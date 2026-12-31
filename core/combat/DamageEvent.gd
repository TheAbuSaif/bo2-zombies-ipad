class_name DamageEvent
extends RefCounted
## Immutable-style payload describing a single damage application.

var amount: float = 0.0
var damage_type: StringName = &"bullet"
var hit_zone: StringName = &"torso"
var is_headshot: bool = false
var hit_position: Vector3 = Vector3.ZERO
var hit_normal: Vector3 = Vector3.UP
var source: Node = null
var weapon_id: StringName = &""
var penetration_index: int = 0


static func create(
		p_amount: float,
		p_type: StringName = &"bullet",
		p_source: Node = null,
		p_weapon_id: StringName = &""
) -> DamageEvent:
	var ev := DamageEvent.new()
	ev.amount = p_amount
	ev.damage_type = p_type
	ev.source = p_source
	ev.weapon_id = p_weapon_id
	return ev
