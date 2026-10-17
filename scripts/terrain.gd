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
			_paint(c, 2, 0.75)
		for x in b.size.x:
			for y in b.size.y:
				_paint(b.cell + Vector2i(x, y), 2, 1.0)
	_paint_roads()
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
	for pair: Array in [["grass", "aerial_grass_rock"], ["dirt", "dirt_aerial_02"], ["rock", "aerial_rocks_02"], ["sand", "coast_sand_01"]]:
		mat.set_shader_parameter(pair[0] + "_diff", Assets.texture(pair[1], "diff"))
		mat.set_shader_parameter(pair[0] + "_nor", Assets.texture(pair[1], "nor"))
		mat.set_shader_parameter(pair[0] + "_arm", Assets.texture(pair[1], "arm"))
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
