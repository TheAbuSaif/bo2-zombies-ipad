class_name PerfOverlay
extends CanvasLayer
## Native-resolution 2D performance, M1 soak-test, and iPadOS pointer-lock telemetry overlay.
## Tracks FPS, 1% low FPS, frame time vs. target budget, 3D vs 2D resolution,
## Metal draw calls (live & peak), unified RAM + VRAM (live & peak vs 2.5 GB ceiling),
## soak-test elapsed timer, and live GCMouseLock / BackBoardServices diagnostics.

const SAMPLE_COUNT: int = 240
const UPDATE_INTERVAL_SEC: float = 0.12
const BYTES_PER_MB: float = 1048576.0

@onready var _panel: PanelContainer = $Margin/Panel
@onready var _stats_label: RichTextLabel = $Margin/Panel/StatsLabel

var _frame_times_ms: PackedFloat32Array = PackedFloat32Array()
var _sample_idx: int = 0
var _sample_filled: int = 0
var _update_accum: float = 0.0
var _driver_name: String = "unknown"
var _soak_elapsed_sec: float = 0.0
var _peak_vram_mb: float = 0.0
var _peak_total_mb: float = 0.0
var _peak_draws: int = 0


func _ready() -> void:
	_frame_times_ms.resize(SAMPLE_COUNT)
	_driver_name = RenderingServer.get_current_rendering_driver_name().to_upper()
	GameSettings.settings_changed.connect(_on_settings_changed)
	_on_settings_changed()
	_refresh_text()


func _exit_tree() -> void:
	if GameSettings.settings_changed.is_connected(_on_settings_changed):
		GameSettings.settings_changed.disconnect(_on_settings_changed)


func _on_settings_changed() -> void:
	visible = GameSettings.show_perf_overlay


func _process(delta: float) -> void:
	_soak_elapsed_sec += delta
	_frame_times_ms[_sample_idx] = delta * 1000.0
	_sample_idx = (_sample_idx + 1) % SAMPLE_COUNT
	if _sample_filled < SAMPLE_COUNT:
		_sample_filled += 1

	if not visible:
		return

	_update_accum += delta
	if _update_accum >= UPDATE_INTERVAL_SEC:
		_update_accum = 0.0
		_refresh_text()


func _refresh_text() -> void:
	var fps: float = Engine.get_frames_per_second()
	var budget_ms: float = 1000.0 / float(max(GameSettings.max_fps, 1))

	var sum_ms: float = 0.0
	var peak_ms: float = 0.0
	var sorted: Array[float] = []
	sorted.resize(_sample_filled)
	for i: int in _sample_filled:
		var t: float = _frame_times_ms[i]
		sorted[i] = t
		sum_ms += t
		if t > peak_ms:
			peak_ms = t
	var avg_ms: float = sum_ms / float(max(_sample_filled, 1))

	var one_pct_low_fps: float = fps
	if _sample_filled >= 10:
		sorted.sort()
		var idx_99: int = clampi(int(floor(float(_sample_filled - 1) * 0.99)), 0, _sample_filled - 1)
		var p99_ms: float = maxf(sorted[idx_99], 0.1)
		one_pct_low_fps = 1000.0 / p99_ms

	var fps_color: String = "#4ade80"
	if avg_ms > budget_ms * 1.15:
		fps_color = "#f87171"
	elif avg_ms > budget_ms * 0.95:
		fps_color = "#facc15"

	var vp: Viewport = get_viewport()
	var native_size: Vector2i = DisplayServer.window_get_size()
	var scale_3d: float = GameSettings.scaling_3d_scale
	if vp != null:
		scale_3d = vp.scaling_3d_scale
	var render_w: int = int(round(float(native_size.x) * scale_3d))
	var render_h: int = int(round(float(native_size.y) * scale_3d))

	var draw_calls: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var primitives: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	if draw_calls > _peak_draws:
		_peak_draws = draw_calls

	var ram_mb: float = float(OS.get_static_memory_usage()) / BYTES_PER_MB
	var vram_mb: float = Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / BYTES_PER_MB
	var total_mb: float = ram_mb + vram_mb
	if vram_mb > _peak_vram_mb:
		_peak_vram_mb = vram_mb
	if total_mb > _peak_total_mb:
		_peak_total_mb = total_mb

	var mem_color: String = "#4ade80"
	if total_mb >= GameSettings.RAM_HARD_CEILING_MB * 0.80:
		mem_color = "#f87171"
	elif total_mb >= GameSettings.RAM_TARGET_MB:
		mem_color = "#facc15"

	var soak_mins: int = int(_soak_elapsed_sec) / 60
	var soak_secs: int = int(_soak_elapsed_sec) % 60
	var refresh_hz: float = DisplayServer.screen_get_refresh_rate()

	var lines: PackedStringArray = PackedStringArray()
	lines.append("[color=%s][b]FPS: %.0f / %d[/b][/color] (1%% low: %.0f) | avg %.2f ms / pk %.2f ms | %.0f Hz | Soak %02d:%02d" % [
		fps_color, fps, GameSettings.max_fps, one_pct_low_fps, avg_ms, peak_ms, refresh_hz, soak_mins, soak_secs
	])
	lines.append("3D: [b]%s %d%%[/b] (%dx%d)  |  2D HUD: Native (%dx%d)  |  %s/Mobile" % [
		GameSettings.get_scaling_mode_label(),
		int(round(scale_3d * 100.0)),
		render_w,
		render_h,
		native_size.x,
		native_size.y,
		_driver_name,
	])
	var draw_line: String = "Draws: %d (pk %d)  |  Prims: %d" % [draw_calls, _peak_draws, primitives]
	if GameSettings.has_ios_mouse_lock():
		var diag: String = GameSettings.get_lock_diagnostics()
		if not diag.is_empty():
			draw_line += "  |  " + diag
		else:
			draw_line += "  |  OS=%s Req=%s Mouse=%s" % [
				"YES" if GameSettings.is_pointer_locked() else "NO",
				"YES" if GameSettings.is_pointer_lock_requested() else "NO",
				"YES" if GameSettings.is_external_mouse_connected() else "NO",
			]
	elif OS.get_name() == "iOS":
		draw_line += "  |  GCMouseLock: OFF"
	lines.append(draw_line)
	lines.append("[color=%s]RAM: %.1f MB  |  VRAM: %.1f MB (pk %.1f)  |  Est: %.1f / %.0f MB (pk %.1f)[/color]" % [
		mem_color, ram_mb, vram_mb, _peak_vram_mb, total_mb, GameSettings.RAM_HARD_CEILING_MB, _peak_total_mb
	])

	_stats_label.text = "\n".join(lines)
