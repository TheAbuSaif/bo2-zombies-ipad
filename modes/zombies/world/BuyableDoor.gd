class_name BuyableDoor
extends Interactable
## Point-buyable doorway/debris barrier that unlocks a zone and enables its
## NavigationLink3D bridge in O(1) with zero runtime NavMesh rebake hitch.

signal door_opened(door: BuyableDoor)

@export var door_label: String = "Diner"
@export var cost: int = 750
@export var target_zone: StringName = &"diner"
@export var nav_link_path: NodePath = NodePath("")

@onready var _blocker_shape: CollisionShape3D = $BlockerBody/BlockerShape
@onready var _nav_blocker: NavigationObstacle3D = get_node_or_null("NavBlocker") as NavigationObstacle3D
@onready var _door_visual: Node3D = $DoorVisual
@onready var _label: Label3D = $DoorVisual/DoorLabel

var is_opened: bool = false
var _nav_link: NavigationLink3D = null


func _ready() -> void:
	super._ready()
	add_to_group(&"buyable_doors")
	if not nav_link_path.is_empty():
		_nav_link = get_node_or_null(nav_link_path) as NavigationLink3D
	_refresh_visuals()


func get_interact_prompt(_actor: Node) -> String:
	if is_opened:
		return ""
	return "Press [F] to Open %s [Cost: %d]" % [door_label, cost]


func interact(_actor: Node) -> bool:
	if is_opened:
		return false
	var pm: PointsManager = get_tree().get_first_node_in_group(&"points_manager") as PointsManager
	if pm == null or not pm.try_spend(cost, &"door_buy"):
		AudioManager.play_2d(&"buy_deny", -5.0, 1.0)
		return false

	is_opened = true
	_refresh_visuals()
	var zm: ZoneManager = get_tree().get_first_node_in_group(&"zone_manager") as ZoneManager
	if zm != null:
		zm.unlock_zone(target_zone)
	door_opened.emit(self)
	AudioManager.play_3d(&"door_open", global_position, -2.0, 1.0)
	return true


func reset_door() -> void:
	is_opened = false
	_refresh_visuals()


func _refresh_visuals() -> void:
	if _label != null:
		_label.text = "%s\n%d" % [door_label.to_upper(), cost]
	if _door_visual != null:
		_door_visual.visible = not is_opened
	if _blocker_shape != null:
		_blocker_shape.set_deferred(&"disabled", is_opened)
	if _nav_blocker != null:
		_nav_blocker.affect_navigation_mesh = not is_opened
		_nav_blocker.carve_navigation_mesh = not is_opened
	set_deferred(&"monitorable", not is_opened)
	if _nav_link != null:
		_nav_link.enabled = is_opened
