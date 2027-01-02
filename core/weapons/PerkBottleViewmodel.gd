class_name PerkBottleViewmodel
extends Node3D
## Authentic BO2 first-person Perk-a-Cola glass bottle drinking viewmodel.
## Driven by WeaponManager while FPSController locks all actions except WASD + Space.
## Features per-perk colored translucent glass + glowing liquid that visibly drains,
## metallic bottle cap popped off by the left hand, and real 49-bone FPSHandsRig!

const HANDS_SCENE: PackedScene = preload("res://core/weapons/hands/fps_hands.tscn")

@onready var _bottle_root: Node3D = $BottlePivot
@onready var _glass_body: MeshInstance3D = $BottlePivot/GlassBody
@onready var _glass_neck: MeshInstance3D = $BottlePivot/GlassNeck
@onready var _glass_shoulder: MeshInstance3D = $BottlePivot/GlassShoulder
@onready var _liquid_core: MeshInstance3D = $BottlePivot/LiquidCore
@onready var _label_band: MeshInstance3D = $BottlePivot/LabelBand
@onready var _bottle_cap: MeshInstance3D = $BottlePivot/BottleCap

var _hands: FPSHandsRig = null
var _active: bool = false
var _elapsed: float = 0.0
var _duration: float = 2.15
var _cap_popped: bool = false
var _cap_rest_pos: Vector3 = Vector3(0.0, 0.148, 0.0)


func _ready() -> void:
	visible = false
	if _bottle_cap != null:
		_cap_rest_pos = _bottle_cap.position
	_disable_shadows_recursive(self)

	var h: Node = HANDS_SCENE.instantiate()
	if h is FPSHandsRig:
		_hands = h as FPSHandsRig
		_hands.name = "PerkDrinkHandsRig"
		add_child(_hands)


