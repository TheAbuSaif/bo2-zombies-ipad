class_name PauseMenu
extends CanvasLayer
## Mode-agnostic in-game pause & settings overlay (120/60 FPS, FSR scale, FOV,
## sensitivity, ADS toggle, PerfOverlay toggle, 5-bus audio mixer sliders,
## Restart Match, and Return to Start Screen).

signal resume_requested()
signal restart_requested()
signal main_menu_requested()

@onready var _fps_btn: Button = $Center/Panel/Scroll/VBox/DisplayRow/FpsBtn
@onready var _mode_btn: Button = $Center/Panel/Scroll/VBox/DisplayRow/ModeBtn
@onready var _scale_btn: Button = $Center/Panel/Scroll/VBox/ScaleBtn
@onready var _perf_btn: Button = $Center/Panel/Scroll/VBox/PerfBtn
@onready var _fov_label: Label = $Center/Panel/Scroll/VBox/FovLabel
@onready var _fov_slider: HSlider = $Center/Panel/Scroll/VBox/FovSlider
@onready var _sens_label: Label = $Center/Panel/Scroll/VBox/SensLabel
@onready var _sens_slider: HSlider = $Center/Panel/Scroll/VBox/SensSlider
@onready var _ads_toggle_btn: Button = $Center/Panel/Scroll/VBox/AdsToggleBtn

@onready var _master_label: Label = $Center/Panel/Scroll/VBox/AudioGrid/MasterLabel
@onready var _master_slider: HSlider = $Center/Panel/Scroll/VBox/AudioGrid/MasterSlider
@onready var _sfx_label: Label = $Center/Panel/Scroll/VBox/AudioGrid/SfxLabel
@onready var _sfx_slider: HSlider = $Center/Panel/Scroll/VBox/AudioGrid/SfxSlider
@onready var _music_label: Label = $Center/Panel/Scroll/VBox/AudioGrid/MusicLabel
@onready var _music_slider: HSlider = $Center/Panel/Scroll/VBox/AudioGrid/MusicSlider
@onready var _amb_label: Label = $Center/Panel/Scroll/VBox/AudioGrid/AmbLabel
@onready var _amb_slider: HSlider = $Center/Panel/Scroll/VBox/AudioGrid/AmbSlider
@onready var _ui_label: Label = $Center/Panel/Scroll/VBox/AudioGrid/UiLabel
@onready var _ui_slider: HSlider = $Center/Panel/Scroll/VBox/AudioGrid/UiSlider

@onready var _resume_btn: Button = $Center/Panel/Scroll/VBox/ActionRow/ResumeBtn
@onready var _restart_btn: Button = $Center/Panel/Scroll/VBox/ActionRow/RestartBtn
@onready var _menu_btn: Button = $Center/Panel/Scroll/VBox/ActionRow/MainMenuBtn

var _scale_index: int = 1
var _suppress_audio_callbacks: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

	_fps_btn.pressed.connect(_on_fps_pressed)
	_mode_btn.pressed.connect(_on_mode_pressed)
	_scale_btn.pressed.connect(_on_scale_pressed)
	_perf_btn.pressed.connect(_on_perf_pressed)
	_fov_slider.value_changed.connect(_on_fov_changed)
	_sens_slider.value_changed.connect(_on_sens_changed)
	_ads_toggle_btn.pressed.connect(_on_ads_toggle_pressed)

	_master_slider.value_changed.connect(_on_master_vol_changed)
	_sfx_slider.value_changed.connect(_on_sfx_vol_changed)
	_music_slider.value_changed.connect(_on_music_vol_changed)
	_amb_slider.value_changed.connect(_on_amb_vol_changed)
	_ui_slider.value_changed.connect(_on_ui_vol_changed)

	_resume_btn.pressed.connect(func() -> void:
		AudioManager.play_ui(&"ui_click", -6.0)
		resume_requested.emit()
	)
	_restart_btn.pressed.connect(func() -> void:
		AudioManager.play_ui(&"ui_click", -6.0)
		close_menu()
		restart_requested.emit()
	)
	_menu_btn.pressed.connect(func() -> void:
		AudioManager.play_ui(&"ui_click", -6.0)
		close_menu()
		main_menu_requested.emit()
	)

	_sync_from_settings()


func open_menu() -> void:
	_sync_from_settings()
	visible = true
	get_tree().paused = true


func close_menu() -> void:
	visible = false
	get_tree().paused = false


