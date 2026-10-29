class_name Fx
extends RefCounted
## Short-lived visual effects: particle fire, smoke and debris, scorch decals, muzzle flashes, tracers.
## One-shot effects free themselves.

const MAX_SCORCH := 40
## 8x8 flipbook rendered from a Blender fire/smoke simulation (tools/blender/explosion.py).
const EXPLOSION_SHEET := "res://assets/blender/explosion_sheet.png"

static var _cache := {}
static var _scorch_count := 0


# --- Public effects ----------------------------------------------------------

static func tracer(parent: Node3D, from: Vector3, to: Vector3, color := Color(2.0, 1.5, 0.7), width := 0.04, life := 0.08) -> void:
	var span := to - from
	var length := span.length()
	if length < 0.05:
		return
	var mi := Mats.add(parent, Mats.box(Vector3(width, width, length)), _hdr_unshaded(color), Vector3.ZERO, Vector3.ZERO, false)
	var up := Vector3.UP if absf(span.normalized().y) < 0.95 else Vector3.RIGHT
	mi.global_transform = Transform3D(Basis.looking_at(span, up), (from + to) * 0.5)
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3(0.2, 0.2, 1.0), life)
	tw.tween_callback(mi.queue_free)


static func tracer_material() -> StandardMaterial3D:
	return _hdr_unshaded(Color(2.4, 1.6, 0.7))


## Floating combat text ("Penetrated", "Deflected").
static func popup(parent: Node3D, pos: Vector3, text: String, color: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 30
	l.outline_size = 8
	l.pixel_size = 0.01
	l.modulate = color
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.render_priority = 2
	parent.add_child(l)
	l.global_position = pos
	var tw := l.create_tween().set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y + 0.9, 1.1).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 1.1).set_delay(0.4)
	tw.chain().tween_callback(l.queue_free)


## Shell bouncing off armour: a spray of sparks and a glancing tracer.
static func ricochet(parent: Node3D, pos: Vector3, incoming: Vector3) -> void:
	var sparks := _process_mat("ricochet", func(m: ParticleProcessMaterial) -> void:
		m.direction = Vector3.UP
		m.spread = 70.0
		m.initial_velocity_min = 3.0
		m.initial_velocity_max = 8.0
		m.gravity = Vector3(0, -9, 0)
		m.scale_min = 0.3
		m.scale_max = 0.6
		m.color_ramp = _gradient([Color(8, 6, 3, 1), Color(3, 1.5, 0.4, 1), Color(1, 0.3, 0.05, 0)]))
	_burst(parent, pos, 14, 0.4, sparks, _fire_material(), 0.1)
	var bounce := Vector3(incoming.x, 0.0, incoming.z).normalized().rotated(Vector3.UP, randf_range(-1.0, 1.0)) + Vector3.UP * 0.6
	tracer(parent, pos, pos + bounce.normalized() * 3.0, Color(2.4, 1.8, 1.0), 0.03, 0.12)
	_flash(parent, pos, Color(1.0, 0.85, 0.6), 1.5, 2.0, 0.08)


## Blast of dust kicked up at the ground by a gun firing.
static func muzzle_dust(parent: Node3D, ground_pos: Vector3) -> void:
	var dust := _process_mat("muzzle_dust", func(m: ParticleProcessMaterial) -> void:
		m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		m.emission_ring_axis = Vector3.UP
		m.emission_ring_radius = 0.4
		m.emission_ring_inner_radius = 0.1
		m.emission_ring_height = 0.05
		m.direction = Vector3.UP
		m.spread = 80.0
		m.initial_velocity_min = 0.8
		m.initial_velocity_max = 2.0
		m.damping_min = 1.5
		m.damping_max = 2.5
		m.gravity = Vector3(0, 0.2, 0)
		m.angle_min = 0.0
		m.angle_max = 360.0
		m.scale_curve = _curve([Vector2(0, 0.5), Vector2(1, 1.6)])
		m.color_ramp = _gradient([Color(0.45, 0.4, 0.32, 0.0), Color(0.45, 0.4, 0.32, 0.45), Color(0.5, 0.46, 0.4, 0.0)]))
	_burst(parent, ground_pos, 8, 1.2, dust, _smoke_material(), 0.7)


