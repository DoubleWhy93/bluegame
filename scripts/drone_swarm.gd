class_name DroneSwarm
extends Node3D
## Airfield air support: small one-way drones dive on a marked area one after another. Each hits a small
## spot and is gone, so AA cannot stop them; spread out and they do little.

var game: Game
var team := Team.PLAYER
var point := Vector3.ZERO
var _marker: Node2D
var _left := 0


func _ready() -> void:
	var d: Dictionary = Defs.AIRCRAFT.drone
	var color := Team.color(team)
	var r := float(d.scatter) + float(d.radius)
	_marker = Node2D.new()
	_marker.position = WorldView.to_screen(point)
	_marker.draw.connect(func() -> void:
		Fx.draw_ground_ring(_marker, Vector2.ZERO, r, Color(color, 0.9), 3.0)
		Fx.draw_ellipse(_marker, Vector2.ZERO, r, Color(color, 0.1)))
	WorldView.current.markers.add_child(_marker)
	_left = int(d.count)
	var side := -1.0 if team == Team.PLAYER else 1.0
	for i in _left:
		var a := randf() * TAU
		var hit := point + Vector3(cos(a), 0.0, sin(a)) * randf_range(0.0, float(d.scatter))
		var start := hit + Vector3(side * 50.0, 16.0, randf_range(-8.0, 8.0))
		_launch(start, hit, 1.2 + i * 0.28)


func _launch(start: Vector3, hit: Vector3, time: float) -> void:
	var sprite := Sheet.sprite("drone", Sheet.team_variant(team))
	var to := Vector2(hit.x - start.x, hit.z - start.z)
	sprite.frame = Iso.frame_of(Iso.heading_of(to.normalized()), sprite.hframes * sprite.vframes)
	WorldView.current.air.add_child(sprite)
	_place(0.0, sprite, start, hit)
	var tw := create_tween()
	tw.tween_method(_place.bind(sprite, start, hit), 0.0, 1.0, time)
	tw.tween_callback(func() -> void:
		var d: Dictionary = Defs.AIRCRAFT.drone
		sprite.queue_free()
		game.damage_area(team, hit, float(d.radius), float(d.damage))
		Fx.explosion(game.world, hit + Vector3.UP * 0.4, 1.1)
		_left -= 1
		if _left <= 0:
			_marker.queue_free()
			queue_free())


func _place(f: float, sprite: Sprite2D, a: Vector3, b: Vector3) -> void:
	var p := a.lerp(b, f)
	sprite.position = WorldView.to_screen(WorldView.on_ground(p))
	sprite.position.y += Iso.to_screen(Vector2.ZERO, p.y).y
