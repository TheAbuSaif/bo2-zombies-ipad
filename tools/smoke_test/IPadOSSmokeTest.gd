extends Node3D
## Phase 0 Hardware Gate Smoke Test for iPad Pro M1 (8 GB RAM) + Windows dev.
## Verifies:
##   1. Magic Keyboard (GCKeyboard) simultaneous multi-key chord input (W+Shift+C).
##   2. External mouse raw delta capture (MOUSE_MODE_CAPTURED) & unbroken >720° yaw spin.
##   3. Native Metal Mobile renderer 120 Hz pacing, FSR 1.0 3D scale presets, native 2D HUD,
##      and 24 moving shadow-casting entity stress test.

const STANDING_EYE_HEIGHT: float = 1.7
const CROUCH_EYE_HEIGHT: float = 1.0
const WALK_SPEED: float = 6.0
const SPRINT_SPEED: float = 9.8
const ARENA_HALF_BOUND: float = 13.5
const STRESS_COUNT: int = 24
const SPIN_PASS_DEGREES: float = 720.0
const WHEEL_FLASH_SEC: float = 0.25

@onready var _player_pivot: Node3D = $PlayerPivot
@onready var _camera: Camera3D = $PlayerPivot/Camera3D
@onready var _rotating_cubes: Node3D = $Arena/RotatingCubes
@onready var _stress_pool: Node3D = $StressPool

@onready var _diag_label: RichTextLabel = $SmokeHUD/DiagMargin/DiagPanel/DiagLabel
@onready var _capture_banner: PanelContainer = $SmokeHUD/CaptureBanner
@onready var _btn_capture: Button = $SmokeHUD/CaptureBanner/VBox/CaptureBtn
@onready var _btn_fps: Button = $SmokeHUD/BottomBar/HBox/FpsBtn
@onready var _btn_mode: Button = $SmokeHUD/BottomBar/HBox/ModeBtn
@onready var _btn_stress: Button = $SmokeHUD/BottomBar/HBox/StressBtn
@onready var _btn_reset: Button = $SmokeHUD/BottomBar/HBox/ResetBtn
@onready var _btn_native: Button = $SmokeHUD/BottomBar/HBox/Scale100Btn
@onready var _btn_ultra: Button = $SmokeHUD/BottomBar/HBox/Scale77Btn
@onready var _btn_quality: Button = $SmokeHUD/BottomBar/HBox/Scale67Btn
@onready var _btn_perf: Button = $SmokeHUD/BottomBar/HBox/Scale50Btn

var _pointer_captured: bool = false
var _yaw_rad: float = 0.0
var _pitch_rad: float = 0.0
var _last_delta: Vector2 = Vector2.ZERO
var _cum_yaw_deg: float = 0.0
var _max_abs_yaw_deg: float = 0.0
var _spin_passed: bool = false
var _motion_events: int = 0

var _lmb_down: bool = false
var _rmb_down: bool = false
var _wheel_dir: String = "-"
var _wheel_timer: float = 0.0

var _chord_passed: bool = false
var _stress_active: bool = false
var _stress_agents: Array[Node3D] = []
var _stress_angles: PackedFloat32Array = PackedFloat32Array()
var _stress_radii: PackedFloat32Array = PackedFloat32Array()
var _stress_speeds: PackedFloat32Array = PackedFloat32Array()

var _elapsed: float = 0.0
var _diag_accum: float = 0.0


func _ready() -> void:
	_build_stress_pool()
	_camera.fov = GameSettings.fov
	GameSettings.settings_changed.connect(_on_settings_changed)

	_btn_capture.pressed.connect(_request_capture)
	_btn_fps.pressed.connect(func() -> void: GameSettings.toggle_fps_cap())
	_btn_mode.pressed.connect(func() -> void: GameSettings.toggle_scaling_mode())
	_btn_stress.pressed.connect(_toggle_stress)
	_btn_reset.pressed.connect(_reset_gate_tests)
	_btn_native.pressed.connect(func() -> void: GameSettings.set_scale_preset(0))
	_btn_ultra.pressed.connect(func() -> void: GameSettings.set_scale_preset(1))
	_btn_quality.pressed.connect(func() -> void: GameSettings.set_scale_preset(2))
	_btn_perf.pressed.connect(func() -> void: GameSettings.set_scale_preset(4))

	_on_settings_changed()
	_update_capture_ui()
	_refresh_diagnostics()


