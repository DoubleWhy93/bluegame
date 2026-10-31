class_name GunshipView
extends Node2D
## Draws a Gunship: a directional aircraft sprite (gunship sheet, or the fighter as a stand-in) lifted to its
## altitude, with a shadow on the ground.

var ship: Gunship
var _sprite: Sprite2D
var _shadow: Node2D


func setup(p_ship: Gunship) -> void:
	ship = p_ship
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


func _process(_delta: float) -> void:
	if not is_instance_valid(ship) or not ship.is_inside_tree():
		return
	visible = true
	var p := ship.position
	position = Iso.to_screen(Vector2(p.x, p.z))
	_sprite.position = Vector2(0, Iso.to_screen(Vector2.ZERO, p.y).y)
	_sprite.frame = Iso.frame_of(ship.heading, _sprite.hframes * _sprite.vframes)
	_shadow.position = position


func on_destroyed() -> void:
	var fall := create_tween()
	fall.tween_property(_sprite, "position:y", 0.0, 0.7).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	fall.parallel().tween_property(_sprite, "rotation", randf_range(-1.0, 1.0), 0.7)
	fall.tween_callback(func() -> void:
		Fx.explosion_at(position, 1.8)
		_shadow.queue_free()
		queue_free())


func _exit_tree() -> void:
	if is_instance_valid(_shadow) and not _shadow.is_queued_for_deletion():
		_shadow.queue_free()
