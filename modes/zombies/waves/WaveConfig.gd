class_name WaveConfig
extends Resource
## BO2 round-based wave scaling parameters.

@export var max_active_zombies: int = 24
@export var base_round_health: float = 150.0
@export var linear_health_step: float = 100.0
@export var high_round_multiplier: float = 1.1
@export var spawn_interval_sec: float = 1.35
@export var between_rounds_delay_sec: float = 4.5


func get_health_for_round(round_num: int) -> float:
	if round_num <= 1:
		return base_round_health
	if round_num <= 9:
		return base_round_health + float(round_num - 1) * linear_health_step
	var hp: float = base_round_health + 8.0 * linear_health_step
	for _r: int in range(10, round_num + 1):
		hp *= high_round_multiplier
	return round(hp)


func get_zombie_count_for_round(round_num: int) -> int:
	match round_num:
		1:
			return 6
		2:
			return 8
		3:
			return 13
		4:
			return 18
		5:
			return 24
		_:
			return int(round(24.0 + float(round_num - 5) * 4.5))


func get_speed_range_for_round(round_num: int) -> Vector2:
	if round_num <= 2:
		return Vector2(2.0, 2.55) # Walkers
	if round_num <= 4:
		return Vector2(3.0, 3.95) # Shamblers / Joggers
	return Vector2(4.45, 5.45) # Runners / Sprinters
