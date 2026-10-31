class_name Dropship
extends Gunship
## A one-use transport: flies to a point, sets its tanks down and leaves. It never shoots, and AA can bring
## it down on the way in, with the tanks still aboard.

const LAND_HEIGHT := 1.4

var _landed := 0.0


func target_priority(_e: Entity) -> float:
	return INF


func _update_movement(delta: float) -> void:
	if _leaving:
		super._update_movement(delta)
		return
	var to := Vector3(point.x - global_position.x, 0.0, point.z - global_position.z)
	var pos := global_position
	if to.length() > 0.5:
		var vel := to.normalized() * speed
		heading = rotate_toward(heading, atan2(-vel.x, -vel.z), delta * 2.5)
		pos += vel * minf(delta, to.length() / speed)
	var low := to.length() < 8.0
	pos.y = move_toward(pos.y, LAND_HEIGHT if low else 4.5, delta * 2.0)
	global_position = pos
	if to.length() <= 0.5 and pos.y <= LAND_HEIGHT + 0.05:
		_landed += delta
		if _landed >= 1.0:
			_unload()


func _unload() -> void:
	var d: Dictionary = Defs.AIRCRAFT.dropship
	var c := Defs.world_to_cell(point)
	for i in int(d.tanks):
		game.drop_tank(team, String(d.tank), int(d.tier), c + Vector2i(i * 2 - 2, 2))
	_leaving = true


func _fire(_target: Entity) -> void:
	pass
