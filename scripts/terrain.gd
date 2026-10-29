class_name Terrain
extends Node3D
## Visual side of the map: textured ground with riverbanks and worn roads, water, bridges, rocks and scenery.
## Game logic (walkability, pathing) stays in Game; this only reads the level and the placed buildings.

const MASK_RES := 4
const MARGIN := 40.0

## Rock models and the scale that makes each roughly fill one 2 m cell.
const ROCKS := {
	"boulder_01": 1.15,
	"namaqualand_boulder_02": 0.8,
	"namaqualand_boulder_05": 1.45,
	"rock_07": 6.5,
	"rock_09": 13.0,
}

var game: Game
var _fields: Array[Rect2i] = []
var _rows: Array
var _mask: Image
var _rng := RandomNumberGenerator.new()


func build(p_game: Game) -> void:
	game = p_game
	_rows = game.level.map
	_rng.seed = 1234
	_build_mask()
	_build_ground()
	_build_water()
	for y in game.map_size.y:
		for x in game.map_size.x:
			var c := Vector2i(x, y)
			match _char(c):
				"#":
					_add_rock(c)
				"=":
					_add_bridge(c)
	_scatter_scenery()
	_plant_hedges()
	_scatter_grass()


func _char(c: Vector2i) -> String:
	if not game.in_bounds(c):
		return ""
	var row: String = _rows[c.y]
	return row[c.x]


# --- Mask ------------------------------------------------------------------

func _build_mask() -> void:
	var size := game.map_size * MASK_RES
	_mask = Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	_mask.fill(Color(0, 0, 0, 1))
	for y in game.map_size.y:
		for x in game.map_size.x:
			var ch := _char(Vector2i(x, y))
			if ch == "~" or ch == "=":
				_paint(Vector2i(x, y), 0, 1.0)
	# Worn ground around buildings, and dirt roads connecting them (a minimum spanning tree).
	for b in game.buildings:
		for c in game.cells_around(b):
			_paint(c, 2, 0.55)
		for x in b.size.x:
			for y in b.size.y:
				_paint(b.cell + Vector2i(x, y), 2, 1.0)
	_paint_roads()
	_plan_fields()
	for i in 4:
		_blur()


func _paint(c: Vector2i, channel: int, value: float) -> void:
	if not game.in_bounds(c):
		return
	for py in MASK_RES:
		for px in MASK_RES:
			var p := c * MASK_RES + Vector2i(px, py)
			var col := _mask.get_pixelv(p)
			col[channel] = maxf(col[channel], value)
			_mask.set_pixelv(p, col)


func _paint_roads() -> void:
	var nodes: Array[Vector2i] = []
	for b in game.buildings:
		nodes.append(game.nearest_free_cell(b.exit_cell() if b.kind == "factory" else b.cell + b.size / 2))
	var connected: Array[int] = [0]
	while connected.size() < nodes.size():
		var best_a := -1
		var best_b := -1
		var best_d := INF
		for a in connected:
			for bi in nodes.size():
				if connected.has(bi):
					continue
				var d := Vector2(nodes[a]).distance_to(Vector2(nodes[bi]))
				if d < best_d:
					best_d = d
					best_a = a
					best_b = bi
		connected.append(best_b)
		var path: Array[Vector2i] = game.astar.get_id_path(nodes[best_a], nodes[best_b], true)
		for c in path:
			_paint(c, 2, 0.85)


func _blur() -> void:
	var w := _mask.get_width()
	var h := _mask.get_height()
	var src := _mask.duplicate() as Image
	for y in h:
		for x in w:
			var acc := Color(0, 0, 0, 0)
			var n := 0
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var sx := x + dx
					var sy := y + dy
					if sx >= 0 and sy >= 0 and sx < w and sy < h:
						acc += src.get_pixel(sx, sy)
						n += 1
			var col := acc / n
			col.a = 1.0
			_mask.set_pixel(x, y, col)


# --- Ground & water --------------------------------------------------------

