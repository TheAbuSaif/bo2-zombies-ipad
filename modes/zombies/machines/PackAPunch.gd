class_name PackAPunch
extends Interactable
## BO2 Pack-a-Punch machine (5000 pts, requires Power ON).
## Takes player's active weapon, upgrades over 3.5s, and offers upgraded weapon for 12s.

signal weapon_upgraded(display_name: String)

enum PaPState { IDLE, UPGRADING, READY }

const UPGRADE_COST: int = 5000
const UPGRADE_TIME_SEC: float = 3.5
const GRAB_WINDOW_SEC: float = 12.0
const MARQUEE_TEX: Texture2D = preload("res://assets/environment/textures/sign_pack_a_punch.png")

@onready var _status_bulb: MeshInstance3D = $StatusBulb
@onready var _machine_label: Label3D = $MachineLabel
@onready var _preview_root: Node3D = $WeaponPreview
@onready var _preview_label: Label3D = $WeaponPreview/PreviewLabel
@onready var _cog_mesh: MeshInstance3D = $CogMesh
@onready var _pap_glow: OmniLight3D = $PaPGlow
@onready var _marquee_sign: MeshInstance3D = $MarqueeSign

var _state: PaPState = PaPState.IDLE
var _state_timer: float = 0.0
var _upgraded_weapon: WeaponData = null
var _mat_off := StandardMaterial3D.new()
var _mat_on := StandardMaterial3D.new()
var _mat_marquee := StandardMaterial3D.new()


func _ready() -> void:
	super._ready()
	add_to_group(&"pack_a_punch")
	_mat_off.albedo_color = Color(0.95, 0.16, 0.12, 1)
	_mat_off.emission_enabled = true
	_mat_off.emission = Color(1.0, 0.18, 0.12, 1)
	_mat_off.emission_energy_multiplier = 2.6

	_mat_on.albedo_color = Color(0.24, 0.92, 1.0, 1)
	_mat_on.emission_enabled = true
	_mat_on.emission = Color(0.24, 0.88, 1.0, 1)
	_mat_on.emission_energy_multiplier = 3.2

	_mat_marquee.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_marquee.albedo_texture = MARQUEE_TEX
	_mat_marquee.emission_enabled = true
	_mat_marquee.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	_mat_marquee.emission_texture = MARQUEE_TEX
	_mat_marquee.emission = Color.WHITE
	_mat_marquee.roughness = 0.35
	if _marquee_sign != null:
		_marquee_sign.set_surface_override_material(0, _mat_marquee)

	var zm: ZoneManager = _get_zone_manager()
	if zm != null and not zm.power_state_changed.is_connected(_on_power_changed):
		zm.power_state_changed.connect(_on_power_changed)
	_refresh_visuals()


func reset_machine() -> void:
	_state = PaPState.IDLE
	_state_timer = 0.0
	_upgraded_weapon = null
	_refresh_visuals()


func _on_power_changed(_is_on: bool) -> void:
	_refresh_visuals()


func get_interact_prompt(actor: Node) -> String:
	var zm: ZoneManager = _get_zone_manager()
	var powered: bool = zm != null and zm.power_is_on
	if not powered:
		return "Pack-a-Punch — Requires Power"
	if _state == PaPState.UPGRADING:
		return "Upgrading Weapon..."
	if _state == PaPState.READY and _upgraded_weapon != null:
		return "Press [F] to Take %s" % _upgraded_weapon.display_name
	var wm: WeaponManager = actor.get_node_or_null("WeaponManager") as WeaponManager
	var cur: WeaponData = wm.get_current_weapon() if wm != null else null
	if cur == null:
		return "Equip a Weapon to Upgrade"
	if cur.is_pack_a_punched or cur.pap_upgrade_data == null:
		return "%s — Already Upgraded" % cur.display_name
	return "Press [F] to Pack-a-Punch %s [Cost: %d]" % [cur.display_name, UPGRADE_COST]


