class_name Fx
extends RefCounted
## Visual effects for the 2D isometric view: Blender-simulated explosion flipbooks, particle smoke, fire,
## dust and sparks, tracers, ground rings and scorch marks, and short-lived dynamic lights that light
## normal-mapped sprites. Positions are world metres (Vector3, y up) unless a name says otherwise; the
## `_parent` arguments are kept from the 3D version's API and ignored (everything goes to WorldView).

const EXPLOSION := "res://assets/blender/explosion_sheet.png"
## The simulation's first frames are a soft ball before the fire takes shape.
const EXPLOSION_FIRST_FRAME := 9


static func _view() -> WorldView:
	return WorldView.current


static func _fx_layer() -> Node2D:
	return WorldView.current.fx


static func tracer(_parent: Node, from: Vector3, to: Vector3, color := Color(2.0, 1.5, 0.7), width := 0.04, life := 0.08) -> void:
	var a := WorldView.to_screen(from)
	var b := WorldView.to_screen(to)
	var line := Line2D.new()
	line.points = PackedVector2Array([a, b])
	line.width = maxf(2.0, width * Iso.PPM * 0.8)
	line.default_color = color
	_fx_layer().add_child(line)
	var tw := line.create_tween()
	tw.tween_property(line, "modulate:a", 0.0, life)
	tw.tween_callback(line.queue_free)


## A lightning bolt between two world points: a jagged white core in a blue glow. `sound` is off for chain jumps,
## which would otherwise stack the same crack several times in one shot.
static func arc_bolt(from: Vector3, to: Vector3, sound := true) -> void:
	if sound:
		Sfx.at("zap", from)
	var a := WorldView.to_screen(from)
	var b := WorldView.to_screen(to)
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	var pts := PackedVector2Array([a])
	var side := (b - a).orthogonal().normalized()
	var steps := maxi(3, int(a.distance_to(b) / 16.0))
	for i in range(1, steps):
		pts.append(a.lerp(b, float(i) / steps) + side * randf_range(-11.0, 11.0))
	pts.append(b)
	for spec: Array in [[9.0, Color(0.3, 0.75, 2.2, 0.6)], [3.0, Color(2.6, 3.0, 3.6)]]:
		var line := Line2D.new()
		line.points = pts
		line.width = spec[0]
		line.default_color = spec[1]
		line.material = mat
		_fx_layer().add_child(line)
		var tw := line.create_tween()
		tw.tween_property(line, "modulate:a", 0.0, 0.2)
		tw.tween_callback(line.queue_free)
	_flash(b, Color(0.5, 0.8, 1.0), 1.6, 3.0, 0.18)


## A gout of flame from `from` along `dir` (world, flat), reaching `reach` metres.
## One burst of a flamethrower: a stream of fire from `from` along `dir` (world, flat) that spreads, rolls
## upward and turns to smoke at `reach` metres. Bursts overlap into a continuous stream while firing.
static func flame_jet(_parent: Node, from: Vector3, dir: Vector3, reach: float) -> void:
	Sfx.at("flame", from)
	var a := WorldView.to_screen(from)
	# Aim at the ground at the end of the reach, so the stream arcs down onto its target.
	var b := WorldView.to_screen(Vector3(from.x, 0.3, from.z) + dir * reach)
	var screen_dir := (b - a).normalized()
	var life := 0.5
	var speed := a.distance_to(b) / life
	var fire := _stream(a, 70, life, speed, screen_dir, 5.0, [
		Color(3.2, 2.6, 1.6, 1.0), Color(3.0, 1.5, 0.35, 0.95), Color(1.6, 0.4, 0.05, 0.7), Color(0.2, 0.06, 0.02, 0.0)])
	fire.scale_amount_min = 0.12
	fire.scale_amount_max = 0.22
	fire.scale_amount_curve = _grow_curve(0.4, 2.2)
	fire.gravity = Vector2(0, -90)
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	fire.material = mat
	# Greasy smoke rolling off the far end of the stream.
	var smoke := _stream(a.lerp(b, 0.75), 10, 1.4, 25.0, Vector2(0.2, -1.0), 30.0, [
		Color(0.08, 0.06, 0.05, 0.0), Color(0.1, 0.08, 0.07, 0.55), Color(0.3, 0.28, 0.26, 0.0)])
	smoke.scale_amount_min = 0.4
	smoke.scale_amount_max = 0.7
	smoke.scale_amount_curve = _grow_curve(0.5, 2.0)
	smoke.gravity = Vector2(6, -20)
	_flash(a.lerp(b, 0.6), Color(1.0, 0.5, 0.15), 2.2, reach * 0.9, 0.45)


