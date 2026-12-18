class_name WorldView
extends Node2D
## Shared isometric projection and overlay layers. First Light renders a real-time
## 3D world beneath them. Classic mode and other missions use the baked map.
##
## Layers, back to front: ground (map render), decals (scorch marks), markers (build cells, orders),
## shadows (air units' shadows), units (y-sorted buildings, turrets, tanks, wrecks), air (y-sorted UFOs
## and jets), fx (explosions, smoke, tracers).

const GRADE := "res://shaders/grit_grade.gdshader"
## Overall light level before dynamic lights; dusk-like so flashes and fires read.
const AMBIENT := Color(0.82, 0.8, 0.78)
const TREE_PPM := 40.0
const FALL_FRAMES := 16


class SceneryTree extends Sprite2D:
	var shade: Sprite2D
	var canopy_shadow: Sprite2D

	func set_burn(amount: float) -> void:
		set_instance_shader_parameter("burn", amount)


static var current: WorldView

var game: Game
const RiverWorld = preload("res://scripts/view/river_world.gd")
var river: RiverWorld
var camera: IsoCamera
var ground: Sprite2D
var decals: Node2D
var tracks: Node2D
var _prints: TrackBatch
var markers: Node2D
var shadows: Node2D
var units: Node2D
var air: Node2D
var fx: Node2D
var soft: Texture2D
var smoke_puff: Texture2D
var smoke_roll: Texture2D
var streak_profile: Texture2D
var tank_finish := ShaderMaterial.new()
var building_damage := ShaderMaterial.new()
var foundation_shadow := ShaderMaterial.new()
var tank_flash := ShaderMaterial.new()
var flame_stream := ShaderMaterial.new()
var explosion_finish := ShaderMaterial.new()
var blast_front := ShaderMaterial.new()
var open_flame := ShaderMaterial.new()
var ground_fire := ShaderMaterial.new()
var _ruins: Texture2D
var _cottages: Dictionary[Vector2, Sprite2D] = {}
var _trees: Dictionary[Vector2i, SceneryTree] = {}
var _fallen: Dictionary[Vector2i, bool] = {}
var _scorch_material := ShaderMaterial.new()


func setup(p_game: Game, level_name: String) -> void:
	game = p_game
	current = self
	soft = _soft_texture()
	smoke_puff = _smoke_texture()
	smoke_roll = _smoke_roll_texture()
	open_flame.shader = preload("res://shaders/open_flame.gdshader")
	ground_fire.shader = preload("res://shaders/ground_fire.gdshader")
	explosion_finish.shader = preload("res://shaders/explosion.gdshader")
	blast_front.shader = preload("res://shaders/blast_front.gdshader")
	explosion_finish.set_shader_parameter("billow", smoke_puff)
	streak_profile = _streak_texture()
	tank_finish.shader = load("res://shaders/tank_finish.gdshader")
	tank_finish.set_shader_parameter("patina", load("res://assets/textures/rusty_metal_02/rusty_metal_02_diff_1k.jpg"))
	building_damage.shader = preload("res://shaders/building_damage.gdshader")
	building_damage.set_shader_parameter("patina", tank_finish.get_shader_parameter("patina"))
	tank_flash.shader = load("res://shaders/tank_flash.gdshader")
	ground = Sprite2D.new()
	var meta_path := "res://assets/sprites/%s.json" % level_name
	if level_name == "level_01" and not OS.get_cmdline_user_args().has("--classic"):
		river = RiverWorld.new()
		flame_stream.shader = preload("res://shaders/flame_stream.gdshader")
		game.world.add_child(river)
		river.setup(game)
	elif FileAccess.file_exists(meta_path):
		var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(meta_path))
		var base := "res://assets/sprites/%s" % level_name
		ground.texture = CanvasTexture.new()
		ground.texture.diffuse_texture = load(base + (".jpg" if ResourceLoader.exists(base + ".jpg") else ".png"))
		for n: String in [base + "_n.jpg", base + "_n.png"]:
			if ResourceLoader.exists(n):
				ground.texture.normal_texture = load(n)
				break
		ground.centered = false
		var origin: Array = meta.origin
		ground.offset = -Vector2(float(origin[0]), float(origin[1]))
		ground.scale = Vector2.ONE * Iso.PPM / float(meta.ppm)
		if level_name == "level_01":
			_add_countryside(base)
	else:
		push_warning("No map render for %s; run tools/blender/level_map.py" % level_name)
	add_child(ground)
	tracks = _layer(0)
	decals = _layer(0)
	if river:
		tracks.reparent(river.ground_marks,false)
		decals.reparent(river.ground_marks,false)
	if level_name == "level_01" and _ruins:
		_add_trees("res://assets/sprites/level_01_damage.json")
	markers = _layer(1)
	shadows = _layer(2)
	units = _layer(3, true)
	air = _layer(20, true)
	fx = _layer(30)
	# Fire, smoke and debris carry their own light; scene lights don't shade them.
	fx.child_entered_tree.connect(func(n: Node) -> void:
		if n is CanvasItem:
			(n as CanvasItem).light_mask = 0)
	var ambient := CanvasModulate.new()
	var daylight := level_name == "level_01"
	ambient.color = Color(1.0, 0.985, 0.95) if daylight else AMBIENT
	add_child(ambient)
	_add_grade(daylight)
	camera = IsoCamera.new()
	add_child(camera)
	var w := float(game.map_size.x) * Defs.TILE
	var d := float(game.map_size.y) * Defs.TILE
	camera.bounds = Rect2(Iso.to_screen(Vector2(0, d)).x, 0.0, Iso.to_screen(Vector2(w, 0)).x - Iso.to_screen(Vector2(0, d)).x,
		Iso.to_screen(Vector2(w, d)).y)


