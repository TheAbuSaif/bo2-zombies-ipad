extends Node
## Persists and applies runtime performance, display, FOV, audio bus volumes,
## and mouse settings, and registers default BO2 Keyboard & Mouse InputMap actions.
## Must never reference res://modes/.

signal settings_changed()

const SETTINGS_PATH: String = "user://settings.cfg"

## iPad Pro M1 (8 GB unified RAM) SideStore memory budget targets (MB).
const RAM_TARGET_MB: float = 1536.0
const RAM_HARD_CEILING_MB: float = 2560.0

## AMD FSR 1.0 / 3D resolution scale presets (2D HUD always renders native Retina).
const SCALE_PRESETS: Array[Dictionary] = [
	{"label": "Native 100%", "scale": 1.00},
	{"label": "Ultra Quality 77%", "scale": 0.77},
	{"label": "Quality 67%", "scale": 0.67},
	{"label": "Balanced 59%", "scale": 0.59},
	{"label": "Performance 50%", "scale": 0.50},
]

const MIN_FOV: float = 65.0
const MAX_FOV: float = 105.0

var max_fps: int = 120
var scaling_3d_mode: Viewport.Scaling3DMode = Viewport.SCALING_3D_MODE_FSR
var scaling_3d_scale: float = 0.77
var fsr_sharpness: float = 0.2
var fov: float = 90.0
var mouse_sensitivity: float = 0.0022
var ads_sensitivity_multiplier: float = 0.65
var ads_toggle: bool = false
var show_perf_overlay: bool = true

## Audio mixer volumes (linear 0.0..1.0) wired to default_bus_layout.tres buses.
var master_volume: float = 1.0
var sfx_volume: float = 0.90
var music_volume: float = 0.80
var ambience_volume: float = 0.78
var ui_volume: float = 0.85

var _ios_mouse_lock: Object = null


func _ready() -> void:
	if ClassDB.class_exists(&"GCMouseLock"):
		_ios_mouse_lock = ClassDB.instantiate(&"GCMouseLock")
	_ensure_default_input_map()
	load_settings()
	apply_all()


func _exit_tree() -> void:
	if _ios_mouse_lock != null and is_instance_valid(_ios_mouse_lock):
		_ios_mouse_lock.free()
		_ios_mouse_lock = null


func has_ios_mouse_lock() -> bool:
	return _ios_mouse_lock != null and is_instance_valid(_ios_mouse_lock)


func set_pointer_locked(locked: bool) -> void:
	if has_ios_mouse_lock():
		_ios_mouse_lock.call(&"set_pointer_locked", locked)
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if locked else Input.MOUSE_MODE_VISIBLE


func reassert_pointer_lock() -> void:
	if has_ios_mouse_lock():
		_ios_mouse_lock.call(&"reassert_pointer_lock")


func is_pointer_locked() -> bool:
	if has_ios_mouse_lock():
		return bool(_ios_mouse_lock.call(&"is_pointer_locked"))
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func is_pointer_lock_requested() -> bool:
	if has_ios_mouse_lock():
		return bool(_ios_mouse_lock.call(&"is_pointer_lock_requested"))
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func is_external_mouse_connected() -> bool:
	if has_ios_mouse_lock():
		return bool(_ios_mouse_lock.call(&"is_mouse_connected"))
	return true


func is_window_fullscreen() -> bool:
	if has_ios_mouse_lock() and _ios_mouse_lock.has_method(&"is_window_fullscreen"):
		return bool(_ios_mouse_lock.call(&"is_window_fullscreen"))
	return true


func get_lock_diagnostics() -> String:
	if has_ios_mouse_lock() and _ios_mouse_lock.has_method(&"get_lock_diagnostics"):
		return String(_ios_mouse_lock.call(&"get_lock_diagnostics"))
	return ""


