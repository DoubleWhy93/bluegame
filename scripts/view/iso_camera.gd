class_name IsoCamera
extends Camera2D
## RTS camera over the isometric map. WASD / arrows / screen edge to pan, wheel to zoom, middle-drag to pan.

const PAN_SPEED := 1500.0
const EDGE := 10.0
## Zoom 1 draws sprites at Iso.PPM; this draws them pixel for pixel as rendered.
const NATIVE := Iso.RENDER_PPM / Iso.PPM
const MIN_ZOOM := NATIVE * 0.45
const MAX_ZOOM := NATIVE * 1.25

## Allowed camera centre, canvas pixels.
var bounds := Rect2(0, 0, 4000, 2000)
var target_zoom := NATIVE
var locked := false
var _dragging := false


func _ready() -> void:
	zoom = Vector2.ONE * target_zoom
	make_current()


func _process(delta: float) -> void:
	if locked:
		return
	# Pan at a constant real-time speed even when the game is sped up.
	var dt := delta / maxf(Engine.time_scale, 0.001)
	var dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		dir.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		dir.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		dir.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		dir.x += 1.0
	var vp := get_viewport()
	var m := vp.get_mouse_position()
	var size := vp.get_visible_rect().size
	if DisplayServer.window_is_focused() and Rect2(Vector2.ZERO, size).has_point(m):
		if m.x < EDGE:
			dir.x -= 1.0
		elif m.x > size.x - EDGE:
			dir.x += 1.0
		if m.y < EDGE:
			dir.y -= 1.0
		elif m.y > size.y - EDGE:
			dir.y += 1.0
	if dir != Vector2.ZERO:
		position += dir.normalized() * PAN_SPEED / zoom.x * dt
	position = position.clamp(bounds.position, bounds.end)
	zoom = Vector2.ONE * lerpf(zoom.x, target_zoom, minf(1.0, dt * 10.0))


func _unhandled_input(event: InputEvent) -> void:
	if locked:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			target_zoom = minf(MAX_ZOOM, target_zoom * 1.12)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			target_zoom = maxf(MIN_ZOOM, target_zoom * 0.88)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = mb.pressed
	elif event is InputEventMouseMotion and _dragging:
		position -= (event as InputEventMouseMotion).relative / zoom.x