## Heavy gun firing: big flash, a lingering cloud of blast smoke and a dust ring kicked up from the ground.
static func muzzle_blast(_parent: Node, pos: Vector3, dir: Vector3, size := 1.0) -> void:
	if size >= 0.6:
		Sfx.at("artillery", pos)
	var at := WorldView.to_screen(pos)
	var forward := (WorldView.to_screen(pos + dir) - at).normalized()
	_flash(at, Color(1.0, 0.75, 0.4), 3.2, 6.0 * size, 0.25)
	var flash := _burst(at, 18, 0.22, Color(4, 3, 1.4), Color(1.2, 0.4, 0.1, 0), 260.0 * size, 25.0)
	flash.direction = forward
	flash.scale_amount_min = 0.4 * size
	flash.scale_amount_max = 0.8 * size
	var smoke := _burst(at, 22, 2.2, Color(0.45, 0.42, 0.38, 0.7), Color(0.55, 0.52, 0.48, 0.0), 120.0 * size, 50.0)
	smoke.direction = forward
	smoke.explosiveness = 0.9
	smoke.damping_min = 120.0
	smoke.damping_max = 160.0
	smoke.gravity = Vector2(4, -14)
	smoke.scale_amount_min = 0.5 * size
	smoke.scale_amount_max = 0.9 * size
	smoke.scale_amount_curve = _grow_curve(0.6, 2.4)
	var ground := WorldView.to_screen(WorldView.on_ground(pos))
	var dust := _burst(ground, 24, 1.2, Color(0.42, 0.37, 0.3, 0.6), Color(0.5, 0.45, 0.38, 0.0), 140.0 * size, 180.0)
	dust.direction = Vector2.RIGHT
	dust.gravity = Vector2.ZERO
	dust.damping_min = 120.0
	dust.damping_max = 160.0
	dust.scale_amount_min = 0.35 * size
	dust.scale_amount_max = 0.6 * size
	dust.scale_amount_curve = _grow_curve(0.6, 1.8)


## Artillery landing: a big blast, a shockwave ring of dust, earth and debris thrown up, a lasting crater,
## and a small camera shake.
static func heavy_impact(_parent: Node, ground: Vector3, size := 1.6) -> void:
	ground = WorldView.on_ground(ground)
	var at := WorldView.to_screen(ground)
	explosion_at(at, size)
	_flash(at + Vector2(0, -16), Color(1.0, 0.6, 0.25), 3.6, 9.0 * size, 0.8)
	var ring := _burst(at, 36, 1.0, Color(0.45, 0.4, 0.33, 0.75), Color(0.5, 0.45, 0.38, 0.0), 260.0 * size, 180.0)
	ring.direction = Vector2.RIGHT
	ring.gravity = Vector2.ZERO
	ring.damping_min = 260.0
	ring.damping_max = 320.0
	ring.scale_amount_min = 0.4 * size
	ring.scale_amount_max = 0.7 * size
	ring.scale_amount_curve = _grow_curve(0.6, 2.0)
	# Flatten the ring onto the ground plane.
	ring.scale = Vector2(1.0, sin(Iso.ELEVATION))
	var clods := _burst(at, int(18 * size), 1.1, Color(0.18, 0.14, 0.1), Color(0.2, 0.16, 0.12, 0.0), 380.0 * size, 35.0)
	clods.gravity = Vector2(0, 700)
	clods.scale_amount_min = 0.05
	clods.scale_amount_max = 0.12
	scorch(null, ground, size * 1.1)
	_view().camera.shake(5.0 * size, 0.35)


