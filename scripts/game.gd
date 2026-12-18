class_name Game
extends Node
## Root of a mission: loads the level, owns the world and entity lists, and handles player input.
##
## Command-line options (after `--`):
##   --level=NAME         play levels/NAME.json (default: the one chosen in the menu, else level_01)
##   --autoplay           both sides are AI-controlled, game runs at 3x and prints a report
##   --shot=PATH          save a screenshot to PATH and quit
##   --shot-at=SECONDS    game time to take the screenshot at (default 3)
##   --quit-at=SECONDS    quit autoplay after this much game time (default 900)
##   --tier=N             every factory starts at tier N (for testing upgraded tanks)
##   --select-factory     start with the player's first factory selected (for screenshots of its panel)
##   --zoom=N, --look=X,Z camera zoom (1 = sprites drawn as rendered) and world point to look at

## The mission list, in campaign order (levels/<name>.json, map art assets/sprites/<name>.jpg).
const LEVELS := ["level_01", "level_02", "level_03", "level_04", "level_05", "level_06", "level_07", "level_08"]
## Level to load; set by the menu before it switches to the game scene.
static var level_name := "level_01"

var time := 0.0
var level: Dictionary = {}
var map_size := Vector2i.ZERO
## Ground height (metres) at each cell's centre, smoothed so plateaus have sloped edges.
var _heights := PackedFloat32Array()
var astar := AStarGrid2D.new()
var gold := {Team.PLAYER: 0.0, Team.ENEMY: 0.0}
## One-use aircraft in reserve per side: kind (Defs.AIRCRAFT) -> count.
var air := {Team.PLAYER: {"fighter": 0, "bomber": 0, "gunship": 0, "dropship": 0, "drone": 0},
	Team.ENEMY: {"fighter": 0, "bomber": 0, "gunship": 0, "dropship": 0, "drone": 0}}
var tech := {Team.PLAYER: 0.0, Team.ENEMY: 0.0}
var buildings: Array[Building] = []
var turrets: Array[Turret] = []
var units: Array[Unit] = []
var selection: Array[Unit] = []
## A player building picked with a click (factories: choose type, upgrade, set rally point).
var selected_building: Building
## Destination cell -> the tank heading there, so tanks sent to the same spot fan out instead of stacking.
var _claims := {}
var ais := {}
var game_over := false
## Gold income multiplier per side (the AI's head start on some levels).
var income_mult := {Team.PLAYER: 1.0, Team.ENEMY: 1.0}
var autoplay := false

## Entities in metres and, on First Light, the real-time terrain and meshes.
var world: Node3D
## The 2D isometric presentation of the world.
var view: WorldView
var hud: Hud

var build_mode := ""
## Aircraft kind being targeted by the player ("" when not calling an air strike).
var air_mode := ""
var drag_active := false
var drag_rect := Rect2()
var _drag_start := Vector2.ZERO
var _marker_timer := 0.0
var _report_timer := 0.0
var _shot_path := ""
var _shot_at := 3.0
var _quit_at := 900.0
var _zoom := -1.0
var _look: Variant = null
var _select_factory := false
var _start_tier := 0
## Scripted arrivals still to come (see _apply_start).
var _events: Array = []


