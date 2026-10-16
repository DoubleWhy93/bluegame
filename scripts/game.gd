class_name Game
extends Node
## Root of a mission: loads the level, owns the world and entity lists, and handles player input.
##
## Command-line options (after `--`):
##   --autoplay           both sides are AI-controlled, game runs at 3x and prints a report
##   --shot=PATH          save a screenshot to PATH and quit
##   --shot-at=SECONDS    game time to take the screenshot at (default 3)
##   --quit-at=SECONDS    quit autoplay after this much game time (default 900)

const LEVEL_PATH := "res://levels/level_01.json"

var time := 0.0
var level: Dictionary = {}
var map_size := Vector2i.ZERO
var astar := AStarGrid2D.new()
var gold := {Team.PLAYER: 0.0, Team.ENEMY: 0.0}
var strike_charges := {Team.PLAYER: 0, Team.ENEMY: 0}
var buildings: Array[Building] = []
var turrets: Array[Turret] = []
var units: Array[Unit] = []
var selection: Array[Unit] = []
var ais := {}
var game_over := false
var autoplay := false

var world: Node3D
var camera_rig: CameraRig
var hud: Hud

var build_mode := ""
var strike_mode := false
var drag_active := false
var drag_rect := Rect2()
var _drag_start := Vector2.ZERO
var _markers: Array[MeshInstance3D] = []
var _ghost: MeshInstance3D
var _marker_timer := 0.0
var _report_timer := 0.0
var _shot_path := ""
var _shot_at := 3.0
var _quit_at := 900.0
var _water_mesh: PlaneMesh
var _water_mat: ShaderMaterial


func _ready() -> void:
	_parse_args()
	level = _load_level(LEVEL_PATH)
	_setup_environment()
	world = Node3D.new()
	world.name = "World"
	add_child(world)
	_build_terrain()
	_spawn_buildings()
	gold[Team.PLAYER] = float(level.start_gold.player)
	gold[Team.ENEMY] = float(level.start_gold.enemy)

	camera_rig = CameraRig.new()
	camera_rig.name = "CameraRig"
	add_child(camera_rig)
	camera_rig.bounds = Rect2(Vector2.ZERO, Vector2(map_size) * Defs.TILE)
	var hq_pos := team_hq_position(Team.PLAYER)
	camera_rig.position = Vector3(hq_pos.x + 14.0, 0.0, hq_pos.z)

	ais[Team.ENEMY] = _make_ai(Team.ENEMY)
	if autoplay:
		ais[Team.PLAYER] = _make_ai(Team.PLAYER)
		Engine.time_scale = 3.0

	hud = Hud.new()
	hud.name = "Hud"
	hud.game = self
	add_child(hud)


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--autoplay":
			autoplay = true
		elif arg.begins_with("--shot="):
			_shot_path = arg.trim_prefix("--shot=")
		elif arg.begins_with("--shot-at="):
			_shot_at = arg.trim_prefix("--shot-at=").to_float()
		elif arg.begins_with("--quit-at="):
			_quit_at = arg.trim_prefix("--quit-at=").to_float()


func _load_level(path: String) -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert(data is Dictionary, "Could not parse level " + path)
	return data


func _make_ai(t: int) -> CommanderAI:
	var ai := CommanderAI.new()
	ai.name = "AI_%d" % t
	ai.game = self
	ai.team = t
	add_child(ai)
	return ai


func ai_for(t: int) -> CommanderAI:
	return ais.get(t, null)


func _process(delta: float) -> void:
	if game_over:
		return
	time += delta
	if build_mode != "":
		_marker_timer -= delta
		if _marker_timer <= 0.0:
			_refresh_markers()
	_update_ghost()
	if autoplay:
		_report_timer -= delta
		if _report_timer <= 0.0:
			_report_timer = 30.0
			print(status_line())
		if time >= _quit_at:
			print("[autoplay] time limit reached: " + status_line())
			get_tree().quit()
	if _shot_path != "" and time >= _shot_at:
		_take_screenshot()


