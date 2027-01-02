class_name StartScreen
extends Node3D
## Cinematic BO2 / BO3 Zombies Start Screen:
## Rotating 3D shattered Earth globe with glowing Hanford/Green Run lava fissures,
## volcanic ash/ember particles, subtle mouse parallax camera orbit, Treyarch-grade
## cracked steel title logo, sleek Solo Play / Settings / Controls menu, and fade deploy.

const TOWN_SCENE_PATH: String = "res://modes/zombies/maps/town_plaza/town_plaza.tscn"

@onready var _globe: MeshInstance3D = $EarthPivot/FracturedEarth
@onready var _atmo_shell: MeshInstance3D = $EarthPivot/AtmosphereShell
@onready var _debris_ring: Node3D = get_node_or_null("EarthPivot/DebrisRing") as Node3D
@onready var _beacon_ring: MeshInstance3D = $EarthPivot/FracturedEarth/HanfordBeacon
@onready var _cam_pivot: Node3D = $CameraPivot
@onready var _camera: Camera3D = $CameraPivot/Camera3D
@onready var _rim_light: OmniLight3D = $EarthPivot/VolcanicRimLight

@onready var _play_btn: Button = $UI/LeftMenu/MenuVBox/PlayBtn
@onready var _settings_btn: Button = $UI/LeftMenu/MenuVBox/SettingsBtn
@onready var _intel_btn: Button = $UI/LeftMenu/MenuVBox/IntelBtn
@onready var _intel_panel: PanelContainer = $UI/IntelPanel
@onready var _intel_close_btn: Button = $UI/IntelPanel/VBox/CloseIntelBtn
@onready var _logo_rect: TextureRect = $UI/LeftMenu/LogoRect
@onready var _fade_rect: ColorRect = $UI/FadeRect
@onready var _pause_menu: PauseMenu = $SettingsMenu

var _time: float = 0.0
var _launching: bool = false
var _fade_alpha: float = 1.0
var _mouse_norm: Vector2 = Vector2.ZERO


func _ready() -> void:
	get_tree().paused = false
	GameSettings.set_pointer_locked(false)
	AudioManager.stop_all_music()
	AudioManager.start_ambience("res://assets/audio/ambience/town_volcanic_loop.ogg", -9.5)

	if _intel_panel != null:
		_intel_panel.visible = false
	if _fade_rect != null:
		_fade_rect.visible = true
		_fade_rect.color = Color(0.0, 0.0, 0.0, 1.0)
		_fade_alpha = 1.0

	if _play_btn != null:
		_play_btn.pressed.connect(_on_play_pressed)
		_play_btn.mouse_entered.connect(_on_btn_hover)
	if _settings_btn != null:
		_settings_btn.pressed.connect(_on_settings_pressed)
		_settings_btn.mouse_entered.connect(_on_btn_hover)
	if _intel_btn != null:
		_intel_btn.pressed.connect(_on_intel_pressed)
		_intel_btn.mouse_entered.connect(_on_btn_hover)
	if _intel_close_btn != null:
		_intel_close_btn.pressed.connect(func() -> void:
			AudioManager.play_ui(&"ui_click", -6.0)
			if _intel_panel != null:
				_intel_panel.visible = false
		)
	if _pause_menu != null:
		_pause_menu.resume_requested.connect(func() -> void: _pause_menu.close_menu())
		_pause_menu.restart_requested.connect(_on_play_pressed)
		_pause_menu.main_menu_requested.connect(func() -> void: _pause_menu.close_menu())

	# Position Earth initially so North America & the glowing Hanford WA crater face camera cleanly.
	if _globe != null:
		_globe.rotation_degrees = Vector3(16.0, 48.0, -9.0)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var vp: Vector2 = get_viewport().get_visible_rect().size
		if vp.x > 1.0 and vp.y > 1.0:
			var pos: Vector2 = (event as InputEventMouseMotion).position
			_mouse_norm = Vector2(
				clampf((pos.x / vp.x) * 2.0 - 1.0, -1.0, 1.0),
				clampf((pos.y / vp.y) * 2.0 - 1.0, -1.0, 1.0)
			)
	elif event is InputEventKey and not _launching:
		var ke: InputEventKey = event as InputEventKey
		if ke.pressed and not ke.echo:
			if ke.physical_keycode == KEY_ENTER or ke.physical_keycode == KEY_KP_ENTER:
				if (_intel_panel == null or not _intel_panel.visible) and (_pause_menu == null or not _pause_menu.visible):
					_on_play_pressed()
			elif ke.physical_keycode == KEY_ESCAPE:
				if _intel_panel != null and _intel_panel.visible:
					_intel_panel.visible = false
				elif _pause_menu != null and _pause_menu.visible:
					_pause_menu.close_menu()