func _exit_tree() -> void:
	if GameSettings.settings_changed.is_connected(_on_settings_changed):
		GameSettings.settings_changed.disconnect(_on_settings_changed)
	GameSettings.set_pointer_locked(false)


func _on_settings_changed() -> void:
	_camera.fov = GameSettings.fov
	_btn_fps.text = "FPS: %d [6/F6]" % GameSettings.max_fps
	_btn_mode.text = "%s [7/F7]" % GameSettings.get_scaling_mode_label()
	_refresh_diagnostics()


func _request_capture() -> void:
	_pointer_captured = true
	GameSettings.set_pointer_locked(true)
	_update_capture_ui()
	_refresh_diagnostics()


func _release_capture() -> void:
	_pointer_captured = false
	GameSettings.set_pointer_locked(false)
	_update_capture_ui()
	_refresh_diagnostics()


func _update_capture_ui() -> void:
	_capture_banner.visible = not _pointer_captured


func _reset_gate_tests() -> void:
	_cum_yaw_deg = 0.0
	_max_abs_yaw_deg = 0.0
	_spin_passed = false
	_chord_passed = false
	_motion_events = 0
	_last_delta = Vector2.ZERO
	_refresh_diagnostics()


func _toggle_stress() -> void:
	_stress_active = not _stress_active
	for agent: Node3D in _stress_agents:
		agent.visible = _stress_active
	_btn_stress.text = "24 Zombies: %s [8/F8]" % ("ON" if _stress_active else "OFF")
	_refresh_diagnostics()


func _build_stress_pool() -> void:
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.35
	capsule.height = 1.75
	capsule.radial_segments = 12
	capsule.rings = 4

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.55, 0.16, 0.14)
	mat.roughness = 0.65

	_stress_angles.resize(STRESS_COUNT)
	_stress_radii.resize(STRESS_COUNT)
	_stress_speeds.resize(STRESS_COUNT)

	for i: int in STRESS_COUNT:
		var body := MeshInstance3D.new()
		body.name = "StressDummy_%02d" % i
		body.mesh = capsule
		body.material_override = mat
		body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		body.visible = false
		_stress_pool.add_child(body)
		_stress_agents.append(body)

		var ring_frac: float = float(i) / float(STRESS_COUNT)
		_stress_angles[i] = ring_frac * TAU
		_stress_radii[i] = 5.5 + float(i % 4) * 2.1
		_stress_speeds[i] = 0.45 + float(i % 3) * 0.22


func _apply_raw_mouse_delta(rel: Vector2) -> void:
	_last_delta = rel
	_motion_events += 1
	var yaw_step: float = -rel.x * GameSettings.mouse_sensitivity
	var pitch_step: float = -rel.y * GameSettings.mouse_sensitivity
	_yaw_rad += yaw_step
	_pitch_rad = clampf(_pitch_rad + pitch_step, deg_to_rad(-88.0), deg_to_rad(88.0))
	_cum_yaw_deg += rad_to_deg(yaw_step)
	_max_abs_yaw_deg = maxf(_max_abs_yaw_deg, absf(_cum_yaw_deg))
	if _max_abs_yaw_deg >= SPIN_PASS_DEGREES:
		_spin_passed = true
	_apply_look()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if not GameSettings.has_ios_mouse_lock():
			if mb.button_index == MOUSE_BUTTON_LEFT:
				_lmb_down = mb.pressed
				if mb.pressed and not _pointer_captured:
					_request_capture()
					get_viewport().set_input_as_handled()
			elif mb.button_index == MOUSE_BUTTON_RIGHT:
				_rmb_down = mb.pressed
			elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_wheel_dir = "UP"
				_wheel_timer = WHEEL_FLASH_SEC
			elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_wheel_dir = "DOWN"
				_wheel_timer = WHEEL_FLASH_SEC
		else:
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and not _pointer_captured:
				_request_capture()
				get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseMotion:
		if not GameSettings.has_ios_mouse_lock():
			var mm: InputEventMouseMotion = event
			if _pointer_captured:
				_apply_raw_mouse_delta(mm.relative)
			else:
				_last_delta = mm.relative
				_motion_events += 1
		return

	if event is InputEventKey:
		var ke: InputEventKey = event
		if not ke.pressed or ke.echo:
			return
		match ke.physical_keycode:
			KEY_ESCAPE:
				if _pointer_captured:
					_release_capture()
				else:
					_request_capture()
			KEY_TAB:
				if _pointer_captured:
					_release_capture()
				else:
					_request_capture()
			KEY_F1, KEY_1:
				GameSettings.set_scale_preset(0)
			KEY_F2, KEY_2:
				GameSettings.set_scale_preset(1)
			KEY_F3, KEY_3:
				GameSettings.set_scale_preset(2)
			KEY_F4, KEY_4:
				GameSettings.set_scale_preset(3)
			KEY_F5, KEY_5:
				GameSettings.set_scale_preset(4)
			KEY_F6, KEY_6:
				GameSettings.toggle_fps_cap()
			KEY_F7, KEY_7:
				GameSettings.toggle_scaling_mode()
			KEY_F8, KEY_8:
				_toggle_stress()
			KEY_F9, KEY_9:
				GameSettings.toggle_perf_overlay()