## A lobbed artillery round: glowing shell, smoke trail and a shadow on the ground under it.
## Call `place_round(round, pos)` every frame and `end_round(round)` on impact.
static func artillery_round() -> Node2D:
	var r := Node2D.new()
	r.z_index = 5
	r.light_mask = 0
	r.draw.connect(func() -> void:
		if r.has_meta("dead"):
			return
		r.draw_circle(Vector2.ZERO, 8.0, Color(2.0, 1.4, 0.7, 0.35))
		r.draw_circle(Vector2.ZERO, 4.0, Color(3.0, 2.6, 1.8)))
	var trail := CPUParticles2D.new()
	trail.texture = _view().soft
	trail.amount = 40
	trail.lifetime = 0.9
	trail.local_coords = false
	trail.gravity = Vector2(0, -8)
	trail.initial_velocity_max = 6.0
	trail.spread = 180.0
	trail.scale_amount_min = 0.22
	trail.scale_amount_max = 0.32
	trail.scale_amount_curve = _grow_curve(0.6, 2.2)
	trail.color_ramp = _ramp([Color(1.6, 1.0, 0.5, 0.8), Color(0.4, 0.38, 0.35, 0.45), Color(0.5, 0.48, 0.45, 0.0)], [0.0, 0.15, 1.0])
	trail.light_mask = 0
	r.add_child(trail)
	r.set_meta("trail", trail)
	var shadow := Node2D.new()
	shadow.draw.connect(func() -> void: draw_ellipse(shadow, Vector2.ZERO, 0.35, Color(0, 0, 0, 0.35)))
	_view().shadows.add_child(shadow)
	r.set_meta("shadow", shadow)
	_fx_layer().add_child(r)
	return r


static func place_round(r: Node2D, pos: Vector3) -> void:
	r.position = WorldView.to_screen(pos)
	var shadow: Node2D = r.get_meta("shadow")
	shadow.position = WorldView.to_screen(WorldView.on_ground(pos))
	# The shadow tightens as the round comes down.
	shadow.scale = Vector2.ONE * clampf(1.6 - pos.y * 0.12, 0.6, 1.6)


static func end_round(r: Node2D) -> void:
	(r.get_meta("shadow") as Node2D).queue_free()
	var trail: CPUParticles2D = r.get_meta("trail")
	trail.emitting = false
	# Hide the round but let its smoke trail fade out before removing it.
	r.set_meta("dead", true)
	r.queue_redraw()
	var tw := r.create_tween()
	tw.tween_interval(trail.lifetime)
	tw.tween_callback(r.queue_free)


## Anti-air burst: a sharp flash and a black puff of flak smoke that hangs in the air.
static func flak_burst(_parent: Node, pos: Vector3) -> void:
	Sfx.at("flak", pos)
	var at := WorldView.to_screen(pos)
	_flash(at, Color(1.0, 0.7, 0.35), 1.4, 2.0, 0.12)
	var flash := _burst(at, 8, 0.12, Color(4, 3, 1.5), Color(1, 0.4, 0.1, 0), 90.0, 180.0)
	flash.scale_amount_min = 0.15
	flash.scale_amount_max = 0.3
	var puff := _burst(at, 6, 1.6, Color(0.06, 0.06, 0.06, 0.85), Color(0.2, 0.2, 0.2, 0.0), 30.0, 180.0)
	puff.gravity = Vector2(4, -6)
	puff.scale_amount_min = 0.35
	puff.scale_amount_max = 0.55
	puff.scale_amount_curve = _grow_curve(0.5, 1.6)
	puff.z_index = 25


## A streak that follows a projectile; update with set_streak().
static func streak(color := Color(2.2, 1.6, 0.7)) -> Line2D:
	var line := Line2D.new()
	line.width = 3.0
	line.default_color = color
	line.gradient = Gradient.new()
	line.gradient.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1)])
	_fx_layer().add_child(line)
	return line


static func popup(_parent: Node, pos: Vector3, text: String, color: Color) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	label.add_theme_constant_override("outline_size", 4)
	label.add_theme_font_size_override("font_size", 15)
	label.position = WorldView.to_screen(pos) - Vector2(40, 10)
	_fx_layer().add_child(label)
	var tw := label.create_tween()
	tw.tween_property(label, "position:y", label.position.y - 28.0, 0.9)
	tw.parallel().tween_property(label, "modulate:a", 0.0, 0.9).set_delay(0.4)
	tw.tween_callback(label.queue_free)