func _build_ground() -> void:
	var map_world := Vector2(game.map_size) * Defs.TILE
	var plane := PlaneMesh.new()
	plane.size = map_world + Vector2.ONE * MARGIN * 2.0
	plane.subdivide_width = int(plane.size.x * 2.0)
	plane.subdivide_depth = int(plane.size.y * 2.0)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/terrain.gdshader")
	mat.set_shader_parameter("mask_tex", ImageTexture.create_from_image(_mask))
	mat.set_shader_parameter("map_size_world", map_world)
	mat.set_shader_parameter("noise_tex", _noise_texture(512, 0.01, false))
	for pair: Array in [["grass", "leafy_grass"], ["mud", "muddy_tracks"], ["wet", "mud_forest"], ["field", "farm_furrows"]]:
		mat.set_shader_parameter(pair[0] + "_diff", Assets.texture(pair[1], "diff"))
		mat.set_shader_parameter(pair[0] + "_nor", Assets.texture(pair[1], "nor"))
		mat.set_shader_parameter(pair[0] + "_arm", Assets.texture(pair[1], "arm"))
	mat.set_shader_parameter("grass2_diff", Assets.texture("grass_ground", "diff"))
	var ground := Mats.add(self, plane, mat, Vector3(map_world.x * 0.5, 0.0, map_world.y * 0.5))
	ground.name = "Ground"
	# The plane is displaced in the shader; give it generous bounds so it never gets culled.
	ground.extra_cull_margin = 4.0


func _build_water() -> void:
	var map_world := Vector2(game.map_size) * Defs.TILE
	var plane := PlaneMesh.new()
	plane.size = map_world
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/water.gdshader")
	mat.set_shader_parameter("normal_a", _noise_texture(256, 0.04, true))
	mat.set_shader_parameter("normal_b", _noise_texture(256, 0.025, true))
	var water := Mats.add(self, plane, mat, Vector3(map_world.x * 0.5, -0.35, map_world.y * 0.5), Vector3.ZERO, false)
	water.name = "Water"


func _noise_texture(size: int, frequency: float, as_normal: bool) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.seed = _rng.randi()
	noise.frequency = frequency
	noise.fractal_octaves = 4
	var tex := NoiseTexture2D.new()
	tex.width = size
	tex.height = size
	tex.seamless = true
	tex.noise = noise
	tex.generate_mipmaps = true
	if as_normal:
		tex.as_normal_map = true
		tex.bump_strength = 6.0
	return tex


# --- Structures & scenery --------------------------------------------------

func _add_rock(c: Vector2i) -> void:
	var ids := ROCKS.keys()
	var id: String = ids[_rng.randi() % ids.size()]
	var base := Defs.cell_to_world(c) + Vector3(_rng.randf_range(-0.3, 0.3), -0.12, _rng.randf_range(-0.3, 0.3))
	Assets.place(self, id, base, float(ROCKS[id]) * _rng.randf_range(0.85, 1.25), _rng.randf() * 360.0)
	if _rng.randf() < 0.5:
		var off := Vector3(_rng.randf_range(-0.8, 0.8), -0.05, _rng.randf_range(-0.8, 0.8))
		Assets.place(self, "rock_09", Defs.cell_to_world(c) + off, _rng.randf_range(4.0, 7.0), _rng.randf() * 360.0)


func _add_bridge(c: Vector2i) -> void:
	var p := Defs.cell_to_world(c)
	var deck := Assets.pbr("concrete_floor_worn_001", 0.6, Color(0.62, 0.6, 0.57))
	Mats.add(self, Mats.box(Vector3(Defs.TILE, 0.3, Defs.TILE)), deck, p + Vector3(0, -0.1, 0))
	# Concrete barriers on the open sides, pillars down into the water.
	for dz: int in [-1, 1]:
		if _char(c + Vector2i(0, dz)) != "=":
			for i in 2:
				var x := (i - 0.5) * Defs.TILE * 0.5
				Assets.place(self, "concrete_road_barrier", p + Vector3(x, 0.05, dz * 0.82), 0.62)
			Mats.add(self, Mats.cylinder(0.22, 0.26, 1.2), deck, p + Vector3(0, -0.8, dz * 0.6))


