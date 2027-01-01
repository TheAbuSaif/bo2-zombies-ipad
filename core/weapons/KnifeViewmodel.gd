class_name KnifeViewmodel
extends Node3D
## First-person BO2 Bowie/Combat Knife viewmodel driven by MeleeController.
## Auto-detects drop-in custom model at res://core/weapons/viewmodels/assets/combat_knife.glb
## (.fbx supported); otherwise displays the built-in multi-part steel blade + gloved hand.

const CUSTOM_KNIFE_PATHS: Array[String] = [
	"res://core/weapons/viewmodels/assets/combat_knife.glb",
	"res://core/weapons/viewmodels/assets/combat_knife.fbx",
]

@onready var _builtin_knife: Node3D = $BuiltinKnife


func _ready() -> void:
	visible = false
	for path: String in CUSTOM_KNIFE_PATHS:
		if ResourceLoader.exists(path):
			var res: Resource = ResourceLoader.load(path)
			if res is PackedScene:
				var inst: Node = (res as PackedScene).instantiate()
				if inst != null:
					inst.name = "CustomKnifeModel"
					add_child(inst)
					if _builtin_knife != null:
						_builtin_knife.visible = false
					break


func update_knife_animation(active: bool, progress: float, is_lunge: bool) -> void:
	if not active:
		visible = false
		return
	visible = true
	var u: float = clampf(progress, 0.0, 1.0)

	if is_lunge:
		# Aggressive BO2 lunge stab straight into reticle center.
		var thrust: float = 0.0
		if u < 0.25:
			thrust = 1.0 - pow(1.0 - u / 0.25, 3.0)
		else:
			thrust = 1.0 - smoothstep(0.25, 1.0, u)
		position = Vector3(0.24, -0.14, -0.22).lerp(Vector3(0.03, -0.04, -0.56), thrust)
		rotation_degrees = Vector3(-18.0, 8.0, -24.0).lerp(Vector3(-76.0, 4.0, -12.0), thrust)
	else:
		# Snappy horizontal slash sweeping upper-right -> center -> lower-left.
		var arc: float = 0.0
		if u < 0.28:
			arc = 1.0 - pow(1.0 - u / 0.28, 3.0)
			position = Vector3(0.38, -0.04, -0.32).lerp(Vector3(0.0, -0.04, -0.44), arc)
			rotation_degrees = Vector3(-10.0, -52.0, -68.0).lerp(Vector3(-22.0, 18.0, -18.0), arc)
		else:
			arc = smoothstep(0.28, 1.0, u)
			position = Vector3(0.0, -0.04, -0.44).lerp(Vector3(-0.36, -0.26, -0.28), arc)
			rotation_degrees = Vector3(-22.0, 18.0, -18.0).lerp(Vector3(-34.0, 72.0, 38.0), arc)