func _ready() -> void:
	Sfx.ambient()
	_parse_args()
	level = _load_level("res://levels/%s.json" % level_name)
	world = Node3D.new()
	world.name = "World"
	add_child(world)
	_build_terrain()
	view = WorldView.new()
	view.name = "View"
	add_child(view)
	view.setup(self, level_name)
	_spawn_buildings()
	if _start_tier > 0:
		for b in buildings:
			if b.kind == "factory":
				b.tier = _start_tier
	gold[Team.PLAYER] = float(level.start_gold.player)
	gold[Team.ENEMY] = float(level.start_gold.enemy)
	_apply_start()

	var hq_pos := team_hq_position(Team.PLAYER)
	view.look_at_world(Vector3(hq_pos.x + 10.0, 0.0, hq_pos.z))
	if view.river and _look == null and _zoom < 0.0:
		for site in buildings:
			if site.team == Team.PLAYER and site.kind == "factory":
				view.look_at_world(hq_pos.lerp(site.position,0.5))
				view.camera.target_zoom = IsoCamera.NATIVE * 0.47
				view.camera.zoom = Vector2.ONE * view.camera.target_zoom
				break
	if _look != null:
		view.look_at_world(_look)
	if _zoom > 0.0:
		view.camera.target_zoom = _zoom * IsoCamera.NATIVE
		view.camera.zoom = Vector2.ONE * view.camera.target_zoom

	ais[Team.ENEMY] = _make_ai(Team.ENEMY)
	if autoplay:
		ais[Team.PLAYER] = _make_ai(Team.PLAYER)
		Engine.time_scale = 3.0

	if _select_factory:
		for b in buildings:
			if b.kind == "factory" and b.team == Team.PLAYER:
				selected_building = b
				set_rally(b, b.global_position + Vector3(8, 0, 4))
				break

	hud = Hud.new()
	if level_name == "level_01":
		hud.layer = 6  # Keep the daylight grade below the interface.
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
		elif arg.begins_with("--zoom="):
			_zoom = arg.trim_prefix("--zoom=").to_float()
		elif arg.begins_with("--level="):
			level_name = arg.trim_prefix("--level=")
		elif arg.begins_with("--tier="):
			_start_tier = clampi(arg.trim_prefix("--tier=").to_int(), 1, Defs.MAX_TIER)
		elif arg == "--select-factory":
			_select_factory = true
		elif arg.begins_with("--look="):
			var xz := arg.trim_prefix("--look=").split(",")
			_look = Vector3(xz[0].to_float(), 0.0, xz[1].to_float())


## Per-level head starts (all optional in the level file):
##   "start_tech": {"player": n, "enemy": n}
##   "air": {"player": {"bomber": 2, ...}, "enemy": {...}}      aircraft already in reserve
##   "units": [{"team", "type", "tier", "cell"}]                 tanks already on the field
##   "turrets": [{"team", "kind", "cell"}]                       defences already built
##   "ai": {"income": 1.5, "doctrine": "...", "wave": 6,         enemy income multiplier and how it fights:
##          "focus": ["id"]}                                     see CommanderAI
##   "events": [{"at": s, "repeat": s, "until": s, "grow": n,    tanks arriving at a cell, once or on a timer
##               "on_capture": "id", "team", "cell", "say",      ("grow" adds tanks to each repeat), or when the
##               "units": [{"type", "tier", "n"}]}]              player captures the building with that id
##   "rules": {"player": {...}, "enemy": {...}}                  what each side may use: lists "turrets",
##                                                               "aircraft" and "lab", and "ufo": false.
##                                                               Anything left out is allowed.
func _apply_start() -> void:
	var tech_start: Dictionary = level.get("start_tech", {})
	for side: String in tech_start:
		tech[Team.from_string(side)] = float(tech_start[side])
	var air_start: Dictionary = level.get("air", {})
	for side: String in air_start:
		var d: Dictionary = air_start[side]
		for k: String in d:
			air[Team.from_string(side)][k] = int(d[k])
	for entry: Dictionary in level.get("turrets", []):
		var c: Array = entry.cell
		var tr := Turret.new()
		tr.setup(self, String(entry.kind), Vector2i(int(c[0]), int(c[1])), Team.from_string(String(entry.team)))
		world.add_child(tr)
		turrets.append(tr)
		astar.set_point_solid(tr.cell, true)
	for entry: Dictionary in level.get("units", []):
		var c: Array = entry.cell
		_add_tank(Team.from_string(String(entry.team)), String(entry.type), int(entry.get("tier", 1)), Vector2i(int(c[0]), int(c[1])))
	income_mult[Team.ENEMY] = float(level.get("ai", {}).get("income", 1.0))
	_events = level.get("events", []).duplicate(true)


func _add_tank(t: int, kind: String, tier: int, c: Vector2i) -> Tank:
	var tk := Tank.new()
	tk.setup(self, t, kind, tier)
	world.add_child(tk)
	tk.global_position = Defs.cell_to_world(nearest_free_cell(c))
	tk.global_position.y = height_at(tk.global_position)
	tk.face(team_hq_position(Team.ENEMY if t == Team.PLAYER else Team.PLAYER) - tk.global_position)
	units.append(tk)
	return tk


