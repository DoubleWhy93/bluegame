class_name FighterStrike
extends Node3D
## Radar air support: a jet flies in and hits a small area. AA cannot stop it.

var game: Game
var team := Team.PLAYER
var point := Vector3.ZERO
var _marker: Node2D
var _jet: Sprite2D
var _airframe: MeshInstance3D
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
	var heading := Iso.heading_of(Vector2(-side, 0.0))
	if view.river and view.river.meshes.has("Fighter"):
		_airframe = view.river.spawn("Fighter",point)
		_airframe.hide()
		_airframe.scale = Vector3.ONE*1.36
		_airframe.rotation.y = heading
		_airframe.set_instance_shader_parameter("vehicle",true)
		_airframe.set_instance_shader_parameter("paint",color)
		for wing in [-1.0,1.0]:
			_trail(Vector3(wing*1.2,-0.05,0.91),Vector2(0.28,4.4),false)
			_trail(Vector3(wing*0.13,0.02,1.46),Vector2(0.27,1.13),true)
	else:
		_jet = Sheet.sprite("fighter", Sheet.team_variant(team))
		_jet.frame = Iso.frame_of(heading, _jet.hframes * _jet.vframes)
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
	tw.tween_callback(queue_free)


func _trail(socket: Vector3, size: Vector2, hot: bool) -> void:
	var strip := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = size
	strip.mesh = quad
	strip.position = socket + Vector3.BACK*size.y*0.5
	strip.rotation.x = -PI*0.5
	strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/jet_wake.gdshader")
	material.set_shader_parameter("hot",hot)
	strip.material_override = material
	_airframe.add_child(strip)


func _exit_tree() -> void:
	for item in [_jet,_shadow,_airframe,_marker]:
		if is_instance_valid(item) and not item.is_queued_for_deletion():
			item.queue_free()


func _process(delta: float) -> void:
	_pulse += delta * 12.0
	if is_instance_valid(_marker):
		_marker.queue_redraw()


func _place_jet(f: float, a: Vector3, b: Vector3) -> void:
	var p := a.lerp(b, f)
	if _airframe:
		_airframe.position = p
		var climb := smoothstep(-5.0,8.0,(p.x-point.x)*-signf(_airframe.rotation.y))
		_airframe.rotation.x = lerpf(-0.043,0.1,climb)
		_airframe.rotation.z = lerpf(0.13,-0.37,climb)
		_airframe.show()
		return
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
