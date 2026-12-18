class_name Fx
extends RefCounted
## Visual effects for the 2D isometric view: Blender-simulated explosion flipbooks, particle smoke, fire,
## dust and sparks, tracers, ground rings and scorch marks, and short-lived dynamic lights that light
## normal-mapped sprites. Positions are world metres (Vector3, y up) unless a name says otherwise; the
## `_parent` arguments are kept from the 3D version's API and ignored (everything goes to WorldView).

const EXPLOSION := "res://assets/blender/explosion_sheet.png"
const SOIL := preload("res://assets/blender/impact_soil.png")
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
	if _view().river:
		_discharge(pts,side,mat)
		_flash(a,Color(0.31,0.65,1.0),1.5,1.75,0.17)
		_flash(b,Color(0.43,0.73,1.0),2.1,2.65,0.24)
		var motes := _burst(b,11,0.32,Color(0.71,0.95,1),Color(0.35,0.68,1,0),191.0,145.0)
		motes.gravity = Vector2(0,155)
		motes.scale_amount_min = 0.052
		motes.scale_amount_max = 0.118
		return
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


static func _filament(root: Node2D, path: PackedVector2Array, width: float, tint: Color) -> Line2D:
	var line := Line2D.new()
	line.use_parent_material = true
	line.points = path
	line.width = width
	line.default_color = tint
	line.joint_mode = Line2D.LINE_JOINT_ROUND
	line.antialiased = true
	root.add_child(line)
	return line


static func _discharge(path: PackedVector2Array, side: Vector2, mat: Material) -> void:
	var root := Node2D.new()
	root.material = mat
	_fx_layer().add_child(root)
	# Derive little offshoots from the original path without drawing additional
	# random numbers from the game's shared stream.
	var fine := PackedVector2Array([path[0]])
	for i in range(1,path.size()):
		var mid := (path[i-1]+path[i])*0.5
		fine.append(mid+side*3.5*sin(mid.x+mid.y))
		fine.append(path[i])
		if i%5 == 2 and i+2 < path.size():
			var split := side*(1.0 if i%2 == 0 else -1.0)
			var fork := PackedVector2Array([path[i],path[i]+split*13.0,
				path[i+1]+split*16.0,path[i+1]+split*21.0,path[i+2]+split*28.0])
			var branch := _filament(root,fork,1.5,Color(0.34,0.69,1.0,0.82))
			branch.width_curve = _grow_curve(1.0,0.05)
	for endpoint: Vector2 in [path[0],path[-1]]:
		var halo := Sprite2D.new()
		halo.texture = _view().soft
		halo.position = endpoint
		halo.modulate = Color(0.19,0.59,1,0.67)
		halo.use_parent_material = true
		root.add_child(halo)
	_filament(root,path,21.0,Color(0.15,0.37,1.0,0.07))
	_filament(root,fine,7.0,Color(0.24,0.56,1.0,0.36))
	_filament(root,fine,1.75,Color(0.86,0.96,1.0))
	var tw := root.create_tween()
	tw.tween_property(root,"modulate:a",0.34,0.069)
	tw.tween_property(root,"modulate:a",0.91,0.028)
	tw.tween_property(root,"modulate:a",0.0,0.136)
	tw.tween_callback(root.queue_free)