func consume_raw_mouse_delta() -> Vector2:
	if has_ios_mouse_lock():
		return _ios_mouse_lock.call(&"consume_delta")
	return Vector2.ZERO


func get_raw_mouse_button_mask() -> int:
	if has_ios_mouse_lock():
		return int(_ios_mouse_lock.call(&"get_button_mask"))
	return 0


func consume_raw_mouse_scroll_y() -> float:
	if has_ios_mouse_lock():
		return float(_ios_mouse_lock.call(&"consume_scroll_y"))
	return 0.0


func apply_audio_volumes() -> void:
	master_volume = clampf(master_volume, 0.0, 1.0)
	sfx_volume = clampf(sfx_volume, 0.0, 1.0)
	music_volume = clampf(music_volume, 0.0, 1.0)
	ambience_volume = clampf(ambience_volume, 0.0, 1.0)
	ui_volume = clampf(ui_volume, 0.0, 1.0)
	_apply_bus_volume(&"Master", master_volume)
	_apply_bus_volume(&"SFX", sfx_volume)
	_apply_bus_volume(&"Music", music_volume)
	_apply_bus_volume(&"Ambience", ambience_volume)
	_apply_bus_volume(&"UI", ui_volume)


func _apply_bus_volume(bus_name: StringName, linear_val: float) -> void:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	var muted: bool = linear_val <= 0.005
	AudioServer.set_bus_mute(idx, muted)
	if not muted:
		AudioServer.set_bus_volume_db(idx, linear_to_db(linear_val))


func apply_all() -> void:
	if max_fps != 60 and max_fps != 120:
		max_fps = 120
	Engine.max_fps = max_fps
	fov = clampf(fov, MIN_FOV, MAX_FOV)
	scaling_3d_scale = clampf(scaling_3d_scale, 0.50, 1.00)
	fsr_sharpness = clampf(fsr_sharpness, 0.0, 2.0)

	if has_ios_mouse_lock():
		_ios_mouse_lock.call(&"set_preferred_fps", max_fps)

	var vp: Viewport = get_viewport()
	if vp != null:
		vp.scaling_3d_mode = scaling_3d_mode
		vp.scaling_3d_scale = scaling_3d_scale
		vp.fsr_sharpness = fsr_sharpness

	apply_audio_volumes()
	settings_changed.emit()


func set_scale_preset(index: int) -> void:
	if index < 0 or index >= SCALE_PRESETS.size():
		return
	scaling_3d_scale = float(SCALE_PRESETS[index]["scale"])
	apply_all()
	save_settings()


func set_fps_cap(fps: int) -> void:
	max_fps = 60 if fps <= 60 else 120
	apply_all()
	save_settings()


func toggle_fps_cap() -> void:
	set_fps_cap(60 if max_fps == 120 else 120)


func toggle_scaling_mode() -> void:
	if scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR:
		scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	else:
		scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
	apply_all()
	save_settings()


func toggle_perf_overlay() -> void:
	show_perf_overlay = not show_perf_overlay
	apply_all()
	save_settings()


func get_scaling_mode_label() -> String:
	return "FSR 1.0" if scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR else "Bilinear"


