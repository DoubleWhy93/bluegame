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
		ground.texture = Iso.lit_texture("res://assets/sprites/%s.png" % level_name)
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
func ground_point(viewport_pos: Vector2) -> Vector3:
	var canvas := get_viewport().get_canvas_transform().affine_inverse() * viewport_pos
	var g := Iso.to_ground(canvas)
	return Vector3(g.x, 0.0, g.y)


## World point to viewport pixels (for the HUD and picking).
func to_viewport(p: Vector3) -> Vector2:
	return get_viewport().get_canvas_transform() * to_screen(p)


func look_at_world(p: Vector3) -> void:
	camera.position = to_screen(p)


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
		pts.append(Iso.to_screen(centre + corner))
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
