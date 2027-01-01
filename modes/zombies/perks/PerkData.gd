class_name PerkData
extends Resource
## Data-driven Perk-a-Cola definition (.tres).

@export var perk_id: StringName = &"juggernog"
@export var display_name: String = "Juggernog"
@export var short_badge: String = "JUG"
@export var cost: int = 2500
@export var requires_power: bool = true
@export var max_purchases_per_match: int = 0 # 0 = unlimited
@export var badge_color: Color = Color(0.92, 0.18, 0.16, 1.0)
@export var jingle_sfx_key: StringName = &"perk_jugg"
