class_name GunshipView
extends Node2D
## First Light aircraft share a grounded shadow and damage response.
## Classic missions retain their directional sheets.

var ship: Gunship
var _sprite: Sprite2D
var _shadow: Node2D
var _airframe: MeshInstance3D
var _main: MeshInstance3D
var _tail: MeshInstance3D
var _phase := 0.0
var _last_heading := 0.0
var _transport := false
var _bomber := false
var _wash: CPUParticles2D


func setup(p_ship: Gunship) -> void:
	ship = p_ship
	var river := WorldView.current.river
	var model: String = {"gunship":"Gunship", "dropship":"Dropship", "bomber":"Bomber"}.get(ship.plane,"")
	if river and river.meshes.has(model):
		_transport = model == "Dropship"
		_bomber = model == "Bomber"
		_airframe = river.spawn(model,ship.position)
		_airframe.hide()
		_airframe.set_instance_shader_parameter("vehicle",true)
		_airframe.set_instance_shader_parameter("paint",Team.color(ship.team))
		if _bomber:
			_airframe.scale = Vector3.ONE*1.25
		else:
			_setup_rotors()
		# Soft ground reference below the aircraft. The sun casts the
		# longer directional shadow separately.
		_shadow = Node2D.new()
		_shadow.scale.y = sin(Iso.ELEVATION)
		_shadow.hide()
		var shade := Sprite2D.new()
		shade.texture = WorldView.current.soft
		var footprint := Vector2(3.5,6.1) if _transport else Vector2(2.56,4.34)
		if _bomber:
			footprint = Vector2(6.2,4.7)
			shade.self_modulate.a = 0.48
		shade.scale = footprint*Iso.PPM/shade.texture.get_width()
		shade.modulate = Color(0.05,0.04,0.025,0.48)
		_shadow.add_child(shade)
		if _transport:
			_setup_wash()
		river.ground_marks.add_child(_shadow)
		WorldView.current.air.add_child(self)
		visible = false
		return
	var sheet := ship.plane if not Sheet.meta(ship.plane).is_empty() else "fighter"
	_sprite = Sheet.sprite(sheet, Sheet.team_variant(ship.team))
	if sheet == "fighter":
		_sprite.scale *= 1.25
	add_child(_sprite)
	_shadow = Node2D.new()
	_shadow.draw.connect(func() -> void: Fx.draw_ellipse(_shadow, Vector2.ZERO, 1.2, Color(0, 0, 0, 0.3)))
	WorldView.current.shadows.add_child(_shadow)
	WorldView.current.air.add_child(self)
	visible = false


func _setup_rotors() -> void:
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/rotor.gdshader")
	if _transport:
		_main = _rotor(material,3.5,Vector3(0,1.26,-1.6))
		_tail = _rotor(material,3.5,Vector3(0,1.68,1.75))
		_tail.rotation.x = -PI*0.5
		_main.set_instance_shader_parameter("blades",3.0)
		_tail.set_instance_shader_parameter("blades",3.0)
	else:
		_main = _rotor(material,3.0,Vector3(0,0.96,-0.05))
		_tail = _rotor(material,0.60,Vector3(0.12,0.66,1.88))
		_tail.rotation.y = PI*0.5
		_tail.set_instance_shader_parameter("blades",2.0)
	_main.rotation.x = -PI*0.5


func _setup_wash() -> void:
	_wash = CPUParticles2D.new()
	_wash.emitting = false
	# Leave suspended dust behind as the transport pulls away.
	_wash.local_coords = false
	_wash.texture = WorldView.current.soft
	_wash.amount = 78
	_wash.lifetime = 0.82
	_wash.gravity = Vector2.ZERO
	_wash.spread = 180.0
	_wash.initial_velocity_min = Iso.PPM*3.3
	_wash.initial_velocity_max = Iso.PPM*5.4
	_wash.scale_amount_min = Iso.PPM*1.2/_wash.texture.get_width()
	_wash.scale_amount_max = _wash.scale_amount_min*2.1
	var haze := Gradient.new()
	haze.colors = PackedColorArray([Color(0.67,0.5,0.31,0), Color(0.79,0.63,0.41,0.24), Color(0.86,0.72,0.54,0)])
	haze.offsets = PackedFloat32Array([0.0,0.46,1.0])
	_wash.color_ramp = haze
	_shadow.add_child(_wash)


