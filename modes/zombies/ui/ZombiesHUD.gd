class_name ZombiesHUD
extends CanvasLayer
## Native-Retina Zombies HUD: BO2 chalk/blood round counter, points + pooled popups,
## remaining zombie count, and Game Over modal with instant Restart button.

signal restart_requested()

const POPUP_POOL_SIZE: int = 10
const POPUP_LIFETIME_SEC: float = 0.85

@onready var _round_label: Label = $RoundMargin/RoundLabel
@onready var _zombies_left_label: Label = $RoundMargin/ZombiesLeftLabel
@onready var _points_label: Label = $PointsPanel/PointsLabel
@onready var _perk_row: HBoxContainer = $PerkRow
@onready var _powerup_row: HBoxContainer = $PowerUpRow
@onready var _revive_panel: PanelContainer = $RevivePanel
@onready var _revive_bar: ProgressBar = $RevivePanel/VBox/ReviveBar
@onready var _nuke_flash: ColorRect = $NukeFlash
@onready var _popup_layer: Control = $PopupLayer
@onready var _game_over_panel: PanelContainer = $GameOverPanel
@onready var _stats_label: Label = $GameOverPanel/VBox/StatsLabel
@onready var _restart_btn: Button = $GameOverPanel/VBox/RestartBtn
@onready var _banner_label: Label = $BannerLabel

var _popups: Array[Dictionary] = []
var _round_pulse: float = 0.0
var _banner_timer: float = 0.0
var _banner_duration: float = 2.6
var _nuke_flash_alpha: float = 0.0
var _popup_rng := RandomNumberGenerator.new()


func _ready() -> void:
	_popup_rng.randomize()
	_game_over_panel.visible = false
	_banner_label.visible = false
	_revive_panel.visible = false
	_nuke_flash.modulate.a = 0.0
	_restart_btn.pressed.connect(func() -> void: restart_requested.emit())
	_allocate_popup_pool()


func _allocate_popup_pool() -> void:
	for i: int in POPUP_POOL_SIZE:
		var lbl := Label.new()
		lbl.name = "PtPopup_%02d" % i
		lbl.visible = false
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lbl.add_theme_font_size_override("font_size", 22)
		lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
		lbl.add_theme_constant_override("shadow_offset_x", 1)
		lbl.add_theme_constant_override("shadow_offset_y", 1)
		_popup_layer.add_child(lbl)
		_popups.append({
			"label": lbl,
			"timer": 0.0,
			"vel": Vector2.ZERO,
		})


func reset_ui() -> void:
	_game_over_panel.visible = false
	_banner_label.visible = false
	_banner_timer = 0.0
	_revive_panel.visible = false
	_revive_bar.value = 0.0
	_nuke_flash_alpha = 0.0
	_nuke_flash.modulate.a = 0.0
	_clear_container(_perk_row)
	_clear_container(_powerup_row)
	_round_label.text = "1"
	_zombies_left_label.text = ""
	_points_label.text = "500"
	_round_pulse = 0.0
	for p: Dictionary in _popups:
		p["timer"] = 0.0
		(p["label"] as Label).visible = false


func _clear_container(container: Node) -> void:
	if container == null:
		return
	for child: Node in container.get_children():
		child.queue_free()


func _make_badge(text: String, accent: Color, min_width: float) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(min_width, 38.0)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(accent.r * 0.25, accent.g * 0.25, accent.b * 0.25, 0.88)
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.border_color = accent
	style.corner_radius_top_left = 5
	style.corner_radius_top_right = 5
	style.corner_radius_bottom_right = 5
	style.corner_radius_bottom_left = 5
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	panel.add_theme_stylebox_override("panel", style)
	var lbl := Label.new()
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.add_theme_color_override("font_color", Color(1.0, 0.98, 0.92, 1.0))
	panel.add_child(lbl)
	return panel


func update_perks(owned: Array[PerkData]) -> void:
	_clear_container(_perk_row)
	for perk: PerkData in owned:
		if perk == null:
			continue
		_perk_row.add_child(_make_badge(perk.short_badge, perk.badge_color, 52.0))


