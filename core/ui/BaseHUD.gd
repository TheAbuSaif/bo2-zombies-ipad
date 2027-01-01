class_name BaseHUD
extends CanvasLayer
## Authentic BO2-grade native-Retina 2D FPS HUD:
## - Dynamic hipfire crosshair with ADS fade + white/crimson hitmarkers
## - BO2 blood-splatter low-health vignette
## - BO2 fiery heat-haze blur & orange/red screen overlay when stepping on lava
## - 4-slot pooled directional crimson hit-indicator arcs pointing toward attackers
## - Gritty BO2 bottom-right weapon / mag / reserve / frag / stance HUD block
## - Live iPadOS pointer-lock diagnostic hint if OS refuses lock after app switch

signal capture_requested()

const HIT_ARC_POOL_SIZE: int = 4
const HIT_ARC_LIFETIME_SEC: float = 0.85

@onready var _lava_fx: ColorRect = $LavaScreenFX
@onready var _damage_vignette: ColorRect = $DamageVignette
@onready var _hit_arc_layer: Control = $HitArcLayer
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

@onready var _interact_label: Label = $InteractLabel
@onready var _weapon_label: Label = $AmmoPanel/VBox/WeaponLabel
@onready var _mag_label: Label = $AmmoPanel/VBox/AmmoRow/MagLabel
@onready var _reserve_label: Label = $AmmoPanel/VBox/AmmoRow/ReserveLabel
@onready var _stance_label: Label = $AmmoPanel/VBox/MetaRow/StanceLabel
@onready var _frag_label: Label = $AmmoPanel/VBox/MetaRow/FragLabel
@onready var _reload_bar: ProgressBar = $AmmoPanel/VBox/ReloadBar
@onready var _frag_cook_bar: ProgressBar = $FragCookBar
@onready var _capture_prompt: PanelContainer = $CapturePrompt
@onready var _capture_btn: Button = $CapturePrompt/VBox/CaptureBtn
@onready var _lock_hint_label: Label = $LockHintLabel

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

# BO2 fiery lava heat-blur screen overlay state.
var _in_lava: bool = false
var _lava_fx_intensity: float = 0.0
var _lava_fx_mat: ShaderMaterial = null

# Pooled directional red hit-indicator arcs: {world_pos: Vector3, timer: float}
var _hit_arcs: Array[Dictionary] = []
var _lock_refused_elapsed: float = 0.0