## A gout of flame from `from` along `dir` (world, flat), reaching `reach` metres.
## One burst of a flamethrower: a stream of fire from `from` along `dir` (world, flat) that spreads, rolls
## upward and turns to smoke at `reach` metres. Bursts overlap into a continuous stream while firing.
static func flame_jet(_parent: Node, from: Vector3, dir: Vector3, reach: float, source: TankView = null) -> void:
	Sfx.at("flame", from)
	var a := WorldView.to_screen(from)
	# Aim at the ground at the end of the reach, so the stream arcs down onto its target.
	var b := WorldView.to_screen(Vector3(from.x, 0.3, from.z) + dir * reach)
	if source:
		a = WorldView.to_screen(source.flame_origin(from))
	var screen_dir := (b - a).normalized()
	if _view().river:
		var jet := Sprite2D.new()
		jet.texture = _view().soft
		jet.material = _view().flame_stream
		jet.position = (a+b)*0.5
		jet.rotation = screen_dir.angle()
		jet.scale = Vector2(a.distance_to(b),132.0)/jet.texture.get_size()
		jet.set_instance_shader_parameter("lift",screen_dir.x)
		_fx_layer().add_child(jet)
		var flow := jet.create_tween()
		flow.tween_method(func(age: float) -> void: jet.set_instance_shader_parameter("age",age),0.0,0.8,0.8)
		flow.tween_callback(jet.queue_free)
		var cinders := _stream(a,18,0.48,a.distance_to(b)*2.2,screen_dir,7.0,
			[Color(1,0.94,0.58),Color(1,0.59,0.09),Color(1,0.15,0.03,0)])
		cinders.gravity = Vector2(4,-123)
		cinders.scale_amount_min = 0.045
		cinders.scale_amount_max = 0.096
		var plume := _stream(a.lerp(b,0.83),10,0.94,54,Vector2(0.27,-1),40,
			[Color(0.89,0.32,0.087,0),Color(0.24,0.19,0.16,0.58),Color(0.33,0.31,0.28,0)])
		_billows(plume)
		plume.scale_amount_curve = _grow_curve(0.25,1.15)
		plume.gravity = Vector2(9,-40)
		plume.visible = false
		var delay := plume.create_tween()
		delay.tween_interval(0.29)
		delay.tween_callback(plume.show)
		_flash(a,Color(1,0.42,0.13),1.7,1.75,0.38)
		_flash(a.lerp(b,0.75),Color(1,0.33,0.064),2.0,reach*0.68,0.71)
		return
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
	if _view().river:
		flash.particle_flag_align_y = true
		flash.split_scale = true
		flash.scale_curve_x = _grow_curve(0.21,0.025)
		flash.scale_curve_y = _grow_curve(0.57,0.12)
	var smoke := _burst(at, 22, 2.2, Color(0.45, 0.42, 0.38, 0.7), Color(0.55, 0.52, 0.48, 0.0), 120.0 * size, 50.0)
	_billows(smoke)
	smoke.direction = forward
	smoke.explosiveness = 0.9
	smoke.damping_min = 120.0
	smoke.damping_max = 160.0
	smoke.gravity = Vector2(4, -14)
	smoke.scale_amount_min = 0.5 * size
	smoke.scale_amount_max = 0.9 * size
	smoke.scale_amount_curve = _grow_curve(0.6, 2.4)
	if _view().river:
		smoke.amount = 12
		smoke.lifetime = 1.37
		smoke.color_ramp = _ramp([Color(0.89,0.61,0.28,0.23),Color(0.66,0.6,0.53,0.38),Color(0.69,0.68,0.65,0.0)],[0.0,0.14,1.0])
		smoke.gravity = Vector2(16,-44)
		smoke.scale_amount_curve = _grow_curve(0.48,2.9)
	var ground := WorldView.to_screen(WorldView.on_ground(pos))
	var dust := _burst(ground, 24, 1.2, Color(0.42, 0.37, 0.3, 0.6), Color(0.5, 0.45, 0.38, 0.0), 140.0 * size, 180.0)
	_billows(dust)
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
	if _view().river and _view().river.is_open_water(ground):
		Sfx.at_screen("explosion_s" if size < 1.7 else "explosion_m" if size < 2.3 else "explosion_l",at)
		_flash(at,Color(1.0,0.67,0.28),2.9,4.5*size,0.17)
		_view().river.splash(ground,clampf(size*0.78,0.76,1.95))
		_crater(ground,size*0.82,true)
		_view().camera.shake(5.0*size,0.35)
		return
	explosion_at(at, size)
	_flash(at + Vector2(0, -16), Color(1.0, 0.6, 0.25), 3.6, 9.0 * size, 0.8)
	var ring := _burst(at, 36, 1.0, Color(0.45, 0.4, 0.33, 0.75), Color(0.5, 0.45, 0.38, 0.0), 260.0 * size, 180.0)
	ring.direction = Vector2.RIGHT
	_billows(ring)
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
	if _view().river:
		clods.spread = 61.0
		clods.split_scale = true
		clods.particle_flag_align_y = true
		clods.scale_curve_x = _grow_curve(0.52,0.18)
		clods.scale_curve_y = _grow_curve(1.54,0.23)
		ring.color_ramp = _ramp([Color(0.54,0.41,0.29,0.29),Color(0.46,0.38,0.28,0.65),
			Color(0.53,0.45,0.39,0.0)],[0,0.26,1])
	_crater(ground, size * 0.82, true)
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
	line.width = 14.0
	line.texture = _view().streak_profile
	line.texture_mode = Line2D.LINE_TEXTURE_STRETCH
	line.width_curve = _grow_curve(0.08, 1.0)
	line.end_cap_mode = Line2D.LINE_CAP_NONE
	line.gradient = _ramp([Color(0.88, 0.32, 0.06, 0), Color(1.0, 0.56, 0.14, 0.74), color, Color.WHITE],
		[0.0, 0.54, 0.88, 1.0])
	line.antialiased = true
	_fx_layer().add_child(line)
	return line


static func ricochet(_parent: Node, pos: Vector3, incoming: Vector3, target: TankView = null) -> void:
	if target:
		pos = target.impact_anchor(pos,true,incoming)
	Sfx.at("ricochet", pos)
	var at := WorldView.to_screen(pos)
	var away := -Iso.to_screen(Vector2(incoming.x, incoming.z)).normalized()
	var sweep := Vector2(away.x, -0.58 - absf(away.y) * 0.42).normalized()
	if _view().river and absf(sweep.x) < 0.36:
		sweep = Vector2(-0.42 if sweep.x < 0 else 0.42, -1.0).normalized()
	_impact_sparks(at, sweep, true)
	# A cool glint leaves the contact point. Its motion stays entirely in canvas space.
	var glint := Line2D.new()
	glint.position = at
	glint.points = PackedVector2Array([Vector2.ZERO, sweep * (65.0 if _view().river else 46.0)])
	glint.width = 4.5
	glint.width_curve = _grow_curve(0.1, 1.0)
	glint.gradient = _ramp([Color(0.32, 0.67, 1, 0), Color(0.56, 0.89, 1), Color.WHITE])
	glint.end_cap_mode = Line2D.LINE_CAP_ROUND
	if _view().river:
		glint.texture = _view().streak_profile
		glint.texture_mode = Line2D.LINE_TEXTURE_STRETCH
		glint.end_cap_mode = Line2D.LINE_CAP_NONE
		glint.width = 12.0
		glint.gradient = _ramp([Color(0.38,0.65,1,0),Color(0.49,0.79,1,0.8),
			Color(1.6,2.0,2.4),Color(1,1,1,0)],[0.0,0.64,0.92,1.0])
	glint.antialiased = true
	_fx_layer().add_child(glint)
	var tw := glint.create_tween().set_parallel()
	var duration := 0.32 if _view().river else 0.19
	tw.tween_property(glint, "position", at + sweep * (131.0 if _view().river else 92.0), duration)
	tw.tween_property(glint, "modulate:a", 0.0, duration - 0.05).set_delay(0.05)
	tw.chain().tween_callback(glint.queue_free)
	_flash(at, Color(0.48, 0.77, 1.0), 2.2, 2.1, 0.14)


