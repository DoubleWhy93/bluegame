class_name UfoView
extends Node2D
## First Light uses a spinning saucer with a ventral projector. Classic missions
## keep the original directional sheet and ground light.

var ufo: Ufo
var _sprite: Sprite2D
var _shadow: Node2D
var _glow: PointLight2D
var _spin := 0.0
var _last := Vector3.ZERO
var _disc: MeshInstance3D
var _tilt := Vector3.UP
var _falling := false


func setup(p_ufo: Ufo) -> void:
	ufo = p_ufo
	var world := WorldView.current
	if world.river and world.river.meshes.has("Saucer"):
		_disc = world.river.spawn("Saucer",ufo.position)
		_disc.set_instance_shader_parameter("vehicle",true)
		_disc.set_instance_shader_parameter("paint",Team.color(ufo.team))
		_disc.hide()
		var shade := Sprite2D.new()
		shade.texture = world.soft
		shade.scale = Vector2(1.0,sin(Iso.ELEVATION))*3.95*Iso.PPM/shade.texture.get_width()
		shade.modulate = Color(0.04,0.032,0.021,0.46)
		_shadow = shade
		_shadow.hide()
		world.river.ground_marks.add_child(_shadow)
		world.air.add_child(self)
		_spin = randf()*16.0
		visible = false
		return
	_sprite = Sheet.sprite("ufo", Sheet.team_variant(ufo.team))
	add_child(_sprite)
	_shadow = Node2D.new()
	_shadow.draw.connect(func() -> void:
		Fx.draw_ellipse(_shadow, Vector2.ZERO, 1.25, Color(0, 0, 0, 0.35)))
	WorldView.current.shadows.add_child(_shadow)
	_glow = Fx.light(Team.color(ufo.team).lerp(Color.WHITE, 0.4), 0.9, 3.5)
	_shadow.add_child(_glow)
	WorldView.current.air.add_child(self)
	_last = ufo.position
	_spin = randf() * 16.0
	visible = false


func _process(delta: float) -> void:
	if not _falling and is_instance_valid(ufo) and ufo.is_inside_tree():
		_update(delta)
		visible = true
	queue_redraw()


func _update(delta: float) -> void:
	var p := ufo.position
	var ground := Vector2(p.x, p.z)
	# Sorted by its ground point; the sprite itself is lifted by the altitude.
	position = Iso.to_screen(ground)
	_shadow.position = position
	_spin += delta * 10.0
	if _disc:
		var motion := (p-_last)/maxf(delta,0.001) if _disc.visible else Vector3.ZERO
		motion.y = 0.0
		_tilt = _tilt.lerp(Vector3.UP+motion.limit_length(6.0)*0.035,1.0-exp(-delta*5.0))
		_disc.basis = Basis(Quaternion(Vector3.UP,_tilt.normalized()))*Basis(Vector3.UP,_spin*TAU/16.0)
		_disc.position = p
		_disc.set_instance_shader_parameter("damage",0.68*(1.0-ufo.hp/ufo.max_hp))
		_disc.show()
		_shadow.show()
		_last = p
		return
	_sprite.position = Vector2(0, Iso.to_screen(Vector2.ZERO, p.y).y)
	_sprite.frame = int(_spin) % int(Sheet.meta("ufo").get("frames", 1))
	if delta > 0.0:
		var vel := (p - _last) / delta
		_sprite.rotation = lerp_angle(_sprite.rotation, clampf(Iso.to_screen(Vector2(vel.x, vel.z)).x * 0.0012, -0.2, 0.2), minf(1.0, delta * 4.0))
	_last = p


func _draw() -> void:
	if is_instance_valid(ufo) and ufo.selected:
		Fx.draw_ground_ring(self, Vector2.ZERO, 1.6, Color(0.45, 1.0, 0.6, 0.9))


func fire_beam(hit: Vector3) -> void:
	var color := Team.color(ufo.team).lightened(0.3)
	if not _disc:
		Fx.tracer(ufo.game.world,ufo.global_position+Vector3.DOWN*0.45,hit,Color(color.r*2.5,color.g*2.5,color.b*2.5),0.07,0.12)
		return
	var river := WorldView.current.river
	var source := ufo.global_position-_disc.basis.y*0.49
	var axis := (source-hit).normalized()
	var across := axis.cross(river.camera.global_basis.z)
	if across.length_squared() < 0.0001:
		across = river.camera.global_basis.x
	across = across.normalized()
	var beam := MeshInstance3D.new()
	var strip := QuadMesh.new()
	strip.size = Vector2(0.76,source.distance_to(hit))
	beam.mesh = strip
	beam.position = (source+hit)*0.5
	beam.basis = Basis(across,axis,across.cross(axis))
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pulse := ShaderMaterial.new()
	pulse.shader = preload("res://shaders/saucer_pulse.gdshader")
	pulse.set_shader_parameter("tint",Team.color(ufo.team))
	beam.material_override = pulse
	river.add_child(beam)
	var flash := OmniLight3D.new()
	flash.light_color = color
	flash.light_energy = 3.1
	flash.omni_range = 2.4
	beam.add_child(flash)
	flash.global_position = source-Vector3.UP*0.25
	var fade := beam.create_tween()
	fade.tween_method(func(value: float) -> void: pulse.set_shader_parameter("strength",value),1.0,0.0,0.17)
	fade.parallel().tween_property(flash,"light_energy",0.0,0.17)
	fade.tween_callback(beam.queue_free)


func on_destroyed() -> void:
	# Falls out of the sky and blows up on the ground.
	var fall := create_tween()
	_falling = true
	if _disc:
		_disc.set_instance_shader_parameter("damage",1.4)
		fall.tween_property(_disc,"position:y",0.52,0.6).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		fall.parallel().tween_property(_disc,"rotation:z",randf_range(-0.8,0.8),0.6)
		fall.parallel().tween_property(_disc,"rotation:y",1.9,0.6).as_relative()
		fall.tween_callback(func() -> void:
			Fx.explosion_at(position,1.8)
			queue_free())
		return
	var ground_y := 0.0
	fall.tween_property(_sprite, "position:y", ground_y, 0.6).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	fall.parallel().tween_property(_sprite, "rotation", randf_range(-0.8, 0.8), 0.6)
	fall.tween_callback(func() -> void:
		Fx.explosion_at(position, 1.8)
		_shadow.queue_free()
		queue_free())


func _exit_tree() -> void:
	if is_instance_valid(_disc):
		_disc.queue_free()
	if is_instance_valid(_shadow) and not _shadow.is_queued_for_deletion():
		_shadow.queue_free()
