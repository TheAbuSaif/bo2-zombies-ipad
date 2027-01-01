class_name MysteryBox
extends Interactable
## BO2 Mystery Box with vertical sky beam, lid animation, cycling weapon roll,
## 10s grab window, and Teddy Bear refund + relocation sequence.

enum BoxState { INACTIVE, IDLE, ROLLING, READY, TEDDY }

const ROLL_DURATION_SEC: float = 3.4
const GRAB_WINDOW_SEC: float = 10.0
const TEDDY_DELAY_SEC: float = 2.2

@export var location_name: String = "Central Plaza"

@onready var _lid_pivot: Node3D = $LidPivot
@onready var _sky_beam: MeshInstance3D = $SkyBeam
@onready var _weapon_display: Node3D = $WeaponDisplay
@onready var _display_mesh: MeshInstance3D = $WeaponDisplay/PreviewMesh
@onready var _display_label: Label3D = $WeaponDisplay/DisplayLabel
@onready var _box_label: Label3D = $BoxLabel
@onready var _base_collider: CollisionShape3D = $BaseBody/CollisionShape3D
@onready var _box_glow: OmniLight3D = $BoxGlow
@onready var _glow_seam: MeshInstance3D = $GlowSeam

var _state: BoxState = BoxState.INACTIVE
var _state_timer: float = 0.0
var _cycle_timer: float = 0.0
var _rolled_weapon: WeaponData = null
var _paid_cost: int = 950
var _mat_gun := StandardMaterial3D.new()
var _mat_teddy := StandardMaterial3D.new()


func _ready() -> void:
	super._ready()
	add_to_group(&"mystery_boxes")

	_mat_gun.albedo_color = Color(0.28, 0.86, 1.0, 1.0)
	_mat_gun.emission_enabled = true
	_mat_gun.emission = Color(0.18, 0.72, 1.0, 1.0)
	_mat_gun.emission_energy_multiplier = 1.4

	_mat_teddy.albedo_color = Color(0.95, 0.28, 0.22, 1.0)
	_mat_teddy.emission_enabled = true
	_mat_teddy.emission = Color(1.0, 0.22, 0.16, 1.0)
	_mat_teddy.emission_energy_multiplier = 2.0

	_apply_visual_state()


func is_busy() -> bool:
	return _state == BoxState.ROLLING or _state == BoxState.READY or _state == BoxState.TEDDY


func set_box_active(active: bool) -> void:
	if active:
		if _state == BoxState.INACTIVE:
			_state = BoxState.IDLE
			_rolled_weapon = null
			_state_timer = 0.0
	else:
		_state = BoxState.INACTIVE
		_rolled_weapon = null
		_state_timer = 0.0
	_apply_visual_state()


func get_interact_prompt(_actor: Node) -> String:
	var mgr: MysteryBoxManager = _get_manager()
	var cost: int = mgr.get_current_cost() if mgr != null else 950
	match _state:
		BoxState.IDLE:
			return "Press [F] for Random Weapon [Cost: %d]" % cost
		BoxState.READY:
			if _rolled_weapon != null:
				return "Press [F] to Take %s" % _rolled_weapon.display_name
			return ""
		BoxState.TEDDY:
			return "TEDDY BEAR! Box is Moving..."
		_:
			return ""


func interact(actor: Node) -> bool:
	var mgr: MysteryBoxManager = _get_manager()
	var pm: PointsManager = get_tree().get_first_node_in_group(&"points_manager") as PointsManager
	var wm: WeaponManager = actor.get_node_or_null("WeaponManager") as WeaponManager
	if mgr == null or pm == null or wm == null:
		return false

	if _state == BoxState.IDLE:
		var cost: int = mgr.get_current_cost()
		if not pm.try_spend(cost, &"mystery_box"):
			AudioManager.play_2d(&"buy_deny", -5.0, 1.0)
			return false
		_paid_cost = cost
		_rolled_weapon = mgr.pick_random_weapon(wm)
		mgr.notify_roll_started()
		_state = BoxState.ROLLING
		_state_timer = ROLL_DURATION_SEC
		_cycle_timer = 0.0
		_apply_visual_state()
		AudioManager.play_3d(&"sfx_box_open", global_position, -3.0, 1.0, 28.0)
		AudioManager.play_music_3d(&"mystery_box_jingle", global_position, -2.0, 34.0)
		return true

	if _state == BoxState.READY and _rolled_weapon != null:
		wm.give_or_replace_weapon(_rolled_weapon)
		AudioManager.play_2d(&"sfx_buy_chaching", -4.0, 1.08)
		AudioManager.play_3d(&"sfx_box_close", global_position, -3.5, 1.0, 26.0)
		_rolled_weapon = null
		_state = BoxState.IDLE
		_apply_visual_state()
		if not mgr.fire_sale_active and mgr.should_trigger_teddy():
			mgr.relocate_from(self)
		return true

	return false


