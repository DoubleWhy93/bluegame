class_name DroneSwarm
extends Node3D
## Airfield air support: small one-way drones dive on a marked area one after another. Each hits a small
## spot and is gone, so AA cannot stop them; spread out and they do little.

var game: Game
var team := Team.PLAYER
var point := Vector3.ZERO
var _marker: Node2D
var _left := 0
var _prop_material: ShaderMaterial
var _airframes: Array[MeshInstance3D] = []


func _ready() -> void:
	var d: Dictionary = Defs.AIRCRAFT.drone
	var color := Team.color(team)
	var r := float(d.scatter) + float(d.radius)
	_marker = Node2D.new()
	_marker.position = WorldView.to_screen(point)
	_marker.draw.connect(func() -> void:
		Fx.draw_ground_ring(_marker, Vector2.ZERO, r, Color(color, 0.9), 3.0)
		Fx.draw_ellipse(_marker, Vector2.ZERO, r, Color(color, 0.1)))
	var view := WorldView.current
	if view.river:
		view.river.ground_marks.add_child(_marker)
	else:
		view.markers.add_child(_marker)
	_left = int(d.count)
	var side := -1.0 if team == Team.PLAYER else 1.0
	for i in _left:
		var a := randf() * TAU
		var hit := point + Vector3(cos(a), 0.0, sin(a)) * randf_range(0.0, float(d.scatter))
		var start := hit + Vector3(side * 50.0, 16.0, randf_range(-8.0, 8.0))
		_launch(start, hit, 1.2 + i * 0.28)


func _launch(start: Vector3, hit: Vector3, time: float) -> void:
	var river := WorldView.current.river
	var to := Vector2(hit.x - start.x, hit.z - start.z)
	var yaw := Iso.heading_of(to.normalized())
	var tw := create_tween()
	var visual: Node
	if river and river.meshes.has("Drone"):
		var drone := river.spawn("Drone",start)
		_airframes.append(drone)
		drone.rotation.y = yaw
		drone.scale = Vector3.ONE*1.23
		drone.set_instance_shader_parameter("vehicle",true)
		drone.set_instance_shader_parameter("paint",Team.color(team))
		var prop := _propeller(drone)
		tw.tween_method(_dive.bind(drone,prop,start,hit,time),0.0,1.0,time)
		visual = drone
	else:
		var sprite := Sheet.sprite("drone", Sheet.team_variant(team))
		sprite.frame = Iso.frame_of(yaw, sprite.hframes * sprite.vframes)
		WorldView.current.air.add_child(sprite)
		_place(0.0, sprite, start, hit)
		tw.tween_method(_place.bind(sprite, start, hit), 0.0, 1.0, time)
		visual = sprite
	tw.tween_callback(func() -> void:
		var d: Dictionary = Defs.AIRCRAFT.drone
		visual.queue_free()
		game.damage_area(team, hit, float(d.radius), float(d.damage))
		Fx.explosion(game.world, hit + Vector3.UP * 0.4, 1.1)
		_left -= 1
		if _left <= 0:
			_marker.queue_free()
			queue_free())


func _propeller(drone: MeshInstance3D) -> MeshInstance3D:
	if not _prop_material:
		_prop_material = ShaderMaterial.new()
		_prop_material.shader = preload("res://shaders/rotor.gdshader")
	var prop := MeshInstance3D.new()
	var disc := QuadMesh.new()
	disc.size = Vector2.ONE*0.51
	prop.mesh = disc
	prop.material_override = _prop_material
	prop.set_instance_shader_parameter("blades",3.0)
	prop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	prop.position = Vector3(0,0.025,0.642)
	drone.add_child(prop)
	return prop


func _dive(f: float, drone: MeshInstance3D, prop: MeshInstance3D, a: Vector3, b: Vector3, duration: float) -> void:
	# Follow the tangent of the visual dive. The hit point and time are
	# shared with the original sprite path.
	var p := a.lerp(b,f)
	# A shallow approach keeps the following drones visible at tactical zoom.
	p.y = lerpf(a.y,b.y,0.66*f+0.34*f*f*f)
	drone.position = p
	var distance := Vector2(b.x-a.x,b.z-a.z).length()
	drone.rotation.x = atan2((0.66+1.02*f*f)*(b.y-a.y),distance)
	drone.rotation.z = 0.39*sin(f*8.0+duration*5.0)*(1.0-smoothstep(0.84,1.0,f))
	prop.set_instance_shader_parameter("phase",f*duration*57.0)


func _exit_tree() -> void:
	for drone in _airframes:
		if is_instance_valid(drone) and not drone.is_queued_for_deletion():
			drone.queue_free()
	if is_instance_valid(_marker) and not _marker.is_queued_for_deletion():
		_marker.queue_free()


func _place(f: float, sprite: Sprite2D, a: Vector3, b: Vector3) -> void:
	var p := a.lerp(b, f)
	sprite.position = WorldView.to_screen(WorldView.on_ground(p))
	sprite.position.y += Iso.to_screen(Vector2.ZERO, p.y).y