static func ricochet(_parent: Node, pos: Vector3, incoming: Vector3) -> void:
	Sfx.at("ricochet", pos)
	var at := WorldView.to_screen(pos)
	var away := -Iso.to_screen(Vector2(incoming.x, incoming.z)).normalized()
	var p := _burst(at, 10, 0.25, Color(3.0, 2.4, 1.4), Color(1.0, 0.5, 0.2, 0.0), 260.0, 35.0)
	p.direction = away + Vector2(0, -0.6)
	p.scale_amount_min = 0.05
	p.scale_amount_max = 0.1
	_flash(at, Color(1.0, 0.85, 0.6), 1.2, 1.5, 0.1)


static func muzzle_dust(_parent: Node, ground_pos: Vector3) -> void:
	var p := _burst(WorldView.to_screen(WorldView.on_ground(ground_pos)), 10, 0.9, Color(0.42, 0.38, 0.32, 0.5), Color(0.5, 0.46, 0.4, 0.0), 70.0, 180.0)
	p.direction = Vector2.UP
	p.gravity = Vector2(0, -20)
	p.scale_amount_min = 0.4
	p.scale_amount_max = 0.8


## A quick spit of welding sparks with a blue-white flash.
static func weld_sparks(at: Vector2) -> void:
	_flash(at, Color(0.7, 0.85, 1.0), 1.4, 1.6, 0.12)
	var p := _burst(at, 8, 0.35, Color(4, 3.5, 2.2), Color(1, 0.5, 0.1, 0), 90.0, 180.0)
	p.gravity = Vector2(0, 260)
	p.scale_amount_min = 0.08
	p.scale_amount_max = 0.16


static func muzzle_flash(_parent: Node, pos: Vector3, size := 1.0) -> void:
	Sfx.at("mg" if size < 0.8 else "gun" if size < 1.4 else "cannon", pos)
	var at := WorldView.to_screen(pos)
	_flash(at, Color(1.0, 0.75, 0.4), 2.0, 3.0 * size, 0.15)
	var p := _burst(at, 10, 0.18, Color(4, 2.8, 1.2), Color(1, 0.4, 0.1, 0), 120.0 * size, 8.0)
	p.spread = 180.0
	p.scale_amount_min = 0.25 * size
	p.scale_amount_max = 0.5 * size


static func explosion(_parent: Node, pos: Vector3, size := 1.0, _color := Color(1.0, 0.55, 0.2)) -> void:
	explosion_at(WorldView.to_screen(pos), size)
	if pos.y - WorldView.on_ground(pos).y < 1.5:
		scorch(null, pos, size * 0.7)


## Explosion from the Blender fire/smoke simulation flipbook, anchored at its base, at a canvas position.
static func explosion_at(at: Vector2, size: float) -> void:
	Sfx.at_screen("hit" if size < 0.9 else "explosion_s" if size < 1.7 else "explosion_m" if size < 2.3 else "explosion_l", at)
	var s := Sprite2D.new()
	s.texture = load(EXPLOSION)
	s.hframes = 8
	s.vframes = 8
	s.frame = EXPLOSION_FIRST_FRAME
	s.offset = Vector2(0, -100)
	s.scale = Vector2.ONE * size * (3.0 * Iso.PPM / 256.0)
	s.position = at
	_fx_layer().add_child(s)
	var tw := s.create_tween()
	tw.tween_property(s, "frame", 63, 1.5 * sqrt(size))
	tw.tween_callback(s.queue_free)
	_flash(at + Vector2(0, -10), Color(1.0, 0.62, 0.28), 2.4, 6.0 * size, 0.6)
	var dirt := _burst(at, int(16 * size), 0.6, Color(0.3, 0.24, 0.17, 0.9), Color(0.35, 0.3, 0.24, 0), 240.0 * size, 25.0)
	dirt.gravity = Vector2(0, 300)
	dirt.scale_amount_min = 0.12
	dirt.scale_amount_max = 0.3


