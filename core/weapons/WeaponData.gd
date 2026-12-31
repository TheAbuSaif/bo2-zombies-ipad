class_name WeaponData
extends Resource
## Data-driven weapon specification (.tres) covering all Phase 1 & Phase 2 archetypes.
## Swapping meshes/audio in Milestone 3 requires editing only .tres resources.

enum WeaponClass { PISTOL, SMG, AR, SHOTGUN, LMG, WONDER }
enum FireMode { SEMI_AUTO, FULL_AUTO }

@export_group("Identity")
@export var weapon_id: StringName = &"m1911"
@export var display_name: String = "M1911"
@export var weapon_class: WeaponClass = WeaponClass.PISTOL
@export var fire_mode: FireMode = FireMode.SEMI_AUTO

@export_group("Ballistics & Damage")
@export var damage: float = 30.0
@export var headshot_multiplier: float = 2.5
@export var rpm: float = 400.0
@export var pellet_count: int = 1
@export var max_range: float = 95.0
@export var max_penetration_targets: int = 3
@export var penetration_damage_falloff: float = 0.72
@export var is_projectile: bool = false

@export_group("Ammo & Handling")
@export var mag_size: int = 8
@export var max_reserve: int = 32
@export var start_reserve: int = 32
@export var reload_time: float = 1.65
@export var move_speed_multiplier: float = 1.00
@export var sprint_to_fire_time: float = 0.16
@export var ads_time: float = 0.15
@export var ads_fov_multiplier: float = 0.84

@export_group("Recoil & Spread")
@export var hip_spread_deg: float = 2.2
@export var ads_spread_deg: float = 0.25
@export var spread_bloom_per_shot_deg: float = 0.65
@export var max_spread_bloom_deg: float = 4.0
@export var recoil_pitch_deg: float = 2.0
@export var recoil_yaw_deg: float = 0.7
@export var recoil_recovery_rate: float = 11.0
@export var viewmodel_kick_z: float = 0.045
@export var viewmodel_kick_pitch_deg: float = 4.0

@export_group("Viewmodel & Audio")
@export var viewmodel_scene: PackedScene = null
@export var hip_offset: Vector3 = Vector3(0.18, -0.17, -0.32)
@export var ads_offset: Vector3 = Vector3(0.0, -0.044, -0.22)
@export var fire_sfx_key: StringName = &"pistol_shot"
@export var fire_sfx_stream: AudioStream = null
@export var fire_volume_db: float = -4.0
@export var fire_pitch_jitter: float = 0.04

@export_group("Projectile & Explosive")
@export var projectile_pool_key: StringName = &""
@export var projectile_speed: float = 42.0
@export var projectile_gravity: float = 0.0
@export var splash_radius: float = 3.2
@export var splash_damage: float = 800.0
@export var self_damage_scale: float = 0.12

@export_group("Special Handling & Upgrade")
@export var shell_by_shell_reload: bool = false
@export var shell_reload_time: float = 0.45
@export var is_dual_wield: bool = false
@export var is_pack_a_punched: bool = false
@export var pap_upgrade_data: WeaponData = null
@export var pap_fire_sfx_key: StringName = &"pap_shot"
