class_name UfoView
extends Node2D
## Draws a UFO: a spinning 16-frame sprite lifted to its altitude (tools/blender/ufo.py), a soft shadow on
## the ground below, a downward glow light, and a tilt toward where it's flying.

var ufo: Ufo
var _sprite: Sprite2D
var _shadow: Node2D
var _glow: PointLight2D
var _spin := 0.0
var _last := Vector3.ZERO


func setup(p_ufo: Ufo) -> void:
	ufo = p_ufo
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
	if is_instance_valid(ufo) and ufo.is_inside_tree():
		_update(delta)
		visible = true
	queue_redraw()


func _update(delta: float) -> void:
	var p := ufo.position
	var ground := Vector2(p.x, p.z)
	# Sorted by its ground point; the sprite itself is lifted by the altitude.
	position = Iso.to_screen(ground)
	_sprite.position = Vector2(0, Iso.to_screen(Vector2.ZERO, p.y).y)
	_shadow.position = position
	_spin += delta * 10.0
	_sprite.frame = int(_spin) % int(Sheet.meta("ufo").get("frames", 1))
	if delta > 0.0:
		var vel := (p - _last) / delta
		_sprite.rotation = lerp_angle(_sprite.rotation, clampf(Iso.to_screen(Vector2(vel.x, vel.z)).x * 0.0012, -0.2, 0.2), minf(1.0, delta * 4.0))
	_last = p


func _draw() -> void:
	if is_instance_valid(ufo) and ufo.selected:
		Fx.draw_ground_ring(self, Vector2.ZERO, 1.6, Color(0.45, 1.0, 0.6, 0.9))


func on_destroyed() -> void:
	# Falls out of the sky and blows up on the ground.
	var fall := create_tween()
	var ground_y := 0.0
	fall.tween_property(_sprite, "position:y", ground_y, 0.6).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	fall.parallel().tween_property(_sprite, "rotation", randf_range(-0.8, 0.8), 0.6)
	fall.tween_callback(func() -> void:
		Fx.explosion_at(position, 1.8)
		_shadow.queue_free()
		queue_free())
