class_name TurretView
extends Node2D
## Draws a Turret: a static base and a 32-direction head in its team's colours (tools/blender/turrets.py).

var turret: Turret
var _head: Sprite2D
var _recoil := 0.0


func setup(p_turret: Turret) -> void:
	turret = p_turret
	var sheet := "turret_" + turret.kind
	add_child(Sheet.sprite(sheet, "", "base_frame", "base_anchor", sheet + "_base"))
	_head = Sheet.sprite(sheet, Sheet.team_variant(turret.team), "frame", "anchor", sheet + "_head")
	add_child(_head)
	WorldView.current.units.add_child(self)
	position = WorldView.to_screen(turret.position)
	_update()


static func muzzle(kind: String) -> Vector2:
	var m: Array = Sheet.meta("turret_" + kind).get("muzzle", [0.8, 0.7])
	return Vector2(float(m[0]), float(m[1]))


func on_fired() -> void:
	_recoil = 1.0


func _process(delta: float) -> void:
	if is_instance_valid(turret):
		_recoil = maxf(0.0, _recoil - delta * 4.0)
		_update()


func _update() -> void:
	_head.frame = Iso.frame_of(turret.yaw, _head.hframes * _head.vframes)
	_head.position = Iso.to_screen(-Iso.forward(turret.yaw) * _recoil * 0.08)


func _draw() -> void:
	if is_instance_valid(turret) and turret.is_alive():
		Fx.draw_team_disc(self, Vector2.ZERO, 0.95, turret.team)


func on_destroyed() -> void:
	queue_redraw()
	_head.modulate = Color(0.3, 0.27, 0.25)
	_head.position += Vector2(randf_range(-4, 4), randf_range(0, 4))
	var smoke := Fx.smoke_column(self, Vector2(0, -16), 0.8)
	var tw := create_tween()
	tw.tween_interval(10.0)
	tw.tween_callback(func() -> void: smoke.emitting = false)
	tw.tween_property(self, "modulate:a", 0.0, 4.0)
	tw.tween_callback(queue_free)
