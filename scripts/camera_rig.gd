class_name CameraRig
extends Node3D
## Tilted top-down RTS camera. WASD / arrows / screen edge to pan, wheel to zoom, middle-drag to pan.

const MIN_ZOOM := 14.0
const MAX_ZOOM := 70.0
const PITCH_DEG := 56.0
const PAN_SPEED := 26.0
const EDGE := 10.0

var camera: Camera3D
var bounds := Rect2(0, 0, 80, 48)
var zoom := 40.0
var target_zoom := 40.0
var _dragging := false


func _ready() -> void:
	camera = Camera3D.new()
	camera.fov = 40.0
	camera.far = 500.0
	add_child(camera)
	camera.make_current()
	_apply_zoom()


func _apply_zoom() -> void:
	var pitch := deg_to_rad(PITCH_DEG)
	camera.position = Vector3(0.0, sin(pitch) * zoom, cos(pitch) * zoom)
	camera.rotation = Vector3(-pitch, 0.0, 0.0)


func _process(delta: float) -> void:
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
		var step := dir.normalized() * PAN_SPEED * (zoom / 34.0) * dt
		position.x += step.x
		position.z += step.y
	position.x = clampf(position.x, bounds.position.x, bounds.end.x)
	position.z = clampf(position.z, bounds.position.y, bounds.end.y)
	zoom = lerpf(zoom, target_zoom, minf(1.0, dt * 10.0))
	_apply_zoom()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			target_zoom = maxf(MIN_ZOOM, target_zoom * 0.88)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			target_zoom = minf(MAX_ZOOM, target_zoom * 1.12)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = mb.pressed
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		var k := zoom / 600.0
		position.x -= mm.relative.x * k
		position.z -= mm.relative.y * k
