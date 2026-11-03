class_name WorldView
extends Node2D
## The 2D presentation of a mission: pre-rendered isometric map, sprite views of every entity, effects,
## dynamic lights and the colour grade. Game logic still runs on Node3D entities in world metres
## (x east, z south, y up); this layer only draws them, through Iso's projection.
##
## Layers, back to front: ground (map render), decals (scorch marks), markers (build cells, orders),
## shadows (air units' shadows), units (y-sorted buildings, turrets, tanks, wrecks), air (y-sorted UFOs
## and jets), fx (explosions, smoke, tracers).

const GRADE := "res://shaders/grit_grade.gdshader"
## Overall light level before dynamic lights; dusk-like so flashes and fires read.
const AMBIENT := Color(0.82, 0.8, 0.78)

static var current: WorldView

var game: Game
var camera: IsoCamera
var ground: Sprite2D
var decals: Node2D
var markers: Node2D
var shadows: Node2D
var units: Node2D
var air: Node2D
var fx: Node2D
var soft: Texture2D


func setup(p_game: Game, level_name: String) -> void:
	game = p_game
	current = self
	soft = _soft_texture()
	ground = Sprite2D.new()
	var meta_path := "res://assets/sprites/%s.json" % level_name
	if FileAccess.file_exists(meta_path):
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
	else:
		push_warning("No map render for %s; run tools/blender/level_map.py" % level_name)
	add_child(ground)
	decals = _layer(0)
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
	ambient.color = AMBIENT
	add_child(ambient)
	_add_grade()
	camera = IsoCamera.new()
	add_child(camera)
	var w := float(game.map_size.x) * Defs.TILE
	var d := float(game.map_size.y) * Defs.TILE
	camera.bounds = Rect2(Iso.to_screen(Vector2(0, d)).x, 0.0, Iso.to_screen(Vector2(w, 0)).x - Iso.to_screen(Vector2(0, d)).x,
		Iso.to_screen(Vector2(w, d)).y)


func _layer(z: int, y_sort := false) -> Node2D:
	var n := Node2D.new()
	n.z_index = z
	n.y_sort_enabled = y_sort
	add_child(n)
	return n


func _add_grade() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load(GRADE)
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