## Timed arrivals. An event with "repeat" comes back, "grow" tanks stronger, until "until".
func _run_events() -> void:
	for e: Dictionary in _events.duplicate():
		if not e.has("at") or time < float(e.at):
			continue
		_fire_event(e)
		e.fired = int(e.get("fired", 0)) + 1
		e.at = float(e.at) + float(e.get("repeat", 0.0))
		if not e.has("repeat") or float(e.at) > float(e.get("until", INF)):
			_events.erase(e)


func _fire_event(e: Dictionary) -> void:
	var t := Team.from_string(String(e.team))
	var c: Array = e.cell
	var extra := int(e.get("fired", 0)) * int(e.get("grow", 0))
	var specs: Array = e.units
	var cells := formation_cells(Vector2i(int(c[0]), int(c[1])), specs.reduce(func(n: int, u: Dictionary) -> int: return n + int(u.n) + extra, 0))
	var i := 0
	for u: Dictionary in specs:
		for _k in int(u.n) + extra:
			var tk := _add_tank(t, String(u.type), int(u.get("tier", 1)), cells[i])
			i += 1
			if ai_for(t) != null:
				ai_for(t).assign_tank(tk)
	if e.has("say"):
		hud.toast(String(e.say), Team.color(t))
		Sfx.ui("alert")


func allows_turret(t: int, kind: String) -> bool:
	return _rules(t).get("turrets", Defs.TURRET_ORDER).has(kind)


func allows_air(t: int, kind: String) -> bool:
	return _rules(t).get("aircraft", Defs.AIRCRAFT_ORDER).has(kind)


func allows_ufo(t: int) -> bool:
	return bool(_rules(t).get("ufo", true))


## What an airfield of this side can build, in switching order.
func planes(t: int) -> Array:
	return Defs.PLANES.filter(func(k: String) -> bool: return allows_air(t, k))


## What a Super Lab of this side can build, in switching order.
func lab_units(t: int) -> Array:
	return Defs.LAB_UNITS.filter(func(k: String) -> bool: return _rules(t).get("lab", Defs.LAB_UNITS).has(k))


func _rules(t: int) -> Dictionary:
	return level.get("rules", {}).get("player" if t == Team.PLAYER else "enemy", {})


func objective() -> Dictionary:
	return level.get("goal", {"type": "capture_hq"})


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
	_update_cursor()
	_run_events()
	if String(objective().get("type", "")) == "survive":
		_check_end()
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
		air_total(Team.PLAYER), air_total(Team.ENEMY)]


func _take_screenshot() -> void:
	var path := _shot_path
	_shot_path = ""
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("[shot] saved " + path)
	get_tree().quit()


# --- World setup -----------------------------------------------------------

## Walkability from the ASCII map; the visuals are the pre-rendered map.
func _build_terrain() -> void:
	var rows: Array = level.map
	map_size = Vector2i(String(rows[0]).length(), rows.size())
	astar.region = Rect2i(Vector2i.ZERO, map_size)
	astar.cell_size = Vector2.ONE
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.update()
	for y in map_size.y:
		var row: String = rows[y]
		for x in map_size.x:
			if row[x] == "#" or row[x] == "~":
				astar.set_point_solid(Vector2i(x, y), true)
			elif row[x] == "T":
				# Paths go around woods when there's a reasonable way round.
				astar.set_point_weight_scale(Vector2i(x, y), 1.8)
	_build_heights()


## High-ground cells sit at HIGH_GROUND; a blur gives their edges a slope one cell wide.
func _build_heights() -> void:
	var raw := PackedFloat32Array()
	raw.resize(map_size.x * map_size.y)
	for y in map_size.y:
		var row: String = level.map[y]
		for x in map_size.x:
			raw[y * map_size.x + x] = Defs.HIGH_GROUND if row[x] == "^" else 0.0
	_heights = raw.duplicate()
	for y in map_size.y:
		for x in map_size.x:
			if raw[y * map_size.x + x] > 0.0:
				continue
			# Ground next to a plateau rises halfway toward it.
			var m := 0.0
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var c := Vector2i(x + dx, y + dy)
					if in_bounds(c):
						m = maxf(m, raw[c.y * map_size.x + c.x])
			_heights[y * map_size.x + x] = m * 0.3


func terrain_at(c: Vector2i) -> String:
	if not in_bounds(c):
		return "#"
	return String(level.map[c.y])[c.x]


