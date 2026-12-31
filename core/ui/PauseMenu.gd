class_name PauseMenu
extends CanvasLayer
## Mode-agnostic Pause & Graphics/Input Settings overlay wired directly to GameSettings.

signal resume_requested()
signal restart_requested()

@onready var _resume_btn: Button = $Center/Panel/VBox/ButtonsRow/ResumeBtn
@onready var _restart_btn: Button = $Center/Panel/VBox/ButtonsRow/RestartBtn
@onready var _fps_btn: Button = $Center/Panel/VBox/FpsRow/FpsBtn
@onready var _upscaler_btn: Button = $Center/Panel/VBox/UpscalerRow/UpscalerBtn
@onready var _scale_opt: OptionButton = $Center/Panel/VBox/ScaleRow/ScaleOpt
@onready var _fov_slider: HSlider = $Center/Panel/VBox/FovRow/FovSlider
@onready var _fov_val: Label = $Center/Panel/VBox/FovRow/FovVal
@onready var _sens_slider: HSlider = $Center/Panel/VBox/SensRow/SensSlider
@onready var _sens_val: Label = $Center/Panel/VBox/SensRow/SensVal
@onready var _ads_sens_slider: HSlider = $Center/Panel/VBox/AdsSensRow/AdsSensSlider
@onready var _ads_sens_val: Label = $Center/Panel/VBox/AdsSensRow/AdsSensVal
@onready var _ads_toggle_chk: CheckButton = $Center/Panel/VBox/AdsToggleChk
@onready var _perf_chk: CheckButton = $Center/Panel/VBox/PerfOverlayChk


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

	_scale_opt.clear()
	for preset: Dictionary in GameSettings.SCALE_PRESETS:
		_scale_opt.add_item(String(preset["label"]))

	_resume_btn.pressed.connect(func() -> void: resume_requested.emit())
	_restart_btn.pressed.connect(func() -> void: restart_requested.emit())
	_fps_btn.pressed.connect(_on_fps_toggle)
	_upscaler_btn.pressed.connect(_on_upscaler_toggle)
	_scale_opt.item_selected.connect(_on_scale_selected)
	_fov_slider.value_changed.connect(_on_fov_changed)
	_sens_slider.value_changed.connect(_on_sens_changed)
	_ads_sens_slider.value_changed.connect(_on_ads_sens_changed)
	_ads_toggle_chk.toggled.connect(_on_ads_toggle_changed)
	_perf_chk.toggled.connect(_on_perf_overlay_changed)

	_sync_from_settings()


func open_menu() -> void:
	_sync_from_settings()
	visible = true
	get_tree().paused = true
	GameSettings.set_pointer_locked(false)


func close_menu() -> void:
	visible = false
	get_tree().paused = false
	GameSettings.save_settings()


func _sync_from_settings() -> void:
	_fps_btn.text = "%d FPS" % GameSettings.max_fps
	_upscaler_btn.text = GameSettings.get_scaling_mode_label()

	var selected_idx: int = 1
	for i: int in GameSettings.SCALE_PRESETS.size():
		if is_equal_approx(float(GameSettings.SCALE_PRESETS[i]["scale"]), GameSettings.scaling_3d_scale):
			selected_idx = i
			break
	_scale_opt.selected = selected_idx

	_fov_slider.set_value_no_signal(GameSettings.fov)
	_fov_val.text = "%d°" % int(round(GameSettings.fov))

	_sens_slider.set_value_no_signal(GameSettings.mouse_sensitivity)
	_sens_val.text = "%.4f" % GameSettings.mouse_sensitivity

	_ads_sens_slider.set_value_no_signal(GameSettings.ads_sensitivity_multiplier)
	_ads_sens_val.text = "%.2fx" % GameSettings.ads_sensitivity_multiplier

	_ads_toggle_chk.set_pressed_no_signal(GameSettings.ads_toggle)
	_perf_chk.set_pressed_no_signal(GameSettings.show_perf_overlay)


func _on_fps_toggle() -> void:
	GameSettings.toggle_fps_cap()
	_sync_from_settings()


func _on_upscaler_toggle() -> void:
	GameSettings.toggle_scaling_mode()
	_sync_from_settings()


func _on_scale_selected(idx: int) -> void:
	GameSettings.set_scale_preset(idx)
	_sync_from_settings()


func _on_fov_changed(val: float) -> void:
	GameSettings.fov = val
	GameSettings.apply_all()
	_fov_val.text = "%d°" % int(round(val))


func _on_sens_changed(val: float) -> void:
	GameSettings.mouse_sensitivity = val
	_sens_val.text = "%.4f" % val


func _on_ads_sens_changed(val: float) -> void:
	GameSettings.ads_sensitivity_multiplier = val
	_ads_sens_val.text = "%.2fx" % val


func _on_ads_toggle_changed(enabled: bool) -> void:
	GameSettings.ads_toggle = enabled


func _on_perf_overlay_changed(enabled: bool) -> void:
	GameSettings.show_perf_overlay = enabled
	GameSettings.apply_all()