func _process(delta: float) -> void:
	if _state == BoxState.INACTIVE or _state == BoxState.IDLE:
		if _lid_pivot != null:
			_lid_pivot.rotation.x = lerpf(_lid_pivot.rotation.x, 0.0, clampf(delta * 8.0, 0.0, 1.0))
		if _box_glow != null and _state == BoxState.IDLE:
			_box_glow.light_energy = 1.65 + sin(Time.get_ticks_msec() * 0.004) * 0.35
		return

	if _lid_pivot != null:
		_lid_pivot.rotation.x = lerpf(_lid_pivot.rotation.x, deg_to_rad(-78.0), clampf(delta * 9.0, 0.0, 1.0))
	if _box_glow != null:
		_box_glow.light_energy = 2.8 + sin(Time.get_ticks_msec() * 0.012) * 0.45

	_state_timer -= delta
	var mgr: MysteryBoxManager = _get_manager()

	if _state == BoxState.ROLLING:
		var progress: float = 1.0 - clampf(_state_timer / ROLL_DURATION_SEC, 0.0, 1.0)
		if _weapon_display != null:
			_weapon_display.position.y = lerpf(0.62, 1.48, ease(progress, 0.45))
			_weapon_display.rotation.y += delta * 2.2
		_cycle_timer -= delta
		if _cycle_timer <= 0.0:
			_cycle_timer = lerpf(0.08, 0.24, progress)
			if _display_label != null and mgr != null:
				_display_label.text = mgr.get_display_weapon_name_random()
		if _state_timer <= 0.0:
			if mgr != null and mgr.should_trigger_teddy():
				_state = BoxState.TEDDY
				_state_timer = TEDDY_DELAY_SEC
				_rolled_weapon = null
				var pm: PointsManager = get_tree().get_first_node_in_group(&"points_manager") as PointsManager
				if pm != null:
					pm.add_points(_paid_cost, &"box_refund")
				AudioManager.play_announcer(&"box_teddy", -2.5)
				_apply_visual_state()
			else:
				_state = BoxState.READY
				_state_timer = GRAB_WINDOW_SEC
				_apply_visual_state()
	elif _state == BoxState.READY:
		if _weapon_display != null:
			_weapon_display.position.y = lerpf(1.48, 0.62, clampf((1.0 - _state_timer / GRAB_WINDOW_SEC) * 0.4, 0.0, 0.4))
			_weapon_display.rotation.y += delta * 1.4
		if _state_timer <= 0.0:
			AudioManager.play_3d(&"sfx_box_close", global_position, -3.5, 1.0, 26.0)
			_rolled_weapon = null
			_state = BoxState.IDLE
			_apply_visual_state()
	elif _state == BoxState.TEDDY:
		if _weapon_display != null:
			_weapon_display.position.y += delta * 1.35
			_weapon_display.rotation.y += delta * 5.0
		if _state_timer <= 0.0:
			AudioManager.play_3d(&"sfx_box_close", global_position, -3.5, 0.9, 26.0)
			_state = BoxState.IDLE
			_apply_visual_state()
			if mgr != null:
				mgr.relocate_from(self)


func _apply_visual_state() -> void:
	var is_active: bool = _state != BoxState.INACTIVE
	set_deferred(&"monitorable", is_active and (_state == BoxState.IDLE or _state == BoxState.READY))
	if _base_collider != null:
		_base_collider.set_deferred(&"disabled", not is_active)
	if _sky_beam != null:
		_sky_beam.visible = is_active
	if _box_glow != null:
		_box_glow.visible = is_active
	if _glow_seam != null:
		_glow_seam.visible = is_active
	if _box_label != null:
		var mgr: MysteryBoxManager = _get_manager()
		var cost: int = mgr.get_current_cost() if mgr != null else 950
		_box_label.visible = is_active
		_box_label.text = "MYSTERY BOX\n%d" % cost if _state == BoxState.IDLE else ""
	if _weapon_display != null:
		_weapon_display.visible = (_state == BoxState.ROLLING or _state == BoxState.READY or _state == BoxState.TEDDY)
		if _state == BoxState.ROLLING:
			_weapon_display.position.y = 0.62
	if _display_mesh != null:
		_display_mesh.set_surface_override_material(0, _mat_teddy if _state == BoxState.TEDDY else _mat_gun)
	if _display_label != null:
		if _state == BoxState.READY and _rolled_weapon != null:
			_display_label.text = _rolled_weapon.display_name
			_display_label.modulate = Color(0.35, 1.0, 0.92, 1.0)
		elif _state == BoxState.TEDDY:
			_display_label.text = "TEDDY BEAR!"
			_display_label.modulate = Color(1.0, 0.34, 0.28, 1.0)
		elif _state == BoxState.ROLLING:
			_display_label.modulate = Color(1.0, 0.88, 0.38, 1.0)


func _get_manager() -> MysteryBoxManager:
	return get_tree().get_first_node_in_group(&"mystery_box_manager") as MysteryBoxManager