## Ground height at a world point, interpolated between cell centres.
func height_at(p: Vector3) -> float:
	if _heights.is_empty():
		return 0.0
	var fx := p.x / Defs.TILE - 0.5
	var fz := p.z / Defs.TILE - 0.5
	var x0 := clampi(floori(fx), 0, map_size.x - 1)
	var z0 := clampi(floori(fz), 0, map_size.y - 1)
	var x1 := mini(x0 + 1, map_size.x - 1)
	var z1 := mini(z0 + 1, map_size.y - 1)
	var tx := clampf(fx - x0, 0.0, 1.0)
	var tz := clampf(fz - z0, 0.0, 1.0)
	var a := lerpf(_heights[z0 * map_size.x + x0], _heights[z0 * map_size.x + x1], tx)
	var b := lerpf(_heights[z1 * map_size.x + x0], _heights[z1 * map_size.x + x1], tx)
	return lerpf(a, b, tz)


func in_woods(p: Vector3) -> bool:
	return terrain_at(Defs.world_to_cell(p)) == "T"


func _spawn_buildings() -> void:
	for entry in level.buildings:
		var d: Dictionary = entry
		var cell_arr: Array = d.cell
		var b := Building.new()
		b.setup(self, String(d.type), Vector2i(int(cell_arr[0]), int(cell_arr[1])), Team.from_string(String(d.team)),
			String(d.get("tank", "battle")))
		b.plane = String(d.get("plane", "bomber"))
		b.id = String(d.get("id", ""))
		b.tier = int(d.get("tier", b.tier))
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
					# A little jitter breaks ties randomly; a fixed scan order would always favour one side
					# of the map.
					var d := float(dx * dx + dy * dy) + randf() * 0.5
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


## Reserve a destination near `c` for tank `t`: the closest walkable cell no other tank is heading to,
## preferring cells without claimed neighbours so parked tanks don't sit bumper to bumper.
func claim_cell(t: Tank, c: Vector2i) -> Vector2i:
	release_claim(t)
	c = nearest_free_cell(c)
	var best := c
	var best_s := INF
	for dy in range(-4, 5):
		for dx in range(-4, 5):
			var n := c + Vector2i(dx, dy)
			if not is_walkable(n) or _claimed_by_other(n, t):
				continue
			var crowd := 0
			for ny in range(-1, 2):
				for nx in range(-1, 2):
					if (nx != 0 or ny != 0) and _claimed_by_other(n + Vector2i(nx, ny), t):
						crowd += 1
			var s := Vector2(dx, dy).length() + crowd * 0.9 + randf() * 0.3
			if s < best_s:
				best_s = s
				best = n
	_claims[best] = t
	return best


func release_claim(t: Tank) -> void:
	for k: Vector2i in _claims.keys():
		if _claims[k] == t:
			_claims.erase(k)


func _claimed_by_other(c: Vector2i, t: Tank) -> bool:
	if not _claims.has(c):
		return false
	var o: Variant = _claims[c]
	if not is_instance_valid(o) or not (o as Tank).is_alive():
		_claims.erase(c)
		return false
	return o != t


## Push vector keeping units of the same layer (ground/air) from stacking.
func separation(u: Unit) -> Vector3:
	var push := Vector3.ZERO
	var min_d := 2.6 if u.is_air else 1.9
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
	t.setup(self, f.team, f.tank_type, f.tier)
	t.source = f
	world.add_child(t)
	t.global_position = Defs.cell_to_world(nearest_free_cell(f.exit_cell()))
	t.face(Vector3(f.exit_side, 0, 0))
	units.append(t)
	Fx.ring(world, t.global_position + Vector3.UP * 0.1, Team.color(t.team), 1.5)
	(f.view as BuildingView).on_produced()
	var ai := ai_for(f.team)
	if ai != null and f.rally == null:
		ai.on_tank_spawned(t)
	else:
		t.move_to(f.rally_point())


## Raise a factory one tier with tech points. Returns false if it can't be afforded or is maxed.
func upgrade_factory(t: int, f: Building) -> bool:
	var cost := f.upgrade_cost()
	if f.kind != "factory" or f.team != t or cost < 0 or float(tech[t]) < cost:
		return false
	tech[t] = float(tech[t]) - cost
	f.tier += 1
	Fx.ring(world, f.global_position, Team.color(t), 4.0)
	return true


