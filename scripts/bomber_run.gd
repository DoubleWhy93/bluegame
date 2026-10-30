class_name BomberRun
extends Node3D
## A one-use bomber: flies in from its side of the map and carpet-bombs a line through the target point,
## along its flight path. Like the fighter strike, AA can't stop it; the line makes it good against
## columns of tanks and turret rows, poor against a single spread-out target.

var game: Game
var team := Team.PLAYER
var point := Vector3.ZERO
var _jet: Sprite2D
var _shadow: Node2D
var _marker: Node2D


func _ready() -> void:
	var d: Dictionary = Defs.AIRCRAFT.bomber
	var view := WorldView.current
	var side := -1.0 if team == Team.PLAYER else 1.0
	var dir := Vector3(-side, 0.0, 0.0)
	var n := int(d.bombs)
	var half := (n - 1) * 0.5 * float(d.spacing)
	# Marker: the strip that will be bombed.
	_marker = Node2D.new()
	var color := Team.color(team)
	_marker.draw.connect(func() -> void:
		var a := WorldView.to_screen(point - dir * half)
		var b := WorldView.to_screen(point + dir * half)
		_marker.draw_line(a, b, Color(color, 0.8), 3.0)
		Fx.draw_ground_ring(_marker, a, float(d.radius), Color(color, 0.6))
		Fx.draw_ground_ring(_marker, b, float(d.radius), Color(color, 0.6)))
	view.markers.add_child(_marker)
	var sheet := "bomber" if not Sheet.meta("bomber").is_empty() else "fighter"
	_jet = Sheet.sprite(sheet, Sheet.team_variant(team))
	if sheet == "fighter":
		_jet.scale *= 1.5
	_jet.frame = Iso.frame_of(Iso.heading_of(Vector2(dir.x, dir.z)), _jet.hframes * _jet.vframes)
	view.air.add_child(_jet)
	_shadow = Node2D.new()
	_shadow.draw.connect(func() -> void: Fx.draw_ellipse(_shadow, Vector2.ZERO, 1.6, Color(0, 0, 0, 0.3)))
	view.shadows.add_child(_shadow)
	var start := point - dir * 70.0 + Vector3.UP * 9.0
	var first := point - dir * half + Vector3.UP * 8.0
	var last := point + dir * half + Vector3.UP * 8.0
	var leave := point + dir * 70.0 + Vector3.UP * 10.0
	var speed := 26.0
	var tw := create_tween()
	tw.tween_method(_place.bind(start, first), 0.0, 1.0, start.distance_to(first) / speed)
	tw.tween_method(_place.bind(first, last), 0.0, 1.0, first.distance_to(last) / speed)
	tw.tween_method(_place.bind(last, leave), 0.0, 1.0, last.distance_to(leave) / speed)
	tw.tween_callback(func() -> void:
		_jet.queue_free()
		_shadow.queue_free()
		queue_free())
	# Bombs leave the bay as the bomber passes each point and land a moment later.
	var t0 := start.distance_to(first) / speed
	for i in n:
		var p := point - dir * half + dir * (i * float(d.spacing))
		get_tree().create_timer(t0 + i * float(d.spacing) / speed + 0.45).timeout.connect(_drop.bind(p))
	get_tree().create_timer(t0 + n * float(d.spacing) / speed + 0.6).timeout.connect(_marker.queue_free)


func _place(f: float, a: Vector3, b: Vector3) -> void:
	var p := a.lerp(b, f)
	var ground := WorldView.to_screen(WorldView.on_ground(p))
	_jet.position = ground + Vector2(0, Iso.to_screen(Vector2.ZERO, p.y).y)
	_shadow.position = ground


func _drop(p: Vector3) -> void:
	var d: Dictionary = Defs.AIRCRAFT.bomber
	game.damage_area(team, p, float(d.radius), float(d.damage))
	Fx.heavy_impact(game.world, p, 1.5)
