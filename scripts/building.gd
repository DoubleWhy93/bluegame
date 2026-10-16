class_name Building
extends Entity
## A fixed map structure. Buildings are never destroyed: at 0 HP they switch to the attacker's team.

var kind := ""
var cell := Vector2i.ZERO
var size := Vector2i.ONE
var timer := 0.0
## +1 if units leave through the east side, -1 for west (always faces the map center).
var exit_side := 1
var _accent: StandardMaterial3D
var _dish: Node3D
var _label: Label3D


func setup(p_game: Game, p_kind: String, p_cell: Vector2i, p_team: int) -> void:
	game = p_game
	kind = p_kind
	cell = p_cell
	team = p_team
	var def: Dictionary = Defs.BUILDINGS[kind]
	size = def.size
	max_hp = def.hp
	hp = max_hp
	bar_height = float(def.height) + 1.0
	radius = 0.0
	position = Vector3((cell.x + size.x * 0.5) * Defs.TILE, 0.0, (cell.y + size.y * 0.5) * Defs.TILE)
	exit_side = 1 if position.x < game.map_size.x * Defs.TILE * 0.5 else -1
	_accent = Mats.team_accent(Team.color(team))
	_build_visual(def)
	match kind:
		"hq":
			timer = Defs.HQ_UFO_INTERVAL * 0.5
		"factory":
			timer = Defs.FACTORY_TANK_INTERVAL * 0.7


func display_name() -> String:
	return String(Defs.BUILDINGS[kind].name)


func footprint_rect() -> Rect2:
	return Rect2(Vector2(cell) * Defs.TILE, Vector2(size) * Defs.TILE)


func flat_distance_to(p: Vector3) -> float:
	var r := footprint_rect()
	var dx := maxf(maxf(r.position.x - p.x, 0.0), p.x - r.end.x)
	var dz := maxf(maxf(r.position.y - p.z, 0.0), p.z - r.end.y)
	return sqrt(dx * dx + dz * dz)


func aim_point() -> Vector3:
	return global_position + Vector3.UP * 1.2


func closest_point(p: Vector3, inset := 0.0) -> Vector3:
	var r := footprint_rect().grow(-inset)
	return Vector3(clampf(p.x, r.position.x, r.end.x), 0.0, clampf(p.z, r.position.y, r.end.y))


func occupies(c: Vector2i) -> bool:
	return Rect2i(cell, size).has_point(c)


func exit_cell() -> Vector2i:
	var y := cell.y + floori(size.y * 0.5)
	var x := cell.x + size.x if exit_side > 0 else cell.x - 1
	return Vector2i(x, y)


func rally_cell() -> Vector2i:
	return exit_cell() + Vector2i(3 * exit_side, 0)


## 0..1 progress toward the next thing this building produces, or -1 if it produces nothing.
func production_progress() -> float:
	if team == Team.NEUTRAL:
		return -1.0
	match kind:
		"hq":
			return timer / Defs.HQ_UFO_INTERVAL
		"factory":
			return timer / Defs.FACTORY_TANK_INTERVAL
		"radar":
			return timer / Defs.RADAR_INTERVAL
	return -1.0


func _process(delta: float) -> void:
	if _dish:
		_dish.rotate_y(delta * 1.2)
	if team == Team.NEUTRAL:
		return
	match kind:
		"hq":
			if game.count_ufos_from(self) < Defs.HQ_UFO_CAP:
				timer += delta
			if timer >= Defs.HQ_UFO_INTERVAL:
				timer = 0.0
				game.spawn_ufo(self)
		"factory":
			if game.count_units(team, false) < Defs.TANK_CAP:
				timer += delta
			if timer >= Defs.FACTORY_TANK_INTERVAL:
				timer = 0.0
				game.spawn_tank(self)
		"mine":
			game.add_gold(team, Defs.MINE_INCOME * delta)
		"radar":
			if int(game.strike_charges[team]) < Defs.RADAR_MAX_CHARGES:
				timer += delta
			if timer >= Defs.RADAR_INTERVAL:
				timer = 0.0
				game.strike_charges[team] = int(game.strike_charges[team]) + 1


func _on_depleted(attacker_team: int) -> void:
	var old_team := team
	team = attacker_team
	hp = max_hp * Defs.CAPTURE_HP_FRACTION
	timer = 0.0
	Mats.set_team_color(_accent, Team.color(team))
	_label.modulate = Team.color(team).lightened(0.35)
	Fx.explosion(game.world, aim_point(), 2.6, Team.color(team))
	Fx.ring(game.world, global_position + Vector3.UP * 0.2, Team.color(team), maxf(size.x, size.y) * Defs.TILE)
	game.on_building_captured(self, old_team)


# --- Visuals ---------------------------------------------------------------

func _build_visual(def: Dictionary) -> void:
	var w := size.x * Defs.TILE
	var d := size.y * Defs.TILE
	var concrete := Mats.solid(Color(0.43, 0.43, 0.41), 0.05, 0.9)
	Mats.add(self, Mats.box(Vector3(w - 0.1, 0.12, d - 0.1)), _accent, Vector3(0, 0.06, 0))
	Mats.add(self, Mats.box(Vector3(w - 0.4, 0.3, d - 0.4)), concrete, Vector3(0, 0.15, 0))
	match kind:
		"hq":
			_build_hq()
		"factory":
			_build_factory(w)
		"mine":
			_build_mine()
		"radar":
			_build_radar()
	_label = Label3D.new()
	_label.text = String(def.name).to_upper()
	_label.font_size = 40
	_label.outline_size = 12
	_label.pixel_size = 0.012
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.modulate = Team.color(team).lightened(0.35)
	_label.position = Vector3(0, bar_height + 0.7, 0)
	add_child(_label)