func get_scale_preset_label() -> String:
	for preset: Dictionary in SCALE_PRESETS:
		if is_equal_approx(float(preset["scale"]), scaling_3d_scale):
			return String(preset["label"])
	return "Custom %d%%" % int(round(scaling_3d_scale * 100.0))


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("display", "max_fps", max_fps)
	cfg.set_value("display", "scaling_3d_mode", int(scaling_3d_mode))
	cfg.set_value("display", "scaling_3d_scale", scaling_3d_scale)
	cfg.set_value("display", "fsr_sharpness", fsr_sharpness)
	cfg.set_value("display", "fov", fov)
	cfg.set_value("display", "show_perf_overlay", show_perf_overlay)
	cfg.set_value("input", "mouse_sensitivity", mouse_sensitivity)
	cfg.set_value("input", "ads_sensitivity_multiplier", ads_sensitivity_multiplier)
	cfg.set_value("input", "ads_toggle", ads_toggle)
	cfg.set_value("audio", "master_volume", master_volume)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("audio", "music_volume", music_volume)
	cfg.set_value("audio", "ambience_volume", ambience_volume)
	cfg.set_value("audio", "ui_volume", ui_volume)
	var err: Error = cfg.save(SETTINGS_PATH)
	if err != OK:
		push_warning("GameSettings: Failed to save %s (error %d)" % [SETTINGS_PATH, err])


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	max_fps = int(cfg.get_value("display", "max_fps", max_fps))
	var saved_mode: int = int(cfg.get_value("display", "scaling_3d_mode", int(scaling_3d_mode)))
	if saved_mode == int(Viewport.SCALING_3D_MODE_FSR):
		scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
	else:
		scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	scaling_3d_scale = float(cfg.get_value("display", "scaling_3d_scale", scaling_3d_scale))
	fsr_sharpness = float(cfg.get_value("display", "fsr_sharpness", fsr_sharpness))
	fov = float(cfg.get_value("display", "fov", fov))
	show_perf_overlay = bool(cfg.get_value("display", "show_perf_overlay", show_perf_overlay))
	mouse_sensitivity = float(cfg.get_value("input", "mouse_sensitivity", mouse_sensitivity))
	ads_sensitivity_multiplier = float(cfg.get_value("input", "ads_sensitivity_multiplier", ads_sensitivity_multiplier))
	ads_toggle = bool(cfg.get_value("input", "ads_toggle", ads_toggle))
	master_volume = float(cfg.get_value("audio", "master_volume", master_volume))
	sfx_volume = float(cfg.get_value("audio", "sfx_volume", sfx_volume))
	music_volume = float(cfg.get_value("audio", "music_volume", music_volume))
	ambience_volume = float(cfg.get_value("audio", "ambience_volume", ambience_volume))
	ui_volume = float(cfg.get_value("audio", "ui_volume", ui_volume))


func _ensure_default_input_map() -> void:
	_register_key_action(&"move_forward", [KEY_W])
	_register_key_action(&"move_back", [KEY_S])
	_register_key_action(&"move_left", [KEY_A])
	_register_key_action(&"move_right", [KEY_D])
	_register_key_action(&"sprint", [KEY_SHIFT])
	_register_key_action(&"crouch_prone", [KEY_C, KEY_CTRL])
	_register_key_action(&"jump", [KEY_SPACE])
	_register_key_action(&"reload", [KEY_R])
	_register_key_action(&"interact", [KEY_F])
	_register_key_action(&"melee", [KEY_V, KEY_E])
	_register_key_action(&"throw_frag", [KEY_G])
	_register_key_action(&"weapon_slot_1", [KEY_1])
	_register_key_action(&"weapon_slot_2", [KEY_2])
	_register_key_action(&"pause", [KEY_ESCAPE])
	_register_mouse_button_action(&"fire", [MOUSE_BUTTON_LEFT])
	_register_mouse_button_action(&"ads", [MOUSE_BUTTON_RIGHT])
	_register_mouse_button_action(&"weapon_next", [MOUSE_BUTTON_WHEEL_UP])
	_register_mouse_button_action(&"weapon_prev", [MOUSE_BUTTON_WHEEL_DOWN])


func _register_key_action(action: StringName, keycodes: Array[Key]) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	if not InputMap.action_get_events(action).is_empty():
		return
	for code: Key in keycodes:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		InputMap.action_add_event(action, ev)


func _register_mouse_button_action(action: StringName, buttons: Array[MouseButton]) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	if not InputMap.action_get_events(action).is_empty():
		return
	for btn: MouseButton in buttons:
		var ev := InputEventMouseButton.new()
		ev.button_index = btn
		InputMap.action_add_event(action, ev)
