class_name FPSHandsRig
extends Node3D
## First-person 3D tactical gloved arms & hands attached to WeaponViewmodel.
## Auto-detects a drop-in custom model at res://core/weapons/hands/assets/fps_hands.glb
## (.fbx supported) and otherwise renders sculpted procedural BO2 tactical sleeves,
## fingerless leather gloves, armored knuckles, wristwatch, and wrapped grip fingers.

const CUSTOM_HANDS_PATHS: Array[String] = [
	"res://core/weapons/hands/assets/fps_hands.glb",
	"res://core/weapons/hands/assets/fps_hands.fbx",
]

@onready var _right_arm: Node3D = $RightArm
@onready var _left_arm: Node3D = $LeftArm

var _has_custom_model: bool = false


func _ready() -> void:
	for path: String in CUSTOM_HANDS_PATHS:
		if ResourceLoader.exists(path):
			var res: Resource = ResourceLoader.load(path)
			if res is PackedScene:
				var inst: Node = (res as PackedScene).instantiate()
				if inst != null:
					inst.name = "CustomHandsModel"
					add_child(inst)
					_has_custom_model = true
					if _right_arm != null:
						_right_arm.visible = false
					if _left_arm != null:
						_left_arm.visible = false
					break


func configure_for_weapon(data: WeaponData) -> void:
	if _has_custom_model or data == null or _right_arm == null or _left_arm == null:
		return

	if data.is_dual_wield:
		# Akimbo / Mustang & Sally: right & left arms mirror onto dual grips.
		_right_arm.position = Vector3(0.18, -0.068, -0.015)
		_right_arm.rotation_degrees = Vector3(0.0, 0.0, 0.0)
		_left_arm.position = Vector3(-0.18, -0.068, -0.015)
		_left_arm.rotation_degrees = Vector3(0.0, 0.0, 0.0)
		return

	var wid: String = String(data.weapon_id).to_lower()
	var is_pistol: bool = (
		wid.contains("m1911")
		or wid.contains("python")
		or wid.contains("cobra")
		or wid.contains("ray_gun")
	)
	_right_arm.position = Vector3(0.0, -0.068, -0.012)
	_right_arm.rotation_degrees = Vector3(0.0, 0.0, 0.0)

	if is_pistol:
		# Realistic two-handed Weaver pistol cup around right grip.
		_left_arm.position = Vector3(-0.026, -0.074, -0.018)
		_left_arm.rotation_degrees = Vector3(6.0, -18.0, 12.0)
	else:
		# Forward support hand gripping rifle/SMG/shotgun/LMG handguard.
		var reach_z: float = -0.25
		var grip_y: float = -0.036
		if wid.contains("hamr") or wid.contains("hmr"):
			reach_z = -0.28
			grip_y = -0.044
		elif wid.contains("olympia") or wid.contains("hades"):
			reach_z = -0.26
			grip_y = -0.028
		elif wid.contains("m14") or wid.contains("mnesia"):
			reach_z = -0.27
			grip_y = -0.032
		_left_arm.position = Vector3(-0.014, grip_y, reach_z)
		_left_arm.rotation_degrees = Vector3(4.0, -28.0, 16.0)
