class_name Unit
extends Entity
## Base for mobile units. Subclasses implement movement, targeting rules and firing.

var speed := 4.0
var attack_range := 8.0
var damage := 10.0
var fire_interval := 1.0
var cooldown := 0.0
var waypoints := PackedVector3Array()
var waypoint_index := 0
## Explicit attack order (from the player or the AI). Auto-targets are picked when it's out of range.
var order_target: Entity = null
var current_target: Entity = null
var selected := false
var _retarget := 0.0
var _ring: MeshInstance3D


func set_selected(v: bool) -> void:
	selected = v
	if _ring:
		_ring.visible = v


func is_moving() -> bool:
	return waypoint_index < waypoints.size()


func order_valid() -> bool:
	return is_instance_valid(order_target) and order_target.is_alive() and Team.hostile(team, order_target.team)


## Lower = preferred. INF means this unit can't attack that entity at all.
func target_priority(_e: Entity) -> float:
	return INF


func can_attack(e: Entity) -> bool:
	return target_priority(e) < INF


func move_to(_p: Vector3) -> void:
	pass


func attack(_e: Entity) -> void:
	pass


func _process(delta: float) -> void:
	cooldown -= delta
	_retarget -= delta
	if not order_valid():
		order_target = null
	if not _target_ok(current_target):
		current_target = null
	if _retarget <= 0.0:
		_retarget = 0.25
		if order_target != null and _in_range(order_target):
			current_target = order_target
		else:
			current_target = game.pick_target_for_unit(self)
	_update_movement(delta)
	if current_target != null and cooldown <= 0.0 and _ready_to_fire(current_target):
		cooldown = fire_interval
		_fire(current_target)


func _target_ok(e: Variant) -> bool:
	return is_instance_valid(e) and e.is_alive() and Team.hostile(team, e.team) and _in_range(e)


func _in_range(e: Entity) -> bool:
	return e.flat_distance_to(global_position) <= attack_range


func _update_movement(_delta: float) -> void:
	pass


## Units with a traversing weapon return false until it points at the target.
func _ready_to_fire(_target: Entity) -> bool:
	return true


func _fire(_target: Entity) -> void:
	pass


func _make_ring(r: float, y := 0.05) -> void:
	_ring = Mats.add(self, Mats.torus(r, r + 0.15), Mats.glow(Color(0.45, 1.0, 0.6), 2.5), Vector3(0, y, 0), Vector3.ZERO, false)
	_ring.visible = false