## Production speed multiplier for a side: 1 plus a boost per Power Plant it holds.
func production_speed(t: int) -> float:
	var n := 0
	for b in buildings:
		if b.team == t and b.kind == "power":
			n += 1
	return 1.0 + Defs.POWER_BOOST * mini(n, Defs.POWER_MAX)


func count_from(b: Building) -> int:
	var n := 0
	for u in units:
		if u is Tank and (u as Tank).source == b and u.team == b.team:
			n += 1
	return n


func air_total(t: int) -> int:
	var n := 0
	for k: String in air[t]:
		n += int(air[t][k])
	return n


func tech_rate(t: int) -> float:
	var n := 0
	for b in buildings:
		if b.team == t and b.kind == "tech":
			n += 1
	return n * Defs.TECH_RATE


func spawn_ufo(hq: Building) -> void:
	var u := Ufo.new()
	u.setup(self, hq.team, hq)
	world.add_child(u)
	u.global_position = hq.global_position + Vector3.UP * 2.5
	units.append(u)
	(hq.view as BuildingView).on_produced()


func on_entity_destroyed(e: Entity) -> void:
	if e is Unit:
		units.erase(e)
		selection.erase(e)
		if e is Tank:
			release_claim(e as Tank)
	elif e is Turret:
		turrets.erase(e)
		astar.set_point_solid((e as Turret).cell, false)


func on_building_captured(b: Building, old_team: int) -> void:
	if b.team == Team.PLAYER:
		hud.toast("%s captured" % b.display_name(), Team.color(Team.PLAYER))
		Sfx.ui("capture")
	elif old_team == Team.PLAYER:
		hud.toast("%s lost!" % b.display_name(), Team.color(Team.ENEMY))
		Sfx.ui("alert")
	if b.id != "":
		if b.team == Team.PLAYER:
			for e: Dictionary in _events.duplicate():
				if String(e.get("on_capture", "")) == b.id:
					_fire_event(e)
					_events.erase(e)
		_check_end()
	if b.kind == "hq":
		# The HQ's UFO is tied to it and goes down with it.
		for u in units.duplicate():
			if u is Ufo and (u as Ufo).home == b and u.team == old_team:
				u.take_damage(u.hp + 1.0, b.team)
		_check_end()
	if build_mode != "":
		_refresh_markers()


## Losing all your HQs always loses. Winning depends on the level's goal:
##   capture_hq (default)  take every enemy HQ
##   capture               own every building whose "id" is listed in goal.ids
##   survive               hold out (keep an HQ) for goal.seconds
func _check_end() -> void:
	var has := {Team.PLAYER: false, Team.ENEMY: false}
	for b in buildings:
		if b.kind == "hq" and has.has(b.team):
			has[b.team] = true
	if not has[Team.PLAYER]:
		_end(false)
		return
	var goal := objective()
	match String(goal.get("type", "capture_hq")):
		"capture_hq":
			if not has[Team.ENEMY]:
				_end(true)
		"capture":
			var ids: Array = goal.get("ids", [])
			for b in buildings:
				if ids.has(b.id) and b.team != Team.PLAYER:
					return
			_end(true)
		"survive":
			if time >= float(goal.get("seconds", 600)):
				_end(true)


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
	gold[t] = float(gold[t]) + amount * float(income_mult[t])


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
			if not u._in_range(e):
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


## `unit_mult` scales the damage to units (tanks, aircraft) only, e.g. artillery built for structures.
## Burns every hostile ground entity in a cone from `from` along `forward`. Ignores armour. Buildings in
## range always burn: they're too big to miss.
## The nearest hostile ground unit or turret within `rng` of `from`, leaving out `skip`, for lightning to jump to.
func chain_target(t: int, from: Vector3, rng: float, skip: Array[Entity]) -> Entity:
	var best: Entity = null
	var best_d := rng
	for list: Array in [units, turrets]:
		for e: Entity in list:
			if not is_instance_valid(e) or not e.is_alive() or e.is_air or not Team.hostile(t, e.team) or skip.has(e):
				continue
			var d := e.flat_distance_to(from)
			if d <= best_d:
				best_d = d
				best = e
	return best


