class_name Building
extends Entity
## A fixed map structure. Buildings are never destroyed: at 0 HP they switch to the attacker's team.

var kind := ""
var cell := Vector2i.ZERO
var size := Vector2i.ONE
var timer := 0.0
## +1 if units leave through the east side, -1 for west (always faces the map center).
var exit_side := 1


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
	view = BuildingView.new()
	(view as BuildingView).setup(self)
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
			# No army cap: every factory keeps producing on its own timer.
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
	Fx.explosion(game.world, aim_point(), 2.6, Team.color(team))
	Fx.ring(game.world, global_position + Vector3.UP * 0.2, Team.color(team), maxf(size.x, size.y) * Defs.TILE)
	game.on_building_captured(self, old_team)