func _sync_from_settings() -> void:
	_suppress_audio_callbacks = true
	_fps_btn.text = "FPS Cap: %d Hz" % GameSettings.max_fps
	_mode_btn.text = "Upscaler: %s" % GameSettings.get_scaling_mode_label()
	_scale_btn.text = "3D Scale: %s" % GameSettings.get_scale_preset_label()
	_perf_btn.text = "Perf Overlay: %s" % ("ON" if GameSettings.show_perf_overlay else "OFF")
	_fov_slider.set_value_no_signal(GameSettings.fov)
	_fov_label.text = "Field of View: %d°" % int(round(GameSettings.fov))
	var sens_ui: float = GameSettings.mouse_sensitivity / 0.0022
	_sens_slider.set_value_no_signal(sens_ui)
	_sens_label.text = "Mouse Sensitivity: %.2fx" % sens_ui
	_ads_toggle_btn.text = "ADS Mode: %s" % ("Toggle" if GameSettings.ads_toggle else "Hold")

	_master_slider.set_value_no_signal(GameSettings.master_volume * 100.0)
	_master_label.text = "Master: %d%%" % int(round(GameSettings.master_volume * 100.0))
	_sfx_slider.set_value_no_signal(GameSettings.sfx_volume * 100.0)
	_sfx_label.text = "SFX: %d%%" % int(round(GameSettings.sfx_volume * 100.0))
	_music_slider.set_value_no_signal(GameSettings.music_volume * 100.0)
	_music_label.text = "Music: %d%%" % int(round(GameSettings.music_volume * 100.0))
	_amb_slider.set_value_no_signal(GameSettings.ambience_volume * 100.0)
	_amb_label.text = "Ambience: %d%%" % int(round(GameSettings.ambience_volume * 100.0))
	_ui_slider.set_value_no_signal(GameSettings.ui_volume * 100.0)
	_ui_label.text = "UI: %d%%" % int(round(GameSettings.ui_volume * 100.0))

	for i: int in GameSettings.SCALE_PRESETS.size():
		if is_equal_approx(float(GameSettings.SCALE_PRESETS[i]["scale"]), GameSettings.scaling_3d_scale):
			_scale_index = i
			break
	_suppress_audio_callbacks = false


func _on_fps_pressed() -> void:
	AudioManager.play_ui(&"ui_click", -7.0)
	GameSettings.toggle_fps_cap()
	_sync_from_settings()


func _on_mode_pressed() -> void:
	AudioManager.play_ui(&"ui_click", -7.0)
	GameSettings.toggle_scaling_mode()
	_sync_from_settings()


func _on_scale_pressed() -> void:
	AudioManager.play_ui(&"ui_click", -7.0)
	_scale_index = (_scale_index + 1) % GameSettings.SCALE_PRESETS.size()
	GameSettings.set_scale_preset(_scale_index)
	_sync_from_settings()


func _on_perf_pressed() -> void:
	AudioManager.play_ui(&"ui_click", -7.0)
	GameSettings.toggle_perf_overlay()
	_sync_from_settings()


func _on_fov_changed(value: float) -> void:
	GameSettings.fov = value
	GameSettings.apply_all()
	GameSettings.save_settings()
	_fov_label.text = "Field of View: %d°" % int(round(value))


func _on_sens_changed(value: float) -> void:
	GameSettings.mouse_sensitivity = value * 0.0022
	GameSettings.save_settings()
	_sens_label.text = "Mouse Sensitivity: %.2fx" % value


func _on_ads_toggle_pressed() -> void:
	AudioManager.play_ui(&"ui_click", -7.0)
	GameSettings.ads_toggle = not GameSettings.ads_toggle
	GameSettings.save_settings()
	_sync_from_settings()


func _on_master_vol_changed(value: float) -> void:
	if _suppress_audio_callbacks:
		return
	GameSettings.master_volume = value / 100.0
	GameSettings.apply_audio_volumes()
	GameSettings.save_settings()
	_master_label.text = "Master: %d%%" % int(round(value))


func _on_sfx_vol_changed(value: float) -> void:
	if _suppress_audio_callbacks:
		return
	GameSettings.sfx_volume = value / 100.0
	GameSettings.apply_audio_volumes()
	GameSettings.save_settings()
	_sfx_label.text = "SFX: %d%%" % int(round(value))


func _on_music_vol_changed(value: float) -> void:
	if _suppress_audio_callbacks:
		return
	GameSettings.music_volume = value / 100.0
	GameSettings.apply_audio_volumes()
	GameSettings.save_settings()
	_music_label.text = "Music: %d%%" % int(round(value))


func _on_amb_vol_changed(value: float) -> void:
	if _suppress_audio_callbacks:
		return
	GameSettings.ambience_volume = value / 100.0
	GameSettings.apply_audio_volumes()
	GameSettings.save_settings()
	_amb_label.text = "Ambience: %d%%" % int(round(value))


func _on_ui_vol_changed(value: float) -> void:
	if _suppress_audio_callbacks:
		return
	GameSettings.ui_volume = value / 100.0
	GameSettings.apply_audio_volumes()
	GameSettings.save_settings()
	_ui_label.text = "UI: %d%%" % int(round(value))