func _ready() -> void:
	_interact_label.text = ""
	_reload_bar.visible = false
	_frag_cook_bar.visible = false
	_hitmarker.visible = false
	_damage_vignette.modulate.a = 0.0
	if _lock_hint_label != null:
		_lock_hint_label.visible = false
	if _lava_fx != null:
		_lava_fx.visible = false
		_lava_fx_mat = _lava_fx.material as ShaderMaterial
		if _lava_fx_mat != null:
			_lava_fx_mat.set_shader_parameter(&"intensity", 0.0)
	if _hit_arc_layer != null:
		_hit_arc_layer.draw.connect(_draw_hit_arcs)

	_hit_arcs.clear()
	for _i: int in HIT_ARC_POOL_SIZE:
		_hit_arcs.append({
			"world_pos": Vector3.ZERO,
			"timer": 0.0,
		})

	_capture_btn.pressed.connect(func() -> void:
		AudioManager.play_ui(&"ui_click", -6.0)
		capture_requested.emit()
	)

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
	EventBus.player_hazard_exposure_changed.connect(_on_hazard_exposure_changed)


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
	if EventBus.player_hazard_exposure_changed.is_connected(_on_hazard_exposure_changed):
		EventBus.player_hazard_exposure_changed.disconnect(_on_hazard_exposure_changed)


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
		_ch_top.position = Vector2(-1.0, -spread - 10.0)
		_ch_bottom.position = Vector2(-1.0, spread)
		_ch_left.position = Vector2(-spread - 10.0, -1.0)
		_ch_right.position = Vector2(spread, -1.0)
	var ch_alpha: float = clampf(1.0 - _ads_alpha * 1.18, 0.0, 1.0)
	_ch_top.modulate.a = ch_alpha
	_ch_bottom.modulate.a = ch_alpha
	_ch_left.modulate.a = ch_alpha
	_ch_right.modulate.a = ch_alpha

	# Hitmarker decay.
	if _hitmarker_timer > 0.0:
		_hitmarker_timer = maxf(_hitmarker_timer - delta, 0.0)
		_hitmarker.visible = _hitmarker_timer > 0.0
		_hitmarker.modulate.a = clampf(_hitmarker_timer / 0.14, 0.0, 1.0)

	# BO2 low-health + hit-flash crimson blood vignette.
	_damage_flash = maxf(_damage_flash - delta * 2.3, 0.0)
	var hp_ratio: float = _cur_hp / maxf(_max_hp, 1.0)
	var low_hp_alpha: float = clampf((0.68 - hp_ratio) * 1.15, 0.0, 0.62)
	var vig_alpha: float = clampf(maxf(low_hp_alpha, _damage_flash * 0.58), 0.0, 0.72)
	_damage_vignette.modulate.a = vig_alpha

	# BO2 Lava heat-haze blur & fiery orange/red screen overlay.
	var target_lava: float = 0.88 if _in_lava else 0.0
	var lava_rate: float = 9.5 if _in_lava else 4.2
	_lava_fx_intensity = lerpf(_lava_fx_intensity, target_lava, 1.0 - exp(-lava_rate * delta))
	if _lava_fx != null:
		var show_lava: bool = _lava_fx_intensity > 0.008
		_lava_fx.visible = show_lava
		if show_lava and _lava_fx_mat != null:
			_lava_fx_mat.set_shader_parameter(&"intensity", _lava_fx_intensity)

	# Directional crimson hit-indicator arcs.
	var any_arc: bool = false
	for arc: Dictionary in _hit_arcs:
		var t: float = float(arc["timer"])
		if t > 0.0:
			t = maxf(t - delta, 0.0)
			arc["timer"] = t
			if t > 0.0:
				any_arc = true
	if _hit_arc_layer != null:
		if any_arc or _hit_arc_layer.visible:
			_hit_arc_layer.visible = any_arc
			if any_arc:
				_hit_arc_layer.queue_redraw()

	# Low-health heartbeat audio cue (pauses once regeneration begins).
	if _cur_hp > 0.0 and hp_ratio < 0.55 and not _is_regenerating:
		_heartbeat_timer -= delta
		if _heartbeat_timer <= 0.0:
			var t: float = clampf(hp_ratio / 0.55, 0.0, 1.0)
			AudioManager.play_ui(&"health_heartbeat", lerpf(-5.0, -13.0, t), 1.0)
			_heartbeat_timer = lerpf(0.62, 1.05, t)
	else:
		_heartbeat_timer = 0.0

	# Live iPadOS pointer-lock refusal diagnostic banner (only appears if OS refuses lock > 0.8s).
	if _lock_hint_label != null and GameSettings.has_ios_mouse_lock():
		if GameSettings.is_pointer_lock_requested() and not GameSettings.is_pointer_locked() and not _capture_prompt.visible:
			_lock_refused_elapsed += delta
			if _lock_refused_elapsed >= 0.8:
				_lock_hint_label.visible = true
				if not GameSettings.is_window_fullscreen():
					_lock_hint_label.text = "iPadOS Windowed Mode blocks mouse lock — switch to Full-Screen Apps in Settings > Multitasking & Gestures"
				else:
					_lock_hint_label.text = "iPadOS delayed mouse lock — click once in screen, or swipe Notification Center down & up to reset"
		else:
			_lock_refused_elapsed = 0.0
			_lock_hint_label.visible = false


func _draw_hit_arcs() -> void:
	if _hit_arc_layer == null or _player == null or not is_instance_valid(_player):
		return
	var center: Vector2 = _hit_arc_layer.size * 0.5
	var radius: float = 112.0
	var half_span: float = 0.34
	var player_xform: Transform3D = _player.global_transform

	for arc: Dictionary in _hit_arcs:
		var t: float = float(arc["timer"])
		if t <= 0.0:
			continue
		var alpha: float = clampf(t / HIT_ARC_LIFETIME_SEC, 0.0, 1.0)
		alpha = alpha * alpha
		var world_pos: Vector3 = arc["world_pos"] as Vector3
		var to_src: Vector3 = world_pos - player_xform.origin
		var local_dir: Vector3 = player_xform.basis.inverse() * to_src
		# In Godot, player forward is -Z, right is +X. Screen up is -Y (-PI/2).
		var yaw: float = atan2(local_dir.x, -local_dir.z)
		var screen_angle: float = yaw - PI * 0.5

		# Outer dark blood shadow arc + bright glowing crimson inner arc.
		_hit_arc_layer.draw_arc(
			center,
			radius,
			screen_angle - half_span,
			screen_angle + half_span,
			18,
			Color(0.28, 0.0, 0.0, alpha * 0.72),
			14.0,
			true
		)
		_hit_arc_layer.draw_arc(
			center,
			radius,
			screen_angle - half_span * 0.88,
			screen_angle + half_span * 0.88,
			16,
			Color(0.98, 0.10, 0.08, alpha * 0.96),
			8.0,
			true
		)
		# Crisp center apex tip pointing toward the attacker.
		var tip_outer: Vector2 = center + Vector2(cos(screen_angle), sin(screen_angle)) * (radius + 14.0)
		var tip_l: Vector2 = center + Vector2(cos(screen_angle - 0.10), sin(screen_angle - 0.10)) * (radius + 3.0)
		var tip_r: Vector2 = center + Vector2(cos(screen_angle + 0.10), sin(screen_angle + 0.10)) * (radius + 3.0)
		_hit_arc_layer.draw_colored_polygon(
			PackedVector2Array([tip_outer, tip_l, tip_r]),
			Color(1.0, 0.18, 0.12, alpha * 0.98)
		)