func status_line() -> String:
	var owned := {Team.PLAYER: 0, Team.ENEMY: 0, Team.NEUTRAL: 0}
	for b in buildings:
		owned[b.team] = int(owned[b.team]) + 1
	return "[t=%5.1f] buildings P/E/N=%d/%d/%d tanks P/E=%d/%d ufos P/E=%d/%d turrets P/E=%d/%d gold P/E=%d/%d strikes P/E=%d/%d" % [
		time, owned[Team.PLAYER], owned[Team.ENEMY], owned[Team.NEUTRAL],
		count_units(Team.PLAYER, false), count_units(Team.ENEMY, false),
		count_units(Team.PLAYER, true), count_units(Team.ENEMY, true),
		count_turrets(Team.PLAYER), count_turrets(Team.ENEMY),
		int(gold[Team.PLAYER]), int(gold[Team.ENEMY]),
		int(strike_charges[Team.PLAYER]), int(strike_charges[Team.ENEMY])]


func _take_screenshot() -> void:
	var path := _shot_path
	_shot_path = ""
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("[shot] saved " + path)
	get_tree().quit()


# --- World setup -----------------------------------------------------------

func _setup_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.16, 0.27, 0.45)
	sky_mat.sky_horizon_color = Color(0.62, 0.68, 0.75)
	sky_mat.ground_bottom_color = Color(0.1, 0.1, 0.12)
	sky_mat.ground_horizon_color = Color(0.5, 0.52, 0.55)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.08
	env.ssao_enabled = true
	env.fog_enabled = true
	env.fog_density = 0.003
	env.fog_light_color = Color(0.55, 0.6, 0.68)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -38, 0)
	sun.light_energy = 1.3
	sun.light_color = Color(1.0, 0.95, 0.88)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 140.0
	add_child(sun)


func _build_terrain() -> void:
	var rows: Array = level.map
	map_size = Vector2i(String(rows[0]).length(), rows.size())
	astar.region = Rect2i(Vector2i.ZERO, map_size)
	astar.cell_size = Vector2.ONE
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.update()

	var center := Vector3(map_size.x, 0.0, map_size.y) * Defs.TILE * 0.5
	var skirt := PlaneMesh.new()
	skirt.size = Vector2(map_size) * Defs.TILE + Vector2(200, 200)
	Mats.add(world, skirt, Mats.solid(Color(0.16, 0.18, 0.15), 0.0, 1.0), center + Vector3.DOWN * 0.05)
	var plane := PlaneMesh.new()
	plane.size = Vector2(map_size) * Defs.TILE
	var ground_mat := ShaderMaterial.new()
	ground_mat.shader = load("res://shaders/ground.gdshader")
	Mats.add(world, plane, ground_mat, center)

	_water_mesh = PlaneMesh.new()
	_water_mesh.size = Vector2.ONE * Defs.TILE
	_water_mat = ShaderMaterial.new()
	_water_mat.shader = load("res://shaders/water.gdshader")

	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for y in map_size.y:
		var row: String = rows[y]
		for x in map_size.x:
			var c := Vector2i(x, y)
			match row[x]:
				"#":
					astar.set_point_solid(c, true)
					_add_rock(c, rng)
				"~":
					astar.set_point_solid(c, true)
					_add_water(c)
				"=":
					_add_water(c)
					_add_bridge(c)


func _add_rock(c: Vector2i, rng: RandomNumberGenerator) -> void:
	var base := Defs.cell_to_world(c)
	for i in rng.randi_range(1, 3):
		var h := rng.randf_range(0.8, 2.4)
		var s := Vector3(rng.randf_range(0.9, 1.9), h, rng.randf_range(0.9, 1.9))
		var off := Vector3(rng.randf_range(-0.4, 0.4), h * 0.5 - 0.1, rng.randf_range(-0.4, 0.4))
		var shade := rng.randf_range(0.28, 0.4)
		Mats.add(world, Mats.box(s), Mats.solid(Color(shade, shade * 0.95, shade * 0.88), 0.0, 0.95), base + off,
				Vector3(rng.randf_range(-8, 8), rng.randf() * 90.0, rng.randf_range(-8, 8)))


func _add_water(c: Vector2i) -> void:
	Mats.add(world, _water_mesh, _water_mat, Defs.cell_to_world(c) + Vector3.UP * 0.02, Vector3.ZERO, false)


