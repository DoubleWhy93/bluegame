extends Node2D
## 2D art-style test: isometric pre-rendered terrain and tank sprites with rendered normal maps, lit by
## dynamic lights (explosions, muzzle flashes, burning wrecks), Blender-simulated explosion flipbooks,
## particle smoke and fire, and a gritty full-screen grade. Two Shermans and two Panzers close in and fight.
##
## Run: Godot.exe --path . res://scenes/sprite_test.tscn [-- --shot=PATH --shot-at=SECONDS]

const TERRAIN := "res://assets/sprites/terrain_patch.png"
const EXPLOSION := "res://assets/blender/explosion_sheet.png"
const GRADE := "res://shaders/grit_grade.gdshader"
## Overall light level before dynamic lights; dusk-like so flashes and fires read.
const AMBIENT := Color(0.8, 0.78, 0.76)

var tanks: Array[Tank2D] = []
var _units: Node2D
var _fx: Node2D
var _time := 0.0
var _shot_path := ""
var _shot_at := 6.0
var _pixel := 1.0
var _soft: Texture2D


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			_shot_path = arg.trim_prefix("--shot=")
		elif arg.begins_with("--shot-at="):
			_shot_at = arg.trim_prefix("--shot-at=").to_float()
		elif arg.begins_with("--pixel="):
			_pixel = arg.trim_prefix("--pixel=").to_float()
	_soft = _soft_texture()
	var cam := Camera2D.new()
	# Sprites were rendered at RENDER_PPM; this zoom draws them pixel for pixel.
	cam.zoom = Vector2.ONE * (Iso.RENDER_PPM / Iso.PPM)
	add_child(cam)
	cam.make_current()
	var bg := Sprite2D.new()
	bg.texture = Iso.lit_texture(TERRAIN)
	bg.scale = Vector2.ONE * Iso.SPRITE_SCALE
	add_child(bg)
	var ambient := CanvasModulate.new()
	ambient.color = AMBIENT
	add_child(ambient)
	_add_grade()
	# Units sort by their ground position so nearer tanks draw on top.
	_units = Node2D.new()
	_units.y_sort_enabled = true
	add_child(_units)
	_fx = Node2D.new()
	_fx.z_index = 10
	# Fire, smoke and debris carry their own light; scene lights don't shade them.
	_fx.child_entered_tree.connect(func(n: Node) -> void:
		if n is CanvasItem:
			(n as CanvasItem).light_mask = 0)
	add_child(_fx)
	# Start and goal in screen metres (x right, y down): the sides meet along the road.
	var layout := [
		[Team.PLAYER, Vector2(-11.0, -1.5), Vector2(-4.0, -0.8)],
		[Team.PLAYER, Vector2(-12.0, 2.0), Vector2(-4.5, 1.6)],
		[Team.ENEMY, Vector2(11.0, -2.0), Vector2(4.0, -1.4)],
		[Team.ENEMY, Vector2(12.0, 1.5), Vector2(4.5, 1.8)],
	]
	for entry: Array in layout:
		var t := Tank2D.new()
		_units.add_child(t)
		var start := Iso.to_ground(entry[1] * Iso.PPM)
		t.setup(self, entry[0], start, Iso.heading_of(-start))
		t.waypoint = Iso.to_ground(entry[2] * Iso.PPM)
		tanks.append(t)
	for t in tanks:
		t.target = _nearest_enemy(t)


func _nearest_enemy(t: Tank2D) -> Tank2D:
	var best: Tank2D = null
	for o in tanks:
		if o.team != t.team and o.alive() and (best == null or t.ground.distance_to(o.ground) < t.ground.distance_to(best.ground)):
			best = o
	return best


func _process(delta: float) -> void:
	_time += delta
	for t in tanks:
		if t.alive() and not (is_instance_valid(t.target) and t.target.alive()):
			t.target = _nearest_enemy(t)
	if _shot_path != "" and _time >= _shot_at:
		var path := _shot_path
		_shot_path = ""
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(path)
		print("[sprite_test] saved ", path)
		get_tree().quit()


func fire(shooter: Tank2D, target: Tank2D) -> void:
	var from := shooter.muzzle_screen()
	_muzzle_flash(from)
	var hit := randf() < 0.7
	var dest_ground := target.ground if hit else target.ground + Vector2.from_angle(randf() * TAU) * randf_range(1.2, 2.5)
	var dest := Iso.to_screen(dest_ground, 0.6 if hit else 0.0)
	var tracer := Line2D.new()
	tracer.width = 3.0
	tracer.default_color = Color(2.2, 1.6, 0.7)
	tracer.points = PackedVector2Array([from, from])
	_fx.add_child(tracer)
	var flight := from.distance_to(dest) / 900.0
	var tw := tracer.create_tween()
	tw.tween_method(func(f: float) -> void:
		var head := from.lerp(dest, f)
		tracer.points = PackedVector2Array([from.lerp(dest, maxf(f - 0.25, 0.0)), head]), 0.0, 1.0, flight)
	tw.tween_callback(func() -> void:
		tracer.queue_free()
		explode(dest, 0.9 if hit else 0.6)
		if hit and is_instance_valid(target):
			target.take_hit(60.0))