func _disable_shadows_recursive(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c: Node in node.get_children():
		_disable_shadows_recursive(c)


func is_drinking() -> bool:
	return _active


func start_drink(perk_color: Color, duration_sec: float = 2.15) -> void:
	_active = true
	_elapsed = 0.0
	_duration = maxf(duration_sec, 0.8)
	_cap_popped = false
	visible = true

	if _bottle_cap != null:
		_bottle_cap.visible = true
		_bottle_cap.position = _cap_rest_pos
		_bottle_cap.rotation = Vector3.ZERO

	if _liquid_core != null:
		_liquid_core.scale = Vector3.ONE
		_liquid_core.position.y = -0.025

	_apply_perk_bottle_colors(perk_color)


func cancel_drink() -> void:
	_active = false
	_elapsed = 0.0
	visible = false


func _apply_perk_bottle_colors(perk_color: Color) -> void:
	# Tinted glossy soda glass (color-matched per Perk-a-Cola!)
	var glass_mat := StandardMaterial3D.new()
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_mat.albedo_color = Color(
		lerpf(0.22, perk_color.r, 0.65),
		lerpf(0.22, perk_color.g, 0.65),
		lerpf(0.22, perk_color.b, 0.65),
		0.48
	)
	glass_mat.roughness = 0.08
	glass_mat.metallic = 0.12
	glass_mat.rim_enabled = true
	glass_mat.rim = 0.55
	glass_mat.rim_tint = 0.5
	for mi: MeshInstance3D in [_glass_body, _glass_shoulder, _glass_neck]:
		if mi != null:
			mi.set_surface_override_material(0, glass_mat)

	# Glowing effervescent Perk-a-Cola liquid inside the bottle
	var liq_mat := StandardMaterial3D.new()
	liq_mat.albedo_color = perk_color
	liq_mat.roughness = 0.15
	liq_mat.emission_enabled = true
	liq_mat.emission = perk_color
	liq_mat.emission_energy_multiplier = 1.65
	if _liquid_core != null:
		_liquid_core.set_surface_override_material(0, liq_mat)

	# Vintage printed paper label wrap around bottle belly
	var lbl_mat := StandardMaterial3D.new()
	lbl_mat.albedo_color = perk_color.lightened(0.28)
	lbl_mat.roughness = 0.65
	lbl_mat.emission_enabled = true
	lbl_mat.emission = perk_color
	lbl_mat.emission_energy_multiplier = 0.32
	if _label_band != null:
		_label_band.set_surface_override_material(0, lbl_mat)

	# Metallic crimp cap matching perk accent
	var cap_mat := StandardMaterial3D.new()
	cap_mat.albedo_color = perk_color.darkened(0.22)
	cap_mat.metallic = 0.88
	cap_mat.roughness = 0.25
	if _bottle_cap != null:
		_bottle_cap.set_surface_override_material(0, cap_mat)


func update_drink(delta: float) -> void:
	if not _active:
		visible = false
		return

	_elapsed += delta
	var p: float = clampf(_elapsed / _duration, 0.0, 1.0)
	if p >= 1.0:
		_active = false
		visible = false
		return

	visible = true

	# 5-stage authentic BO2 Perk-a-Cola bottle animation:
	# 0.00..0.18 Raise bottle | 0.18..0.30 Flick cap off | 0.30..0.44 Tilt to lips
	# 0.44..0.80 Chug + drain liquid | 0.80..1.00 Lower/toss bottle out of frame
	var pos := Vector3(0.14, -0.14, -0.32)
	var rot := Vector3(0.0, 0.0, 0.0)
	var l_target := Vector3(-0.34, -0.26, 0.14)
	var l_euler := Vector3(10.0, 18.0, -24.0)

	if p < 0.18:
		var u: float = 1.0 - pow(1.0 - (p / 0.18), 3.0)
		pos = Vector3(0.24, -0.44, -0.24).lerp(Vector3(0.11, -0.12, -0.33), u)
		rot = Vector3(-28.0, 12.0, -18.0).lerp(Vector3(8.0, -10.0, 10.0), u)
		l_target = Vector3(-0.28, -0.30, 0.12).lerp(Vector3(-0.045, 0.115, 0.065), u)
	elif p < 0.32:
		var u: float = (p - 0.18) / 0.14
		pos = Vector3(0.11, -0.12, -0.33).lerp(Vector3(0.09, -0.10, -0.31), u)
		rot = Vector3(8.0, -10.0, 10.0).lerp(Vector3(14.0, -6.0, 14.0), u)
		# Left hand pops the bottle cap cleanly off!
		l_target = Vector3(-0.045, 0.115, 0.065).lerp(Vector3(-0.24, 0.16, 0.04), smoothstep(0.0, 1.0, u))
		if u >= 0.35 and not _cap_popped:
			_cap_popped = true
			AudioManager.play_2d(&"sfx_frag_pin", -6.5, 1.38)
		if _bottle_cap != null and u >= 0.35:
			var cu: float = (u - 0.35) / 0.65
			_bottle_cap.position = _cap_rest_pos + Vector3(-0.18 * cu, 0.14 * sin(cu * PI) - 0.08 * cu * cu, -0.06 * cu)
			_bottle_cap.rotation = Vector3(cu * 9.0, cu * 5.0, cu * 12.0)
	elif p < 0.45:
		if _bottle_cap != null:
			_bottle_cap.visible = false
		var u: float = smoothstep(0.32, 0.45, p)
		pos = Vector3(0.09, -0.10, -0.31).lerp(Vector3(0.035, -0.025, -0.21), u)
		rot = Vector3(14.0, -6.0, 14.0).lerp(Vector3(64.0, -4.0, 22.0), u)
		l_target = Vector3(-0.24, 0.16, 0.04).lerp(Vector3(-0.36, -0.28, 0.15), u)
	elif p < 0.82:
		if _bottle_cap != null:
			_bottle_cap.visible = false
		var u: float = (p - 0.45) / 0.37
		# Rhythmic gulp tilts while liquid visibly drains!
		var gulp: float = sin(u * PI * 4.0)
		pos = Vector3(0.035, -0.025 + gulp * 0.008, -0.21)
		rot = Vector3(64.0 + u * 16.0 + gulp * 3.5, -4.0, 22.0)
		l_target = Vector3(-0.36, -0.28, 0.15)
		if _liquid_core != null:
			var fill: float = lerpf(1.0, 0.10, smoothstep(0.0, 0.92, u))
			_liquid_core.scale = Vector3(1.0, fill, 1.0)
			_liquid_core.position.y = -0.088 + 0.063 * fill
	else:
		if _bottle_cap != null:
			_bottle_cap.visible = false
		var u: float = smoothstep(0.82, 1.0, p)
		pos = Vector3(0.035, -0.025, -0.21).lerp(Vector3(0.24, -0.46, -0.22), u)
		rot = Vector3(80.0, -4.0, 22.0).lerp(Vector3(-18.0, 24.0, -32.0), u)
		l_target = Vector3(-0.36, -0.28, 0.15)

	position = pos
	rotation_degrees = rot

	if _hands != null:
		# Right gloved hand wraps cleanly around the bottle lower body while left hand pops cap & lowers!
		_hands.set_custom_targets(
			delta,
			Vector3(0.032, -0.035, 0.085),
			l_target,
			Vector3(10.0, 0.0, 18.0),
			l_euler
		)