static func muzzle_flash(parent: Node3D, pos: Vector3, size := 1.0) -> void:
	var pm := _process_mat("muzzle", func(m: ParticleProcessMaterial) -> void:
		m.spread = 180.0
		m.initial_velocity_min = 0.5
		m.initial_velocity_max = 1.5
		m.gravity = Vector3.ZERO
		m.scale_min = 0.5
		m.scale_max = 1.0
		m.color_ramp = _gradient([Color(6, 4.5, 2.2, 1), Color(2, 0.8, 0.2, 0.6), Color(0.2, 0.2, 0.2, 0)]))
	_burst(parent, pos, 6, 0.12, pm, _fire_material(), 0.5 * size)
	_flash(parent, pos, Color(1.0, 0.75, 0.4), 1.5 * size, 2.5 * size, 0.08)


static func explosion(parent: Node3D, pos: Vector3, size := 1.0, _color := Color(1.0, 0.55, 0.2)) -> void:
	if ResourceLoader.exists(EXPLOSION_SHEET):
		_fireball(parent, pos, size)
		_after_blast(parent, pos, size)
		return
	var fire := _process_mat("fire", func(m: ParticleProcessMaterial) -> void:
		m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		m.emission_sphere_radius = 0.25
		m.direction = Vector3.UP
		m.spread = 180.0
		m.initial_velocity_min = 1.5
		m.initial_velocity_max = 4.0
		m.damping_min = 4.0
		m.damping_max = 6.0
		m.gravity = Vector3(0, 1.5, 0)
		m.angle_min = 0.0
		m.angle_max = 360.0
		m.scale_min = 0.7
		m.scale_max = 1.3
		m.scale_curve = _curve([Vector2(0, 0.4), Vector2(0.25, 1.0), Vector2(1, 1.4)])
		m.color_ramp = _gradient([Color(5, 3.6, 1.8, 1), Color(3, 1.1, 0.25, 0.95), Color(0.35, 0.12, 0.05, 0.6), Color(0.04, 0.04, 0.04, 0)]))
	_burst(parent, pos, int(14 * size) + 6, 0.7, fire, _fire_material(), 1.1 * size, size)

	var smoke := _process_mat("smoke_burst", func(m: ParticleProcessMaterial) -> void:
		m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		m.emission_sphere_radius = 0.4
		m.direction = Vector3.UP
		m.spread = 70.0
		m.initial_velocity_min = 0.6
		m.initial_velocity_max = 1.8
		m.damping_min = 0.8
		m.damping_max = 1.2
		m.gravity = Vector3(0.3, 0.9, 0.1)
		m.angle_min = 0.0
		m.angle_max = 360.0
		m.angular_velocity_min = -30.0
		m.angular_velocity_max = 30.0
		m.scale_curve = _curve([Vector2(0, 0.5), Vector2(1, 2.2)])
		m.color_ramp = _gradient([Color(0.25, 0.23, 0.21, 0.0), Color(0.22, 0.2, 0.19, 0.75), Color(0.35, 0.34, 0.33, 0.4), Color(0.45, 0.45, 0.45, 0)]))
	_burst(parent, pos + Vector3.UP * 0.3, int(8 * size) + 4, 2.6, smoke, _smoke_material(), 1.4 * size, size)

	if size >= 1.0:
		var debris := _process_mat("debris", func(m: ParticleProcessMaterial) -> void:
			m.direction = Vector3.UP
			m.spread = 55.0
			m.initial_velocity_min = 3.0
			m.initial_velocity_max = 7.0
			m.gravity = Vector3(0, -14, 0)
			m.angle_min = 0.0
			m.angle_max = 360.0
			m.angular_velocity_min = -400.0
			m.angular_velocity_max = 400.0
			m.scale_min = 0.5
			m.scale_max = 1.5)
		_burst(parent, pos, int(6 * size), 1.0, debris, null, 0.12 * size, size, _debris_mesh())
		scorch(parent, pos, size)
	_flash(parent, pos + Vector3.UP * 0.6, Color(1.0, 0.6, 0.25), 3.0 * size, 3.5 * size, 0.35)