func _add_countryside(base: String) -> void:
	foundation_shadow.shader = preload("res://shaders/foundation_shadow.gdshader")
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/countryside.gdshader")
	mat.set_shader_parameter("grass", load("res://assets/textures/grass_ground/grass_ground_diff_1k.jpg"))
	mat.set_shader_parameter("soil", load("res://assets/textures/dirt_aerial_02/dirt_aerial_02_diff_1k.jpg"))
	mat.set_shader_parameter("grass_relief", preload("res://assets/textures/grass_ground/grass_ground_nor_1k.jpg"))
	mat.set_shader_parameter("soil_relief", preload("res://assets/textures/dirt_aerial_02/dirt_aerial_02_nor_1k.jpg"))
	mat.set_shader_parameter("pixels_per_metre", Iso.PPM)
	mat.set_shader_parameter("terrain_origin", -ground.offset * ground.scale)
	mat.set_shader_parameter("terrain_size", ground.texture.get_size() * ground.scale)
	mat.set_shader_parameter("terrain_normals", (ground.texture as CanvasTexture).normal_texture)
	ground.material = mat
	ground.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	var atlas: Texture2D = load(base + "_cottages.jpg")
	_ruins = load(base + "_damage.jpg")
	var layout: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(base + "_cottages.json"))
	var size := int(layout.size)
	var columns := atlas.get_width() / size
	var detail := mat.duplicate() as ShaderMaterial
	detail.set_shader_parameter("columns", columns)
	for i in layout.centres.size():
		var centre: Array = layout.centres[i]
		var tile := Sprite2D.new()
		tile.texture = atlas
		tile.material = detail
		tile.region_enabled = true
		tile.region_rect = Rect2((i % columns) * size, (i / columns) * size, size, size)
		tile.position = Iso.to_screen(Vector2(centre[0], centre[1]), layout.height) / ground.scale
		tile.scale = Vector2.ONE * Iso.PPM / float(layout.ppm) / ground.scale
		ground.add_child(tile)
		_cottages[Vector2(centre[0], centre[1])] = tile