func _build_hq() -> void:
	var steel := Mats.solid(Color(0.55, 0.57, 0.6), 0.5, 0.45)
	var dark := Mats.solid(Color(0.18, 0.19, 0.21), 0.4, 0.5)
	Mats.add(self, Mats.box(Vector3(4.2, 2.0, 4.2)), steel, Vector3(0, 1.3, 0))
	Mats.add(self, Mats.box(Vector3(4.3, 0.25, 4.3)), dark, Vector3(0, 2.35, 0))
	Mats.add(self, Mats.box(Vector3(2.8, 0.9, 2.8)), _accent, Vector3(0, 2.9, 0))
	Mats.add(self, Mats.sphere(1.0, true), Mats.glow(Color(0.55, 0.75, 0.9), 0.5), Vector3(0, 3.35, 0))
	Mats.add(self, Mats.cylinder(0.04, 0.06, 2.2), dark, Vector3(1.5, 4.2, 1.5))
	Mats.add(self, Mats.sphere(0.12), Mats.glow(Color(1, 0.2, 0.2), 6.0), Vector3(1.5, 5.3, 1.5), Vector3.ZERO, false)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			Mats.add(self, Mats.cylinder(0.3, 0.35, 2.6), dark, Vector3(sx * 2.2, 1.3, sz * 2.2))


func _build_factory(w: float) -> void:
	var wall := Mats.solid(Color(0.5, 0.48, 0.45), 0.2, 0.8)
	var dark := Mats.solid(Color(0.15, 0.15, 0.16), 0.3, 0.6)
	Mats.add(self, Mats.box(Vector3(4.6, 1.8, 4.6)), wall, Vector3(0, 1.2, 0))
	for i in 3:
		var z := -1.53 + i * 1.53
		Mats.add(self, Mats.prism(Vector3(1.53, 0.8, 4.6)), _accent, Vector3(0, 2.5, z), Vector3(0, 90, 0))
	Mats.add(self, Mats.cylinder(0.3, 0.38, 2.4), dark, Vector3(-1.6 * exit_side, 3.0, -1.6))
	Mats.add(self, Mats.cylinder(0.25, 0.32, 2.0), dark, Vector3(-1.6 * exit_side, 2.8, -0.7))
	# Door faces the side where tanks come out.
	var door_x := (w * 0.5 - 0.65) * exit_side
	Mats.add(self, Mats.box(Vector3(0.12, 1.4, 2.4)), dark, Vector3(door_x, 0.95, 0))
	Mats.add(self, Mats.box(Vector3(0.14, 0.12, 2.4)), Mats.glow(Color(1.0, 0.75, 0.3), 4.0), Vector3(door_x, 1.75, 0), Vector3.ZERO, false)


func _build_mine() -> void:
	var frame := Mats.solid(Color(0.3, 0.3, 0.32), 0.6, 0.4)
	var gold_mat := Mats.solid(Color(1.0, 0.78, 0.25), 1.0, 0.3)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			Mats.add(self, Mats.box(Vector3(0.14, 2.8, 0.14)), frame, Vector3(sx * 0.6, 1.6, sz * 0.6), Vector3(-sz * 6, 0, sx * 6))
	Mats.add(self, Mats.box(Vector3(1.4, 0.35, 1.4)), _accent, Vector3(0, 3.0, 0))
	Mats.add(self, Mats.cylinder(0.35, 0.35, 0.2), frame, Vector3(0, 3.3, 0), Vector3(90, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = cell.x * 97 + cell.y
	for i in 7:
		var a := rng.randf() * TAU
		var r := rng.randf_range(1.0, 1.6)
		var s := rng.randf_range(0.18, 0.32)
		Mats.add(self, Mats.box(Vector3(s, s, s)), gold_mat, Vector3(cos(a) * r, 0.35 + s * 0.5, sin(a) * r), Vector3(rng.randf() * 40, rng.randf() * 90, 0))


func _build_radar() -> void:
	var steel := Mats.solid(Color(0.6, 0.62, 0.65), 0.6, 0.35)
	var dark := Mats.solid(Color(0.2, 0.21, 0.23), 0.4, 0.5)
	Mats.add(self, Mats.box(Vector3(2.4, 0.9, 2.4)), steel, Vector3(0, 0.75, 0))
	Mats.add(self, Mats.cylinder(0.18, 0.25, 1.6), dark, Vector3(0, 2.0, 0))
	_dish = Node3D.new()
	_dish.position = Vector3(0, 2.8, 0)
	add_child(_dish)
	Mats.add(_dish, Mats.cylinder(1.3, 0.25, 0.35), _accent, Vector3(0, 0.3, 0.2), Vector3(-55, 0, 0))
	Mats.add(_dish, Mats.cylinder(0.04, 0.04, 1.2), dark, Vector3(0, 0.6, -0.3), Vector3(-55, 0, 0))
	Mats.add(_dish, Mats.sphere(0.1), Mats.glow(Color(0.5, 1.0, 0.8), 5.0), Vector3(0, 1.0, -0.6), Vector3.ZERO, false)