func _scatter_scenery() -> void:
	var near_building := {}
	for b in game.buildings:
		for c in game.cells_around(b):
			near_building[c] = true
	var placed := 0
	var tries := 0
	while placed < 80 and tries < 2000:
		tries += 1
		var c := Vector2i(_rng.randi_range(0, game.map_size.x - 1), _rng.randi_range(0, game.map_size.y - 1))
		if _char(c) != "." or near_building.has(c) or not game.is_walkable(c):
			continue
		var m := _mask.get_pixel(c.x * MASK_RES + 2, c.y * MASK_RES + 2)
		if m.b > 0.35 or m.r > 0.05:
			continue
		var pos := Defs.cell_to_world(c) + Vector3(_rng.randf_range(-0.8, 0.8), 0.0, _rng.randf_range(-0.8, 0.8))
		var roll := _rng.randf()
		if roll < 0.45:
			Assets.place(self, "shrub_02", pos, _rng.randf_range(0.22, 0.38), _rng.randf() * 360.0)
		elif roll < 0.8:
			Assets.place(self, "shrub_04", pos, _rng.randf_range(1.2, 2.0), _rng.randf() * 360.0)
		elif roll < 0.88:
			Assets.place(self, "dead_tree_trunk", pos, _rng.randf_range(0.45, 0.7), _rng.randf() * 360.0)
		else:
			Assets.place(self, "rock_09", pos, _rng.randf_range(2.0, 4.0), _rng.randf() * 360.0)
		placed += 1


# --- Fields, hedgerows, grass ------------------------------------------------

## Ploughed fields in open ground, mirrored for both sides of the map.
func _plan_fields() -> void:
	var near_building := {}
	for b in game.buildings:
		for c in game.cells_around(b):
			near_building[c] = true
		for x in b.size.x:
			for y in b.size.y:
				near_building[b.cell + Vector2i(x, y)] = true
	var half := game.map_size.x / 2
	for attempt in 800:
		if _fields.size() >= 6:
			break
		var size := Vector2i(_rng.randi_range(3, 6), _rng.randi_range(3, 4))
		var pos := Vector2i(_rng.randi_range(1, half - size.x - 2), _rng.randi_range(1, game.map_size.y - size.y - 1))
		var rect := Rect2i(pos, size)
		var mirror := Rect2i(game.map_size - pos - size, size)
		if _field_ok(rect, near_building) and _field_ok(mirror, near_building):
			_fields.append(rect)
			_fields.append(mirror)
	for r in _fields:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				_paint(Vector2i(x, y), 1, 1.0)


func _field_ok(rect: Rect2i, near_building: Dictionary) -> bool:
	for other in _fields:
		if other.grow(1).intersects(rect):
			return false
	for y in range(rect.position.y - 1, rect.end.y + 1):
		for x in range(rect.position.x - 1, rect.end.x + 1):
			var c := Vector2i(x, y)
			if _char(c) != "." or near_building.has(c) or not game.is_walkable(c):
				return false
	return true