## Keep the canopy behind playable units and sort overlapping trees at their roots.
func _add_trees(layout_path: String) -> void:
	var layout: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(layout_path))
	var sheet: Texture2D = load("res://assets/sprites/first_light_trees.png")
	var brush: Texture2D = load("res://assets/sprites/first_light_undergrowth.png")
	_scorch_material.shader = load("res://shaders/scorched_canopy.gdshader")
	var floor_cover := _layer(0)
	var shade := _layer(0)
	var grove := _layer(0, true)
	for entry: Array in layout.trees:
		var base := Vector2(entry[0], entry[1])
		var key := Defs.world_to_cell(Vector3(base.x, 0, base.y))
		var tree := SceneryTree.new()
		tree.texture = sheet
		tree.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		tree.hframes = FALL_FRAMES
		tree.vframes = 6
		tree.frame = (hash(key) % 3) * 2 * FALL_FRAMES
		tree.position = Iso.to_screen(base)
		tree.scale = Vector2.ONE * float(entry[2]) * Iso.PPM / TREE_PPM
		tree.offset = Vector2(56, -56)
		grove.add_child(tree)
		_trees[key] = tree
		# Keep the low growth at the root when the canopy falls. Vary its
		# orientation independently of the species without touching the game RNG.
		var variation := hash(Vector2i(key.y, -key.x))
		var shrub := Sprite2D.new()
		shrub.texture = brush
		shrub.texture_filter = tree.texture_filter
		shrub.hframes = 4
		shrub.vframes = 2
		shrub.frame = variation % 8
		shrub.flip_h = (variation & 8) != 0
		shrub.scale = Vector2.ONE * Iso.SPRITE_SCALE * clampf(float(entry[2]), 0.74, 1.03)
		shrub.position = tree.position
		shrub.modulate = Color(0.78, 0.77, 0.72)
		floor_cover.add_child(shrub)
		var shadow := Sprite2D.new()
		shadow.texture = smoke_puff
		shadow.position = tree.position + Vector2(5, 0) * tree.scale.x
		shadow.scale = Vector2(1.65, 0.85) * tree.scale.x
		shadow.modulate = Color(0.035, 0.027, 0.017, 0.61)
		shade.add_child(shadow)
		tree.shade = shadow
		# Project the standing frame about its root, away from the morning sun.
		var canopy := Sprite2D.new()
		canopy.texture = sheet
		canopy.texture_filter = tree.texture_filter
		canopy.hframes = tree.hframes
		canopy.vframes = tree.vframes
		canopy.frame = tree.frame
		canopy.offset = tree.offset
		canopy.transform = Transform2D(Vector2(0.77, 0.28) * tree.scale.x,
			Vector2(-0.68, 0.23) * tree.scale.y, tree.position)
		canopy.modulate = Color(0.045, 0.06, 0.08, 0.39)
		shade.add_child(canopy)
		tree.canopy_shadow = canopy


func _fall_tree(key: Vector2i, at: Vector2) -> void:
	var tree := _trees[key]
	_fallen[key] = true
	var left := tree.position.x < at.x
	if left:
		tree.frame += FALL_FRAMES
		tree.offset.x = -56
	var origin := tree.frame
	var style := floori(float(origin) / (2 * FALL_FRAMES))
	var angle := deg_to_rad([-19.0, 0.0, 8.0][style])
	var offset := Vector2(cos(angle), -sin(angle) * sin(Iso.ELEVATION)) * (-80 if left else 80)
	var landing := tree.position + offset * tree.scale.x
	var shadow := tree.shade
	tree.material = _scorch_material
	var fall := tree.create_tween()
	fall.tween_interval(float(hash(key) % 8) * 0.015)
	fall.tween_property(tree, "frame", origin + 12, 0.72)
	fall.parallel().tween_method(tree.set_burn, 0.0, 1.0, 0.68)
	fall.parallel().tween_property(tree.canopy_shadow, "modulate:a", 0.0, 0.55)
	fall.parallel().tween_property(shadow, "position", tree.position.lerp(landing, 0.69), 0.72).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	fall.parallel().tween_property(shadow, "rotation", -angle * 0.5, 0.72)
	fall.parallel().tween_property(shadow, "scale", Vector2(2.65, 0.68) * tree.scale.x, 0.72)
	fall.tween_callback(tree.canopy_shadow.queue_free)
	fall.tween_callback(Fx.tree_landing.bind(landing))
	fall.tween_property(tree, "frame", origin + FALL_FRAMES - 1, 0.21)