static func _billows(p: CPUParticles2D) -> void:
	p.texture = _view().smoke_puff
	p.angle_min = -180
	p.angle_max = 180
	p.angular_velocity_min = -65
	p.angular_velocity_max = 65


static func muzzle_dust(_parent: Node, ground_pos: Vector3) -> void:
	var p := _burst(WorldView.to_screen(WorldView.on_ground(ground_pos)), 14, 0.75, Color(0.77, 0.65, 0.47, 0.28), Color(0.63, 0.54, 0.42, 0.0), 132.0, 180.0)
	_billows(p)
	p.local_coords = true
	p.scale.y = sin(Iso.ELEVATION)
	p.gravity = Vector2.ZERO
	p.damping_min = 110
	p.damping_max = 150
	p.scale_amount_min = 0.44
	p.scale_amount_max = 0.88
	p.scale_amount_curve = _grow_curve(0.35, 1.65)


## A quick spit of welding sparks with a blue-white flash.
static func weld_sparks(at: Vector2) -> void:
	_flash(at, Color(0.7, 0.85, 1.0), 1.4, 1.6, 0.12)
	if _view().river:
		var spray := _burst(at,14,0.31,Color.WHITE,Color.TRANSPARENT,102.0,114.0)
		spray.color_ramp = _ramp([Color(0.74,0.91,1),Color(1,0.72,0.29),Color(1,0.29,0.05,0)],[0.0,0.36,1.0])
		spray.gravity = Vector2(0,490)
		spray.particle_flag_align_y = true
		spray.split_scale = true
		spray.scale_curve_x = _grow_curve(0.042,0.01)
		spray.scale_curve_y = _grow_curve(0.16,0.027)
		return
	var p := _burst(at, 8, 0.35, Color(4, 3.5, 2.2), Color(1, 0.5, 0.1, 0), 90.0, 180.0)
	p.gravity = Vector2(0, 260)
	p.scale_amount_min = 0.08
	p.scale_amount_max = 0.16


## Each bright streak follows a short section of the chip's curved path.
## Draw them together so each hit needs just one transient canvas node.
static func _hot_trails(at: Vector2, axis: Vector2, glance: bool) -> void:
	var trails := Node2D.new()
	trails.position = at
	trails.z_index = 2
	trails.light_mask = 0
	_fx_layer().add_child(trails)
	var scatter := RandomNumberGenerator.new()
	scatter.seed = hash(at + axis)
	var paths: Array[Vector2] = []
	var lives := PackedFloat32Array()
	var width := 0.37 if glance else 1.42
	for i in (7 if glance else 12):
		var angle := scatter.randf_range(-width,width)
		var speed := scatter.randf_range(150,470) * (1.31 if glance else 1.0)
		paths.append(axis.rotated(angle)*speed)
		lives.append(scatter.randf_range(0.14,0.43))
	var state := {"age":0.0}
	var hot := Color(0.42,0.82,1.0) if glance else Color(1.0,0.46,0.09)
	var fall := Vector2(11,306)
	trails.draw.connect(func() -> void:
		var age: float = state.age
		for i in paths.size():
			var t := age / lives[i]
			if t >= 1.0:
				continue
			var start := maxf(0.0,age-0.056*(1.0-t))
			var tip := paths[i]*age + fall*age*age
			var tail := paths[i]*start + fall*start*start
			var intensity := 1.0 - smoothstep(0.13,1.0,t)
			var mid := tail.lerp(tip,0.39)
			trails.draw_line(tail,tip,Color(hot,0.36*intensity),2.6,true)
			trails.draw_line(mid,tip,Color(hot.lerp(Color.WHITE,0.66*intensity),intensity),1.3,true)
	)
	var travel := trails.create_tween()
	travel.tween_method(func(age: float) -> void:
		state.age = age
		trails.queue_redraw()
	,0.0,0.43,0.43)
	travel.tween_callback(trails.queue_free)


static func _impact_sparks(at: Vector2, direction: Vector2, deflected := false) -> void:
	var sparks := _burst(at, 17, 0.39, Color.WHITE, Color.TRANSPARENT, 350.0, 32.0 if deflected else 83.0)
	var hot := Color(0.62, 0.88, 1.0) if deflected else Color(1.0, 0.67, 0.16)
	sparks.color_ramp = _ramp([Color.WHITE, hot, Color(hot, 0)], [0, 0.42, 1])
	sparks.z_index = 1
	sparks.direction = direction.normalized()
	sparks.gravity = Vector2(0, 460)
	sparks.particle_flag_align_y = true
	sparks.scale_curve_x = _grow_curve(0.058, 0.012)
	sparks.scale_curve_y = _grow_curve(0.34, 0.04)
	if _view().river:
		_hot_trails(at,sparks.direction,deflected)
		sparks.lifetime = 0.52
		sparks.scale_curve_x = _grow_curve(0.036,0.009)
		sparks.scale_curve_y = _grow_curve(0.105,0.019)
		sparks.initial_velocity_min = 61.0
		sparks.initial_velocity_max = 227.0
		sparks.explosiveness = 0.84
		sparks.color_ramp = _ramp([Color.WHITE,hot,Color(hot,0)],[0,0.23,1])
	sparks.split_scale = true