func _add_bridge(c: Vector2i) -> void:
	var p := Defs.cell_to_world(c)
	Mats.add(world, Mats.box(Vector3(Defs.TILE, 0.12, Defs.TILE * 0.96)), Mats.solid(Color(0.42, 0.36, 0.3), 0.1, 0.85), p + Vector3.UP * 0.04)
	for dz: int in [-1, 1]:
		if not _is_bridge(c + Vector2i(0, dz)):
			Mats.add(world, Mats.box(Vector3(Defs.TILE, 0.3, 0.1)), Mats.solid(Color(0.3, 0.3, 0.32), 0.6, 0.4), p + Vector3(0, 0.25, dz * 0.9))


func _is_bridge(c: Vector2i) -> bool:
	if not in_bounds(c):
		return false
	var row: String = level.map[c.y]
	return row[c.x] == "="


func _spawn_buildings() -> void:
	for entry in level.buildings:
		var d: Dictionary = entry
		var cell_arr: Array = d.cell
		var b := Building.new()
		b.setup(self, String(d.type), Vector2i(int(cell_arr[0]), int(cell_arr[1])), Team.from_string(String(d.team)))
		world.add_child(b)
		buildings.append(b)
		for x in b.size.x:
			for y in b.size.y:
				astar.set_point_solid(b.cell + Vector2i(x, y), true)


# --- Grid & pathing --------------------------------------------------------

func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < map_size.x and c.y < map_size.y


func is_walkable(c: Vector2i) -> bool:
	return in_bounds(c) and not astar.is_point_solid(c)


func clamp_cell(c: Vector2i) -> Vector2i:
	return Vector2i(clampi(c.x, 0, map_size.x - 1), clampi(c.y, 0, map_size.y - 1))


func nearest_free_cell(c: Vector2i) -> Vector2i:
	c = clamp_cell(c)
	if is_walkable(c):
		return c
	for r in range(1, 12):
		var best := Vector2i(-1, -1)
		var best_d := INF
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var n := c + Vector2i(dx, dy)
				if is_walkable(n):
					var d := float(dx * dx + dy * dy)
					if d < best_d:
						best_d = d
						best = n
		if best_d < INF:
			return best
	return c


func find_path(from_world: Vector3, to_cell: Vector2i) -> PackedVector3Array:
	var from := nearest_free_cell(Defs.world_to_cell(from_world))
	var to := nearest_free_cell(to_cell)
	var ids: Array[Vector2i] = astar.get_id_path(from, to, true)
	var pts := PackedVector3Array()
	for i in range(1, ids.size()):
		pts.append(Defs.cell_to_world(ids[i]))
	return pts


## A walkable cell to stand on when attacking `target`, on the side facing `from`.
func approach_cell(target: Entity, from: Vector3) -> Vector2i:
	var p := target.global_position
	if target is Building:
		p = (target as Building).closest_point(from)
	return nearest_free_cell(Defs.world_to_cell(p))


