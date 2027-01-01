class_name BaseHUD
extends CanvasLayer
## Mode-agnostic native-Retina 2D FPS HUD:
## dynamic hipfire crosshair, ADS fade, white/red hitmarkers, BO2 damage vignette,
## ammo/weapon readout, stance badge, [F] interact prompt, and mouse capture banner.

signal capture_requested()

@onready var _crosshair: Control = $Crosshair
@onready var _ch_top: ColorRect = $Crosshair/Top
@onready var _ch_bottom: ColorRect = $Crosshair/Bottom
@onready var _ch_left: ColorRect = $Crosshair/Left
@onready var _ch_right: ColorRect = $Crosshair/Right
@onready var _hitmarker: Control = $Crosshair/Hitmarker
@onready var _hm_lines: Array[ColorRect] = [
	$Crosshair/Hitmarker/LineA,
	$Crosshair/Hitmarker/LineB,
	$Crosshair/Hitmarker/LineC,
	$Crosshair/Hitmarker/LineD,
]

@onready var _damage_vignette: ColorRect = $DamageVignette
@onready var _interact_label: Label = $InteractLabel
@onready var _weapon_label: Label = $AmmoPanel/VBox/WeaponLabel
@onready var _ammo_label: Label = $AmmoPanel/VBox/AmmoLabel
@onready var _stance_label: Label = $AmmoPanel/VBox/StanceLabel
@onready var _frag_label: Label = $AmmoPanel/VBox/FragLabel
@onready var _reload_bar: ProgressBar = $AmmoPanel/VBox/ReloadBar
@onready var _frag_cook_bar: ProgressBar = $FragCookBar
@onready var _capture_prompt: PanelContainer = $CapturePrompt
@onready var _capture_btn: Button = $CapturePrompt/VBox/CaptureBtn

var _player: FPSController = null
var _hitmarker_timer: float = 0.0
var _damage_flash: float = 0.0
var _cur_hp: float = 100.0
var _max_hp: float = 100.0
var _ads_alpha: float = 0.0
var _mag: int = 0
var _reserve: int = 0
var _is_regenerating: bool = false
var _heartbeat_timer: float = 0.0


func _ready() -> void:
	_interact_label.text = ""
	_reload_bar.visible = false
	_frag_cook_bar.visible = false
	_hitmarker.visible = false
	_damage_vignette.modulate.a = 0.0
	_capture_btn.pressed.connect(func() -> void: capture_requested.emit())

	EventBus.weapon_swapped.connect(_on_weapon_swapped)
	EventBus.weapon_fired.connect(_on_ammo_changed)
	EventBus.weapon_reloaded.connect(_on_ammo_changed)
	EventBus.weapon_ads_changed.connect(_on_ads_changed)
	EventBus.weapon_reload_state_changed.connect(_on_reload_state_changed)
	EventBus.hit_confirmed.connect(_on_hit_confirmed)
	EventBus.interact_prompt_changed.connect(_on_interact_prompt_changed)
	EventBus.player_health_changed.connect(_on_player_health_changed)
	EventBus.player_damaged.connect(_on_player_damaged)
	EventBus.player_stance_changed.connect(_on_stance_changed)
	EventBus.player_regen_started.connect(_on_player_regen_started)
	EventBus.player_regen_completed.connect(_on_player_regen_completed)
	EventBus.player_frags_changed.connect(_on_player_frags_changed)
	EventBus.frag_cook_changed.connect(_on_frag_cook_changed)


func _exit_tree() -> void:
	if EventBus.weapon_swapped.is_connected(_on_weapon_swapped):
		EventBus.weapon_swapped.disconnect(_on_weapon_swapped)
	if EventBus.weapon_fired.is_connected(_on_ammo_changed):
		EventBus.weapon_fired.disconnect(_on_ammo_changed)
	if EventBus.weapon_reloaded.is_connected(_on_ammo_changed):
		EventBus.weapon_reloaded.disconnect(_on_ammo_changed)
	if EventBus.weapon_ads_changed.is_connected(_on_ads_changed):
		EventBus.weapon_ads_changed.disconnect(_on_ads_changed)
	if EventBus.weapon_reload_state_changed.is_connected(_on_reload_state_changed):
		EventBus.weapon_reload_state_changed.disconnect(_on_reload_state_changed)
	if EventBus.hit_confirmed.is_connected(_on_hit_confirmed):
		EventBus.hit_confirmed.disconnect(_on_hit_confirmed)
	if EventBus.interact_prompt_changed.is_connected(_on_interact_prompt_changed):
		EventBus.interact_prompt_changed.disconnect(_on_interact_prompt_changed)
	if EventBus.player_health_changed.is_connected(_on_player_health_changed):
		EventBus.player_health_changed.disconnect(_on_player_health_changed)
	if EventBus.player_damaged.is_connected(_on_player_damaged):
		EventBus.player_damaged.disconnect(_on_player_damaged)
	if EventBus.player_stance_changed.is_connected(_on_stance_changed):
		EventBus.player_stance_changed.disconnect(_on_stance_changed)
	if EventBus.player_regen_started.is_connected(_on_player_regen_started):
		EventBus.player_regen_started.disconnect(_on_player_regen_started)
	if EventBus.player_regen_completed.is_connected(_on_player_regen_completed):
		EventBus.player_regen_completed.disconnect(_on_player_regen_completed)
	if EventBus.player_frags_changed.is_connected(_on_player_frags_changed):
		EventBus.player_frags_changed.disconnect(_on_player_frags_changed)
	if EventBus.frag_cook_changed.is_connected(_on_frag_cook_changed):
		EventBus.frag_cook_changed.disconnect(_on_frag_cook_changed)