static func scatter_leaves(at: Vector2) -> void:
	var leaves := _burst(at, 20, 1.32, Color.WHITE, Color.TRANSPARENT, 94, 88)
	_billows(leaves)
	leaves.direction = Vector2.UP
	leaves.gravity = Vector2(36, 204)
	leaves.angular_velocity_min = -360
	leaves.angular_velocity_max = 360
	leaves.split_scale = true
	leaves.scale_curve_x = _grow_curve(0.14, 0.09)
	leaves.scale_curve_y = _grow_curve(0.075, 0.04)
	leaves.color_ramp = _ramp([Color(0.38, 0.42, 0.13), Color(0.28, 0.21, 0.08),
		Color(0.17, 0.12, 0.06, 0)], [0, 0.65, 1])


static func tree_landing(at: Vector2) -> void:
	var dust := _burst(at, 10, 0.85, Color(0.55, 0.46, 0.29, 0.46), Color(0.68, 0.63, 0.45, 0), 66, 78)
	_billows(dust)
	dust.gravity = Vector2(15, -6)
	dust.damping_min = 48
	dust.damping_max = 70
	dust.scale_amount_curve = _grow_curve(0.28, 0.94)


static func roof_dust(at: Vector2) -> void:
	var smoke := smoke_column(_fx_layer(), at, 0.85)
	var fade := smoke.create_tween()
	fade.tween_interval(5.0)
	fade.tween_callback(func() -> void: smoke.emitting = false)
	fade.tween_interval(smoke.lifetime)
	fade.tween_callback(smoke.queue_free)
	var dust := _burst(at, 22, 1.65, Color.WHITE, Color.TRANSPARENT, 112, 85)
	_billows(dust)
	dust.gravity = Vector2(20, -8)
	dust.damping_min = 88
	dust.damping_max = 110
	dust.color_ramp = _ramp([Color(0.36, 0.29, 0.22, 0.85), Color(0.55, 0.47, 0.38, 0.6),
		Color(0.59, 0.54, 0.46, 0)], [0, 0.36, 1])
	dust.scale_amount_curve = _grow_curve(0.65, 1.65)
	var chips := _burst(at, 18, 0.78, Color(0.35, 0.16, 0.07), Color(0.22, 0.14, 0.1, 0), 152, 67)
	_billows(chips)
	chips.gravity = Vector2(0, 510)
	chips.scale_amount_min = 0.095
	chips.scale_amount_max = 0.21


static func ground_hit(pos: Vector3) -> void:
	var at := WorldView.to_screen(pos)
	Sfx.at_screen("hit", at)
	_crater(pos, 0.48, false)
	if _view().river and _view().river.is_open_water(pos):
		_view().river.splash(pos,0.54)
		return
	var dust := _burst(at, 15, 0.79, Color.WHITE, Color.TRANSPARENT, 102, 65)
	_billows(dust)
	dust.color_ramp = _ramp([Color(0.33, 0.23, 0.14, 0.88), Color(0.69, 0.56, 0.39, 0.65),
		Color(0.76, 0.68, 0.55, 0)], [0, 0.24, 1])
	dust.gravity = Vector2(14, 32)
	dust.damping_min = 84
	dust.damping_max = 118
	dust.scale_amount_min = 0.27
	dust.scale_amount_max = 0.56
	dust.scale_amount_curve = _grow_curve(0.36, 1.85)
	var flecks := _burst(at, 12, 0.46, Color(0.16, 0.1, 0.05), Color(0.31, 0.21, 0.12, 0), 182, 53)
	flecks.gravity = Vector2(0, 625)
	flecks.scale_amount_min = 0.05
	flecks.scale_amount_max = 0.11


