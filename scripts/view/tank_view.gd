class_name TankView
extends Node2D
## Draws a Tank from its pre-rendered sheets: 32-direction hull and turret layers with normal maps,
## exhaust from its stacks, damage smoke, recoil, and a burning wreck that outlives the tank.

## Sheets are named <faction>_<type>_t<tier> (tools/blender/vehicles_*.py rendered by sprites.py).
const FACTIONS := {Team.PLAYER: "player", Team.ENEMY: "enemy"}
## Used when a type/tier hasn't been rendered yet.
const FALLBACK := {Team.PLAYER: "scrapper", Team.ENEMY: "warden"}

var tank: Tank
var _name := ""
var _hull: Sprite2D
var _turret: Sprite2D
var _exhaust: Array[CPUParticles2D] = []
var _smoke: CPUParticles2D
var _recoil := 0.0
var _recoil_m := 0.12
var _ring_r := 1.05
## Directions in the sheet (32 or 64).
var _dirs := 32


static func sheet_name(team: int, kind: String, tier: int) -> String:
	var n := "%s_%s_t%d" % [FACTIONS.get(team, "player"), kind, tier]
	# A sheet counts once it has been rendered (its json has a frame grid and the hull image exists).
	if Sheet.meta(n).has("frames") and ResourceLoader.exists(Sheet.DIR + n + "_hull.png"):
		return n
	if kind == "behemoth":
		return sheet_name(team, "elite", 1)
	if kind == "elite":
		return sheet_name(team, "battle", 3)
	return String(FALLBACK.get(team, "scrapper"))


static func data(team: int, kind: String, tier: int) -> Dictionary:
	return Sheet.meta(sheet_name(team, kind, tier))


func setup(p_tank: Tank) -> void:
	tank = p_tank
	_name = sheet_name(tank.team, tank.kind, tank.tier)
	_dirs = int(Sheet.meta(_name).get("frames", 32))
	_hull = Sheet.sprite(_name, "", "frame", "anchor", _name + "_hull")
	add_child(_hull)
	_turret = Sheet.sprite(_name, "", "frame", "anchor", _name + "_turret")
	add_child(_turret)
	for i in (Sheet.meta(_name).get("exhaust", []) as Array).size():
		var p := Fx.exhaust()
		add_child(p)
		_exhaust.append(p)
	WorldView.current.units.add_child(self)
	visible = false


func on_fired(distance := 0.12) -> void:
	_recoil = 1.0
	_recoil_m = distance


func _process(delta: float) -> void:
	if is_instance_valid(tank) and tank.is_inside_tree():
		_recoil = maxf(0.0, _recoil - delta * 3.0)
		_update()
		visible = true
		if tank.engine_damaged() and _smoke == null:
			_smoke = Fx.smoke_column(self, Vector2(0, -24), 0.7)
	queue_redraw()


func _update() -> void:
	var ground := Vector2(tank.position.x, tank.position.z)
	position = Iso.to_screen(ground, tank.position.y)
	_hull.frame = Iso.frame_of(tank.hull_yaw, _dirs)
	_turret.frame = Iso.frame_of(tank.turret_yaw, _dirs)
	var piv: Array = Sheet.meta(_name).get("pivot", [0, 0, 0])
	var pivot := Iso.forward(tank.hull_yaw) * float(piv[1]) - Iso.forward(tank.turret_yaw) * _recoil * _recoil_m
	_turret.position = Iso.to_screen(pivot)
	var stacks: Array = Sheet.meta(_name).get("exhaust", [])
	for i in _exhaust.size():
		var p: Array = stacks[i]
		var g := Iso.forward(tank.hull_yaw) * float(p[1]) + Iso.forward(tank.hull_yaw - PI / 2) * float(p[0])
		_exhaust[i].position = Iso.to_screen(g, float(p[2]))
		# Stacks behind the turret draw under it, stacks in front over it.
		move_child(_exhaust[i], _turret.get_index() if Iso.to_screen(g).y < 0.0 else get_child_count() - 1)


func _draw() -> void:
	if not is_instance_valid(tank) or not tank.is_alive():
		return
	Fx.draw_team_disc(self, Vector2.ZERO, _ring_r, tank.team)
	if tank.selected:
		Fx.draw_ground_ring(self, Vector2.ZERO, _ring_r + 0.2, Color(0.45, 1.0, 0.6, 0.9))


## The tank is gone: leave a burnt-out hulk that burns, smokes, then fades away.
func on_destroyed() -> void:
	var dark := Color(0.42, 0.38, 0.35)
	_hull.modulate = dark
	_turret.modulate = dark
	_turret.position += Vector2(randf_range(-6, 6), randf_range(-4, 2))
	for e in _exhaust:
		e.emitting = false
	if _smoke:
		_smoke.emitting = false
	var fire := Fx.fire_column(self, Vector2(0, -16))
	var light := Fx.fire_light(self, Vector2(0, -20))
	var smoke := Fx.smoke_column(self, Vector2(0, -26), 1.3)
	var tw := create_tween()
	tw.tween_interval(12.0)
	tw.tween_callback(func() -> void:
		fire.emitting = false
		light.queue_free())
	tw.tween_interval(25.0)
	tw.tween_callback(func() -> void: smoke.emitting = false)
	tw.tween_property(self, "modulate:a", 0.0, 6.0)
	tw.tween_callback(queue_free)
