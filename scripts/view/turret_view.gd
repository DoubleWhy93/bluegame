class_name TurretView
extends Node2D
## First Light uses separate fixed and rotating meshes. Classic uses the original sheets.

var turret: Turret
var _head: Sprite2D
var _recoil := 0.0
var _foundation: MeshInstance3D
var _mount: MeshInstance3D
var _pad: MeshInstance3D


func setup(p_turret: Turret) -> void:
	turret = p_turret
	var sheet := "turret_" + turret.kind
	var river := WorldView.current.river
	if river and river.meshes.has("Fort_head_"+turret.kind) and river.meshes.has("Fort_base_"+turret.kind):
		_foundation = river.spawn("Fort_base_"+turret.kind,turret.position)
		_mount = river.spawn("Fort_head_"+turret.kind,turret.position)
		var offset := Vector2(turret.position.x,turret.position.z)*0.37
		for part in [_foundation,_mount]:
			part.set_instance_shader_parameter("vehicle",true)
			part.set_instance_shader_parameter("paint",Team.color(turret.team))
			part.set_instance_shader_parameter("wear_offset",offset)
		_pad = MeshInstance3D.new()
		_pad.mesh = river.contact
		_pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_foundation.add_child(_pad)
		_pad.position.y = 0.09
		_pad.set_instance_shader_parameter("emplacement",true)
		_pad.set_instance_shader_parameter("owner_colour",Team.color(turret.team))
	else:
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
	if _mount:
		_mount.rotation.y = turret.yaw
		_mount.position = _foundation.position + _mount.basis.z * (0.08*_recoil)
		var wear := clampf(1.0-turret.hp/turret.max_hp,0.0,1.0)
		_mount.set_instance_shader_parameter("damage",wear*0.69)
		_foundation.set_instance_shader_parameter("damage",wear*0.44)
		return
	_head.frame = Iso.frame_of(turret.yaw, _head.hframes * _head.vframes)
	_head.position = Iso.to_screen(-Iso.forward(turret.yaw) * _recoil * 0.08)


func _draw() -> void:
	if not _foundation and is_instance_valid(turret) and turret.is_alive():
		Fx.draw_team_disc(self, Vector2.ZERO, 0.95, turret.team)


func on_destroyed() -> void:
	queue_redraw()
	var shift := Vector2(randf_range(-4, 4), randf_range(0, 4))
	if _head:
		_head.modulate = Color(0.3, 0.27, 0.25)
		_head.position += shift
	var smoke := Fx.smoke_column(self, Vector2(0, -16), 0.8)
	var tw := create_tween()
	if _mount:
		set_process(false)
		_pad.set_instance_shader_parameter("owner_colour",Color.TRANSPARENT)
		for part in [_foundation,_mount,_pad]:
			if part != _pad:
				part.set_instance_shader_parameter("damage",1.4)
			var fade: Tween = part.create_tween()
			fade.tween_interval(10.0)
			fade.tween_property(part,"transparency",1.0,4.0)
		var collapse := _mount.create_tween().set_parallel()
		collapse.tween_property(_mount,"position:y",_mount.position.y-0.16,0.43).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		collapse.tween_property(_mount,"rotation:x",-0.24,0.37)
		collapse.tween_property(_mount,"rotation:z",shift.x*0.055,0.35)
	tw.tween_interval(10.0)
	tw.tween_callback(func() -> void: smoke.emitting = false)
	tw.tween_property(self, "modulate:a", 0.0, 4.0)
	tw.tween_callback(queue_free)


func _exit_tree() -> void:
	for part in [_foundation,_mount]:
		if is_instance_valid(part):
			part.queue_free()