func burn_cone(t: int, from: Vector3, forward: Vector3, rng: float, cone: float, amount: float) -> void:
	for list: Array in [units, turrets, buildings]:
		for e: Entity in list.duplicate():
			if not is_instance_valid(e) or not e.is_alive() or e.is_air or not Team.hostile(t, e.team):
				continue
			if e.flat_distance_to(from) > rng:
				continue
			var to := e.global_position - from
			to.y = 0.0
			if e is Building or to.length() < 0.5 or rad_to_deg(forward.angle_to(to.normalized())) <= cone:
				e.take_damage(amount, t)


func damage_area(t: int, p: Vector3, r: float, amount: float, unit_mult := 1.0) -> void:
	for list: Array in [units.duplicate(), turrets.duplicate(), buildings]:
		for e: Entity in list:
			if is_instance_valid(e) and e.is_alive() and Team.hostile(t, e.team) and e.flat_distance_to(p) <= r:
				e.take_damage(amount * (unit_mult if e is Unit else 1.0), t)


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
	if float(gold[t]) < cost or not can_build_at(t, c) or not allows_turret(t, kind):
		return false
	gold[t] = float(gold[t]) - cost
	var tr := Turret.new()
	tr.setup(self, kind, c, t)
	world.add_child(tr)
	turrets.append(tr)
	astar.set_point_solid(c, true)
	Fx.ring(world, tr.global_position + Vector3.UP * 0.1, Team.color(t), 1.6)
	if t == Team.PLAYER:
		Sfx.ui("build")
	return true


func bomb_landed(t: int, p: Vector3) -> void:
	var d: Dictionary = Defs.AIRCRAFT.bomber
	damage_area(t, p, float(d.radius), float(d.damage))
	Fx.heavy_impact(world, p, 2.4)


## Set down a tank from the air, as near to `c` as there's room.
func drop_tank(t: int, kind: String, tier: int, c: Vector2i) -> void:
	var tk := Tank.new()
	tk.setup(self, t, kind, tier)
	world.add_child(tk)
	tk.global_position = Defs.cell_to_world(nearest_free_cell(c))
	units.append(tk)
	Fx.ring(world, tk.global_position + Vector3.UP * 0.1, Team.color(t), 1.5)
	var ai := ai_for(t)
	if ai != null:
		ai.on_tank_spawned(tk)


## Send one aircraft from a side's reserve at a ground point.
func call_air(t: int, kind: String, point: Vector3) -> bool:
	if int(air[t].get(kind, 0)) <= 0:
		return false
	air[t][kind] = int(air[t][kind]) - 1
	point = Vector3(point.x, 0.0, point.z)
	match kind:
		"fighter":
			var s := FighterStrike.new()
			s.game = self
			s.team = t
			s.point = point
			world.add_child(s)
		"bomber":
			var b := BomberRun.new()
			b.setup_gunship(self, t, point, "bomber")
			world.add_child(b)
			units.append(b)
		"drone":
			var d := DroneSwarm.new()
			d.game = self
			d.team = t
			d.point = point
			world.add_child(d)
		"gunship", "dropship":
			var g: Gunship = Gunship.new() if kind == "gunship" else Dropship.new()
			g.setup_gunship(self, t, point, kind)
			world.add_child(g)
			var side := -1.0 if t == Team.PLAYER else 1.0
			g.global_position = point + Vector3(side * 45.0, 4.5, randf_range(-6.0, 6.0))
			Sfx.at("rotor", point)
			units.append(g)
	return true


func call_strike(t: int, point: Vector3) -> bool:
	return call_air(t, "fighter", point)


# --- Player input ----------------------------------------------------------

func begin_build(kind: String) -> void:
	if game_over or not allows_turret(Team.PLAYER, kind):
		return
	air_mode = ""
	build_mode = kind
	_refresh_markers()
	hud.set_hint("Place a %s next to any of your buildings or turrets. Shift-click to place several. Right-click cancels." % String(Defs.TURRETS[kind].name))


func begin_strike() -> void:
	begin_air("fighter")


func begin_air(kind: String) -> void:
	if game_over or not allows_air(Team.PLAYER, kind):
		return
	var d: Dictionary = Defs.AIRCRAFT[kind]
	if int(air[Team.PLAYER][kind]) <= 0:
		var where := "a radar" if kind == "fighter" else "an airfield set to build them"
		hud.toast("No %s ready. Hold %s." % [String(d.name).to_lower(), where], Color(1, 0.6, 0.4))
		return
	build_mode = ""
	_clear_markers()
	air_mode = kind
	hud.set_hint("Click the ground to send the %s. Right-click cancels." % String(d.name).to_lower())