static func scorch(_parent: Node, pos: Vector3, size := 1.0) -> void:
	var d := Node2D.new()
	d.position = WorldView.to_screen(WorldView.on_ground(pos))
	var r := size * randf_range(0.8, 1.1)
	d.draw.connect(func() -> void:
		draw_ellipse(d, Vector2.ZERO, r, Color(0.06, 0.05, 0.04, 0.22))
		draw_ellipse(d, Vector2.ZERO, r * 0.55, Color(0.03, 0.03, 0.02, 0.2)))
	_view().decals.add_child(d)
	var tw := d.create_tween()
	tw.tween_interval(20.0)
	tw.tween_property(d, "modulate:a", 0.0, 10.0)
	tw.tween_callback(d.queue_free)
	# Keep the number of decals bounded.
	if _view().decals.get_child_count() > 80:
		_view().decals.get_child(0).queue_free()


## Expanding ring on the ground (spawns, orders, captures).
static func ring(_parent: Node, pos: Vector3, color: Color, radius := 1.0) -> void:
	var d := Node2D.new()
	d.position = WorldView.to_screen(WorldView.on_ground(pos))
	var state := {"t": 0.0}
	d.draw.connect(func() -> void:
		var f: float = state.t
		draw_ground_ring(d, Vector2.ZERO, radius * (0.4 + 0.6 * f), Color(color, 1.0 - f)))
	_view().markers.add_child(d)
	var tw := d.create_tween()
	tw.tween_method(func(f: float) -> void:
		state.t = f
		d.queue_redraw(), 0.0, 1.0, 0.6)
	tw.tween_callback(d.queue_free)


## Rising smoke column attached to a node.
static func smoke_column(owner_node: Node2D, offset: Vector2, scale_amt: float) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.texture = _view().soft
	p.amount = 26
	p.lifetime = 3.2
	p.position = offset
	p.direction = Vector2(0.25, -1)
	p.spread = 12.0
	p.initial_velocity_min = 22.0
	p.initial_velocity_max = 38.0
	p.gravity = Vector2(10, -8)
	p.scale_amount_min = 0.5 * scale_amt
	p.scale_amount_max = 0.9 * scale_amt
	p.scale_amount_curve = _grow_curve(0.4, 2.4)
	p.color_ramp = _ramp([Color(0.1, 0.09, 0.08, 0.0), Color(0.12, 0.11, 0.1, 0.65), Color(0.4, 0.39, 0.37, 0.0)], [0.0, 0.15, 1.0])
	p.z_index = 5
	p.light_mask = 0
	owner_node.add_child(p)
	return p


static func fire_column(owner_node: Node2D, offset: Vector2) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.texture = _view().soft
	p.amount = 24
	p.lifetime = 0.7
	p.position = offset
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = Vector2(14, 4)
	p.direction = Vector2.UP
	p.spread = 8.0
	p.initial_velocity_min = 25.0
	p.initial_velocity_max = 45.0
	# CPUParticles2D defaults to 980 px/s² of downward gravity; flames rise.
	p.gravity = Vector2(0, -30)
	p.scale_amount_min = 0.25
	p.scale_amount_max = 0.45
	p.color_ramp = _ramp([Color(3, 2.2, 0.9, 0.9), Color(2, 0.6, 0.1, 0.7), Color(0.2, 0.05, 0.02, 0.0)])
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	p.material = mat
	p.z_index = 4
	p.light_mask = 0
	owner_node.add_child(p)
	return p


## Flickering firelight.
static func fire_light(owner_node: Node2D, offset: Vector2) -> PointLight2D:
	var l := light(Color(1.0, 0.5, 0.2), 1.3, 4.0)
	l.position = offset
	owner_node.add_child(l)
	var tw := l.create_tween().set_loops()
	for i in 6:
		tw.tween_property(l, "energy", randf_range(0.8, 1.6), randf_range(0.06, 0.16))
	return l


## Small steady lamp on a building.
static func lamp(owner_node: Node2D, offset: Vector2) -> PointLight2D:
	var l := light(Color(1.0, 0.85, 0.6), 0.7, 2.0)
	l.position = offset
	owner_node.add_child(l)
	return l


## Thin diesel exhaust puffing from a stack; the owner positions it.
static func exhaust() -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.texture = _view().soft
	p.amount = 14
	p.lifetime = 1.4
	p.direction = Vector2(0.3, -1)
	p.spread = 10.0
	p.initial_velocity_min = 30.0
	p.initial_velocity_max = 45.0
	p.gravity = Vector2(8, -6)
	p.scale_amount_min = 0.12
	p.scale_amount_max = 0.2
	p.scale_amount_curve = _grow_curve(0.5, 2.6)
	p.color_ramp = _ramp([Color(0.08, 0.08, 0.08, 0.7), Color(0.3, 0.29, 0.27, 0.0)])
	p.light_mask = 0
	return p


