class_name ZombiesHUD
extends CanvasLayer
## Native-Retina Zombies HUD: BO2 chalk/tally round counter with Round 1 flying intro
## animation + location typewriter, points + pooled popups, perks/power-ups, and Game Over modal.

signal restart_requested()

const POPUP_POOL_SIZE: int = 10
const POPUP_LIFETIME_SEC: float = 0.85
const INTRO_DURATION_SEC: float = 4.80
const LOC_TEXT_1: String = "Green Run — Town"
const LOC_TEXT_2: String = "Hanford Site, Washington"
const LOC_TEXT_3: String = "October 13, 2025"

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

@onready var _intro_title: Label = $IntroOverlay/RoundIntroTitle
@onready var _intro_fly: Label = $IntroOverlay/RoundFlyLabel
@onready var _loc_box: VBoxContainer = $IntroOverlay/LocationIntroVBox
@onready var _loc_line1: Label = $IntroOverlay/LocationIntroVBox/LocLine1
@onready var _loc_line2: Label = $IntroOverlay/LocationIntroVBox/LocLine2
@onready var _loc_line3: Label = $IntroOverlay/LocationIntroVBox/LocLine3

var _popups: Array[Dictionary] = []
var _round_pulse: float = 0.0
var _banner_timer: float = 0.0
var _banner_duration: float = 2.6
var _nuke_flash_alpha: float = 0.0
var _popup_rng := RandomNumberGenerator.new()

var _intro_active: bool = false
var _intro_elapsed: float = 0.0
var _intro_landed: bool = false


func _ready() -> void:
	_popup_rng.randomize()
	_game_over_panel.visible = false
	_banner_label.visible = false
	_revive_panel.visible = false
	_nuke_flash.modulate.a = 0.0
	_hide_intro_nodes()
	_restart_btn.pressed.connect(func() -> void: restart_requested.emit())
	_allocate_popup_pool()


func _hide_intro_nodes() -> void:
	if _intro_title != null:
		_intro_title.visible = false
	if _intro_fly != null:
		_intro_fly.visible = false
	if _loc_box != null:
		_loc_box.visible = false


func _format_round_display(round_num: int) -> String:
	match round_num:
		1:
			return "I"
		2:
			return "II"
		3:
			return "III"
		4:
			return "IIII"
		5:
			return "V"
		_:
			return "%d" % round_num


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
	_intro_active = false
	_intro_elapsed = 0.0
	_intro_landed = false
	_hide_intro_nodes()
	_clear_container(_perk_row)
	_clear_container(_powerup_row)
	_round_label.text = _format_round_display(1)
	_round_label.visible = true
	_round_label.scale = Vector2.ONE
	_round_label.modulate = Color(1.0, 1.0, 1.0, 1.0)
	_zombies_left_label.text = ""
	_points_label.text = "500"
	_round_pulse = 0.0
	for p: Dictionary in _popups:
		p["timer"] = 0.0
		(p["label"] as Label).visible = false


func play_round_one_intro() -> void:
	_intro_active = true
	_intro_elapsed = 0.0
	_intro_landed = false
	_round_label.text = _format_round_display(1)
	_round_label.visible = false
	if _intro_title != null:
		_intro_title.visible = true
		_intro_title.modulate = Color(1.0, 1.0, 1.0, 0.0)
		_intro_title.scale = Vector2(1.12, 1.12)
	if _intro_fly != null:
		_intro_fly.text = _format_round_display(1)
		_intro_fly.visible = false
		_intro_fly.modulate = Color(1.0, 1.0, 1.0, 1.0)
		_intro_fly.scale = Vector2(1.35, 1.35)
	if _loc_box != null:
		_loc_box.visible = true
		_loc_box.modulate = Color(1.0, 1.0, 1.0, 1.0)
	if _loc_line1 != null:
		_loc_line1.text = ""
	if _loc_line2 != null:
		_loc_line2.text = ""
	if _loc_line3 != null:
		_loc_line3.text = ""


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


const PERK_HUD_ICONS: Dictionary = {
	&"juggernog": preload("res://assets/ui/perk_icon_juggernog.png"),
	&"speed_cola": preload("res://assets/ui/perk_icon_speed_cola.png"),
	&"double_tap_ii": preload("res://assets/ui/perk_icon_double_tap.png"),
	&"quick_revive": preload("res://assets/ui/perk_icon_quick_revive.png"),
}


func update_perks(owned: Array[PerkData]) -> void:
	_clear_container(_perk_row)
	for perk: PerkData in owned:
		if perk == null:
			continue
		var tex: Texture2D = PERK_HUD_ICONS.get(perk.perk_id, null) as Texture2D
		if tex != null:
			var icon := TextureRect.new()
			icon.texture = tex
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.custom_minimum_size = Vector2(54.0, 54.0)
			icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_perk_row.add_child(icon)
		else:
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
	_round_label.visible = true
	_round_label.text = _format_round_display(round_num)
	_round_pulse = 1.0


