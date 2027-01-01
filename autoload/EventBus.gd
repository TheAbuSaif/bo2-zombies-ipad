extends Node
## Mode-agnostic typed signal bus shared across res://core/ and all game modes.
## Must never reference res://modes/.

signal player_damaged(amount: float, damage_type: StringName, source_pos: Vector3)
signal player_died()
signal weapon_fired(weapon_id: StringName, ammo_in_mag: int, ammo_reserve: int)
signal weapon_reloaded(weapon_id: StringName, ammo_in_mag: int, ammo_reserve: int)
signal weapon_swapped(weapon_id: StringName, display_name: String)
signal hit_confirmed(is_headshot: bool, is_kill: bool, damage: float)
signal entity_damaged(entity: Node, damage_event: RefCounted)
signal entity_killed(entity: Node, damage_event: RefCounted)
signal interact_prompt_changed(prompt_text: String)
signal player_health_changed(current_hp: float, max_hp: float)
signal player_stance_changed(stance_name: StringName)
signal weapon_ads_changed(is_ads: bool, ads_alpha: float)
signal weapon_reload_state_changed(is_reloading: bool, progress: float)
signal player_regen_started()
signal player_regen_completed()
signal player_frags_changed(count: int, max_count: int)
signal frag_cook_changed(is_cooking: bool, progress: float)
signal camera_shake_requested(trauma: float, origin: Vector3, max_radius: float)
signal player_hazard_exposure_changed(hazard_type: StringName, active: bool)