## Simulated fireball that rolls up into smoke: 1-3 flipbook billboards.
static func _fireball(parent: Node3D, pos: Vector3, size: float) -> void:
	var pm := _process_mat("fireball", func(m: ParticleProcessMaterial) -> void:
		m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		m.emission_sphere_radius = 0.25
		m.spread = 180.0
		m.initial_velocity_min = 0.0
		m.initial_velocity_max = 0.3
		m.gravity = Vector3(0, 0.25, 0)
		m.angle_min = -25.0
		m.angle_max = 25.0
		m.scale_min = 0.8
		m.scale_max = 1.15
		m.anim_speed_min = 1.0
		m.anim_speed_max = 1.0
		# Skip the first frames, where the blast is still shaped like the emitter.
		m.anim_offset_min = 0.11
		m.anim_offset_max = 0.14)
	var p := GPUParticles3D.new()
	p.amount = 2 if size >= 1.5 else 1
	p.lifetime = 1.3 * sqrt(size) + 0.5
	p.one_shot = true
	p.explosiveness = 0.8
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2.ONE * 3.6 * size
	# The simulation starts near the bottom of each frame; lift the quad so the blast sits on the impact point.
	q.center_offset = Vector3(0, 0.8 * size, 0)
	q.material = _flipbook_material()
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-8, -2, -8), Vector3(16, 16, 16))
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	p.finished.connect(p.queue_free)


## Sparks, debris, light flash and scorch that go with a flipbook fireball.
static func _after_blast(parent: Node3D, pos: Vector3, size: float) -> void:
	if size >= 1.0:
		var debris := _process_mat("debris", func(m: ParticleProcessMaterial) -> void:
			m.direction = Vector3.UP
			m.spread = 55.0
			m.initial_velocity_min = 3.0
			m.initial_velocity_max = 7.0
			m.gravity = Vector3(0, -14, 0)
			m.angle_min = 0.0
			m.angle_max = 360.0
			m.angular_velocity_min = -400.0
			m.angular_velocity_max = 400.0
			m.scale_min = 0.5
			m.scale_max = 1.5)
		_burst(parent, pos, int(10 * size), 1.1, debris, null, 0.07 * size, size, _debris_mesh())
		scorch(parent, pos, size)
	# Earth thrown up by the blast.
	var dirt := _process_mat("dirt_plume", func(m: ParticleProcessMaterial) -> void:
		m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		m.emission_sphere_radius = 0.3
		m.direction = Vector3.UP
		m.spread = 22.0
		m.initial_velocity_min = 3.0
		m.initial_velocity_max = 6.5
		m.gravity = Vector3(0, -5.5, 0)
		m.damping_min = 0.5
		m.damping_max = 1.0
		m.angle_min = 0.0
		m.angle_max = 360.0
		m.scale_curve = _curve([Vector2(0, 0.5), Vector2(0.3, 1.2), Vector2(1, 1.8)])
		m.color_ramp = _gradient([Color(0.24, 0.19, 0.13, 0.0), Color(0.22, 0.17, 0.12, 0.85), Color(0.3, 0.26, 0.2, 0.45), Color(0.38, 0.34, 0.28, 0.0)]))
	_burst(parent, pos, int(9 * size) + 3, 1.7, dirt, _smoke_material(), 0.9 * size)
	var sparks := _process_mat("sparks", func(m: ParticleProcessMaterial) -> void:
		m.direction = Vector3.UP
		m.spread = 80.0
		m.initial_velocity_min = 4.0
		m.initial_velocity_max = 9.0
		m.gravity = Vector3(0, -9, 0)
		m.damping_min = 2.0
		m.damping_max = 3.0
		m.scale_min = 0.3
		m.scale_max = 0.7
		m.color_ramp = _gradient([Color(6, 4, 2, 1), Color(3, 1.2, 0.3, 1), Color(1, 0.2, 0.05, 0)]))
	_burst(parent, pos, int(10 * size) + 4, 0.6, sparks, _fire_material(), 0.12 * size)
	_flash(parent, pos + Vector3.UP * 0.6, Color(1.0, 0.6, 0.25), 3.0 * size, 3.5 * size, 0.35)