## Return true when scenery would obscure the crater. The level grid stays intact.
func disturb_scenery(pos: Vector3, radius: float, heavy: bool) -> bool:
	if river:
		return river.disturb(pos, radius, heavy)
	if not _ruins:
		return false
	var point := Vector2(pos.x, pos.z)
	for centre: Vector2 in _cottages:
		var edge := ((point - centre).abs() - Vector2(2, 1)).max(Vector2.ZERO)
		if edge.length() > radius:
			continue
		var tile := _cottages[centre]
		if heavy and tile.texture != _ruins:
			tile.texture = _ruins
			Fx.roof_dust(Iso.to_screen(centre, 1.25))
	var cell := Defs.world_to_cell(pos)
	var obstructed := game.terrain_at(cell) == "#" or _trees.has(cell)
	var reach := ceili((radius + 1.27) / Defs.TILE)
	for x in range(cell.x - reach, cell.x + reach + 1):
		for y in range(cell.y - reach, cell.y + reach + 1):
			var key := Vector2i(x, y)
			if not _trees.has(key) or _fallen.has(key):
				continue
			var base := (Vector2(key) + Vector2(0.5, 0.5)) * Defs.TILE
			var scale_factor := _trees[key].scale.x * TREE_PPM / Iso.PPM
			if point.distance_to(base) > radius + scale_factor:
				continue
			var crown := Iso.to_screen(base, 2.24 * scale_factor)
			Fx.scatter_leaves(crown)
			if heavy:
				_fall_tree(key, Iso.to_screen(point))
	return obstructed


## Vehicles share one drawing batch per second. Finished batches only fade, never redraw.
class TrackBatch extends Node2D:
	var ruts := PackedVector2Array()
	var treads := PackedVector2Array()
	var ridges := PackedVector2Array()
	var in_soil := false

	func _draw() -> void:
		if in_soil:
			if not ruts.is_empty():
				draw_multiline(ruts,Color(0.22,0.14,0.067,0.18),11.0,true)
				draw_multiline(ruts,Color(0.15,0.095,0.052,0.24),6.0,true)
			if not ridges.is_empty():
				draw_multiline(ridges,Color(0.77,0.57,0.31,0.25),2.1,true)
			if not treads.is_empty():
				draw_multiline(treads,Color(0.105,0.067,0.03,0.51),2.8,true)
			return
		if not ruts.is_empty():
			draw_multiline(ruts, Color(0.2, 0.13, 0.06, 0.075), 11.0, true)
			draw_multiline(ruts, Color(0.13, 0.082, 0.04, 0.13), 5.0, true)
		if not treads.is_empty():
			draw_multiline(treads, Color(0.09, 0.06, 0.03, 0.16), 3.0, true)


func print_tracks(start: Vector2, finish: Vector2, heading: Vector2, tracked: bool, width_scale := 1.0, previous := Vector2.ZERO) -> void:
	if _prints == null:
		_prints = TrackBatch.new()
		_prints.in_soil = river != null
		tracks.add_child(_prints)
		var fade := _prints.create_tween()
		fade.tween_interval(1.0)
		fade.tween_callback(func() -> void: _prints = null)
		fade.tween_interval(19.0)
		fade.tween_property(_prints, "modulate:a", 0.0, 12.0)
		fade.tween_callback(_prints.queue_free)
	var side := Iso.to_screen(heading.orthogonal()) * width_scale
	var last_side := side if previous == Vector2.ZERO else Iso.to_screen(previous.orthogonal()) * width_scale
	var advance := Iso.to_screen(heading)*width_scale
	for sign_x in [-1.0, 1.0]:
		var offset := side * ((0.595 if river else 0.55) * float(sign_x))
		_prints.ruts.append(start + last_side * ((0.595 if river else 0.55) * float(sign_x)))
		_prints.ruts.append(finish + offset)
		var grain := sin((finish.x + offset.x) * 0.39 + finish.y * 0.61)
		if river:
			var centre := finish + offset + side * (0.023 * grain)
			var crossbar := side * (0.135 if tracked else 0.109)
			if tracked:
				_prints.treads.append(centre - crossbar)
				_prints.treads.append(centre + crossbar)
			else:
				for edge in [centre - crossbar, centre + crossbar]:
					_prints.treads.append(edge)
					_prints.treads.append(centre + advance*0.066)
			if grain > -0.71:
				var lip := centre - advance*0.055
				_prints.ridges.append(lip - crossbar*0.87)
				_prints.ridges.append(lip + crossbar*0.87)
		elif tracked and grain > -0.88:
			_prints.treads.append(finish + offset - side * (0.095 + grain * 0.035))
			_prints.treads.append(finish + offset + side * (0.095 - grain * 0.035))
	_prints.queue_redraw()


