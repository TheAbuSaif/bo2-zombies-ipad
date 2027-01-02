class_name KnifeViewmodel
extends Node3D
## First-person BO2 Combat Knife viewmodel driven by MeleeController.
## Uses the real Sketchfab serrated Ka-Bar/Bowie combat_knife.glb held cleanly
## by a real tactical gloved hand, matching BO2's snappy slash & forward lunge arcs.

const KNIFE_GLB_PATH: String = "res://assets/weapons/models/combat_knife.glb"
const HANDS_SCENE: PackedScene = preload("res://core/weapons/hands/fps_hands.tscn")

@onready var _fallback_knife: Node3D = get_node_or_null("BuiltinKnife") as Node3D
var _hands: FPSHandsRig = null


func _ready() -> void:
	visible = false
	var loaded_glb: bool = false
	if ResourceLoader.exists(KNIFE_GLB_PATH):
		var res: Resource = ResourceLoader.load(KNIFE_GLB_PATH)
		if res is PackedScene:
			var inst: Node = (res as PackedScene).instantiate()
			if inst is Node3D:
				var pivot := Node3D.new()
				pivot.name = "SketchfabKnifePivot"
				# Verified from weapon_axes_zoom.png: -X blade tip -> rotY=-90 points blade strictly -Z forward!
				pivot.position = Vector3(0.0149, 0.0181, -0.0856)
				pivot.rotation_degrees = Vector3(0.0, -90.0, 0.0)
				pivot.scale = Vector3(0.0659, 0.0659, 0.0659)
				pivot.add_child(inst)
				add_child(pivot)
				_disable_shadows_recursive(pivot)
				loaded_glb = true

	var h: Node = HANDS_SCENE.instantiate()
	if h is FPSHandsRig:
		_hands = h as FPSHandsRig
		_hands.name = "KnifeHandsRig"
		add_child(_hands)

	if loaded_glb and _fallback_knife != null:
		# Hide the entire blockout knife + blockout forearm now that both combat_knife.glb and fps_arms.glb are active!
		_fallback_knife.visible = false


func _disable_shadows_recursive(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c: Node in node.get_children():
		_disable_shadows_recursive(c)


func update_knife_animation(active: bool, progress: float, is_lunge: bool) -> void:
	if not active:
		visible = false
		return
	visible = true
	var u: float = clampf(progress, 0.0, 1.0)

	if is_lunge:
		# Snappy BO2 lunge thrust straight into center screen (peaks at 0.22 = ~0.088s!).
		var thrust: float = 0.0
		if u < 0.22:
			thrust = 1.0 - pow(1.0 - u / 0.22, 3.0)
		else:
			thrust = 1.0 - smoothstep(0.22, 1.0, u)
		position = Vector3(0.26, -0.15, -0.20).lerp(Vector3(0.02, -0.03, -0.58), thrust)
		rotation_degrees = Vector3(-16.0, 10.0, -28.0).lerp(Vector3(-72.0, 4.0, -14.0), thrust)
	else:
		# Razor-fast BO2 diagonal slash sweeping upper-right -> center -> lower-left!
		if u < 0.24:
			var a: float = 1.0 - pow(1.0 - u / 0.24, 3.0)
			position = Vector3(0.42, -0.02, -0.30).lerp(Vector3(0.0, -0.05, -0.46), a)
			rotation_degrees = Vector3(-8.0, -58.0, -74.0).lerp(Vector3(-24.0, 22.0, -16.0), a)
		else:
			var b: float = smoothstep(0.24, 1.0, u)
			position = Vector3(0.0, -0.05, -0.46).lerp(Vector3(-0.40, -0.28, -0.26), b)
			rotation_degrees = Vector3(-24.0, 22.0, -16.0).lerp(Vector3(-36.0, 78.0, 42.0), b)

	if _hands != null:
		# Right hand locks firmly onto knife handle at 0.66x human scale, left hand tucked off-screen.
		_hands.set_custom_targets(
			get_process_delta_time(),
			Vector3(0.022, -0.008, 0.094),
			Vector3(-0.36, -0.32, 0.16),
			Vector3(10.0, 0.0, 18.0),
			Vector3(0.0, 0.0, 0.0)
		)
