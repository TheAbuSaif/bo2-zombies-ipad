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


func roll_speed_for_round(round_num: int) -> float:
	# Authentic BO2 probabilistic tier system (zombie_move_speed_multiplier = 8):
	# score = (round - 1) * 8 + randi_range(0, 35)
	#   0..40  -> WALK    (1.25 - 1.60 m/s)
	#  41..70  -> RUN     (2.45 - 3.10 m/s)
	#  71+     -> SPRINT  (3.65 - 4.25 m/s, slower than player forward walk 5.4 m/s)
	# High-round super-sprinters (R25+) gradually introduce 4.45 - 4.95 m/s threats.
	if round_num <= 1:
		return randf_range(1.25, 1.60)
	if round_num >= 25:
		var super_chance: float = clampf(float(round_num - 24) * 0.018, 0.0, 0.55)
		if randf() < super_chance:
			return randf_range(4.45, 4.95)
	var base_score: int = (round_num - 1) * 8
	var score: int = base_score + randi_range(0, 35)
	if score <= 40:
		return randf_range(1.25, 1.60)
	if score <= 70:
		return randf_range(2.45, 3.10)
	return randf_range(3.65, 4.25)


func get_speed_range_for_round(round_num: int) -> Vector2:
	if round_num <= 1:
		return Vector2(1.25, 1.60)
	if round_num <= 5:
		return Vector2(1.25, 3.10)
	if round_num < 25:
		return Vector2(2.45, 4.25)
	return Vector2(3.65, 4.95)