func interact(actor: Node) -> bool:
	var zm: ZoneManager = _get_zone_manager()
	if zm == null or not zm.power_is_on:
		AudioManager.play_2d(&"buy_deny", -5.0, 1.0)
		return false
	var wm: WeaponManager = actor.get_node_or_null("WeaponManager") as WeaponManager
	var pm: PointsManager = get_tree().get_first_node_in_group(&"points_manager") as PointsManager
	if wm == null or pm == null:
		return false

	if _state == PaPState.READY and _upgraded_weapon != null:
		var taken_name: String = _upgraded_weapon.display_name
		wm.give_or_replace_weapon(_upgraded_weapon)
		AudioManager.play_2d(&"buy_confirm", -3.0, 1.2)
		weapon_upgraded.emit(taken_name)
		_upgraded_weapon = null
		_state = PaPState.IDLE
		_refresh_visuals()
		return true

	if _state != PaPState.IDLE:
		return false
	var cur: WeaponData = wm.get_current_weapon()
	if cur == null or cur.is_pack_a_punched or cur.pap_upgrade_data == null:
		AudioManager.play_2d(&"buy_deny", -5.0, 1.0)
		return false
	if not pm.try_spend(UPGRADE_COST, &"pack_a_punch"):
		AudioManager.play_2d(&"buy_deny", -5.0, 1.0)
		return false

	_upgraded_weapon = cur.pap_upgrade_data
	wm.take_active_weapon()
	_state = PaPState.UPGRADING
	_state_timer = UPGRADE_TIME_SEC
	AudioManager.play_2d(&"sfx_buy_chaching", -4.0, 1.0)
	AudioManager.play_music_3d(&"pack_a_punch_jingle", global_position, -1.5, 36.0)
	_refresh_visuals()
	return true


func _process(delta: float) -> void:
	var zm: ZoneManager = _get_zone_manager()
	var powered: bool = zm != null and zm.power_is_on
	if powered and _cog_mesh != null:
		_cog_mesh.rotation.y += delta * (4.5 if _state == PaPState.UPGRADING else 0.75)
	if _state == PaPState.IDLE:
		return
	_state_timer -= delta
	if _preview_root != null:
		_preview_root.rotation.y += delta * (4.0 if _state == PaPState.UPGRADING else 1.5)
	if _state == PaPState.UPGRADING and _state_timer <= 0.0:
		_state = PaPState.READY
		_state_timer = GRAB_WINDOW_SEC
		AudioManager.play_3d(&"buy_confirm", global_position, -3.0, 1.25, 28.0)
		_refresh_visuals()
	elif _state == PaPState.READY and _state_timer <= 0.0:
		_upgraded_weapon = null
		_state = PaPState.IDLE
		_refresh_visuals()


func _refresh_visuals() -> void:
	var zm: ZoneManager = _get_zone_manager()
	var powered: bool = zm != null and zm.power_is_on
	if _status_bulb != null:
		_status_bulb.set_surface_override_material(0, _mat_on if powered else _mat_off)
	if _pap_glow != null:
		_pap_glow.light_color = Color(0.20, 0.85, 1.0, 1.0) if powered else Color(1.0, 0.20, 0.12, 1.0)
		_pap_glow.light_energy = (3.4 if _state == PaPState.UPGRADING else 2.5) if powered else 0.35
	if _marquee_sign != null:
		_mat_marquee.albedo_color = Color.WHITE if powered else Color(0.35, 0.35, 0.38, 1.0)
		if not powered:
			_mat_marquee.emission_energy_multiplier = 0.14
		elif _state == PaPState.UPGRADING:
			_mat_marquee.emission_energy_multiplier = 3.4
		elif _state == PaPState.READY:
			_mat_marquee.emission_energy_multiplier = 2.8
		else:
			_mat_marquee.emission_energy_multiplier = 2.2
	if _machine_label != null:
		if not powered:
			_machine_label.text = "PACK-A-PUNCH\n(POWER OFF)"
			_machine_label.modulate = Color(1.0, 0.42, 0.34, 1.0)
		elif _state == PaPState.UPGRADING:
			_machine_label.text = "UPGRADING..."
			_machine_label.modulate = Color(1.0, 0.85, 0.32, 1.0)
		elif _state == PaPState.READY and _upgraded_weapon != null:
			_machine_label.text = "READY:\n%s" % _upgraded_weapon.display_name
			_machine_label.modulate = Color(0.32, 1.0, 0.92, 1.0)
		else:
			_machine_label.text = "PACK-A-PUNCH\n5000"
			_machine_label.modulate = Color(0.36, 0.92, 1.0, 1.0)
	if _preview_root != null:
		_preview_root.visible = (_state == PaPState.READY)
	if _preview_label != null and _upgraded_weapon != null:
		_preview_label.text = _upgraded_weapon.display_name


func _get_zone_manager() -> ZoneManager:
	return get_tree().get_first_node_in_group(&"zone_manager") as ZoneManager