func _apply_look() -> void:
	_player_pivot.rotation.y = _yaw_rad
	_camera.rotation.x = _pitch_rad


func _process(delta: float) -> void:
	_elapsed += delta
	if _wheel_timer > 0.0:
		_wheel_timer -= delta
		if _wheel_timer <= 0.0:
			_wheel_dir = "-"

	if GameSettings.has_ios_mouse_lock():
		if _pointer_captured and not GameSettings.is_pointer_lock_requested():
			_pointer_captured = false
			_update_capture_ui()
		if _pointer_captured:
			var rel: Vector2 = GameSettings.consume_raw_mouse_delta()
			if rel != Vector2.ZERO:
				_apply_raw_mouse_delta(rel)
			var mask: int = GameSettings.get_raw_mouse_button_mask()
			_lmb_down = (mask & 1) != 0
			_rmb_down = (mask & 2) != 0
			var scroll_y: float = GameSettings.consume_raw_mouse_scroll_y()
			if scroll_y > 0.01:
				_wheel_dir = "UP"
				_wheel_timer = WHEEL_FLASH_SEC
			elif scroll_y < -0.01:
				_wheel_dir = "DOWN"
				_wheel_timer = WHEEL_FLASH_SEC

	_update_movement(delta)
	_update_props(delta)
	_update_stress_pool()

	# Check simultaneous Dolphin Dive chord (W + Shift + C)
	if Input.is_physical_key_pressed(KEY_W) and Input.is_physical_key_pressed(KEY_SHIFT) and Input.is_physical_key_pressed(KEY_C):
		_chord_passed = true

	_diag_accum += delta
	if _diag_accum >= 0.05:
		_diag_accum = 0.0
		_refresh_diagnostics()


func _update_movement(delta: float) -> void:
	var move_input := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W):
		move_input.y += 1.0
	if Input.is_physical_key_pressed(KEY_S):
		move_input.y -= 1.0
	if Input.is_physical_key_pressed(KEY_D):
		move_input.x += 1.0
	if Input.is_physical_key_pressed(KEY_A):
		move_input.x -= 1.0

	var forward: Vector3 = -_player_pivot.global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var right: Vector3 = _player_pivot.global_basis.x
	right.y = 0.0
	right = right.normalized()

	var wish_dir: Vector3 = (forward * move_input.y + right * move_input.x)
	if wish_dir.length_squared() > 0.0:
		wish_dir = wish_dir.normalized()

	var speed: float = SPRINT_SPEED if Input.is_physical_key_pressed(KEY_SHIFT) else WALK_SPEED
	var pos: Vector3 = _player_pivot.position + wish_dir * speed * delta
	pos.x = clampf(pos.x, -ARENA_HALF_BOUND, ARENA_HALF_BOUND)
	pos.z = clampf(pos.z, -ARENA_HALF_BOUND, ARENA_HALF_BOUND)

	var target_y: float = CROUCH_EYE_HEIGHT if (Input.is_physical_key_pressed(KEY_C) or Input.is_physical_key_pressed(KEY_CTRL)) else STANDING_EYE_HEIGHT
	if Input.is_physical_key_pressed(KEY_SPACE):
		target_y += 1.1
	pos.y = lerpf(pos.y, target_y, clampf(delta * 14.0, 0.0, 1.0))
	_player_pivot.position = pos