## Explosion from the Blender fire/smoke simulation flipbook, anchored at its base.
func explode(at: Vector2, size: float) -> void:
	var s := Sprite2D.new()
	s.texture = load(EXPLOSION)
	s.hframes = 8
	s.vframes = 8
	s.frame = 7
	s.offset = Vector2(0, -128)
	s.scale = Vector2.ONE * size * (3.4 * Iso.PPM / 256.0)
	s.position = at
	_fx.add_child(s)
	var tw := s.create_tween()
	tw.tween_property(s, "frame", 63, 1.6 * sqrt(size))
	tw.tween_callback(s.queue_free)
	_flash(at, Color(1.0, 0.62, 0.28), 2.4, 7.0 * size, 0.6)
	_dirt(at, size)


## Short-lived dynamic light that fades out; lights units and ground through their normal maps.
func _flash(at: Vector2, color: Color, energy: float, radius_m: float, fade: float) -> void:
	var l := _light(color, energy, radius_m)
	l.position = at
	_fx.add_child(l)
	var tw := l.create_tween()
	tw.tween_property(l, "energy", 0.0, fade).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.tween_callback(l.queue_free)


func _light(color: Color, energy: float, radius_m: float) -> PointLight2D:
	var l := PointLight2D.new()
	l.texture = _soft
	l.color = color
	l.energy = energy
	l.height = 0.6 * Iso.PPM
	l.texture_scale = radius_m * Iso.PPM * 2.0 / _soft.get_width()
	return l


## Flickering firelight on a burning wreck.
func fire_light(owner_node: Node2D, offset: Vector2) -> void:
	var l := _light(Color(1.0, 0.5, 0.2), 1.3, 4.0)
	l.position = offset
	owner_node.add_child(l)
	var tw := l.create_tween().set_loops()
	for i in 6:
		tw.tween_property(l, "energy", randf_range(0.8, 1.6), randf_range(0.06, 0.16))


func _add_grade() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load(GRADE)
	mat.set_shader_parameter("pixel_size", _pixel)
	rect.material = mat
	layer.add_child(rect)


func _muzzle_flash(at: Vector2) -> void:
	_flash(at, Color(1.0, 0.75, 0.4), 2.0, 3.0, 0.15)
	var p := _burst(at, 10, 0.18, Color(4, 2.8, 1.2), Color(1, 0.4, 0.1, 0), 120.0, 8.0)
	p.scale_amount_min = 0.25
	p.scale_amount_max = 0.5


func _dirt(at: Vector2, size: float) -> void:
	var p := _burst(at, int(18 * size), 0.9, Color(0.3, 0.24, 0.17, 0.9), Color(0.35, 0.3, 0.24, 0), 260.0 * size, 25.0)
	p.gravity = Vector2(0, 300)
	p.lifetime = 0.6
	p.direction = Vector2.UP
	p.scale_amount_min = 0.15
	p.scale_amount_max = 0.4


func _burst(at: Vector2, amount: int, life: float, c0: Color, c1: Color, speed: float, spread: float) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.texture = _soft
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = maxi(amount, 1)
	p.lifetime = life
	p.direction = Vector2.UP
	p.spread = spread
	p.initial_velocity_min = speed * 0.5
	p.initial_velocity_max = speed
	var g := Gradient.new()
	g.colors = PackedColorArray([c0, c1])
	p.color_ramp = g
	p.position = at
	_fx.add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)
	return p


## Rising smoke column attached to a tank.
func smoke_column(owner_node: Node2D, offset: Vector2, scale_amt: float) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.texture = _soft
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
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(1, 2.4))
	p.scale_amount_curve = curve
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(0.1, 0.09, 0.08, 0.0), Color(0.12, 0.11, 0.1, 0.65), Color(0.4, 0.39, 0.37, 0.0)])
	g.offsets = PackedFloat32Array([0.0, 0.15, 1.0])
	p.color_ramp = g
	p.z_index = 5
	p.light_mask = 0
	owner_node.add_child(p)
	return p


## Thin diesel exhaust puffing from a stack; the owner moves it to follow the hull.
func exhaust(owner_node: Node2D) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.texture = _soft
	p.amount = 14
	p.lifetime = 1.4
	p.direction = Vector2(0.3, -1)
	p.spread = 10.0
	p.initial_velocity_min = 30.0
	p.initial_velocity_max = 45.0
	p.gravity = Vector2(8, -6)
	p.scale_amount_min = 0.12
	p.scale_amount_max = 0.2
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.5))
	curve.add_point(Vector2(1, 2.6))
	p.scale_amount_curve = curve
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(0.08, 0.08, 0.08, 0.7), Color(0.3, 0.29, 0.27, 0.0)])
	p.color_ramp = g
	p.light_mask = 0
	owner_node.add_child(p)
	return p


func fire_column(owner_node: Node2D, offset: Vector2) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.texture = _soft
	p.amount = 24
	p.lifetime = 0.7
	p.position = offset
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = Vector2(14, 4)
	p.direction = Vector2.UP
	p.spread = 8.0
	p.initial_velocity_min = 25.0
	p.initial_velocity_max = 45.0
	p.scale_amount_min = 0.25
	p.scale_amount_max = 0.45
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(3, 2.2, 0.9, 0.9), Color(2, 0.6, 0.1, 0.7), Color(0.2, 0.05, 0.02, 0.0)])
	p.color_ramp = g
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	p.material = mat
	p.z_index = 4
	p.light_mask = 0
	owner_node.add_child(p)
	return p


func _soft_texture() -> Texture2D:
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 64
	t.height = 64
	return t
