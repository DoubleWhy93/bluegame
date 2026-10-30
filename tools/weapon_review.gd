extends SceneTree
## Visual check of every weapon against its sprite: lines up all tank types and tiers for both sides plus
## the defensive turrets at varied angles, marks where the game thinks each muzzle is, fires everything
## at once and saves screenshots.
##
## Run (needs a window):
##   Godot.exe --path . -s res://tools/weapon_review.gd -- --out=DIR [--side=player|enemy|turrets]
## Writes DIR/review_<side>_markers.png (muzzle markers, nothing firing), _fire.png (just after firing)
## and _flight.png (shells in the air / flames at full reach).
##   --duel=<type>[:tier]  instead: one live player tank of that type against an enemy gun turret and
##                        tank 14 m away, with screenshots every 0.25 s (review_duel_<type>_<n>.png)

var _out := "."
var _side := "player"
var _game: Game
var _tanks: Array[Tank] = []
var _turrets: Array[Turret] = []
var _markers: Node2D
var _duel := ""


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--duel="):
			_duel = arg.trim_prefix("--duel=")
		elif arg.begins_with("--side="):
			_side = arg.trim_prefix("--side=")
	_run.call_deferred()


func _run() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	await process_frame
	await process_frame
	_game = current_scene as Game
	for ai: Node in _game.ais.values():
		ai.process_mode = Node.PROCESS_MODE_DISABLED
	for b in _game.buildings:
		b.process_mode = Node.PROCESS_MODE_DISABLED
		b.view.visible = false
	_game.hud.visible = false
	var origin := Vector3(10, 0, 18)
	if _duel != "":
		await _run_duel(origin)
		quit()
		return
	var target_team := Team.ENEMY if _side != "enemy" else Team.PLAYER
	if _side == "turrets":
		_lineup_turrets(origin)
	else:
		_lineup_tanks(origin, Team.PLAYER if _side == "player" else Team.ENEMY)
	_game.view.look_at_world(origin + Vector3(12, 0, 10))
	_game.view.camera.locked = true
	_game.view.camera.zoom = Vector2.ONE * IsoCamera.NATIVE * 0.95
	_markers = Node2D.new()
	_markers.z_index = 100
	_markers.draw.connect(_draw_markers)
	_game.view.add_child(_markers)
	_markers.queue_redraw()
	await create_timer(1.0).timeout
	# Screen positions for tools that crop per-unit contact sheets.
	for t in _tanks:
		var v := _game.view.to_viewport(t.global_position)
		print("[unit] %s_%s_t%d %d %d" % [TankView.FACTIONS[t.team], t.kind, t.tier, v.x, v.y])
	for tr in _turrets:
		var v := _game.view.to_viewport(tr.global_position)
		print("[unit] turret_%s_%s %d %d" % [tr.kind, Sheet.team_variant(tr.team), v.x, v.y])
	await _shot("markers")
	_markers.visible = false
	# Fire everything at a target straight along each gun, 10 m away.
	var dummy_team := target_team
	for t in _tanks:
		var dummy := _dummy(dummy_team, t.global_position + Vector3(-sin(t.turret_yaw), 0, -cos(t.turret_yaw)) * 10.0)
		t._fire(dummy)
	for tr in _turrets:
		var aim := tr.global_position + Vector3(-sin(tr.yaw), 0, -cos(tr.yaw)) * 8.0
		if tr.hits_air:
			aim.y = 5.0
		tr.target = _dummy(dummy_team, aim)
		tr._fire()
	await create_timer(0.06).timeout
	await _shot("fire")
	await create_timer(0.35).timeout
	await _shot("flight")
	quit()