func _layer(z: int, y_sort := false) -> Node2D:
	var n := Node2D.new()
	n.z_index = z
	n.y_sort_enabled = y_sort
	add_child(n)
	return n


func _add_grade(daylight: bool) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load(GRADE)
	if daylight:
		mat.set_shader_parameter("grain", 0.0)
		mat.set_shader_parameter("vignette", 0.19)
		mat.set_shader_parameter("saturation", 0.88)
		mat.set_shader_parameter("contrast", 1.055)
		mat.set_shader_parameter("highlight_tint", Vector3(1.045, 1.02, 0.98))
		mat.set_shader_parameter("shadow_tint", Vector3(0.91, 1.0, 1.115))
	rect.material = mat
	layer.add_child(rect)


## World point (metres, y up) to canvas pixels.
static func to_screen(p: Vector3) -> Vector2:
	return Iso.to_screen(Vector2(p.x, p.z), p.y)


## Viewport (mouse) position to the ground point under it.
## On high ground the terrain is drawn raised, so the point is refined a few times against the height.
func ground_point(viewport_pos: Vector2) -> Vector3:
	var canvas := get_viewport().get_canvas_transform().affine_inverse() * viewport_pos
	var g := Iso.to_ground(canvas)
	var p := Vector3(g.x, 0.0, g.y)
	for i in 3:
		var h := game.height_at(p)
		g = Iso.to_ground(canvas + Vector2(0, h * Iso.PPM * cos(Iso.ELEVATION)))
		p = Vector3(g.x, h, g.y)
	return p


## A world point dropped onto the terrain surface.
static func on_ground(p: Vector3) -> Vector3:
	return Vector3(p.x, current.game.height_at(p) if current != null else 0.0, p.z)


## World point to viewport pixels (for the HUD and picking).
func to_viewport(p: Vector3) -> Vector2:
	return get_viewport().get_canvas_transform() * to_screen(p)


func look_at_world(p: Vector3) -> void:
	camera.position = to_screen(p)


var _selection_marker: Node2D


func _process(_delta: float) -> void:
	if _selection_marker == null:
		_selection_marker = Node2D.new()
		_selection_marker.draw.connect(_draw_selection)
		markers.add_child(_selection_marker)
	_selection_marker.queue_redraw()


## Outline of the selected building, in its owner's colour if it isn't yours, and for your factory a line
## to its rally flag.
func _draw_selection() -> void:
	var b := game.selected_building
	if not is_instance_valid(b):
		return
	var col := Color(0.45, 1.0, 0.6, 0.9) if b.team == Team.PLAYER else Color(Team.color(b.team), 0.9)
	var r := b.footprint_rect().grow(0.15)
	var pts := PackedVector2Array()
	for corner: Vector2 in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), r.position]:
		pts.append(Iso.to_screen(corner, b.global_position.y))
	_selection_marker.draw_polyline(pts, col, 2.0, true)
	if b.kind != "factory" or b.team != Team.PLAYER:
		return
	var from := to_screen(on_ground(Defs.cell_to_world(b.exit_cell())))
	var to := to_screen(on_ground(b.rally_point()))
	_selection_marker.draw_dashed_line(from, to, Color(col, 0.7), 2.0, 10.0)
	Fx.draw_ground_ring(_selection_marker, to, 0.6, col)
	# Flag: pole and pennant in the team colour.
	var top := to + Vector2(0, -48)
	_selection_marker.draw_line(to, top, Color(0.85, 0.85, 0.8), 2.0)
	_selection_marker.draw_colored_polygon(PackedVector2Array([top, top + Vector2(22, 7), top + Vector2(0, 14)]), Team.color(b.team))


var _build_cells: Array = []
var _ghost := Vector2i(-1, -1)
var _ghost_ok := false
var _build_overlay: Node2D


