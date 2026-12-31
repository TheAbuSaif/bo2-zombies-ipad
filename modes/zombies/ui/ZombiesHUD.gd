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
@onready var _popup_layer: Control = $PopupLayer
@onready var _game_over_panel: PanelContainer = $GameOverPanel
@onready var _stats_label: Label = $GameOverPanel/VBox/StatsLabel
@onready var _restart_btn: Button = $GameOverPanel/VBox/RestartBtn
@onready var _banner_label: Label = $BannerLabel

var _popups: Array[Dictionary] = []
var _round_pulse: float = 0.0
var _banner_timer: float = 0.0
var _banner_duration: float = 2.6
var _popup_rng := RandomNumberGenerator.new()


func _ready() -> void:
	_popup_rng.randomize()
	_game_over_panel.visible = false
	_banner_label.visible = false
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
	_round_label.text = "1"
	_zombies_left_label.text = ""
	_points_label.text = "500"
	_round_pulse = 0.0
	for p: Dictionary in _popups:
		p["timer"] = 0.0
		(p["label"] as Label).visible = false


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