## Hedgerows (bocage) around each field, with a gap for a gate and openings where roads pass.
## Dense rows of lumpy foliage blobs, drawn as one MultiMesh.
func _plant_hedges() -> void:
	var transforms: Array[Transform3D] = []
	var tints: Array[Color] = []
	for r in _fields:
		var world := Rect2(Vector2(r.position) * Defs.TILE, Vector2(r.size) * Defs.TILE).grow(-0.25)
		var gate_side := _rng.randi() % 4
		var corners := [world.position, Vector2(world.end.x, world.position.y), world.end, Vector2(world.position.x, world.end.y)]
		for side in 4:
			var a: Vector2 = corners[side]
			var b: Vector2 = corners[(side + 1) % 4]
			var steps := int(a.distance_to(b) / 0.3)
			for i in steps + 1:
				var t := float(i) / maxf(steps, 1)
				if side == gate_side and absf(t - 0.5) < 0.15:
					continue
				var p := a.lerp(b, t)
				var road := _mask.get_pixel(clampi(int(p.x / Defs.TILE * MASK_RES), 0, _mask.get_width() - 1), clampi(int(p.y / Defs.TILE * MASK_RES), 0, _mask.get_height() - 1)).b
				if road > 0.45:
					continue
				var size := Vector3(_rng.randf_range(0.4, 0.7), _rng.randf_range(0.45, 0.9), _rng.randf_range(0.4, 0.7))
				var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(size)
				var pos := Vector3(p.x + _rng.randf_range(-0.22, 0.22), size.y * _rng.randf_range(0.2, 0.5), p.y + _rng.randf_range(-0.22, 0.22))
				transforms.append(Transform3D(basis, pos))
				var v := _rng.randf_range(0.8, 1.15)
				tints.append(Color(v * _rng.randf_range(0.9, 1.05), v, v * 0.9))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _bush_mesh()
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, tints[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Hedges"
	mmi.multimesh = mm
	mmi.material_override = _foliage_material()
	add_child(mmi)


## A lumpy sphere: an icosphere-like SphereMesh pushed in and out by noise.
func _bush_mesh() -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 14
	sphere.rings = 8
	var arrays := sphere.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 3.0
	for i in verts.size():
		var v := verts[i]
		verts[i] = v * (1.0 + noise.get_noise_3dv(v * 2.0) * 0.5)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _foliage_material() -> StandardMaterial3D:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.08
	noise.fractal_octaves = 3
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	ramp.colors = PackedColorArray([Color(0.07, 0.1, 0.035), Color(0.17, 0.24, 0.08), Color(0.33, 0.38, 0.15)])
	var albedo := NoiseTexture2D.new()
	albedo.width = 256
	albedo.height = 256
	albedo.seamless = true
	albedo.noise = noise
	albedo.color_ramp = ramp
	var normal := NoiseTexture2D.new()
	normal.width = 256
	normal.height = 256
	normal.seamless = true
	normal.noise = noise
	normal.as_normal_map = true
	normal.bump_strength = 10.0
	var m := StandardMaterial3D.new()
	m.albedo_texture = albedo
	m.normal_enabled = true
	m.normal_texture = normal
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.85
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * 0.9
	m.backlight_enabled = true
	m.backlight = Color(0.15, 0.2, 0.05)
	return m


## Thousands of small grass clumps in one MultiMesh, kept off roads, fields, water and building pads.
func _scatter_grass() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = _grass_clump_mesh()
	var transforms: Array[Transform3D] = []
	var tints: Array[Color] = []
	var map_world := Vector2(game.map_size) * Defs.TILE
	var pad := {}
	for b in game.buildings:
		for x in b.size.x:
			for y in b.size.y:
				pad[b.cell + Vector2i(x, y)] = true
	for i in 45000:
		var p := Vector2(_rng.randf() * map_world.x, _rng.randf() * map_world.y)
		var c := Vector2i(floori(p.x / Defs.TILE), floori(p.y / Defs.TILE))
		if _char(c) != "." or pad.has(c):
			continue
		var m := _mask.get_pixel(clampi(int(p.x / Defs.TILE * MASK_RES), 0, _mask.get_width() - 1), clampi(int(p.y / Defs.TILE * MASK_RES), 0, _mask.get_height() - 1))
		if m.b > 0.3 or m.r > 0.06 or m.g > 0.35:
			continue
		var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(1.0, _rng.randf_range(0.5, 1.0), 1.0) * _rng.randf_range(0.7, 1.2))
		transforms.append(Transform3D(basis, Vector3(p.x, 0.0, p.y)))
		var v := _rng.randf_range(0.8, 1.15)
		var dry := _rng.randf() < 0.2
		tints.append(Color(v * (1.15 if dry else 1.0), v, v * (0.75 if dry else 1.0)))
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_custom_data(i, tints[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Grass"
	mmi.multimesh = mm
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/grass.gdshader")
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _grass_clump_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for blade in 14:
		var angle := rng.randf() * TAU
		var root := Vector3(cos(angle), 0.0, sin(angle)) * rng.randf_range(0.0, 0.2)
		var height := rng.randf_range(0.12, 0.28)
		var lean := Vector3(cos(angle), 0.0, sin(angle)) * rng.randf_range(0.04, 0.14)
		var side := Vector3(-sin(angle + 1.2), 0.0, cos(angle + 1.2)) * 0.035
		var segments := 2
		var prev_l := root - side
		var prev_r := root + side
		for s in range(1, segments + 1):
			var t := float(s) / segments
			var center := root + Vector3.UP * height * t + lean * t * t
			var w := 1.0 - t * 0.85
			var l := center - side * w
			var r := center + side * w
			var t0 := float(s - 1) / segments
			for v: Array in [[prev_l, t0], [prev_r, t0], [r, t], [prev_l, t0], [r, t], [l, t]]:
				st.set_color(Color(1, 1, 1, v[1]))
				st.set_normal(Vector3.UP)
				st.add_vertex(v[0])
			prev_l = l
			prev_r = r
	return st.commit()
