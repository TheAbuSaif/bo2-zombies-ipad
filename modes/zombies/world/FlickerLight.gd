class_name FlickerLight
extends OmniLight3D
## Atmospheric flickering/sparking OmniLight3D that respects ZoneManager power state.
## Zero per-frame allocation; deterministic phase offset derived from world position.

@export var requires_power: bool = true
@export var base_energy: float = 2.2
@export var unpowered_energy: float = 0.25
@export var powered_color: Color = Color(1.0, 0.86, 0.62, 1.0)
@export var unpowered_color: Color = Color(0.95, 0.22, 0.08, 1.0)
@export var flicker_intensity: float = 0.18
@export var flicker_speed: float = 9.0
@export var spark_mode: bool = false

var _powered: bool = false
var _time: float = 0.0
var _phase: float = 0.0


func _ready() -> void:
	shadow_enabled = false
	_phase = global_position.x * 1.37 + global_position.z * 2.13
	_time = _phase
	if not requires_power:
		_powered = true
	else:
		var zm: ZoneManager = get_tree().get_first_node_in_group(&"zone_manager") as ZoneManager
		if zm != null:
			_powered = zm.power_is_on
			if not zm.power_state_changed.is_connected(_on_power_changed):
				zm.power_state_changed.connect(_on_power_changed)
	_apply_base()


func _on_power_changed(is_on: bool) -> void:
	if requires_power:
		_powered = is_on
		_apply_base()


func _apply_base() -> void:
	light_color = powered_color if _powered else unpowered_color
	light_energy = base_energy if _powered else unpowered_energy


func _process(delta: float) -> void:
	_time += delta
	var wave: float = (
		sin(_time * flicker_speed + _phase) * 0.5
		+ sin(_time * flicker_speed * 2.71 + _phase * 1.9) * 0.32
		+ sin(_time * flicker_speed * 6.13 + _phase * 0.7) * 0.18
	)
	var target: float = base_energy if _powered else unpowered_energy
	var mult: float = 1.0 + wave * flicker_intensity
	if spark_mode and _powered:
		var burst: float = sin(_time * 1.7 + _phase) * sin(_time * 23.0)
		if burst > 0.90:
			mult = 1.85
		elif burst < -0.92:
			mult = 0.12
	light_energy = maxf(target * mult, 0.0)
