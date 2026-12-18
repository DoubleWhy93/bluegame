class_name BomberRun
extends Gunship
## A one-use bomber: flies in from its side of the map and carpet-bombs a line through the target point,
## along its flight path. It hits very hard but is slow and thin-skinned: unlike the fighter strike it's a
## real aircraft, and about four AA turrets over the target shoot it down before the run is finished.

const ALTITUDE := 8.0
const APPROACH := 70.0
const FALL_TIME := 0.45

var _dir := Vector3.ZERO
var _first := Vector3.ZERO
var _bombs := 0
var _spacing := 0.0
var _released := 0
var _marker: Node2D
var _engines: AudioStreamPlayer2D


func _ready() -> void:
	var d: Dictionary = Defs.AIRCRAFT.bomber
	_dir = Vector3(-1.0 if team == Team.PLAYER else 1.0, 0.0, 0.0)
	_bombs = int(d.bombs)
	_spacing = float(d.spacing)
	var half := (_bombs - 1) * 0.5 * _spacing
	_first = point - _dir * half
	heading = atan2(-_dir.x, -_dir.z)
	global_position = point - _dir * APPROACH + Vector3.UP * ALTITUDE
	_engines = Sfx.at("bomber", global_position)
	# Marker: the strip that will be bombed.
	_marker = Node2D.new()
	var color := Team.color(team)
	_marker.draw.connect(func() -> void:
		var a := WorldView.to_screen(point - _dir * half)
		var b := WorldView.to_screen(point + _dir * half)
		_marker.draw_line(a, b, Color(color, 0.8), 3.0)
		Fx.draw_ground_ring(_marker, a, float(d.radius), Color(color, 0.6))
		Fx.draw_ground_ring(_marker, b, float(d.radius), Color(color, 0.6)))
	WorldView.current.markers.add_child(_marker)


func _exit_tree() -> void:
	if is_instance_valid(_engines):
		_engines.stop()
	if is_instance_valid(_marker):
		_marker.queue_free()


func target_priority(_e: Entity) -> float:
	return INF


func _update_movement(delta: float) -> void:
	global_position += _dir * speed * delta
	if is_instance_valid(_engines):
		_engines.global_position = WorldView.to_screen(WorldView.on_ground(global_position))
	var along := (global_position - _first).dot(_dir)
	# Bombs leave the bay as the bomber passes each point and land a moment later, even if it goes down.
	while _released < _bombs and along >= _released * _spacing:
		var p := _first + _dir * (_released * _spacing)
		(view as GunshipView).release_bomb(p, FALL_TIME)
		get_tree().create_timer(FALL_TIME).timeout.connect(game.bomb_landed.bind(team, p))
		_released += 1
	if along > APPROACH * 2.0:
		game.on_entity_destroyed(self)
		view.queue_free()
		queue_free()


func _fire(_target: Entity) -> void:
	pass