static func tank_hit(pos: Vector3, rear := false, target: TankView = null, incoming := Vector3.ZERO) -> void:
	if target:
		pos = target.impact_anchor(pos,false,incoming)
	var at := WorldView.to_screen(pos)
	Sfx.at_screen("hit", at)
	if pos.y - WorldView.on_ground(pos).y < 1.5:
		scorch(null, pos, 0.6 * 0.7)
	_flash(at, Color(1.0, 0.47, 0.13), 2.8, 3.1, 0.24)
	# Keep a brief ember at the point of contact while the smoke lifts clear.
	var smoke := _burst(at, 11, 0.84, Color.WHITE, Color.TRANSPARENT, 88, 58)
	_billows(smoke)
	smoke.color_ramp = _ramp([Color(1, 0.75, 0.32, 0.9), Color(0.48, 0.28, 0.15, 0.72),
		Color(0.21, 0.2, 0.19, 0.57), Color(0.39, 0.37, 0.34, 0)], [0, 0.11, 0.29, 1])
	smoke.gravity = Vector2(24, -38)
	smoke.damping_min = 54
	smoke.damping_max = 76
	smoke.scale_amount_min = 0.27
	smoke.scale_amount_max = 0.56
	smoke.scale_amount_curve = _grow_curve(0.48, 1.7)
	var embers := _burst(at, 9, 0.48 if rear else 0.21, Color.WHITE, Color.TRANSPARENT, 65, 85)
	_billows(embers)
	embers.color_ramp = _ramp([Color(2, 1.6, 0.82), Color(1.6, 0.44, 0.07), Color(0.8, 0.14, 0.02, 0)], [0, 0.36, 1])
	embers.scale_amount_min = 0.19
	embers.scale_amount_max = 0.42
	embers.scale_amount_curve = _grow_curve(1.15, 0.16)
	embers.gravity = Vector2(0, -42)
	var spray := Vector2.UP
	if _view().river and not incoming.is_zero_approx():
		var face := -Iso.to_screen(Vector2(incoming.x,incoming.z)).normalized()
		spray = (Vector2.UP+face*0.79).normalized()
		smoke.direction = spray
	if rear:
		embers.explosiveness = 0.55
		_impact_sparks(at, Vector2(1 if spray.x>0 else -1, -0.35))
	_impact_sparks(at, spray)


static func tank_flash(pos: Vector3, yaw: float) -> void:
	Sfx.at("gun", pos)
	var at := WorldView.to_screen(pos)
	var forward := Iso.to_screen(Iso.forward(yaw)).normalized()
	_flash(at, Color(1.0, 0.65, 0.26), 2.1, 3.3, 0.14)
	if _view().river:
		# Short lateral jets from the brake as the tube starts moving back.
		var brake := at-Iso.to_screen(Iso.forward(yaw))*0.22
		var port := Iso.to_screen(Iso.forward(yaw).orthogonal())
		for side in [-1.0,1.0]:
			var jet := _burst(brake,5,0.108,Color(2.6,1.5,0.51,0.94),Color(1.0,0.41,0.08,0),port.length()*6.6,19.0)
			jet.direction = port.normalized()*side
			jet.particle_flag_align_y = true
			jet.split_scale = true
			jet.scale_curve_x = _grow_curve(0.15,0.035)
			jet.scale_curve_y = _grow_curve(0.45,0.15)
	var flare := Sprite2D.new()
	flare.texture = _view().smoke_puff
	flare.material = _view().tank_flash
	flare.rotation = forward.angle()
	flare.position = at
	flare.offset.x = 21.0
	flare.scale = Vector2(0.76, 0.72)
	flare.z_index = 1
	_fx_layer().add_child(flare)
	var fade := flare.create_tween().set_parallel()
	fade.tween_property(flare, "modulate:a", 0.0, 0.115).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	fade.tween_property(flare, "scale", Vector2(1.33, 1.1), 0.115).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	fade.chain().tween_callback(flare.queue_free)
	var flame := _burst(at, 12, 0.14, Color(2.4, 1.45, 0.54), Color(1, 0.27, 0.03, 0), 355, 23)
	flame.direction = forward
	flame.particle_flag_align_y = true
	flame.split_scale = true
	flame.scale_curve_x = _grow_curve(0.055, 0.01)
	flame.scale_curve_y = _grow_curve(0.31, 0.08)
	var puff := _burst(at, 11, 0.94, Color.WHITE, Color.TRANSPARENT, 154, 38)
	_billows(puff)
	puff.color_ramp = _ramp([Color(1, 0.77, 0.44, 0.24), Color(0.68, 0.64, 0.57, 0.54),
		Color(0.76, 0.74, 0.72, 0)], [0, 0.18, 1])
	puff.direction = forward
	puff.gravity = Vector2(9, -55)
	puff.damping_min = 92
	puff.damping_max = 125
	puff.scale_amount_min = 0.24
	puff.scale_amount_max = 0.72
	puff.scale_amount_curve = _grow_curve(0.5, 2.25)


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