func update_powerup_timers(timers: Dictionary) -> void:
	_clear_container(_powerup_row)
	for key: Variant in timers.keys():
		var time_left: float = float(timers[key])
		if time_left <= 0.0:
			continue
		var info: Dictionary = PowerUpData.get_info(int(key))
		var badge_text: String = "%s %ds" % [String(info["badge"]), ceili(time_left)]
		var col: Color = info["color"] as Color
		var badge: PanelContainer = _make_badge(badge_text, col, 86.0)
		if time_left < 5.0:
			var blink: float = 0.45 + 0.55 * absf(sin(Time.get_ticks_msec() * 0.012))
			badge.modulate.a = blink
		_powerup_row.add_child(badge)


func update_revive_state(is_downed: bool, progress: float) -> void:
	_revive_panel.visible = is_downed
	_revive_bar.value = clampf(progress, 0.0, 1.0)


func trigger_nuke_flash() -> void:
	_nuke_flash_alpha = 0.88
	_nuke_flash.modulate.a = _nuke_flash_alpha


func set_round(round_num: int) -> void:
	_round_label.text = "%d" % round_num
	_round_pulse = 1.0


func set_zombies_remaining(remaining: int) -> void:
	_zombies_left_label.text = "ZOMBIES: %d" % remaining if remaining > 0 else ""


func on_points_changed(total: int, delta: int) -> void:
	_points_label.text = "%d" % total
	if delta == 0:
		return
	_spawn_popup(delta)


func show_game_over(rounds_survived: int, kills: int, headshots: int) -> void:
	_revive_panel.visible = false
	_stats_label.text = "Survived %d %s\nKills: %d   |   Headshots: %d" % [
		rounds_survived,
		"Round" if rounds_survived == 1 else "Rounds",
		kills,
		headshots,
	]
	_game_over_panel.visible = true


func _spawn_popup(delta: int) -> void:
	for p: Dictionary in _popups:
		if float(p["timer"]) <= 0.0:
			var lbl: Label = p["label"] as Label
			lbl.text = "+%d" % delta if delta > 0 else "%d" % delta
			lbl.add_theme_color_override(
				"font_color",
				Color(1.0, 0.88, 0.32, 1.0) if delta > 0 else Color(1.0, 0.32, 0.28, 1.0)
			)
			lbl.position = Vector2(
				_popup_rng.randf_range(0.0, 48.0),
				_popup_rng.randf_range(-10.0, 10.0)
			)
			lbl.modulate.a = 1.0
			lbl.visible = true
			p["timer"] = POPUP_LIFETIME_SEC
			p["vel"] = Vector2(_popup_rng.randf_range(38.0, 72.0), _popup_rng.randf_range(-34.0, -14.0))
			return


func show_banner(text: String, color: Color = Color(1.0, 0.85, 0.35, 1.0), duration: float = 2.6) -> void:
	if _banner_label == null:
		return
	_banner_label.text = text
	_banner_label.add_theme_color_override("font_color", color)
	_banner_label.modulate.a = 1.0
	_banner_label.visible = true
	_banner_duration = maxf(duration, 0.5)
	_banner_timer = _banner_duration


func _process(delta: float) -> void:
	if _nuke_flash_alpha > 0.0:
		_nuke_flash_alpha = maxf(_nuke_flash_alpha - delta * 1.15, 0.0)
		_nuke_flash.modulate.a = _nuke_flash_alpha

	if _banner_timer > 0.0:
		_banner_timer -= delta
		if _banner_timer <= 0.0:
			_banner_label.visible = false
		else:
			_banner_label.modulate.a = clampf(_banner_timer / minf(_banner_duration * 0.4, 0.8), 0.0, 1.0)

	if _round_pulse > 0.0:
		_round_pulse = maxf(_round_pulse - delta * 1.8, 0.0)
		var s: float = 1.0 + sin(_round_pulse * PI) * 0.28
		_round_label.scale = Vector2(s, s)
		_round_label.modulate = Color(1.0, 0.92, 0.88, 1.0).lerp(Color(0.95, 0.14, 0.10, 1.0), 1.0 - _round_pulse)

	for p: Dictionary in _popups:
		var t: float = float(p["timer"])
		if t <= 0.0:
			continue
		t -= delta
		p["timer"] = t
		var lbl: Label = p["label"] as Label
		if t <= 0.0:
			lbl.visible = false
		else:
			lbl.position += (p["vel"] as Vector2) * delta
			lbl.modulate.a = clampf(t / (POPUP_LIFETIME_SEC * 0.6), 0.0, 1.0)