func cancel_modes() -> void:
	build_mode = ""
	air_mode = ""
	_clear_markers()
	if hud:
		hud.set_hint("")


func _clear_markers() -> void:
	view.set_build_cells([])


func _refresh_markers() -> void:
	_marker_timer = 0.4
	view.set_build_cells(buildable_cells(Team.PLAYER) if build_mode != "" else [])


## Highlights the cell under the cursor in build mode: green if a turret can go there, red if not.
func _update_ghost() -> void:
	if build_mode == "":
		view.set_ghost(Vector2i(-1, -1), false)
		return
	var c := Defs.world_to_cell(ground_point(get_viewport().get_mouse_position()))
	var ok := can_build_at(Team.PLAYER, c) and float(gold[Team.PLAYER]) >= int(Defs.TURRETS[build_mode].cost)
	view.set_ghost(c, ok)


## Crosshair over anything the selected units would attack.
func _update_cursor() -> void:
	var aiming := not selection.is_empty() and build_mode == "" and air_mode == "" \
		and entity_at_screen(get_viewport().get_mouse_position(), Team.PLAYER) != null
	Input.set_default_cursor_shape(Input.CURSOR_CROSS if aiming else Input.CURSOR_ARROW)


func _exit_tree() -> void:
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)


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
			KEY_4:
				begin_build("mortar")
			KEY_5:
				begin_build("flame")
			KEY_6:
				begin_build("missile")
			KEY_T:
				begin_air("dropship")
			KEY_R:
				begin_air("drone")
			KEY_X:
				hud.switch_selected()
			KEY_F:
				begin_air("fighter")
			KEY_B:
				begin_air("bomber")
			KEY_G:
				begin_air("gunship")
			KEY_Q:
				_select_all_tanks()
			KEY_E:
				select_ufo()
			KEY_ESCAPE:
				if build_mode != "" or air_mode != "":
					cancel_modes()
				else:
					hud.toggle_pause()
			KEY_P:
				hud.toggle_pause()
			KEY_U:
				if selected_building != null and not upgrade_factory(Team.PLAYER, selected_building) and selected_building.kind == "factory":
					hud.toast("Not enough tech points." if selected_building.upgrade_cost() > 0 else "Already at the top tier.", Color(1, 0.6, 0.4))
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if build_mode != "":
					_try_place_at(mb.position)
				elif air_mode != "":
					_try_strike_at(mb.position)
				else:
					_drag_start = mb.position
					drag_active = true
					drag_rect = Rect2(mb.position, Vector2.ZERO)
			elif drag_active:
				drag_active = false
				_finish_selection(mb.position, mb.shift_pressed)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			if build_mode != "" or air_mode != "":
				cancel_modes()
			else:
				_issue_order(mb.position)
	elif event is InputEventMouseMotion and drag_active:
		drag_rect = Rect2(_drag_start, Vector2.ZERO).expand((event as InputEventMouseMotion).position)


func ground_point(mpos: Vector2) -> Vector3:
	return view.ground_point(mpos)


## The entity under the cursor. With `hostile_to` set, only entities hostile to that team count,
## so attack orders aren't swallowed by your own units standing near the target.
func entity_at_screen(mpos: Vector2, hostile_to := -99) -> Entity:
	var best: Entity = null
	var best_d := 34.0
	for list: Array in [units, turrets]:
		for e: Entity in list:
			if hostile_to != -99 and not Team.hostile(hostile_to, e.team):
				continue
			var d := view.to_viewport(e.aim_point()).distance_to(mpos)
			if d < best_d:
				best_d = d
				best = e
	if best != null:
		return best
	return building_at_screen(mpos, hostile_to)


