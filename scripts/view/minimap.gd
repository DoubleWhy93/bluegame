class_name Minimap
extends Control
## Corner overview of the whole map, turned to match the isometric view: terrain, buildings and units in
## team colours, and the camera's view. Left-click or drag moves the camera there.

const SIZE := Vector2(300, 170)
const COLORS := {".": Color(0.3, 0.26, 0.21), "#": Color(0.14, 0.13, 0.12), "~": Color(0.05, 0.09, 0.12),
	"=": Color(0.42, 0.38, 0.3), "^": Color(0.5, 0.45, 0.37), "T": Color(0.2, 0.2, 0.13)}

var game: Game
var _terrain: ImageTexture
## Metres on the ground to minimap pixels.
var _to_map: Transform2D


func setup(p_game: Game) -> void:
	game = p_game
	custom_minimum_size = SIZE
	var rows: Array = game.level.get("map", [])
	var img := Image.create(game.map_size.x, game.map_size.y, false, Image.FORMAT_RGB8)
	for y in rows.size():
		var row := String(rows[y])
		for x in row.length():
			img.set_pixel(x, y, COLORS.get(row[x], COLORS["."]))
	_terrain = ImageTexture.create_from_image(img)
	var w := float(game.map_size.x) * Defs.TILE
	var d := float(game.map_size.y) * Defs.TILE
	var x_axis := Iso.to_screen(Vector2(1, 0))
	var y_axis := Iso.to_screen(Vector2(0, 1))
	var corners := [Vector2.ZERO, x_axis * w, y_axis * d, x_axis * w + y_axis * d]
	var box := Rect2(corners[0], Vector2.ZERO)
	for c: Vector2 in corners:
		box = box.expand(c)
	var s := minf((SIZE.x - 8.0) / box.size.x, (SIZE.y - 8.0) / box.size.y)
	var origin := (SIZE - box.size * s) * 0.5 - box.position * s
	_to_map = Transform2D(x_axis * s, y_axis * s, origin)


func _map_point(p: Vector3) -> Vector2:
	return _to_map * Vector2(p.x, p.z)


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, SIZE), Color(0.05, 0.05, 0.05, 0.88))
	# The terrain texture has one pixel per cell, so each pixel is one tile of ground.
	draw_set_transform_matrix(_to_map * Transform2D().scaled(Vector2.ONE * Defs.TILE))
	draw_texture(_terrain, Vector2.ZERO)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	for b in game.buildings:
		var half := Vector2(3.5, 3.5) if b.team != Team.NEUTRAL else Vector2(2.5, 2.5)
		draw_rect(Rect2(_map_point(b.global_position) - half, half * 2.0), Team.color(b.team))
	for t in game.turrets:
		draw_rect(Rect2(_map_point(t.global_position) - Vector2.ONE, Vector2.ONE * 2.0), Team.color(t.team))
	for u in game.units:
		draw_rect(Rect2(_map_point(u.global_position) - Vector2.ONE * 1.5, Vector2.ONE * 3.0), Team.color(u.team).lightened(0.25))
	_draw_view()
	draw_rect(Rect2(Vector2.ZERO, SIZE), Color(0.6, 0.55, 0.4, 0.8), false, 1.0)


func _draw_view() -> void:
	var size := get_viewport_rect().size
	var pts := PackedVector2Array()
	for c: Vector2 in [Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y), Vector2.ZERO]:
		pts.append(_map_point(game.view.ground_point(c)).clamp(Vector2.ZERO, SIZE))
	draw_polyline(pts, Color.WHITE, 1.5)


func _gui_input(event: InputEvent) -> void:
	var press := event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
		and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT
	var drag := event is InputEventMouseMotion and ((event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
	if press or drag:
		var g := _to_map.affine_inverse() * (event as InputEventMouse).position
		game.view.look_at_world(Vector3(g.x, 0.0, g.y))
		accept_event()
