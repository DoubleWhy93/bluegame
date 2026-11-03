class_name FighterStrike
extends Node3D
## Radar air support: a jet flies in and hits a small area. AA cannot stop it.

var game: Game
var team := Team.PLAYER
var point := Vector3.ZERO
var _marker: Node2D
var _jet: Sprite2D
var _shadow: Node2D
var _pulse := 0.0


func _ready() -> void:
	Sfx.at("jet", point)
	var color := Team.color(team)
	var r: float = Defs.STRIKE.radius
	var delay: float = Defs.STRIKE.delay
	var view := WorldView.current
	_marker = Node2D.new()
	_marker.position = WorldView.to_screen(point)
	_marker.draw.connect(func() -> void:
		Fx.draw_ground_ring(_marker, Vector2.ZERO, r * (0.92 + 0.08 * sin(_pulse)), Color(color, 0.9), 3.0)
		Fx.draw_ellipse(_marker, Vector2.ZERO, r, Color(color, 0.12)))
	view.markers.add_child(_marker)

	# Jets come in from their own side of the map, flying along the world x axis.
	var side := -1.0 if team == Team.PLAYER else 1.0
	_jet = Sheet.sprite("fighter", Sheet.team_variant(team))
	_jet.frame = Iso.frame_of(Iso.heading_of(Vector2(-side, 0.0)), _jet.hframes * _jet.vframes)
	view.air.add_child(_jet)
	_shadow = Node2D.new()
	_shadow.draw.connect(func() -> void: Fx.draw_ellipse(_shadow, Vector2.ZERO, 1.0, Color(0, 0, 0, 0.3)))
	view.shadows.add_child(_shadow)
	var start := point + Vector3(side * 70.0, 10.0, 0.0)
	var over := point + Vector3(0.0, 7.0, 0.0)
	var leave := point + Vector3(-side * 70.0, 14.0, 0.0)
	var tw := create_tween()
	tw.tween_method(_place_jet.bind(start, over), 0.0, 1.0, delay)
	tw.tween_callback(_impact)
	tw.tween_method(_place_jet.bind(over, leave), 0.0, 1.0, 1.6)
	tw.tween_callback(func() -> void:
		_jet.queue_free()
		_shadow.queue_free()
		queue_free())


func _process(delta: float) -> void:
	_pulse += delta * 12.0
	if is_instance_valid(_marker):
		_marker.queue_redraw()


func _place_jet(f: float, a: Vector3, b: Vector3) -> void:
	var p := a.lerp(b, f)
	_jet.position = WorldView.to_screen(WorldView.on_ground(p))
	_jet.offset.y = 0.0
	_jet.position.y += Iso.to_screen(Vector2.ZERO, p.y).y
	_shadow.position = WorldView.to_screen(WorldView.on_ground(p))


func _impact() -> void:
	var r: float = Defs.STRIKE.radius
	game.damage_area(team, point, r, Defs.STRIKE.damage)
	Fx.explosion(game.world, point + Vector3.UP * 0.5, 2.4)
	for i in 4:
		var a := randf() * TAU
		var off := Vector3(cos(a), 0.0, sin(a)) * randf_range(0.8, r)
		Fx.explosion(game.world, point + off + Vector3.UP * 0.4, randf_range(1.0, 1.6))
	_marker.queue_free()