static func _flipbook_material() -> StandardMaterial3D:
	if not _cache.has("flipbook_mat"):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.billboard_keep_scale = true
		m.particles_anim_h_frames = 8
		m.particles_anim_v_frames = 8
		m.particles_anim_loop = false
		m.vertex_color_use_as_albedo = true
		m.albedo_texture = load(EXPLOSION_SHEET)
		# Slightly over 1 so the hottest parts of the fire catch the glow.
		m.albedo_color = Color(1.4, 1.3, 1.2)
		# Seen from above, a billboard always cuts into the ground; draw over the scene instead (usual RTS trick).
		m.no_depth_test = true
		m.render_priority = 1
		_cache["flipbook_mat"] = m
	return _cache["flipbook_mat"]


## Dark burn mark on the ground that fades after a while.
static func scorch(parent: Node3D, pos: Vector3, size := 1.0) -> void:
	if _scorch_count >= MAX_SCORCH:
		return
	_scorch_count += 1
	var d := Decal.new()
	d.size = Vector3(2.0 * size, 1.2, 2.0 * size)
	d.texture_albedo = _scorch_texture()
	d.modulate = Color(1, 1, 1, 0.9)
	d.upper_fade = 0.3
	d.lower_fade = 0.3
	parent.add_child(d)
	d.global_position = Vector3(pos.x, 0.0, pos.z)
	d.rotation.y = randf() * TAU
	var tw := d.create_tween()
	tw.tween_interval(60.0)
	tw.tween_property(d, "modulate:a", 0.0, 30.0)
	tw.tween_callback(func() -> void:
		_scorch_count -= 1
		d.queue_free())


## Continuous smoke column (damaged buildings, chimneys). Toggle with `emitting`.
static func smoke_emitter(parent: Node3D, local_pos: Vector3, scale := 1.0, dark := true) -> GPUParticles3D:
	var key := "smoke_column_dark" if dark else "smoke_column_light"
	var base := Color(0.12, 0.11, 0.1) if dark else Color(0.55, 0.55, 0.56)
	var pm := _process_mat(key, func(m: ParticleProcessMaterial) -> void:
		m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		m.emission_sphere_radius = 0.2
		m.direction = Vector3.UP
		m.spread = 12.0
		m.initial_velocity_min = 0.8
		m.initial_velocity_max = 1.4
		m.gravity = Vector3(0.45, 0.25, 0.15)
		m.angle_min = 0.0
		m.angle_max = 360.0
		m.angular_velocity_min = -20.0
		m.angular_velocity_max = 20.0
		m.scale_curve = _curve([Vector2(0, 0.35), Vector2(1, 2.4)])
		m.color_ramp = _gradient([Color(base, 0.0), Color(base, 0.7), Color(base.lightened(0.3), 0.35), Color(base.lightened(0.5), 0.0)]))
	var p := GPUParticles3D.new()
	p.amount = 24
	p.lifetime = 4.0
	p.process_material = pm
	p.draw_pass_1 = _quad(1.0 * scale, _smoke_material())
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-6, -1, -6), Vector3(12, 14, 12))
	p.position = local_pos
	parent.add_child(p)
	return p


