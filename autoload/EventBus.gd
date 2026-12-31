extends Node
## Mode-agnostic typed signal bus shared across res://core/ and all game modes.
## Must never reference res://modes/.

signal player_damaged(amount: float, damage_type: StringName, source_pos: Vector3)
signal player_died()
signal weapon_fired(weapon_id: StringName, ammo_in_mag: int, ammo_reserve: int)
signal weapon_reloaded(weapon_id: StringName, ammo_in_mag: int, ammo_reserve: int)
signal weapon_swapped(weapon_id: StringName, display_name: String)
signal hit_confirmed(is_headshot: bool, is_kill: bool, damage: float)
signal entity_killed(entity: Node, damage_event: RefCounted)
signal interact_prompt_changed(prompt_text: String)