func _spawn_hit_arc(source_pos: Vector3) -> void:
	if source_pos == Vector3.ZERO:
		return
	var best_idx: int = 0
	var lowest_t: float = 999.0
	for i: int in _hit_arcs.size():
		var t: float = float(_hit_arcs[i]["timer"])
		if t < lowest_t:
			lowest_t = t
			best_idx = i
	_hit_arcs[best_idx]["world_pos"] = source_pos
	_hit_arcs[best_idx]["timer"] = HIT_ARC_LIFETIME_SEC


func _on_hazard_exposure_changed(hazard_type: StringName, active: bool) -> void:
	if hazard_type == &"lava":
		_in_lava = active


func _on_weapon_swapped(_weapon_id: StringName, display_name: String) -> void:
	_weapon_label.text = display_name.to_upper()


func _on_ammo_changed(_weapon_id: StringName, ammo_in_mag: int, ammo_reserve: int) -> void:
	_mag = ammo_in_mag
	_reserve = ammo_reserve
	_mag_label.text = "%d" % _mag
	_reserve_label.text = "/ %d" % _reserve
	if _mag <= 2:
		_mag_label.modulate = Color(1.0, 0.24, 0.20, 1.0)
	else:
		_mag_label.modulate = Color(0.98, 0.96, 0.92, 1.0)


func _on_ads_changed(_is_ads: bool, ads_alpha: float) -> void:
	_ads_alpha = ads_alpha


func _on_reload_state_changed(is_reloading: bool, progress: float) -> void:
	_reload_bar.visible = is_reloading
	_reload_bar.value = progress * 100.0


func _on_hit_confirmed(is_headshot: bool, is_kill: bool, _damage: float) -> void:
	_hitmarker_timer = 0.14
	_hitmarker.visible = true
	var col: Color = Color(1.0, 0.18, 0.14, 1.0) if (is_kill or is_headshot) else Color(1.0, 1.0, 1.0, 0.95)
	for line: ColorRect in _hm_lines:
		line.color = col


func _on_interact_prompt_changed(prompt_text: String) -> void:
	_interact_label.text = prompt_text


func _on_player_health_changed(current_hp: float, max_hp: float) -> void:
	_cur_hp = current_hp
	_max_hp = max_hp


func _on_player_damaged(_amount: float, damage_type: StringName, source_pos: Vector3) -> void:
	_damage_flash = 1.0
	_is_regenerating = false
	if damage_type == &"lava":
		_lava_fx_intensity = maxf(_lava_fx_intensity, 0.96)
	else:
		_spawn_hit_arc(source_pos)


func _on_player_regen_started() -> void:
	_is_regenerating = true
	AudioManager.play_ui(&"health_regen_start", -7.0, 1.0)


func _on_player_regen_completed() -> void:
	_is_regenerating = false
	AudioManager.play_ui(&"health_regen_full", -9.0, 1.0)


func _on_stance_changed(stance_name: StringName) -> void:
	_stance_label.text = String(stance_name)


func _on_player_frags_changed(count: int, _max_count: int) -> void:
	_frag_label.text = "M67 [G]: %d" % count
	_frag_label.modulate = Color(1.0, 0.34, 0.28, 1.0) if count <= 0 else Color(0.96, 0.88, 0.56, 1.0)


func _on_frag_cook_changed(is_cooking: bool, progress: float) -> void:
	_frag_cook_bar.visible = is_cooking
	_frag_cook_bar.value = progress * 100.0
	if progress > 0.72:
		_frag_cook_bar.modulate = Color(1.0, 0.22, 0.16, 1.0)
	else:
		_frag_cook_bar.modulate = Color(1.0, 0.78, 0.28, 1.0)