func _update_props(delta: float) -> void:
	var children: Array[Node] = _rotating_cubes.get_children()
	for i: int in children.size():
		var cube: Node3D = children[i] as Node3D
		if cube != null:
			var rate: float = 0.65 + float(i) * 0.2
			cube.rotate_y(rate * delta)
			cube.rotate_x(rate * 0.45 * delta)


func _update_stress_pool() -> void:
	if not _stress_active:
		return
	for i: int in STRESS_COUNT:
		var angle: float = _stress_angles[i] + _elapsed * _stress_speeds[i]
		var r: float = _stress_radii[i]
		var bob: float = absf(sin(_elapsed * 4.2 + float(i))) * 0.14
		_stress_agents[i].position = Vector3(cos(angle) * r, 0.875 + bob, sin(angle) * r)
		_stress_agents[i].rotation.y = -angle


func _key_badge(label: String, key: Key) -> String:
	var active: bool = Input.is_physical_key_pressed(key)
	var col: String = "#4ade80" if active else "#64748b"
	return "[color=%s][b][%s][/b][/color]" % [col, label]


func _refresh_diagnostics() -> void:
	var os_locked: bool = GameSettings.is_pointer_locked()
	var cap_badge: String
	if _pointer_captured:
		if os_locked:
			cap_badge = "[color=#4ade80]LOCKED (OS=YES)[/color]"
		else:
			cap_badge = "[color=#38bdf8]REQUESTED (OS=PENDING)[/color]"
	else:
		cap_badge = "[color=#facc15]UNLOCKED (Click / Tab)[/color]"

	var plugin_line: String
	if GameSettings.has_ios_mouse_lock():
		var mouse_badge: String = "[color=#4ade80]CONNECTED[/color]" if GameSettings.is_external_mouse_connected() else "[color=#f87171]NONE[/color]"
		plugin_line = "Plugin: [color=#4ade80]GCMouseLock[/color]  |  GCMouse: %s" % mouse_badge
	else:
		plugin_line = "Plugin: Native Desktop (%s)" % OS.get_name()

	var spin_badge: String = "[color=#4ade80][PASS][/color]" if _spin_passed else "[color=#94a3b8][PENDING][/color]"
	var chord_badge: String = "[color=#4ade80][PASS][/color]" if _chord_passed else "[color=#94a3b8][PENDING][/color]"
	var lmb_col: String = "#4ade80" if _lmb_down else "#64748b"
	var rmb_col: String = "#4ade80" if _rmb_down else "#64748b"

	var lines: PackedStringArray = PackedStringArray()
	lines.append("[b][color=#ff9f43]PHASE 0B HARDWARE GATE (%s)[/color][/b]" % OS.get_name())
	lines.append(plugin_line)
	lines.append("Mouse Mode: %s  (events: %d)" % [cap_badge, _motion_events])
	lines.append("Raw Delta: (%.1f, %.1f)  |  Buttons: [color=%s]LMB[/color] [color=%s]RMB[/color] Whl:%s" % [
		_last_delta.x, _last_delta.y, lmb_col, rmb_col, _wheel_dir
	])
	lines.append("Gate 1 (>720° Spin): %s  max %.0f° (cur %.0f°)" % [spin_badge, _max_abs_yaw_deg, _cum_yaw_deg])
	lines.append("Gate 2 (W+Shift+C Chord): %s" % chord_badge)
	lines.append("Keys: %s %s %s %s  %s %s %s %s" % [
		_key_badge("W", KEY_W),
		_key_badge("A", KEY_A),
		_key_badge("S", KEY_S),
		_key_badge("D", KEY_D),
		_key_badge("SHIFT", KEY_SHIFT),
		_key_badge("CTRL", KEY_CTRL),
		_key_badge("C", KEY_C),
		_key_badge("SPACE", KEY_SPACE),
	])
	lines.append("      %s %s %s %s %s" % [
		_key_badge("R", KEY_R),
		_key_badge("F", KEY_F),
		_key_badge("V", KEY_V),
		_key_badge("G", KEY_G),
		_key_badge("ESC", KEY_ESCAPE),
	])
	lines.append("Preset: [b]%s — %s[/b]  |  Cap: %d FPS  |  Stress: %s" % [
		GameSettings.get_scaling_mode_label(),
		GameSettings.get_scale_preset_label(),
		GameSettings.max_fps,
		"24 ON" if _stress_active else "OFF",
	])
	_diag_label.text = "\n".join(lines)