## The building drawn under the cursor, walls and roof included; the front one where two overlap.
## With `hostile_to` set, only buildings hostile to that team count.
func building_at_screen(mpos: Vector2, hostile_to := -99) -> Building:
	var best: Building = null
	var best_y := -INF
	for b in buildings:
		if hostile_to != -99 and not Team.hostile(hostile_to, b.team):
			continue
		var r := b.footprint_rect()
		var top := float(Defs.BUILDINGS[b.kind].height)
		var outline := PackedVector2Array()
		for corner: Vector2 in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
			var base := Vector3(corner.x, b.global_position.y, corner.y)
			outline.append(view.to_viewport(base))
			outline.append(view.to_viewport(base + Vector3.UP * top))
		if not Geometry2D.is_point_in_polygon(mpos, Geometry2D.convex_hull(outline)):
			continue
		var y := view.to_viewport(b.global_position).y
		if y > best_y:
			best_y = y
			best = b
	return best


func _try_place_at(mpos: Vector2) -> void:
	var c := Defs.world_to_cell(ground_point(mpos))
	if not can_build_at(Team.PLAYER, c):
		hud.toast("Turrets must touch one of your buildings or turrets, on open ground.", Color(1, 0.8, 0.5))
		Sfx.ui("denied")
	elif not place_turret(Team.PLAYER, build_mode, c):
		hud.toast("Not enough gold.", Color(1, 0.5, 0.4))
		Sfx.ui("denied")
	elif Input.is_key_pressed(KEY_SHIFT):
		_refresh_markers()
	else:
		cancel_modes()


func _try_strike_at(mpos: Vector2) -> void:
	if call_air(Team.PLAYER, air_mode, ground_point(mpos)):
		cancel_modes()


## Point where a factory's new tanks gather (snapped to the nearest open cell).
func set_rally(f: Building, p: Vector3) -> void:
	var c := nearest_free_cell(Defs.world_to_cell(p))
	f.rally = Defs.cell_to_world(c)
	Fx.ring(world, f.rally, Team.color(f.team), 1.4)


func _select(u: Unit) -> void:
	if not selection.has(u):
		selection.append(u)
		u.set_selected(true)


func _clear_selection() -> void:
	for u in selection:
		if is_instance_valid(u):
			u.set_selected(false)
	selection.clear()


## Select the player's UFO(s) and centre the camera on them.
func select_ufo() -> void:
	var ufos: Array[Unit] = []
	for u in units:
		if u.team == Team.PLAYER and u is Ufo:
			ufos.append(u)
	if ufos.is_empty():
		return
	_clear_selection()
	selected_building = null
	for u in ufos:
		_select(u)
	view.look_at_world(Vector3(ufos[0].global_position.x, 0.0, ufos[0].global_position.z))


func _select_all_tanks() -> void:
	_clear_selection()
	selected_building = null
	for u in units:
		if u.team == Team.PLAYER and not u.is_air:
			_select(u)


func _finish_selection(mpos: Vector2, additive: bool) -> void:
	var rect := Rect2(_drag_start, Vector2.ZERO).expand(mpos)
	if not additive:
		_clear_selection()
	if rect.size.length() < 8.0:
		var best: Unit = null
		var best_d := 34.0
		for u in units:
			if u.team != Team.PLAYER:
				continue
			var d := view.to_viewport(u.aim_point()).distance_to(mpos)
			if d < best_d:
				best_d = d
				best = u
		if best != null:
			_select(best)
			selected_building = null
		elif not additive:
			# No unit there: pick the building under the cursor, whoever owns it, to show its info.
			selected_building = building_at_screen(mpos)
			if selected_building != null:
				Sfx.ui("click")
		return
	for u in units:
		if u.team == Team.PLAYER and rect.has_point(view.to_viewport(u.aim_point())):
			_select(u)
	if not selection.is_empty():
		selected_building = null


func _issue_order(mpos: Vector2) -> void:
	if selection.is_empty():
		if selected_building != null and selected_building.kind == "factory" and selected_building.team == Team.PLAYER:
			set_rally(selected_building, ground_point(mpos))
			Sfx.ui("ack")
		return
	var target := entity_at_screen(mpos, Team.PLAYER)
	if target != null:
		for u in selection:
			if u.can_attack(target):
				u.attack(target)
			else:
				u.move_to(target.global_position)
		var size := 1.5
		if target is Building:
			size = (target as Building).size.x * Defs.TILE * 0.7
		Fx.ring(world, target.global_position + Vector3.UP * 0.15, Color(1.0, 0.35, 0.3), size)
		Sfx.ui("ack_attack")
		return
	var point := ground_point(mpos)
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
	Sfx.ui("ack")