func _rotor(material: ShaderMaterial, diameter: float, hub: Vector3) -> MeshInstance3D:
	var rotor := MeshInstance3D.new()
	var disc := QuadMesh.new()
	disc.size = Vector2.ONE*diameter
	rotor.mesh = disc
	rotor.material_override = material
	rotor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rotor.position = hub
	_airframe.add_child(rotor)
	return rotor


func release_bomb(impact: Vector3, duration: float) -> void:
	if not _bomber:
		return
	var river := WorldView.current.river
	# Parent to the world so a released bomb survives the bomber's destruction.
	var start := Vector3(impact.x,ship.global_position.y-0.6,impact.z)
	start += Vector3.BACK.rotated(Vector3.UP,ship.heading)*0.58
	var bomb := river.spawn("Bomb",start)
	bomb.rotation = Vector3(1.22,ship.heading,0)
	bomb.scale = Vector3.ONE*1.25
	var fall := bomb.create_tween()
	fall.tween_property(bomb,"position:y",impact.y,duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	fall.parallel().tween_property(bomb,"position:x",impact.x,duration)
	fall.parallel().tween_property(bomb,"rotation:x",0.0,duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	fall.tween_callback(bomb.queue_free)


func tracer_origin(fallback: Vector3) -> Vector3:
	if _airframe and _airframe.visible:
		return _airframe.to_global(Vector3(0,-0.18,-1.825))
	return fallback


func _process(delta: float) -> void:
	if _main:
		_phase = fposmod(_phase+delta*25.0,TAU)
		_main.set_instance_shader_parameter("phase",_phase)
		_tail.set_instance_shader_parameter("phase",PI/3.0-_phase if _transport else -_phase*3.0)
	if not is_instance_valid(ship) or not ship.is_inside_tree():
		return
	visible = true
	var p := ship.position
	position = Iso.to_screen(Vector2(p.x, p.z))
	if _airframe:
		var turn := angle_difference(_last_heading,ship.heading)/maxf(delta,0.001) if _airframe.visible else 0.0
		_last_heading = ship.heading
		_shadow.position = position
		_shadow.get_child(0).rotation = ship.heading * -1.0 + PI*0.25
		_shadow.show()
		_airframe.position = p
		var flight := smoothstep(Dropship.LAND_HEIGHT,4.5,p.y) if _transport else 1.0
		if _wash:
			_wash.emitting = flight < 0.42
		var bank := clampf(turn*0.13,-0.36,0.36)*flight
		var pitch := 0.0 if _bomber else -0.065*flight
		_airframe.rotation = Vector3(pitch,ship.heading,lerpf(_airframe.rotation.z,bank,1.0-exp(-delta*5.0)))
		_airframe.set_instance_shader_parameter("damage",0.69*(1.0-ship.hp/ship.max_hp))
		_airframe.show()
		return
	_sprite.position = Vector2(0, Iso.to_screen(Vector2.ZERO, p.y).y)
	_sprite.frame = Iso.frame_of(ship.heading, _sprite.hframes * _sprite.vframes)
	_shadow.position = position


func on_destroyed() -> void:
	var fall := create_tween()
	if _airframe:
		_airframe.set_instance_shader_parameter("damage",1.4)
		fall.tween_property(_airframe,"position:y",0.57 if _transport else 0.32,0.7).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		fall.parallel().tween_property(_airframe,"rotation:z",randf_range(-1.0,1.0),0.7)
		fall.tween_callback(func() -> void:
			Fx.explosion_at(position,1.8)
			queue_free())
		return
	fall.tween_property(_sprite, "position:y", 0.0, 0.7).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	fall.parallel().tween_property(_sprite, "rotation", randf_range(-1.0, 1.0), 0.7)
	fall.tween_callback(func() -> void:
		Fx.explosion_at(position, 1.8)
		_shadow.queue_free()
		queue_free())


func _exit_tree() -> void:
	if is_instance_valid(_airframe):
		_airframe.queue_free()
	if is_instance_valid(_shadow) and not _shadow.is_queued_for_deletion():
		_shadow.queue_free()