## Small flickering fire, used on badly damaged buildings.
static func fire_emitter(parent: Node3D, local_pos: Vector3, scale := 1.0) -> GPUParticles3D:
	var pm := _process_mat("fire_column", func(m: ParticleProcessMaterial) -> void:
		m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		m.emission_box_extents = Vector3(0.5, 0.1, 0.5)
		m.direction = Vector3.UP
		m.spread = 10.0
		m.initial_velocity_min = 0.6
		m.initial_velocity_max = 1.2
		m.gravity = Vector3(0, 0.8, 0)
		m.angle_min = 0.0
		m.angle_max = 360.0
		m.scale_curve = _curve([Vector2(0, 1.0), Vector2(1, 0.2)])
		m.color_ramp = _gradient([Color(4, 2.6, 1.0, 0.0), Color(4, 2.2, 0.7, 0.9), Color(1.5, 0.4, 0.1, 0.5), Color(0.1, 0.05, 0.02, 0)]))
	var p := GPUParticles3D.new()
	p.amount = 20
	p.lifetime = 0.8
	p.process_material = pm
	p.draw_pass_1 = _quad(0.7 * scale, _fire_material())
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.position = local_pos
	parent.add_child(p)
	return p


static func ring(parent: Node3D, pos: Vector3, color: Color, radius := 1.0) -> void:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	var mi := Mats.add(parent, Mats.torus(0.9, 1.0), mat, Vector3.ZERO, Vector3.ZERO, false)
	mi.global_position = pos
	mi.scale = Vector3.ONE * radius * 0.4
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(mi, "scale", Vector3(radius, 1.0, radius), 0.45).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.45)
	tw.chain().tween_callback(mi.queue_free)


# --- Building blocks ---------------------------------------------------------

static func _burst(parent: Node3D, pos: Vector3, amount: int, lifetime: float, pm: ParticleProcessMaterial,
		mat: Material, quad_size: float, speed_scale := 1.0, mesh: Mesh = null) -> void:
	var p := GPUParticles3D.new()
	p.amount = maxi(1, amount)
	p.lifetime = lifetime
	p.one_shot = true
	p.explosiveness = 0.92
	p.process_material = pm
	if mesh != null:
		var scaled := mesh.duplicate() as BoxMesh
		scaled.size = Vector3.ONE * quad_size
		p.draw_pass_1 = scaled
	else:
		p.draw_pass_1 = _quad(quad_size, mat)
	# Bigger explosions throw particles further without needing a separate material.
	p.speed_scale = clampf(1.0 / sqrt(maxf(speed_scale, 0.3)), 0.6, 1.4)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-10, -2, -10), Vector3(20, 16, 20))
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	p.finished.connect(p.queue_free)


static func _flash(parent: Node3D, pos: Vector3, color: Color, energy: float, light_range: float, life: float) -> void:
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = energy
	light.omni_range = light_range
	parent.add_child(light)
	light.global_position = pos
	var lt := light.create_tween()
	lt.tween_property(light, "light_energy", 0.0, life)
	lt.tween_callback(light.queue_free)


static func _process_mat(key: String, configure: Callable) -> ParticleProcessMaterial:
	if not _cache.has(key):
		var pm := ParticleProcessMaterial.new()
		configure.call(pm)
		_cache[key] = pm
	return _cache[key]


static func _gradient(colors: Array) -> GradientTexture1D:
	var offsets := PackedFloat32Array()
	var cols := PackedColorArray()
	for i in colors.size():
		offsets.append(float(i) / (colors.size() - 1))
		cols.append(colors[i])
	var g := Gradient.new()
	g.offsets = offsets
	g.colors = cols
	var t := GradientTexture1D.new()
	t.gradient = g
	t.use_hdr = true
	return t


