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
var _frame: StyleBoxFlat
const INK := Color(0.044,0.053,0.052,0.95)


func setup(p_game: Game) -> void:
	game = p_game
	custom_minimum_size = SIZE
	var rows: Array = game.level.get("map", [])
	var img: Image
	if game.view.river:
		img = _river_chart(rows)
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_frame = StyleBoxFlat.new()
		_frame.bg_color = INK
		_frame.set_corner_radius_all(5)
		_frame.set_border_width_all(1)
		_frame.border_color = Color("ac9061")
		_frame.shadow_size = 4
		_frame.shadow_color = Color(0,0,0,0.4)
	else:
		img = Image.create(game.map_size.x, game.map_size.y, false, Image.FORMAT_RGB8)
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


func _river_chart(rows: Array) -> Image:
	# The road and harvest masks come from the same map as the 3D ground.
	# Keep bridges, obstacles and the shore tied to the mission cells.
	var img := preload("res://assets/river/fields.png").get_image()
	if img.is_compressed():
		img.decompress()
	img.clear_mipmaps()
	img.resize(game.map_size.x*2,game.map_size.y*2,Image.INTERPOLATE_LANCZOS)
	var palette := {"~":Color("254559"),"=":Color("e5c285"),"T":Color("374832"),
		"#":Color("48433b"),"^":Color("948973")}
	for y in img.get_height():
		var line := String(rows[y >> 1])
		for x in img.get_width():
			var masks := img.get_pixel(x,y)
			var ground := Color("696a49").lerp(Color("9d824f"),masks.b)
			ground = ground.lerp(Color("c6ac7c"),masks.r)
			ground = ground.lerp(Color("83927a"),smoothstep(0.05,0.55,masks.a))
			img.set_pixel(x,y,palette.get(line[x >> 1],ground))
	img.generate_mipmaps()
	return img


func _map_point(p: Vector3) -> Vector2:
	return _to_map * Vector2(p.x, p.z)


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if _frame:
		draw_style_box(_frame,Rect2(Vector2.ZERO,SIZE))
	else:
		draw_rect(Rect2(Vector2.ZERO, SIZE), Color(0.05, 0.05, 0.05, 0.88))
	var metres_per_pixel := Vector2(game.map_size)*Defs.TILE/_terrain.get_size()
	draw_set_transform_matrix(_to_map * Transform2D().scaled(metres_per_pixel))
	draw_texture(_terrain, Vector2.ZERO)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	for b in game.buildings:
		var half := Vector2(3.5, 3.5) if b.team != Team.NEUTRAL else Vector2(2.5, 2.5)
		var site := Rect2(_map_point(b.global_position) - half, half * 2.0)
		if _frame:
			draw_rect(site.grow(1.4),INK)
			draw_rect(site,Color("e2d5b7") if b.team == Team.NEUTRAL else Team.color(b.team))
		else:
			draw_rect(site,Team.color(b.team))
	for t in game.turrets:
		draw_rect(Rect2(_map_point(t.global_position) - Vector2.ONE, Vector2.ONE * 2.0), Team.color(t.team))
	for u in game.units:
		if _frame:
			draw_circle(_map_point(u.global_position),2.65,INK)
		draw_rect(Rect2(_map_point(u.global_position) - Vector2.ONE * 1.5, Vector2.ONE * 3.0), Team.color(u.team).lightened(0.25))
	_draw_view()
	if not _frame:
		draw_rect(Rect2(Vector2.ZERO, SIZE), Color(0.6, 0.55, 0.4, 0.8), false, 1.0)


func _draw_view() -> void:
	var size := get_viewport_rect().size
	var pts := PackedVector2Array()
	for c: Vector2 in [Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y), Vector2.ZERO]:
		pts.append(_map_point(game.view.ground_point(c)).clamp(Vector2.ZERO, SIZE))
	if _frame:
		draw_polyline(pts,INK,3.5,true)
	draw_polyline(pts, Color.WHITE, 1.5)


func _gui_input(event: InputEvent) -> void:
	var press := event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
		and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT
	var drag := event is InputEventMouseMotion and ((event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
	if press or drag:
		var g := _to_map.affine_inverse() * (event as InputEventMouse).position
		game.view.look_at_world(Vector3(g.x, 0.0, g.y))
		accept_event()
