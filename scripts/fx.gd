class_name Fx
extends RefCounted
## Short-lived visual effects. Everything here frees itself.


static func tracer(parent: Node3D, from: Vector3, to: Vector3, color: Color, width := 0.07, life := 0.1) -> void:
	var span := to - from
	var length := span.length()
	if length < 0.05:
		return
	var mi := Mats.add(parent, Mats.box(Vector3(width, width, length)), Mats.glow(color, 5.0), Vector3.ZERO, Vector3.ZERO, false)
	var up := Vector3.UP if absf(span.normalized().y) < 0.95 else Vector3.RIGHT
	mi.global_transform = Transform3D(Basis.looking_at(span, up), (from + to) * 0.5)
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3(0.15, 0.15, 1.0), life)
	tw.tween_callback(mi.queue_free)


static func explosion(parent: Node3D, pos: Vector3, size := 1.0, color := Color(1.0, 0.55, 0.2)) -> void:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 5.0
	var mi := Mats.add(parent, Mats.sphere(0.5), mat, Vector3.ZERO, Vector3.ZERO, false)
	mi.global_position = pos
	mi.scale = Vector3.ONE * size * 0.3
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(mi, "scale", Vector3.ONE * size * 2.0, 0.35).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.35)
	tw.tween_property(mat, "emission_energy_multiplier", 0.0, 0.35)
	tw.chain().tween_callback(mi.queue_free)
	if size >= 1.2:
		var light := OmniLight3D.new()
		light.light_color = color
		light.light_energy = 2.5
		light.omni_range = size * 4.0
		parent.add_child(light)
		light.global_position = pos + Vector3.UP * 0.5
		var lt := light.create_tween()
		lt.tween_property(light, "light_energy", 0.0, 0.4)
		lt.tween_callback(light.queue_free)


static func ring(parent: Node3D, pos: Vector3, color: Color, radius := 1.0) -> void:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	var mi := Mats.add(parent, Mats.torus(0.85, 1.0), mat, Vector3.ZERO, Vector3.ZERO, false)
	mi.global_position = pos
	mi.scale = Vector3.ONE * radius * 0.4
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(mi, "scale", Vector3(radius, 1.0, radius), 0.45).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.45)
	tw.chain().tween_callback(mi.queue_free)
