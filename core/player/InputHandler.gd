class_name InputHandler
extends Node
## Cross-platform BO2 Keyboard & Mouse input abstraction.
## Seamlessly uses the verified native iPadOS GCMouseLock plugin on iOS
## and stock Godot MOUSE_MODE_CAPTURED + InputMap on Windows/desktop.

signal pointer_lock_changed(locked: bool)
signal pointer_lock_lost()
signal pause_requested()

const CROUCH_DIVE_HOLD_SEC: float = 0.08
const PRONE_HOLD_SEC: float = 0.26
const SCROLL_DEBOUNCE_SEC: float = 0.18

var move_input: Vector2 = Vector2.ZERO
var sprint_held: bool = false
var fire_held: bool = false
var ads_held: bool = false
var interact_held: bool = false
var frag_held: bool = false

## Latched one-shot triggers consumed by physics tick so 120 Hz render frames never drop inputs.
var fire_just_pressed: bool = false
var jump_just_pressed: bool = false
var reload_just_pressed: bool = false
var interact_just_pressed: bool = false
var melee_just_pressed: bool = false
var frag_just_pressed: bool = false
var frag_just_released: bool = false
var crouch_tapped: bool = false
var prone_toggled: bool = false
var dolphin_dive_triggered: bool = false
var weapon_slot_requested: int = 0
var weapon_scroll_dir: int = 0

## Queried by FPSController so holding crouch while sprinting triggers Dolphin Dive.
var is_sprinting_on_ground: bool = false
var allow_capture: bool = true

var _is_captured: bool = false
var _look_delta: Vector2 = Vector2.ZERO
var _prev_lmb: bool = false
var _prev_rmb: bool = false
var _prev_frag_held: bool = false
var _ads_toggled: bool = false
var _scroll_accum: float = 0.0
var _scroll_cooldown: float = 0.0
var _lock_reassert_cooldown: float = 0.0
var _pending_desktop_scroll: int = 0
var _crouch_held_time: float = 0.0
var _crouch_hold_consumed: bool = false
var _prev_crouch_held: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _exit_tree() -> void:
	if _is_captured:
		GameSettings.set_pointer_locked(false)
		_is_captured = false


func is_captured() -> bool:
	return _is_captured


func request_capture() -> void:
	if not allow_capture:
		return
	_is_captured = true
	_look_delta = Vector2.ZERO
	_prev_lmb = false
	_prev_rmb = false
	_lock_reassert_cooldown = 0.0
	_clear_all_inputs()
	GameSettings.set_pointer_locked(true)
	# Drain any stale delta accumulated before capture.
	if GameSettings.has_ios_mouse_lock():
		GameSettings.consume_raw_mouse_delta()
		GameSettings.consume_raw_mouse_scroll_y()
	pointer_lock_changed.emit(true)


func release_capture() -> void:
	if not _is_captured and not GameSettings.is_pointer_lock_requested():
		_lock_reassert_cooldown = 0.0
		_clear_all_inputs()
		return
	_is_captured = false
	_look_delta = Vector2.ZERO
	_prev_lmb = false
	_prev_rmb = false
	_ads_toggled = false
	_lock_reassert_cooldown = 0.0
	_clear_all_inputs()
	GameSettings.set_pointer_locked(false)
	pointer_lock_changed.emit(false)


func reset_ads_toggle() -> void:
	_ads_toggled = false


func consume_look_delta() -> Vector2:
	var d: Vector2 = _look_delta
	_look_delta = Vector2.ZERO
	return d


func consume_physics_triggers() -> void:
	fire_just_pressed = false
	jump_just_pressed = false
	reload_just_pressed = false
	interact_just_pressed = false
	melee_just_pressed = false
	frag_just_pressed = false
	frag_just_released = false
	crouch_tapped = false
	prone_toggled = false
	dolphin_dive_triggered = false
	weapon_slot_requested = 0
	weapon_scroll_dir = 0


func _clear_all_inputs() -> void:
	move_input = Vector2.ZERO
	sprint_held = false
	fire_held = false
	ads_held = false
	interact_held = false
	frag_held = false
	_prev_frag_held = false
	_prev_crouch_held = false
	_crouch_held_time = 0.0
	_crouch_hold_consumed = false
	_scroll_accum = 0.0
	_lock_reassert_cooldown = 0.0
	_pending_desktop_scroll = 0
	consume_physics_triggers()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var ke: InputEventKey = event
		if ke.pressed and not ke.echo:
			if ke.physical_keycode == KEY_ESCAPE:
				pause_requested.emit()
				get_viewport().set_input_as_handled()
				return
			if ke.physical_keycode == KEY_TAB and not get_tree().paused and allow_capture:
				if _is_captured:
					release_capture()
				else:
					request_capture()
				get_viewport().set_input_as_handled()
				return

	if get_tree().paused or not allow_capture:
		return

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and not _is_captured:
			request_capture()
			get_viewport().set_input_as_handled()
			return
		if _is_captured and GameSettings.has_ios_mouse_lock() and not GameSettings.is_pointer_locked():
			if _lock_reassert_cooldown <= 0.0:
				GameSettings.reassert_pointer_lock()
				_lock_reassert_cooldown = 0.25
		if _is_captured and mb.pressed:
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_LEFT:
				_pending_desktop_scroll = 1
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN or mb.button_index == MOUSE_BUTTON_WHEEL_RIGHT:
				_pending_desktop_scroll = -1
		return

	if event is InputEventMouseMotion and _is_captured:
		if GameSettings.has_ios_mouse_lock():
			if not GameSettings.is_pointer_locked() and _lock_reassert_cooldown <= 0.0:
				GameSettings.reassert_pointer_lock()
				_lock_reassert_cooldown = 0.25
		else:
			_look_delta += (event as InputEventMouseMotion).relative


