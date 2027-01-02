class_name FragViewmodel
extends Node3D
## First-person BO2 M67 Frag Grenade viewmodel shown while cooking & throwing [G].
## Uses real Sketchfab frag_grenade.glb with animated real 3D safety pin & pull ring
## (m67_ring_m_m67_0, m67_safety_pin_m_m67_0) and crisp BO2 overhand throw whip!

const CUSTOM_FRAG_PATH: String = "res://assets/weapons/models/frag_grenade.glb"
const HANDS_SCENE: PackedScene = preload("res://core/weapons/hands/fps_hands.tscn")

@onready var _fallback_root: Node3D = $FallbackFrag
@onready var _pin_ring: Node3D = get_node_or_null("FallbackFrag/PinRing") as Node3D

var _hands: FPSHandsRig = null
var _custom_pin_nodes: Array[Dictionary] = []
var _throw_timer: float = 0.0
const THROW_ANIM_SEC: float = 0.24


func _ready() -> void:
	visible = false
	if ResourceLoader.exists(CUSTOM_FRAG_PATH):
		var res: Resource = ResourceLoader.load(CUSTOM_FRAG_PATH)
		if res is PackedScene:
			var inst: Node = (res as PackedScene).instantiate()
			if inst is Node3D:
				var pivot := Node3D.new()
				pivot.name = "CustomFragPivot"
				# Verified from manifest: base at Y=0, height=0.090 -> scale 1.08, center at Y=-0.048.
				pivot.position = Vector3(0.0, -0.048, 0.0)
				pivot.scale = Vector3(1.08, 1.08, 1.08)
				pivot.add_child(inst)
				add_child(pivot)
				_setup_custom_frag(pivot, false)
				if _fallback_root != null:
					_fallback_root.visible = false

	# Attach real 49-bone tactical gloved arms so the player's real hand holds the M67 and pulls the pin!
	var h: Node = HANDS_SCENE.instantiate()
	if h is FPSHandsRig:
		_hands = h as FPSHandsRig
		_hands.name = "FragHandsRig"
		add_child(_hands)


func _setup_custom_frag(node: Node, inside_pin: bool) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var nlow: String = node.name.to_lower()
	var matched: bool = false
	if not inside_pin and node is Node3D and (nlow.contains("ring") or nlow.contains("safety_pin")):
		var n3: Node3D = node as Node3D
		_custom_pin_nodes.append({"node": n3, "rest_pos": n3.position})
		matched = true
	for c: Node in node.get_children():
		_setup_custom_frag(c, inside_pin or matched)


func trigger_throw_animation() -> void:
	_throw_timer = THROW_ANIM_SEC


func update_frag_visual(delta: float, is_cooking: bool, cook_progress: float) -> void:
	if _throw_timer > 0.0:
		_throw_timer = maxf(_throw_timer - delta, 0.0)
		visible = true
		var u: float = 1.0 - (_throw_timer / THROW_ANIM_SEC)
		if u < 0.45:
			var a: float = u / 0.45
			position = Vector3(0.24, -0.06, -0.26).lerp(Vector3(0.14, 0.04, -0.52), a)
			rotation_degrees = Vector3(-18.0, -14.0, 22.0).lerp(Vector3(-75.0, 12.0, -16.0), a)
		else:
			var b: float = (u - 0.45) / 0.55
			position = Vector3(0.14, 0.04, -0.52).lerp(Vector3(0.06, -0.28, -0.34), b)
			rotation_degrees = Vector3(-75.0, 12.0, -16.0).lerp(Vector3(-95.0, 20.0, -30.0), b)
		_set_pin_state(false, 1.0)
		if _hands != null:
			_hands.set_custom_targets(delta, Vector3(0.026, -0.036, 0.092), Vector3(-0.34, -0.28, 0.14), Vector3(12.0, 0.0, 16.0))
		return

	if not is_cooking:
		visible = false
		_set_pin_state(true, 0.0)
		return

	visible = true
	var p: float = clampf(cook_progress, 0.0, 1.0)
	if p < 0.14:
		var raise_t: float = 1.0 - pow(1.0 - (p / 0.14), 3.0)
		position = Vector3(0.28, -0.34, -0.22).lerp(Vector3(0.18, -0.10, -0.31), raise_t)
		rotation_degrees = Vector3(-35.0, 20.0, -25.0).lerp(Vector3(-8.0, -12.0, 16.0), raise_t)
		var pull_u: float = clampf(p / 0.11, 0.0, 1.0)
		_set_pin_state(p < 0.11, pull_u)
		if _hands != null:
			var l_pull: Vector3 = Vector3(-0.042, 0.020, 0.068).lerp(Vector3(-0.22, -0.04, 0.10), pull_u)
			_hands.set_custom_targets(delta, Vector3(0.026, -0.036, 0.092), l_pull, Vector3(12.0, 0.0, 16.0), Vector3(10.0, 18.0, -20.0))
	else:
		_set_pin_state(false, 1.0)
		var tension: float = smoothstep(0.35, 1.0, p)
		var jitter_x: float = sin(Time.get_ticks_msec() * 0.055) * 0.006 * tension
		var jitter_y: float = cos(Time.get_ticks_msec() * 0.071) * 0.006 * tension
		var cock_t: float = clampf((p - 0.14) / 0.12, 0.0, 1.0)
		var base_pos: Vector3 = Vector3(0.18, -0.10, -0.31).lerp(Vector3(0.25, -0.06, -0.26), cock_t)
		position = base_pos + Vector3(jitter_x, jitter_y, 0.0)
		rotation_degrees = Vector3(-8.0, -12.0, 16.0).lerp(Vector3(-18.0, -16.0, 24.0), cock_t)
		if _hands != null:
			_hands.set_custom_targets(delta, Vector3(0.026, -0.036, 0.092), Vector3(-0.34, -0.26, 0.14), Vector3(12.0, 0.0, 16.0))


func _offset_in_parent_space(n: Node3D, vm_offset: Vector3) -> Vector3:
	var parent_3d: Node3D = n.get_parent() as Node3D
	if parent_3d == null or not is_inside_tree():
		return vm_offset
	var world_delta: Vector3 = global_transform.basis * vm_offset
	return parent_3d.global_transform.basis.inverse() * world_delta


func _set_pin_state(pin_visible: bool, pull_u: float) -> void:
	if _pin_ring != null:
		_pin_ring.visible = pin_visible
		_pin_ring.position = Vector3(-0.026 - pull_u * 0.065, 0.052, 0.0)
	for entry: Dictionary in _custom_pin_nodes:
		var n: Node3D = entry["node"] as Node3D
		if n == null:
			continue
		var rest_p: Vector3 = entry["rest_pos"] as Vector3
		n.visible = pin_visible
		n.position = rest_p + _offset_in_parent_space(n, Vector3(-0.06 * pull_u, 0.015 * pull_u, 0.0))