## Animate the short, rolling fire front independently of the slower smoke sheet.
static func _blast_front(at: Vector2, size: float, variation: float) -> void:
	var front := Sprite2D.new()
	front.texture = _view().soft
	front.material = _view().blast_front
	front.z_index = 1
	var width := Iso.PPM * 3.15 * sqrt(size)
	front.scale = Vector2.ONE * width / front.texture.get_width()
	front.position = at + Vector2.UP * width * 0.28
	_fx_layer().add_child(front)
	front.set_instance_shader_parameter("variation",variation)
	var tw := front.create_tween()
	tw.tween_method(func(t: float) -> void:
		front.set_instance_shader_parameter("age",t)
	, 0.0, 1.0, 0.72 * sqrt(size))
	tw.tween_callback(front.queue_free)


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
	var duration := 1.5 * sqrt(size)
	var tw := s.create_tween().set_parallel()
	var playback := tw.tween_property(s, "frame", 63, duration)
	if size >= 1.0:
		var variation := sin(at.x * 0.14 + at.y * 0.37)
		s.material = _view().explosion_finish
		s.set_instance_shader_parameter("variation", variation)
		s.flip_h = variation < 0
		s.scale *= Vector2(0.93, 0.77)
		playback.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_property(s, "position:x", at.x + 31.0 * size, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_property(s, "skew", 0.16 + 0.09 * variation, duration)
		var ash := _burst(at, 17, 1.7, Color.WHITE, Color.TRANSPARENT, 94 * sqrt(size), 55)
		_billows(ash)
		ash.color_ramp = _ramp([Color(0.38, 0.28, 0.21, 0), Color(0.17, 0.15, 0.14, 0.49),
			Color(0.42, 0.39, 0.35, 0)], [0, 0.31, 1])
		ash.gravity = Vector2(31, -22)
		ash.damping_min = 55
		ash.damping_max = 94
		ash.scale_amount_min = 0.38 * sqrt(size)
		ash.scale_amount_max = 0.76 * sqrt(size)
		ash.scale_amount_curve = _grow_curve(0.42, 2.1)
		if _view().river:
			_blast_front(at,size,variation)
		var flecks := _burst(at, 23, 0.73, Color.WHITE, Color.TRANSPARENT, 225.0 * sqrt(size), 112)
		flecks.particle_flag_align_y = true
		flecks.split_scale = true
		flecks.scale_curve_x = _grow_curve(0.061, 0.009)
		flecks.scale_curve_y = _grow_curve(0.27, 0.02)
		flecks.color_ramp = _ramp([Color(1.0, 0.96, 0.76), Color(1, 0.53, 0.14),
			Color(1, 0.22, 0.03, 0)], [0, 0.27, 1])
		flecks.gravity = Vector2(34, 365)
		flecks.damping_min = 92
		flecks.damping_max = 168
		if _view().river:
			flecks.z_index = 2
			flecks.position.y -= 12.0 * sqrt(size)
			flecks.initial_velocity_max = 348.0 * sqrt(size)
			flecks.scale_curve_y = _grow_curve(0.36,0.022)
		_flash(at + Vector2(0, -10), Color(1.0, 0.51, 0.23), 1.85, 3.5 * size, 0.46)
	else:
		_flash(at + Vector2(0, -10), Color(1.0, 0.62, 0.28), 2.4, 6.0 * size, 0.6)
	tw.chain().tween_callback(s.queue_free)
	var dirt := _burst(at, int(16 * size), 0.6, Color(0.3, 0.24, 0.17, 0.9), Color(0.35, 0.3, 0.24, 0), 240.0 * size, 25.0)
	if size >= 1.0:
		dirt.z_index = -1
		dirt.spread = 65.0
	_billows(dirt)
	dirt.explosiveness = 1.0
	dirt.scale_amount_curve = _grow_curve(0.18, 1.3)
	dirt.gravity = Vector2(0, 300)
	dirt.scale_amount_min = 0.12
	dirt.scale_amount_max = 0.3


static func _soil_mark(at: Vector2, frame: int, width: float) -> Sprite2D:
	var mark := Sprite2D.new()
	mark.texture = preload("res://assets/river/churn.png")
	mark.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mark.hframes = 2
	mark.vframes = 2
	mark.frame = frame
	mark.position = at
	var aspect := 0.59 if frame == 1 else 0.83
	mark.scale = Vector2(1.0,aspect) * width * Iso.PPM * 2.0 / mark.texture.get_width()
	mark.skew = sin(at.x * 0.15 + at.y * 0.41) * 0.22
	_add_decal(mark)
	return mark


static func _crater(pos: Vector3, size: float, heavy: bool) -> void:
	var variation := randf_range(0.88, 1.08)
	if _view().disturb_scenery(pos, size, heavy):
		return
	if _view().river and _view().river.is_open_water(pos):
		return
	if _view().river:
		var mark := _soil_mark(WorldView.to_screen(pos), int(heavy), size * variation * 2.65)
		# Vary the broken rim while keeping the sunlit side facing uphill.
		var pattern := sin(pos.x*7.19+pos.z*3.31)
		mark.flip_h = pattern>0.0
		mark.scale.y *= 1.0+pattern*0.115
		var settle := mark.create_tween()
		settle.tween_property(mark,"modulate:a",0.96,0.13).from(0.32)
		settle.tween_interval(80.0)
		settle.tween_property(mark,"modulate:a",0.0,15.0)
		settle.tween_callback(mark.queue_free)
		return
	var pit := Sprite2D.new()
	pit.texture = SOIL
	pit.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	pit.hframes = 4
	pit.vframes = 4
	pit.position = WorldView.to_screen(pos)
	pit.scale = Vector2.ONE * Iso.SPRITE_SCALE * size * variation
	pit.flip_h = int(absf(pos.x * 13 + pos.z * 7)) % 2 == 0
	pit.modulate.a = 0.88
	_add_decal(pit)
	var tw := pit.create_tween()
	tw.tween_property(pit, "frame", 15, 0.62)
	tw.tween_interval(80.0)
	tw.tween_property(pit, "modulate:a", 0.0, 15.0)
	tw.tween_callback(pit.queue_free)


static func _add_decal(d: Node2D) -> void:
	var layer := _view().decals
	layer.add_child(d)
	if layer.get_child_count() > 80:
		var oldest := layer.get_child(0)
		layer.remove_child(oldest)
		oldest.queue_free()


static func scorch(_parent: Node, pos: Vector3, size := 1.0) -> void:
	var d := Node2D.new()
	d.position = WorldView.to_screen(WorldView.on_ground(pos))
	var r := size * randf_range(0.8, 1.1) * Iso.PPM
	var soot := _view().smoke_puff
	d.draw.connect(func() -> void:
		var extent := Vector2(r * 1.4, r * 0.7)
		d.draw_texture_rect(soot, Rect2(-extent, extent * 2), false, Color(0.06, 0.05, 0.04, 0.76))
		d.draw_texture_rect(soot, Rect2(-extent * 0.58, extent * 1.16), false, Color(0.03, 0.03, 0.02, 0.48)))
	_add_decal(d)
	var tw := d.create_tween()
	tw.tween_interval(20.0)
	tw.tween_property(d, "modulate:a", 0.0, 10.0)
	tw.tween_callback(d.queue_free)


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
	p.texture = _view().smoke_roll
	p.angle_min = -32
	p.angle_max = 32
	p.angular_velocity_min = -23
	p.angular_velocity_max = 23
	p.amount = 26
	p.lifetime = 3.2
	p.position = offset
	p.direction = Vector2(0.25, -1)
	p.spread = 12.0
	p.initial_velocity_min = 36.0
	p.initial_velocity_max = 56.0
	p.gravity = Vector2(26, -8)
	p.local_coords = false
	p.scale_amount_min = 0.46 * scale_amt
	p.scale_amount_max = 0.74 * scale_amt
	p.scale_amount_curve = _grow_curve(0.31, 2.15)
	p.color_ramp = _ramp([
		Color(0.21, 0.17, 0.14, 0.0), Color(0.27, 0.24, 0.22, 0.72),
		Color(0.48, 0.46, 0.44, 0.49), Color(0.68, 0.65, 0.60, 0.0)
	], [0.0, 0.20, 0.56, 1.0])
	p.z_index = 5
	p.light_mask = 0
	owner_node.add_child(p)
	return p


## One bounded decal for the whole debris field, including its settled frame.
static func wreck_scatter(at: Vector2, mirrored: bool) -> void:
	if _view().river:
		var earth := _soil_mark(at, 3 if mirrored else 2, 4.35)
		var fade := earth.create_tween()
		fade.tween_interval(79.0)
		fade.tween_property(earth,"modulate:a",0.0,15.0)
		fade.tween_callback(earth.queue_free)
		# First Light throws real wheel, track and armour meshes over the scar.
		return
	var debris := Sprite2D.new()
	debris.texture = preload("res://assets/blender/wreck_scatter.png")
	debris.hframes = 6
	debris.vframes = 4
	debris.position = at
	debris.flip_h = mirrored
	var variation := sin(at.x * 0.31 + at.y * 0.52)
	debris.scale = Vector2(0.9 + 0.13 * variation, 0.93 - 0.09 * variation) * (Iso.PPM * 6.0 / 320.0)
	debris.skew = 0.32 * variation
	_add_decal(debris)
	var soot := Sprite2D.new()
	soot.texture = _view().smoke_puff
	soot.scale = Vector2(3.65, 1.94)
	soot.modulate = Color(0.055, 0.037, 0.024, 0.86)
	soot.show_behind_parent = true
	debris.add_child(soot)
	var tw := debris.create_tween()
	tw.tween_property(debris, "frame", 23, 0.96)
	tw.tween_interval(79.0)
	tw.tween_property(debris, "modulate:a", 0.0, 15.0)
	tw.tween_callback(debris.queue_free)


static func wreck_embers(owner_node: Node2D, offset: Vector2) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.position = offset
	p.texture = _view().soft
	p.amount = 44 if _view().river else 19
	p.lifetime = 1.6
	p.direction = Vector2.UP
	p.spread = 36
	p.initial_velocity_min = 26
	p.initial_velocity_max = 74
	p.gravity = Vector2(26, 5)
	p.scale_amount_min = 0.045
	p.scale_amount_max = 0.105
	p.scale_amount_curve = _grow_curve(1.0, 0.25)
	p.color_ramp = _ramp([Color(2.0, 1.3, 0.42), Color(1.4, 0.35, 0.07), Color(0.75, 0.14, 0.01, 0)])
	p.z_index = 6
	p.light_mask = 0
	owner_node.add_child(p)
	return p


## A single animated silhouette keeps overlapping flames from clipping to white.
static func fire_column(owner_node: Node2D, offset: Vector2) -> Sprite2D:
	var flame := Sprite2D.new()
	flame.texture = _view().soft
	flame.material = _view().open_flame
	flame.scale = Vector2(1.68, 1.72) if _view().river else Vector2(1.25, 1.55)
	flame.offset.y = -flame.texture.get_height() * 0.30
	flame.position = offset
	flame.z_index = 4
	owner_node.add_child(flame)
	flame.set_instance_shader_parameter("broken_edges",_view().river != null)
	flame.set_instance_shader_parameter("offset_seed", fposmod(flame.global_position.dot(Vector2(0.17, 0.37)), 64.0))
	# A node-bound tween pauses and fades with the wreck.
	var cycle := flame.create_tween().set_loops()
	cycle.tween_method(func(t: float) -> void: flame.set_instance_shader_parameter("phase", t), 0.0, 1.0, 4.0)
	return flame


## Keep the burning footprint low enough to see vehicles moving through it.
static func ground_fire(owner_node: Node2D, radius: float, duration: float) -> void:
	var bed := Sprite2D.new()
	bed.texture = _view().soft
	var width := radius * Iso.PPM * 2.4
	bed.scale = Vector2(width, width) / bed.texture.get_size()
	bed.position.y = -width * 0.25
	bed.material = _view().ground_fire
	owner_node.add_child(bed)
	bed.set_instance_shader_parameter("seed_offset", fposmod(owner_node.position.dot(Vector2(0.17, 0.37)), 64.0))
	var glow := fire_light(owner_node, Vector2(0, -25))
	var smoke := smoke_column(owner_node, Vector2.ZERO, 0.55)
	smoke.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	smoke.emission_rect_extents = Vector2(width * 0.31, width * 0.08)
	smoke.modulate.a = 0.38
	var burn := bed.create_tween()
	burn.tween_method(func(age: float) -> void:
		bed.set_instance_shader_parameter("age", age)
		var heat := smoothstep(0.0, 0.08, age) * (1.0 - smoothstep(0.73, 1.0, age))
		glow.color = Color(1.0, 0.41, 0.13) * (0.54 * heat)
		smoke.modulate.a = 0.38 * (1.0 - smoothstep(0.84, 1.0, age))
	, 0.0, 1.0, duration)


## Flickering firelight.
static func fire_light(owner_node: Node2D, offset: Vector2) -> PointLight2D:
	var l := light(Color(1.0, 0.5, 0.2), 1.3, 4.0)
	l.position = offset
	owner_node.add_child(l)
	if _view().river:
		_view().river.reflect_light(l,4.0,2.8 if owner_node is BuildingView else 0.97)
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


## Short-lived wet clods follow a ballistic arc off the treads.
static func track_clods() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.local_coords = false
	p.amount = 39
	p.lifetime = 0.58
	p.spread = 32
	p.gravity = Vector3(0,-10,0)
	p.initial_velocity_min = 1.25
	p.scale_amount_min = 0.21
	p.scale_amount_max = 1.0
	p.angular_velocity_min = -410
	p.angular_velocity_max = 410
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var chunk := SphereMesh.new()
	chunk.radius = 0.052
	chunk.height = 0.068
	chunk.radial_segments = 5
	chunk.rings = 2
	var earth := StandardMaterial3D.new()
	earth.albedo_color = Color("73432a")
	earth.roughness = 0.34
	chunk.material = earth
	p.mesh = chunk
	return p


static func track_dust() -> CPUParticles2D:
	var p := CPUParticles2D.new()
	_billows(p)
	p.local_coords = false
	p.emitting = false
	p.amount = 16
	p.lifetime = 1.18
	p.direction = Vector2.UP
	p.spread = 80
	p.initial_velocity_min = 9
	p.initial_velocity_max = 34
	p.gravity = Vector2(6, -10)
	p.scale_amount_min = 0.36
	p.scale_amount_max = 0.68
	p.scale_amount_curve = _grow_curve(0.55, 1.65)
	p.color_ramp = _ramp([Color(0.52, 0.41, 0.26, 0.33), Color(0.72, 0.64, 0.51, 0)])
	if _view().river:
		p.amount = 34
		p.lifetime = 1.46
		p.spread = 41.0
		p.gravity = Vector2(19,-21)
		p.damping_min = 16
		p.damping_max = 38
		p.scale_amount_curve = _grow_curve(0.32,1.86)
		p.color_ramp = _ramp([Color(0.33,0.23,0.16,0.39),Color(0.65,0.50,0.33,0.52),
			Color(0.73,0.62,0.45,0.21),Color(0.74,0.67,0.56,0.0)],[0.0,0.13,0.54,1.0])
	return p


## One bounded world-space emitter per damaged tank. Drops stay on the
## ground when the hull moves and fade after a repair or loss.
static func oil_drips() -> CPUParticles2D:
	var drops := CPUParticles2D.new()
	drops.texture = _view().smoke_puff
	drops.amount = 58
	drops.lifetime = 7.2
	drops.local_coords = false
	drops.gravity = Vector2.ZERO
	drops.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	drops.emission_rect_extents = Vector2(4.7,2.3)
	drops.split_scale = true
	drops.scale_amount_min = 0.15*Iso.PPM/drops.texture.get_width()
	drops.scale_amount_max = 0.51*Iso.PPM/drops.texture.get_width()
	drops.scale_curve_x = _grow_curve(0.87,1.42)
	drops.scale_curve_y = _grow_curve(0.44,0.71)
	drops.color_ramp = _ramp([Color(0.052,0.047,0.035,0.96),Color(0.076,0.058,0.042,0.85),Color(0.1,0.08,0.063,0)],[0.0,0.62,1.0])
	return drops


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


## Low-pressure smoke left after the initial cannon blast clears.
static func bore_smoke() -> CPUParticles2D:
	var wisp := exhaust()
	wisp.emitting = false
	wisp.local_coords = false
	wisp.texture = _view().smoke_puff
	wisp.amount = 22
	wisp.lifetime = 0.76
	wisp.gravity = Vector2(19,-106)
	wisp.scale_amount_min = 0.22*Iso.PPM/wisp.texture.get_width()
	wisp.scale_amount_max = 0.41*Iso.PPM/wisp.texture.get_width()
	wisp.scale_amount_curve = _grow_curve(0.42,2.85)
	wisp.color_ramp = _ramp([Color(0.87,0.82,0.72,0.51),Color(0.71,0.7,0.65,0.21),Color(0.59,0.61,0.63,0)],[0.0,0.38,1.0])
	return wisp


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
	if _view().river:
		_view().river.reflect_light(l,radius_m,0.9)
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
