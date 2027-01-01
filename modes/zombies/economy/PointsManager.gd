class_name PointsManager
extends Node
## Exact BO2 Zombies point economy.

signal points_changed(total: int, delta: int, reason: StringName)

const START_POINTS: int = 500
const HIT_POINTS: int = 10
const BODY_KILL_POINTS: int = 60
const HEADSHOT_KILL_POINTS: int = 100
const MELEE_KILL_POINTS: int = 130
const REPAIR_POINTS: int = 10

var points: int = START_POINTS
var points_multiplier: int = 1
var _current_round: int = 1
var _round_repair_earned: int = 0


func _ready() -> void:
	add_to_group(&"points_manager")


func reset() -> void:
	points = START_POINTS
	points_multiplier = 1
	_current_round = 1
	_round_repair_earned = 0
	points_changed.emit(points, 0, &"reset")


func on_round_started(round_num: int) -> void:
	_current_round = max(round_num, 1)
	_round_repair_earned = 0


func get_round_repair_cap() -> int:
	return mini(40 + (max(_current_round, 1) - 1) * 50, 450)


func can_earn_repair_points() -> bool:
	return _round_repair_earned < get_round_repair_cap()


func try_award_repair_points() -> bool:
	if not can_earn_repair_points():
		return false
	_round_repair_earned += REPAIR_POINTS
	add_points(REPAIR_POINTS, &"repair")
	return true


func can_afford(cost: int) -> bool:
	return points >= cost


func add_points(amount: int, reason: StringName = &"") -> void:
	if amount == 0:
		return
	var final_amount: int = amount
	if amount > 0 and reason != &"box_refund":
		final_amount = amount * max(points_multiplier, 1)
	points = max(points + final_amount, 0)
	points_changed.emit(points, final_amount, reason)


func try_spend(cost: int, reason: StringName = &"purchase") -> bool:
	if cost < 0 or points < cost:
		return false
	points -= cost
	points_changed.emit(points, -cost, reason)
	return true