func _run_duel(origin: Vector3) -> void:
	var parts := _duel.split(":")
	var kind := parts[0]
	var tier := int(parts[1]) if parts.size() > 1 else 2
	var t := Tank.new()
	t.setup(_game, Team.PLAYER, kind, tier)
	_game.world.add_child(t)
	t.global_position = origin
	t.face(Vector3(1, 0, 0))
	_game.units.append(t)
	var dist := 4.0 if kind == "flame" else 14.0
	var c := Defs.world_to_cell(origin + Vector3(dist, 0, 0))
	var tr := Turret.new()
	tr.setup(_game, "gun", c, Team.ENEMY)
	_game.world.add_child(tr)
	_game.turrets.append(tr)
	tr.process_mode = Node.PROCESS_MODE_DISABLED
	var e := Tank.new()
	e.setup(_game, Team.ENEMY, "battle", 1)
	_game.world.add_child(e)
	e.global_position = origin + Vector3(dist - 1.0, 0, 3)
	e.face(Vector3(-1, 0, 0))
	e.process_mode = Node.PROCESS_MODE_DISABLED
	_game.units.append(e)
	if kind == "flak":
		# Anti-air check: an enemy UFO hovering over the target area.
		var hq: Building = null
		for b in _game.buildings:
			if b.kind == "hq" and b.team == Team.ENEMY:
				hq = b
		var u := Ufo.new()
		u.setup(_game, Team.ENEMY, hq)
		_game.world.add_child(u)
		u.global_position = origin + Vector3(8, 5, 1)
		u.process_mode = Node.PROCESS_MODE_DISABLED
		_game.units.append(u)
		print("[duel] ufo hp before ", u.hp)
		root.set_meta("duel_ufo", u)
	else:
		t.attack(tr)
	_game.view.look_at_world(origin + Vector3(7, 0, 2))
	_game.view.camera.locked = true
	_game.view.camera.zoom = Vector2.ONE * IsoCamera.NATIVE
	for n in 24:
		await create_timer(0.25).timeout
		await _shot("%s_%02d" % [kind, n])
	if root.has_meta("duel_ufo"):
		var u: Variant = root.get_meta("duel_ufo")
		print("[duel] ufo hp after ", u.hp if is_instance_valid(u) else 0.0)


func _lineup_tanks(origin: Vector3, team: int) -> void:
	var i := 0
	for kind: String in Defs.TANK_ORDER:
		for tier in range(1, 4):
			var t := Tank.new()
			t.setup(_game, team, kind, tier)
			_game.world.add_child(t)
			t.global_position = origin + Vector3((tier - 1) * 8.0, 0, Defs.TANK_ORDER.find(kind) * 6.0)
			# Each tank faces a different way so the muzzle is checked across the sprite's directions.
			t.hull_yaw = deg_to_rad(i * 37.0)
			t.turret_yaw = deg_to_rad(i * 37.0 + 50.0)
			t.process_mode = Node.PROCESS_MODE_DISABLED
			_game.units.append(t)
			_tanks.append(t)
			i += 1


func _lineup_turrets(origin: Vector3) -> void:
	var i := 0
	for team: int in [Team.PLAYER, Team.ENEMY]:
		for kind: String in Defs.TURRET_ORDER:
			for a in 3:
				var c := Defs.world_to_cell(origin) + Vector2i(a * 3, (Defs.TURRET_ORDER.find(kind) + team * 3) * 2)
				var tr := Turret.new()
				tr.setup(_game, kind, c, team)
				_game.world.add_child(tr)
				tr.yaw = deg_to_rad(i * 41.0)
				tr.process_mode = Node.PROCESS_MODE_DISABLED
				_game.turrets.append(tr)
				_turrets.append(tr)
				i += 1


## An invisible stand-in target at a point.
func _dummy(team: int, p: Vector3) -> Unit:
	var e := Unit.new()
	e.game = _game
	e.team = team
	e.max_hp = 1e9
	e.hp = 1e9
	e.is_air = p.y > 1.0
	_game.world.add_child(e)
	e.global_position = p
	return e


func _draw_markers() -> void:
	for t in _tanks:
		var m := WorldView.to_screen(t.muzzle_position())
		_markers.draw_circle(m, 4.0, Color(0, 1, 1))
		_markers.draw_line(WorldView.to_screen(t.global_position), m, Color(0, 1, 1, 0.5), 1.0)
	for tr in _turrets:
		var mz := TurretView.muzzle(tr.kind)
		var f := Vector3(-sin(tr.yaw), 0, -cos(tr.yaw))
		var m := WorldView.to_screen(tr.global_position + f * mz.x + Vector3.UP * mz.y)
		_markers.draw_circle(m, 4.0, Color(1, 0, 1))
		_markers.draw_line(WorldView.to_screen(tr.global_position), m, Color(1, 0, 1, 0.5), 1.0)


func _shot(tag: String) -> void:
	await RenderingServer.frame_post_draw
	var path := "%s/review_%s_%s.png" % [_out, "duel" if _duel != "" else _side, tag]
	root.get_viewport().get_texture().get_image().save_png(path)
	print("[review] saved ", path)