func set_zombies_remaining(remaining: int) -> void:
	_zombies_left_label.text = "ZOMBIES: %d" % remaining if remaining > 0 else ""


func on_points_changed(total: int, delta: int) -> void:
	_points_label.text = "%d" % total
	if delta == 0:
		return
	if delta > 0:
		AudioManager.play_ui(&"sfx_points_tick", -12.0, _popup_rng.randf_range(0.95, 1.06))
	_spawn_popup(delta)


func show_game_over(rounds_survived: int, kills: int, headshots: int) -> void:
	_revive_panel.visible = false
	_intro_active = false
	_hide_intro_nodes()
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


func _update_intro(delta: float) -> void:
	_intro_elapsed += delta
	var t: float = _intro_elapsed
	var vp_size: Vector2 = get_viewport().get_visible_rect().size

	# 1. Center "ROUND" title fade in (0.00..0.65s), hold, fade out (1.10..1.55s)
	if _intro_title != null:
		if t < 0.65:
			var u: float = clampf(t / 0.65, 0.0, 1.0)
			_intro_title.visible = true
			_intro_title.modulate.a = u
			var sc: float = lerpf(1.12, 1.0, 1.0 - pow(1.0 - u, 3.0))
			_intro_title.scale = Vector2(sc, sc)
		elif t < 1.10:
			_intro_title.visible = true
			_intro_title.modulate.a = 1.0
			_intro_title.scale = Vector2.ONE
		elif t < 1.55:
			var u2: float = clampf((t - 1.10) / 0.45, 0.0, 1.0)
			_intro_title.modulate.a = 1.0 - u2
		else:
			_intro_title.visible = false

	# 2. Lower-left location typewriter (0.35..2.20s), hold, fade out (3.90..4.70s)
	if _loc_box != null:
		var chars1: int = int(clampf((t - 0.35) / 0.65, 0.0, 1.0) * LOC_TEXT_1.length())
		var chars2: int = int(clampf((t - 1.00) / 0.60, 0.0, 1.0) * LOC_TEXT_2.length())
		var chars3: int = int(clampf((t - 1.60) / 0.55, 0.0, 1.0) * LOC_TEXT_3.length())
		if _loc_line1 != null:
			_loc_line1.text = LOC_TEXT_1.substr(0, chars1)
		if _loc_line2 != null:
			_loc_line2.text = LOC_TEXT_2.substr(0, chars2)
		if _loc_line3 != null:
			_loc_line3.text = LOC_TEXT_3.substr(0, chars3)
		if t >= 3.90:
			_loc_box.modulate.a = clampf(1.0 - (t - 3.90) / 0.80, 0.0, 1.0)
		else:
			_loc_box.modulate.a = 1.0

	# 3. Center "I" flash (1.10..1.55s) then smooth cubic fly to bottom-left RoundLabel (1.55..2.55s)
	if _intro_fly != null:
		var start_pos: Vector2 = vp_size * 0.5 - _intro_fly.pivot_offset + Vector2(0.0, 16.0)
		var end_pos: Vector2 = _round_label.global_position + Vector2(-58.0, -34.0)
		if t >= 1.10 and t < 1.55:
			var f: float = clampf((t - 1.10) / 0.45, 0.0, 1.0)
			_intro_fly.visible = true
			_intro_fly.global_position = start_pos
			var fs: float = lerpf(1.35, 1.05, 1.0 - pow(1.0 - f, 3.0))
			_intro_fly.scale = Vector2(fs, fs)
			_intro_fly.modulate = Color(1.0, 1.0, 1.0, f)
		elif t >= 1.55 and t < 2.55:
			var p: float = clampf((t - 1.55) / 1.0, 0.0, 1.0)
			var ease_p: float = p * p * (3.0 - 2.0 * p)
			_intro_fly.visible = true
			_intro_fly.global_position = start_pos.lerp(end_pos, ease_p)
			var fs2: float = lerpf(1.05, 0.58, ease_p)
			_intro_fly.scale = Vector2(fs2, fs2)
			_intro_fly.modulate = Color(1.0, 1.0, 1.0, 1.0).lerp(Color(0.95, 0.12, 0.08, 1.0), ease_p)
		elif t >= 2.55 and not _intro_landed:
			_intro_landed = true
			_intro_fly.visible = false
			_round_label.visible = true
			_round_pulse = 0.85

	if t >= INTRO_DURATION_SEC:
		_intro_active = false
		_hide_intro_nodes()
		_round_label.visible = true


func _process(delta: float) -> void:
	if _intro_active:
		_update_intro(delta)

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
		_round_pulse = maxf(_round_pulse - delta * 1.6, 0.0)
		var s: float = 1.0 + sin(_round_pulse * PI) * 0.30
		_round_label.scale = Vector2(s, s)
		# Classic BO2 white flash -> glowing crimson settle
		_round_label.modulate = Color(1.0, 0.96, 0.92, 1.0).lerp(Color(0.95, 0.14, 0.10, 1.0), 1.0 - _round_pulse)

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