func _process(delta: float) -> void:
	if _scroll_cooldown > 0.0:
		_scroll_cooldown = maxf(_scroll_cooldown - delta, 0.0)
	if _lock_reassert_cooldown > 0.0:
		_lock_reassert_cooldown = maxf(_lock_reassert_cooldown - delta, 0.0)

	if get_tree().paused or not allow_capture or not _is_captured:
		_clear_all_inputs()
		return

	# Mouse / button / scroll sampling.
	if GameSettings.has_ios_mouse_lock():
		if not GameSettings.is_pointer_lock_requested():
			_is_captured = false
			_clear_all_inputs()
			pointer_lock_changed.emit(false)
			pointer_lock_lost.emit()
			return

		if not GameSettings.is_pointer_locked() and _lock_reassert_cooldown <= 0.0:
			GameSettings.reassert_pointer_lock()
			_lock_reassert_cooldown = 0.50

		_look_delta += GameSettings.consume_raw_mouse_delta()

		var btn_mask: int = GameSettings.get_raw_mouse_button_mask()
		var lmb: bool = (btn_mask & 1) != 0
		if lmb and not _prev_lmb:
			fire_just_pressed = true
		fire_held = lmb
		_prev_lmb = lmb

		var rmb: bool = (btn_mask & 2) != 0
		if GameSettings.ads_toggle:
			if rmb and not _prev_rmb:
				_ads_toggled = not _ads_toggled
			ads_held = _ads_toggled
		else:
			ads_held = rmb
			_ads_toggled = false
		_prev_rmb = rmb

		_scroll_accum += GameSettings.consume_raw_mouse_scroll_y()
		if _scroll_cooldown <= 0.0:
			if absf(_scroll_accum) >= 0.02:
				weapon_scroll_dir = 1 if _scroll_accum > 0.0 else -1
				_scroll_accum = 0.0
				_pending_desktop_scroll = 0
				_scroll_cooldown = SCROLL_DEBOUNCE_SEC
			elif _pending_desktop_scroll != 0:
				weapon_scroll_dir = _pending_desktop_scroll
				_pending_desktop_scroll = 0
				_scroll_accum = 0.0
				_scroll_cooldown = SCROLL_DEBOUNCE_SEC
	else:
		if Input.is_action_just_pressed(&"fire"):
			fire_just_pressed = true
		fire_held = Input.is_action_pressed(&"fire")

		if GameSettings.ads_toggle:
			if Input.is_action_just_pressed(&"ads"):
				_ads_toggled = not _ads_toggled
			ads_held = _ads_toggled
		else:
			ads_held = Input.is_action_pressed(&"ads")
			_ads_toggled = false

		if _pending_desktop_scroll != 0 and _scroll_cooldown <= 0.0:
			weapon_scroll_dir = _pending_desktop_scroll
			_pending_desktop_scroll = 0
			_scroll_cooldown = SCROLL_DEBOUNCE_SEC

	# Movement & keyboard actions (shared across Magic Keyboard & Windows).
	var move := Vector2.ZERO
	if Input.is_action_pressed(&"move_forward"):
		move.y += 1.0
	if Input.is_action_pressed(&"move_back"):
		move.y -= 1.0
	if Input.is_action_pressed(&"move_right"):
		move.x += 1.0
	if Input.is_action_pressed(&"move_left"):
		move.x -= 1.0
	if move.length_squared() > 1.0:
		move = move.normalized()
	move_input = move

	sprint_held = Input.is_action_pressed(&"sprint")

	if Input.is_action_just_pressed(&"jump"):
		jump_just_pressed = true
	if Input.is_action_just_pressed(&"reload"):
		reload_just_pressed = true
	if Input.is_action_just_pressed(&"interact"):
		interact_just_pressed = true
	interact_held = Input.is_action_pressed(&"interact")
	if Input.is_action_just_pressed(&"melee"):
		melee_just_pressed = true
	var frag_now: bool = Input.is_action_pressed(&"throw_frag")
	if frag_now and not _prev_frag_held:
		frag_just_pressed = true
	elif not frag_now and _prev_frag_held:
		frag_just_released = true
	frag_held = frag_now
	_prev_frag_held = frag_now
	if Input.is_action_just_pressed(&"weapon_slot_1"):
		weapon_slot_requested = 1
	elif Input.is_action_just_pressed(&"weapon_slot_2"):
		weapon_slot_requested = 2

	# BO2 Crouch (tap) / Prone (hold) / Dolphin Dive (hold while sprinting).
	var crouch_held: bool = Input.is_action_pressed(&"crouch_prone")
	if crouch_held:
		if not _prev_crouch_held:
			_crouch_held_time = 0.0
			_crouch_hold_consumed = false
		else:
			_crouch_held_time += delta
		if not _crouch_hold_consumed:
			if is_sprinting_on_ground and _crouch_held_time >= CROUCH_DIVE_HOLD_SEC:
				dolphin_dive_triggered = true
				_crouch_hold_consumed = true
			elif _crouch_held_time >= PRONE_HOLD_SEC:
				prone_toggled = true
				_crouch_hold_consumed = true
	elif _prev_crouch_held:
		if not _crouch_hold_consumed:
			crouch_tapped = true
		_crouch_held_time = 0.0
		_crouch_hold_consumed = false
	_prev_crouch_held = crouch_held