func bind_player(player: FPSController) -> void:
	_player = player


func set_capture_prompt_visible(show_prompt: bool) -> void:
	if not show_prompt and _capture_btn != null:
		_capture_btn.release_focus()
	_capture_prompt.visible = show_prompt


func _process(delta: float) -> void:
	# Crosshair spread & ADS fade.
	if _player != null:
		var spread: float = _player.get_crosshair_spread_px()
		_ch_top.position = Vector2(-1.0, -spread - 9.0)
		_ch_bottom.position = Vector2(-1.0, spread)
		_ch_left.position = Vector2(-spread - 9.0, -1.0)
		_ch_right.position = Vector2(spread, -1.0)
	var ch_alpha: float = clampf(1.0 - _ads_alpha * 1.15, 0.0, 1.0)
	_ch_top.modulate.a = ch_alpha
	_ch_bottom.modulate.a = ch_alpha
	_ch_left.modulate.a = ch_alpha
	_ch_right.modulate.a = ch_alpha

	# Hitmarker decay.
	if _hitmarker_timer > 0.0:
		_hitmarker_timer = maxf(_hitmarker_timer - delta, 0.0)
		_hitmarker.visible = _hitmarker_timer > 0.0
		_hitmarker.modulate.a = clampf(_hitmarker_timer / 0.14, 0.0, 1.0)

	# BO2 low-health + hit-flash crimson vignette.
	_damage_flash = maxf(_damage_flash - delta * 2.4, 0.0)
	var hp_ratio: float = _cur_hp / maxf(_max_hp, 1.0)
	var low_hp_alpha: float = clampf((0.68 - hp_ratio) * 1.1, 0.0, 0.58)
	var vig_alpha: float = clampf(maxf(low_hp_alpha, _damage_flash * 0.55), 0.0, 0.68)
	_damage_vignette.modulate.a = vig_alpha

	# Low-health heartbeat audio cue (pauses once regeneration begins).
	if _cur_hp > 0.0 and hp_ratio < 0.55 and not _is_regenerating:
		_heartbeat_timer -= delta
		if _heartbeat_timer <= 0.0:
			var t: float = clampf(hp_ratio / 0.55, 0.0, 1.0)
			AudioManager.play_2d(&"health_heartbeat", lerpf(-5.0, -13.0, t), 1.0)
			_heartbeat_timer = lerpf(0.62, 1.05, t)
	else:
		_heartbeat_timer = 0.0


func _on_weapon_swapped(_weapon_id: StringName, display_name: String) -> void:
	_weapon_label.text = display_name


func _on_ammo_changed(_weapon_id: StringName, ammo_in_mag: int, ammo_reserve: int) -> void:
	_mag = ammo_in_mag
	_reserve = ammo_reserve
	_ammo_label.text = "%d / %d" % [_mag, _reserve]
	if _mag <= 2:
		_ammo_label.modulate = Color(1.0, 0.38, 0.32, 1.0)
	else:
		_ammo_label.modulate = Color(0.96, 0.96, 0.96, 1.0)


func _on_ads_changed(_is_ads: bool, ads_alpha: float) -> void:
	_ads_alpha = ads_alpha


func _on_reload_state_changed(is_reloading: bool, progress: float) -> void:
	_reload_bar.visible = is_reloading
	_reload_bar.value = progress * 100.0


func _on_hit_confirmed(is_headshot: bool, is_kill: bool, _damage: float) -> void:
	_hitmarker_timer = 0.14
	_hitmarker.visible = true
	var col: Color = Color(1.0, 0.22, 0.22, 1.0) if (is_kill or is_headshot) else Color(1.0, 1.0, 1.0, 0.95)
	for line: ColorRect in _hm_lines:
		line.color = col


func _on_interact_prompt_changed(prompt_text: String) -> void:
	_interact_label.text = prompt_text


func _on_player_health_changed(current_hp: float, max_hp: float) -> void:
	_cur_hp = current_hp
	_max_hp = max_hp


func _on_player_damaged(_amount: float, _damage_type: StringName, _source_pos: Vector3) -> void:
	_damage_flash = 1.0
	_is_regenerating = false


func _on_player_regen_started() -> void:
	_is_regenerating = true
	AudioManager.play_2d(&"health_regen_start", -7.0, 1.0)


func _on_player_regen_completed() -> void:
	_is_regenerating = false
	AudioManager.play_2d(&"health_regen_full", -9.0, 1.0)


func _on_stance_changed(stance_name: StringName) -> void:
	_stance_label.text = String(stance_name)


func _on_player_frags_changed(count: int, _max_count: int) -> void:
	_frag_label.text = "FRAGS: %d [G]" % count
	_frag_label.modulate = Color(1.0, 0.42, 0.34, 1.0) if count <= 0 else Color(0.96, 0.92, 0.72, 1.0)


func _on_frag_cook_changed(is_cooking: bool, progress: float) -> void:
	_frag_cook_bar.visible = is_cooking
	_frag_cook_bar.value = progress * 100.0
	if progress > 0.72:
		_frag_cook_bar.modulate = Color(1.0, 0.25, 0.20, 1.0)
	else:
		_frag_cook_bar.modulate = Color(1.0, 0.82, 0.32, 1.0)