## Cells highlighted as valid turret spots while placing a turret.
func set_build_cells(cells: Array) -> void:
	_build_cells = cells
	_overlay().queue_redraw()


## The cell under the cursor in build mode (-1, -1 hides it).
func set_ghost(c: Vector2i, ok: bool) -> void:
	if c == _ghost and ok == _ghost_ok:
		return
	_ghost = c
	_ghost_ok = ok
	_overlay().queue_redraw()


func _overlay() -> Node2D:
	if _build_overlay == null:
		_build_overlay = Node2D.new()
		_build_overlay.draw.connect(_draw_build_overlay)
		markers.add_child(_build_overlay)
	return _build_overlay


func _draw_build_overlay() -> void:
	for c: Vector2i in _build_cells:
		_draw_cell(c, 0.8, Color(0.3, 0.85, 1.0, 0.22), Color(0.4, 0.9, 1.0, 0.7))
	if _ghost.x >= 0:
		var col := Color(0.35, 1.0, 0.5) if _ghost_ok else Color(1.0, 0.3, 0.25)
		_draw_cell(_ghost, 0.95, Color(col, 0.35), col)


func _draw_cell(c: Vector2i, size: float, fill: Color, edge: Color) -> void:
	var centre := (Vector2(c) + Vector2(0.5, 0.5)) * Defs.TILE
	var h := Defs.TILE * size * 0.5
	var pts := PackedVector2Array()
	for corner: Vector2 in [Vector2(-h, -h), Vector2(h, -h), Vector2(h, h), Vector2(-h, h)]:
		var p := centre + corner
		pts.append(Iso.to_screen(p, game.height_at(Vector3(p.x, 0.0, p.y))))
	_build_overlay.draw_colored_polygon(pts, fill)
	pts.append(pts[0])
	_build_overlay.draw_polyline(pts, edge, 1.5, true)


## A Line2D with only two points needs the rounded tip painted into the texture.
func _streak_texture() -> Texture2D:
	var img := Image.create(128, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 128:
			var r := Vector2(maxf(x - 114, 0) / 13.0, (y - 15.5) / 15.5).length()
			var core := 1.0 - smoothstep(0.13, 0.34, r)
			var tint := Color(1, 0.48, 0.08).lerp(Color.WHITE, core)
			tint.a = maxf(core, 0.58 * (1.0 - smoothstep(0, 1, r)))
			img.set_pixel(x, y, tint)
	return ImageTexture.create_from_image(img)


## One shared, irregular density mask. Rotate it per particle without touching the simulation RNG.
## Project one turbulent volume at startup. The denser part of the roll
## shades the underside, while the thin outer wisps catch the light.
func _smoke_roll_texture() -> Texture2D:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.054
	noise.fractal_octaves = 4
	var img := Image.create(96, 96, false, Image.FORMAT_RGBA8)
	for y in 96:
		for x in 96:
			var uv := (Vector2(x, y) - Vector2(47.5, 47.5)) / 47.5
			var r2 := uv.length_squared()
			if r2 >= 1.0:
				continue
			var depth := 0.0
			for slice in 16:
				var z := (slice - 7.5) / 8.0
				var shape := 0.63 - r2 - z * z
				var swirl := noise.get_noise_3d(x, y, z * 47.5)
				depth += smoothstep(-0.12, 0.22, shape + swirl * 0.92)
			var alpha := (1.0 - exp(-depth * 0.18)) * (1.0 - smoothstep(0.60, 1.0, r2))
			var shade := clampf(0.85 - uv.y * 0.36 - uv.x * 0.17 - depth * 0.032, 0.22, 1.0)
			img.set_pixel(x, y, Color(shade, shade, shade, alpha))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _smoke_texture() -> Texture2D:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.058
	noise.fractal_octaves = 4
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var radius := Vector2(x - 31.5, y - 31.5).length() / 31.5
			var grain := noise.get_noise_2d(x, y)
			var density := (1.0 - smoothstep(0.08, 1.0, radius - grain * 0.32))
			density *= (1.0 - smoothstep(0.8, 1.0, radius)) * (0.74 + grain * 0.5)
			img.set_pixel(x, y, Color(1, 1, 1, density))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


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