## Lazy grey smoke from a factory smokestack.
static func stack_smoke() -> CPUParticles2D:
	var p := exhaust()
	p.amount = 20
	p.lifetime = 4.0
	p.initial_velocity_min = 25.0
	p.initial_velocity_max = 35.0
	p.scale_amount_min = 0.3
	p.scale_amount_max = 0.45
	p.color_ramp = _ramp([Color(0.25, 0.24, 0.22, 0.0), Color(0.3, 0.29, 0.27, 0.55), Color(0.5, 0.49, 0.46, 0.0)], [0.0, 0.1, 1.0])
	return p


static func light(color: Color, energy: float, radius_m: float) -> PointLight2D:
	var l := PointLight2D.new()
	l.texture = _view().soft
	l.color = color
	l.energy = energy
	l.height = 0.6 * Iso.PPM
	l.texture_scale = radius_m * Iso.PPM * 2.0 / _view().soft.get_width()
	return l


## Ellipse covering a circle of `radius_m` metres on the ground.
static func draw_ellipse(ci: CanvasItem, center: Vector2, radius_m: float, color: Color) -> void:
	var pts := PackedVector2Array()
	var rx := radius_m * Iso.PPM
	var ry := rx * sin(Iso.ELEVATION)
	for i in 32:
		var a := TAU * i / 32.0
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	ci.draw_colored_polygon(pts, color)


static func draw_ground_ring(ci: CanvasItem, center: Vector2, radius_m: float, color: Color, width := 2.0) -> void:
	var pts := PackedVector2Array()
	var rx := radius_m * Iso.PPM
	var ry := rx * sin(Iso.ELEVATION)
	for i in 41:
		var a := TAU * i / 40.0
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	ci.draw_polyline(pts, color, width, true)


## Ownership mark under a unit or turret: a filled team-colour disc with a bright rim.
static func draw_team_disc(ci: CanvasItem, center: Vector2, radius_m: float, team: int) -> void:
	var c := Team.color(team)
	draw_ellipse(ci, center, radius_m, Color(c, 0.3))
	draw_ground_ring(ci, center, radius_m, Color(c, 1.0), 3.0)


## Short-lived dynamic light that fades out; lights units and ground through their normal maps.
static func _flash(at: Vector2, color: Color, energy: float, radius_m: float, fade: float) -> void:
	var l := light(color, energy, radius_m)
	l.position = at
	_fx_layer().add_child(l)
	var tw := l.create_tween()
	tw.tween_property(l, "energy", 0.0, fade).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.tween_callback(l.queue_free)


## A one-shot emitter that spreads its particles over its lifetime (a stream rather than a burst).
static func _stream(at: Vector2, amount: int, life: float, speed: float, dir: Vector2, spread: float, colors: Array) -> CPUParticles2D:
	var p := _burst(at, amount, life, Color.WHITE, Color.WHITE, speed, spread)
	p.explosiveness = 0.0
	p.direction = dir
	p.initial_velocity_min = speed * 0.85
	p.initial_velocity_max = speed * 1.05
	p.color_ramp = _ramp(colors)
	return p


static func _burst(at: Vector2, amount: int, life: float, c0: Color, c1: Color, speed: float, spread: float) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.texture = _view().soft
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = maxi(amount, 1)
	p.lifetime = life
	p.direction = Vector2.UP
	p.spread = spread
	p.initial_velocity_min = speed * 0.5
	p.initial_velocity_max = speed
	p.color_ramp = _ramp([c0, c1])
	p.position = at
	_fx_layer().add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)
	return p


static func _ramp(colors: Array, offsets: Array = []) -> Gradient:
	var g := Gradient.new()
	g.colors = PackedColorArray(colors)
	if not offsets.is_empty():
		g.offsets = PackedFloat32Array(offsets)
	return g


static func _grow_curve(a: float, b: float) -> Curve:
	var curve := Curve.new()
	curve.max_value = maxf(a, b)
	curve.add_point(Vector2(0, a))
	curve.add_point(Vector2(1, b))
	return curve
