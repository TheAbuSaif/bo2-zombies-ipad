class_name PointsManager
extends Node
## Exact BO2 Zombies point economy.

signal points_changed(total: int, delta: int, reason: StringName)

const START_POINTS: int = 500
const HIT_POINTS: int = 10
const BODY_KILL_POINTS: int = 60
const HEADSHOT_KILL_POINTS: int = 100
const MELEE_KILL_POINTS: int = 130

var points: int = START_POINTS


func _ready() -> void:
	add_to_group(&"points_manager")


func reset() -> void:
	points = START_POINTS
	points_changed.emit(points, 0, &"reset")


func can_afford(cost: int) -> bool:
	return points >= cost


func add_points(amount: int, reason: StringName = &"") -> void:
	if amount == 0:
		return
	points = max(points + amount, 0)
	points_changed.emit(points, amount, reason)


func try_spend(cost: int, reason: StringName = &"purchase") -> bool:
	if cost < 0 or points < cost:
		return false
	points -= cost
	points_changed.emit(points, -cost, reason)
	return true