func _process(delta: float) -> void:
	_time += delta

	# Slow ominous BO2 globe rotation with orbiting volcanic debris & subtle breathing ember rim light.
	if _globe != null:
		_globe.rotation.y += delta * 0.036
	if _atmo_shell != null:
		_atmo_shell.rotation.y -= delta * 0.012
	if _debris_ring != null:
		_debris_ring.rotation.y += delta * 0.065
	if _beacon_ring != null:
		var pulse: float = 1.0 + sin(_time * 4.2) * 0.22
		_beacon_ring.scale = Vector3(pulse, pulse, pulse)
	if _rim_light != null:
		_rim_light.light_energy = 2.6 + sin(_time * 2.4) * 0.35 + cos(_time * 5.2) * 0.18

	# Smooth cinematic camera parallax + gentle floating drift.
	if _cam_pivot != null:
		var target_yaw: float = deg_to_rad(-_mouse_norm.x * 3.8 + sin(_time * 0.28) * 1.4)
		var target_pitch: float = deg_to_rad(-_mouse_norm.y * 2.2 + cos(_time * 0.22) * 0.9)
		_cam_pivot.rotation.y = lerpf(_cam_pivot.rotation.y, target_yaw, 1.0 - exp(-3.5 * delta))
		_cam_pivot.rotation.x = lerpf(_cam_pivot.rotation.x, target_pitch, 1.0 - exp(-3.5 * delta))

	# Subtle molten heat pulse on the title logo.
	if _logo_rect != null:
		var glow: float = 0.94 + 0.06 * sin(_time * 2.2)
		_logo_rect.modulate = Color(1.0, glow, glow * 0.96, 1.0)

	# Cinematic fade-in on arrival and fade-to-black on deploy.
	if _launching:
		_fade_alpha = minf(_fade_alpha + delta * 1.85, 1.0)
		if _fade_rect != null:
			_fade_rect.visible = true
			_fade_rect.color.a = _fade_alpha
		if _fade_alpha >= 0.99:
			get_tree().change_scene_to_file(TOWN_SCENE_PATH)
	elif _fade_alpha > 0.0:
		_fade_alpha = maxf(_fade_alpha - delta * 1.25, 0.0)
		if _fade_rect != null:
			_fade_rect.color.a = _fade_alpha
			if _fade_alpha <= 0.005:
				_fade_rect.visible = false


func _on_btn_hover() -> void:
	AudioManager.play_ui(&"ui_hover", -9.0, randf_range(0.96, 1.04))


func _on_play_pressed() -> void:
	if _launching:
		return
	_launching = true
	AudioManager.play_ui(&"ui_click", -3.0, 0.90)
	AudioManager.play_music(&"round_start", -5.0, false)


func _on_settings_pressed() -> void:
	AudioManager.play_ui(&"ui_click", -5.0)
	if _intel_panel != null:
		_intel_panel.visible = false
	if _pause_menu != null:
		_pause_menu.open_menu()


func _on_intel_pressed() -> void:
	AudioManager.play_ui(&"ui_click", -5.0)
	if _intel_panel != null:
		_intel_panel.visible = not _intel_panel.visible