func formation_cells(center: Vector2i, n: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	center = nearest_free_cell(center)
	var r := 0
	while result.size() < n and r < 8:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var c := center + Vector2i(dx, dy)
				if is_walkable(c) and result.size() < n:
					result.append(c)
		r += 1
	while result.size() < n:
		result.append(center)
	return result


## Push vector keeping units of the same layer (ground/air) from stacking.
func separation(u: Unit) -> Vector3:
	var push := Vector3.ZERO
	var min_d := 2.6 if u.is_air else 1.3
	for o in units:
		if o == u or o.is_air != u.is_air:
			continue
		var d := u.global_position - o.global_position
		d.y = 0.0
		var l := d.length()
		if l < min_d:
			if l < 0.01:
				d = Vector3(randf() - 0.5, 0.0, randf() - 0.5)
				l = 0.01
			push += d.normalized() * (min_d - l)
	return push


# --- Entities --------------------------------------------------------------

func spawn_tank(f: Building) -> void:
	var t := Tank.new()
	t.setup(self, f.team)
	world.add_child(t)
	t.global_position = Defs.cell_to_world(nearest_free_cell(f.exit_cell()))
	t.face(Vector3(f.exit_side, 0, 0))
	units.append(t)
	Fx.ring(world, t.global_position + Vector3.UP * 0.1, Team.color(t.team), 1.5)
	var ai := ai_for(f.team)
	if ai != null:
		ai.on_tank_spawned(t)
	else:
		t.move_to(Defs.cell_to_world(f.rally_cell()))


func spawn_ufo(hq: Building) -> void:
	var u := Ufo.new()
	u.setup(self, hq.team, hq)
	world.add_child(u)
	u.global_position = hq.global_position + Vector3.UP * 2.5
	units.append(u)


func on_entity_destroyed(e: Entity) -> void:
	if e is Unit:
		units.erase(e)
		selection.erase(e)
	elif e is Turret:
		turrets.erase(e)
		astar.set_point_solid((e as Turret).cell, false)


func on_building_captured(b: Building, old_team: int) -> void:
	if b.team == Team.PLAYER:
		hud.toast("%s captured" % b.display_name(), Team.color(Team.PLAYER))
	elif old_team == Team.PLAYER:
		hud.toast("%s lost!" % b.display_name(), Team.color(Team.ENEMY))
	if b.kind == "hq":
		# The HQ's UFO is tied to it and goes down with it.
		for u in units.duplicate():
			if u is Ufo and (u as Ufo).home == b and u.team == old_team:
				u.take_damage(u.hp + 1.0, b.team)
		_check_end()
	if build_mode != "":
		_refresh_markers()


func _check_end() -> void:
	var has := {Team.PLAYER: false, Team.ENEMY: false}
	for b in buildings:
		if b.kind == "hq" and has.has(b.team):
			has[b.team] = true
	if not has[Team.ENEMY]:
		_end(true)
	elif not has[Team.PLAYER]:
		_end(false)


func _end(victory: bool) -> void:
	if game_over:
		return
	game_over = true
	cancel_modes()
	world.process_mode = Node.PROCESS_MODE_DISABLED
	for ai: Node in ais.values():
		ai.process_mode = Node.PROCESS_MODE_DISABLED
	hud.show_end(victory)
	if autoplay:
		print("[autoplay] game over: %s. %s" % ["PLAYER side wins" if victory else "ENEMY side wins", status_line()])
		get_tree().quit()


func add_gold(t: int, amount: float) -> void:
	gold[t] = float(gold[t]) + amount


func income(t: int) -> float:
	var n := 0
	for b in buildings:
		if b.team == t and b.kind == "mine":
			n += 1
	return n * Defs.MINE_INCOME


func count_units(t: int, air: bool) -> int:
	var n := 0
	for u in units:
		if u.team == t and u.is_air == air:
			n += 1
	return n


func count_ufos_from(hq: Building) -> int:
	var n := 0
	for u in units:
		if u is Ufo and (u as Ufo).home == hq and u.team == hq.team:
			n += 1
	return n


func count_turrets(t: int, kind := "") -> int:
	var n := 0
	for tr in turrets:
		if tr.team == t and (kind == "" or tr.kind == kind):
			n += 1
	return n


func turrets_near(p: Vector3, r: float, t: int) -> int:
	var n := 0
	for tr in turrets:
		if tr.team == t and tr.flat_distance_to(p) <= r:
			n += 1
	return n


func team_hq_position(t: int) -> Vector3:
	for b in buildings:
		if b.kind == "hq" and b.team == t:
			return b.global_position
	return Vector3(map_size.x, 0.0, map_size.y) * Defs.TILE * 0.5


func nearest_own_hq(t: int, p: Vector3) -> Building:
	var best: Building = null
	var best_d := INF
	for b in buildings:
		if b.kind == "hq" and b.team == t:
			var d := b.flat_distance_to(p)
			if d < best_d:
				best_d = d
				best = b
	return best


# --- Targeting -------------------------------------------------------------

func pick_target_for_unit(u: Unit) -> Entity:
	var best: Entity = null
	var best_score := INF
	var pos := u.global_position
	for list: Array in [units, turrets, buildings]:
		for e: Entity in list:
			if not Team.hostile(u.team, e.team) or not e.is_alive():
				continue
			var penalty := u.target_priority(e)
			if penalty == INF:
				continue
			var d := e.flat_distance_to(pos)
			if d > u.attack_range:
				continue
			if d + penalty < best_score:
				best_score = d + penalty
				best = e
	return best


func find_hostile_unit(t: int, pos: Vector3, rng: float, air: bool, ground: bool) -> Unit:
	var best: Unit = null
	var best_d := INF
	for u in units:
		if u.team == t or not u.is_alive() or (u.is_air and not air) or (not u.is_air and not ground):
			continue
		var d := u.flat_distance_to(pos)
		if d <= rng and d < best_d:
			best_d = d
			best = u
	return best


## Number of enemy AA turrets covering point `p`, from the point of view of team `t`.
func aa_threat(p: Vector3, t: int, exclude: Entity = null) -> int:
	var n := 0
	for tr in turrets:
		if tr != exclude and tr.hits_air and Team.hostile(t, tr.team) and tr.flat_distance_to(p) <= tr.attack_range + 1.0:
			n += 1
	return n


## Best target for a UFO of team `t`: valuable, weakened, close, and lightly covered by AA.
func ufo_strategic_target(t: int, from: Vector3) -> Entity:
	var best: Entity = null
	var best_s := INF
	for b in buildings:
		if b.team == t:
			continue
		var s := aa_threat(b.global_position, t) * 40.0 + b.flat_distance_to(from) * 0.5
		s -= float(Defs.UFO_VALUE.get(b.kind, 10.0))
		s -= (1.0 - b.hp / b.max_hp) * 30.0
		if b.team == Team.NEUTRAL:
			s += 8.0
		if s < best_s:
			best_s = s
			best = b
	for tr in turrets:
		if not Team.hostile(t, tr.team):
			continue
		var s := aa_threat(tr.global_position, t, tr) * 40.0 + tr.flat_distance_to(from) * 0.5
		s -= 28.0 if tr.hits_air else 6.0
		if s < best_s:
			best_s = s
			best = tr
	return best


func damage_area(t: int, p: Vector3, r: float, amount: float) -> void:
	for list: Array in [units.duplicate(), turrets.duplicate(), buildings]:
		for e: Entity in list:
			if is_instance_valid(e) and e.is_alive() and Team.hostile(t, e.team) and e.flat_distance_to(p) <= r:
				e.take_damage(amount, t)


# --- Turrets & strikes -----------------------------------------------------

## A cell is free for a turret when it's open ground, not a factory exit, and no ground unit is parked on it.
func is_build_point_free(c: Vector2i) -> bool:
	if not is_walkable(c):
		return false
	for b in buildings:
		if b.kind == "factory" and b.exit_cell() == c:
			return false
	var center := Defs.cell_to_world(c)
	for u in units:
		if not u.is_air and Vector2(u.global_position.x - center.x, u.global_position.z - center.z).length() < 1.4:
			return false
	return true


## Turrets can go on any cell touching (including diagonally) a friendly building or turret.
func can_build_at(t: int, c: Vector2i) -> bool:
	if not is_build_point_free(c):
		return false
	for b in buildings:
		if b.team == t and Rect2i(b.cell - Vector2i.ONE, b.size + Vector2i(2, 2)).has_point(c):
			return true
	for tr in turrets:
		if tr.team == t and absi(tr.cell.x - c.x) <= 1 and absi(tr.cell.y - c.y) <= 1:
			return true
	return false


## The ring of cells around a building's footprint.
func cells_around(b: Building) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for y in range(b.cell.y - 1, b.cell.y + b.size.y + 1):
		for x in range(b.cell.x - 1, b.cell.x + b.size.x + 1):
			var c := Vector2i(x, y)
			if not b.occupies(c):
				result.append(c)
	return result


## Every cell where team `t` could place a turret right now.
func buildable_cells(t: int) -> Array[Vector2i]:
	var candidates: Array[Vector2i] = []
	for b in buildings:
		if b.team == t:
			candidates.append_array(cells_around(b))
	for tr in turrets:
		if tr.team == t:
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					candidates.append(tr.cell + Vector2i(dx, dy))
	var seen := {}
	var result: Array[Vector2i] = []
	for c in candidates:
		if not seen.has(c):
			seen[c] = true
			if is_build_point_free(c):
				result.append(c)
	return result


func place_turret(t: int, kind: String, c: Vector2i) -> bool:
	var cost: int = Defs.TURRETS[kind].cost
	if float(gold[t]) < cost or not can_build_at(t, c):
		return false
	gold[t] = float(gold[t]) - cost
	var tr := Turret.new()
	tr.setup(self, kind, c, t)
	world.add_child(tr)
	turrets.append(tr)
	astar.set_point_solid(c, true)
	Fx.ring(world, tr.global_position + Vector3.UP * 0.1, Team.color(t), 1.6)
	return true


func call_strike(t: int, point: Vector3) -> bool:
	if int(strike_charges[t]) <= 0:
		return false
	strike_charges[t] = int(strike_charges[t]) - 1
	var s := FighterStrike.new()
	s.game = self
	s.team = t
	s.point = Vector3(point.x, 0.0, point.z)
	world.add_child(s)
	return true


# --- Player input ----------------------------------------------------------

func begin_build(kind: String) -> void:
	if game_over:
		return
	strike_mode = false
	build_mode = kind
	_refresh_markers()
	hud.set_hint("Place a %s next to any of your buildings or turrets. Shift-click to place several. Right-click cancels." % String(Defs.TURRETS[kind].name))


func begin_strike() -> void:
	if game_over:
		return
	if int(strike_charges[Team.PLAYER]) <= 0:
		hud.toast("No fighter strikes ready. Hold a radar to earn them.", Color(1, 0.6, 0.4))
		return
	build_mode = ""
	_clear_markers()
	strike_mode = true
	hud.set_hint("Click the ground to call a fighter strike. Right-click cancels.")


func cancel_modes() -> void:
	build_mode = ""
	strike_mode = false
	_clear_markers()
	if _ghost:
		_ghost.visible = false
	if hud:
		hud.set_hint("")


func _clear_markers() -> void:
	for m in _markers:
		m.queue_free()
	_markers.clear()


func _refresh_markers() -> void:
	_marker_timer = 0.4
	_clear_markers()
	if build_mode == "":
		return
	var mat := Mats.glow(Color(0.3, 0.85, 1.0), 0.6)
	var tile := Mats.box(Vector3(Defs.TILE * 0.8, 0.03, Defs.TILE * 0.8))
	for c in buildable_cells(Team.PLAYER):
		_markers.append(Mats.add(world, tile, mat, Defs.cell_to_world(c) + Vector3.UP * 0.04, Vector3.ZERO, false))


## Highlights the cell under the cursor in build mode: green if a turret can go there, red if not.
func _update_ghost() -> void:
	if _ghost == null:
		_ghost = Mats.add(world, Mats.box(Vector3(Defs.TILE * 0.95, 0.06, Defs.TILE * 0.95)), Mats.glow(Color.WHITE), Vector3.ZERO, Vector3.ZERO, false)
	var gp: Variant = ground_point(get_viewport().get_mouse_position()) if build_mode != "" else null
	_ghost.visible = gp != null
	if gp == null:
		return
	var c := Defs.world_to_cell(gp)
	var ok := can_build_at(Team.PLAYER, c) and float(gold[Team.PLAYER]) >= int(Defs.TURRETS[build_mode].cost)
	_ghost.position = Defs.cell_to_world(c) + Vector3.UP * 0.06
	_ghost.material_override = Mats.glow(Color(0.35, 1.0, 0.5) if ok else Color(1.0, 0.3, 0.25), 2.5)


func _unhandled_input(event: InputEvent) -> void:
	if game_over:
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return
		match k.keycode:
			KEY_1:
				begin_build("gun")
			KEY_2:
				begin_build("aa")
			KEY_3:
				begin_build("cannon")
			KEY_F, KEY_4:
				begin_strike()
			KEY_Q:
				_select_all_tanks()
			KEY_ESCAPE:
				cancel_modes()
				_clear_selection()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if build_mode != "":
					_try_place_at(mb.position)
				elif strike_mode:
					_try_strike_at(mb.position)
				else:
					_drag_start = mb.position
					drag_active = true
					drag_rect = Rect2(mb.position, Vector2.ZERO)
			elif drag_active:
				drag_active = false
				_finish_selection(mb.position, mb.shift_pressed)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			if build_mode != "" or strike_mode:
				cancel_modes()
			else:
				_issue_order(mb.position)
	elif event is InputEventMouseMotion and drag_active:
		drag_rect = Rect2(_drag_start, Vector2.ZERO).expand((event as InputEventMouseMotion).position)


func ground_point(mpos: Vector2) -> Variant:
	var cam := camera_rig.camera
	return Plane(Vector3.UP, 0.0).intersects_ray(cam.project_ray_origin(mpos), cam.project_ray_normal(mpos))


## The entity under the cursor. With `hostile_to` set, only entities hostile to that team count,
## so attack orders aren't swallowed by your own units standing near the target.
func entity_at_screen(mpos: Vector2, hostile_to := -99) -> Entity:
	var cam := camera_rig.camera
	var best: Entity = null
	var best_d := 34.0
	for list: Array in [units, turrets]:
		for e: Entity in list:
			if hostile_to != -99 and not Team.hostile(hostile_to, e.team):
				continue
			var p3 := e.aim_point()
			if cam.is_position_behind(p3):
				continue
			var d := cam.unproject_position(p3).distance_to(mpos)
			if d < best_d:
				best_d = d
				best = e
	if best != null:
		return best
	var gp: Variant = ground_point(mpos)
	if gp != null:
		for b in buildings:
			if b.flat_distance_to(gp) <= 0.2 and (hostile_to == -99 or Team.hostile(hostile_to, b.team)):
				return b
	return null


func _try_place_at(mpos: Vector2) -> void:
	var gp: Variant = ground_point(mpos)
	if gp == null:
		return
	var c := Defs.world_to_cell(gp)
	if not can_build_at(Team.PLAYER, c):
		hud.toast("Turrets must touch one of your buildings or turrets, on open ground.", Color(1, 0.8, 0.5))
	elif not place_turret(Team.PLAYER, build_mode, c):
		hud.toast("Not enough gold.", Color(1, 0.5, 0.4))
	elif Input.is_key_pressed(KEY_SHIFT):
		_refresh_markers()
	else:
		cancel_modes()


func _try_strike_at(mpos: Vector2) -> void:
	var gp: Variant = ground_point(mpos)
	if gp != null and call_strike(Team.PLAYER, gp):
		cancel_modes()


func _select(u: Unit) -> void:
	if not selection.has(u):
		selection.append(u)
		u.set_selected(true)


func _clear_selection() -> void:
	for u in selection:
		if is_instance_valid(u):
			u.set_selected(false)
	selection.clear()


func _select_all_tanks() -> void:
	_clear_selection()
	for u in units:
		if u.team == Team.PLAYER and not u.is_air:
			_select(u)


func _finish_selection(mpos: Vector2, additive: bool) -> void:
	var rect := Rect2(_drag_start, Vector2.ZERO).expand(mpos)
	if not additive:
		_clear_selection()
	var cam := camera_rig.camera
	if rect.size.length() < 8.0:
		var best: Unit = null
		var best_d := 34.0
		for u in units:
			if u.team != Team.PLAYER or cam.is_position_behind(u.aim_point()):
				continue
			var d := cam.unproject_position(u.aim_point()).distance_to(mpos)
			if d < best_d:
				best_d = d
				best = u
		if best != null:
			_select(best)
		return
	for u in units:
		var p3 := u.aim_point()
		if u.team == Team.PLAYER and not cam.is_position_behind(p3) and rect.has_point(cam.unproject_position(p3)):
			_select(u)


func _issue_order(mpos: Vector2) -> void:
	if selection.is_empty():
		return
	var target := entity_at_screen(mpos, Team.PLAYER)
	if target != null:
		for u in selection:
			if u.can_attack(target):
				u.attack(target)
			else:
				u.move_to(target.global_position)
		Fx.ring(world, target.global_position + Vector3.UP * 0.15, Color(1.0, 0.35, 0.3), 1.5)
		return
	var gp: Variant = ground_point(mpos)
	if gp == null:
		return
	var point: Vector3 = gp
	var tanks := selection.filter(func(u: Unit) -> bool: return not u.is_air)
	var cells := formation_cells(Defs.world_to_cell(point), tanks.size())
	for i in tanks.size():
		(tanks[i] as Unit).move_to(Defs.cell_to_world(cells[i]))
	var air_i := 0
	for u in selection:
		if u.is_air:
			var a := air_i * 2.4
			u.move_to(point + Vector3(cos(a), 0.0, sin(a)) * (2.2 if air_i > 0 else 0.0))
			air_i += 1
	Fx.ring(world, point + Vector3.UP * 0.1, Color(0.45, 1.0, 0.6), 1.2)