static func _curve(points: Array) -> CurveTexture:
	var c := Curve.new()
	c.max_value = 4.0
	for p: Vector2 in points:
		c.add_point(p)
	var t := CurveTexture.new()
	t.curve = c
	return t


static func _quad(size: float, mat: Material) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2.ONE * size
	q.material = mat
	return q


static func _fire_material() -> StandardMaterial3D:
	if not _cache.has("fire_mat"):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.vertex_color_use_as_albedo = true
		m.albedo_texture = _blob_texture("fire", 0.5)
		_cache["fire_mat"] = m
	return _cache["fire_mat"]


static func _smoke_material() -> StandardMaterial3D:
	if not _cache.has("smoke_mat"):
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.vertex_color_use_as_albedo = true
		m.albedo_texture = _blob_texture("smoke", 1.0)
		m.roughness = 1.0
		m.disable_receive_shadows = true
		_cache["smoke_mat"] = m
	return _cache["smoke_mat"]


static func _debris_mesh() -> BoxMesh:
	if not _cache.has("debris_mesh"):
		var b := BoxMesh.new()
		b.material = Mats.solid(Color(0.2, 0.15, 0.1), 0.0, 0.95)
		_cache["debris_mesh"] = b
	return _cache["debris_mesh"]


## Soft, slightly noisy round sprite (white, alpha falloff) for fire and smoke particles.
static func _blob_texture(key: String, noise_amount: float) -> ImageTexture:
	var cache_key := "blob_" + key
	if _cache.has(cache_key):
		return _cache[cache_key]
	var size := 64
	var noise := FastNoiseLite.new()
	noise.seed = hash(key)
	noise.frequency = 0.08
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var d := Vector2(x - size * 0.5 + 0.5, y - size * 0.5 + 0.5).length() / (size * 0.5)
			var falloff := clampf(1.0 - d, 0.0, 1.0)
			falloff = falloff * falloff * (3.0 - 2.0 * falloff)
			var n := 1.0 - noise_amount * 0.5 + noise.get_noise_2d(x, y) * noise_amount * 0.5
			img.set_pixel(x, y, Color(1, 1, 1, clampf(falloff * n, 0.0, 1.0)))
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_cache[cache_key] = tex
	return tex


## Shell crater: dark scorched pit inside a ring of thrown-up soil.
static func _scorch_texture() -> ImageTexture:
	if _cache.has("scorch"):
		return _cache["scorch"]
	var size := 128
	var noise := FastNoiseLite.new()
	noise.seed = 99
	noise.frequency = 0.06
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var pit := Color(0.04, 0.035, 0.03)
	var soil := Color(0.27, 0.21, 0.15)
	for y in size:
		for x in size:
			var n := noise.get_noise_2d(x, y) * 0.5 + 0.5
			var d := Vector2(x - size * 0.5, y - size * 0.5).length() / (size * 0.5) * (0.85 + n * 0.3)
			var ring := clampf(1.0 - absf(d - 0.62) / 0.22, 0.0, 1.0)
			var col := pit.lerp(soil, smoothstep(0.35, 0.62, d))
			var a := clampf((1.0 - smoothstep(0.75, 0.95, d)) * (0.75 + n * 0.25), 0.0, 0.95)
			col = col.lerp(soil.lightened(0.15), ring * 0.4)
			img.set_pixel(x, y, Color(col.r, col.g, col.b, a))
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_cache["scorch"] = tex
	return tex


static func _hdr_unshaded(color: Color) -> StandardMaterial3D:
	var key := "hdr:" + str(color)
	if not _cache.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(minf(color.r, 1.0), minf(color.g, 1.0), minf(color.b, 1.0))
		m.emission_enabled = true
		m.emission = Color(minf(color.r, 1.0), minf(color.g, 1.0), minf(color.b, 1.0))
		m.emission_energy_multiplier = maxf(color.r, maxf(color.g, color.b)) * 2.0
		_cache[key] = m
	return _cache[key]
