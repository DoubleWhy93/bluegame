class_name Building
extends Entity
## A fixed map structure. Buildings are never destroyed: at 0 HP they switch to whichever side dealt them
## the most damage since they last changed hands (not whoever landed the last hit).

var kind := ""
var cell := Vector2i.ZERO
var size := Vector2i.ONE
var timer := 0.0
## +1 if units leave through the east side, -1 for west (always faces the map center).
var exit_side := 1
## Factories: the one tank type this factory builds (fixed, from the level) and its tier (1-3, raised
## with tech points, reset on capture).
var tank_type := "battle"
var tier := 1
## Factories: where new tanks drive to (world point), or null for the default spot outside the door.
var rally: Variant = null
## Airfields: the aircraft this airfield builds (one of Defs.PLANES; starts as set in the level).
var plane := "bomber"
## Name used by level goals (e.g. "capture the lab"); empty for most buildings.
var id := ""
## Damage taken from each side since the last capture (team -> HP removed). Decides who captures it.
var damage_by := {}


func setup(p_game: Game, p_kind: String, p_cell: Vector2i, p_team: int, p_tank := "battle") -> void:
	game = p_game
	kind = p_kind
	tank_type = p_tank
	if p_kind == "lab":
		tank_type = "elite"
	cell = p_cell
	team = p_team
	var def: Dictionary = Defs.BUILDINGS[kind]
	size = def.size
	max_hp = def.hp
	hp = max_hp
	bar_height = float(def.height) + 1.0
	radius = 0.0
	position = Vector3((cell.x + size.x * 0.5) * Defs.TILE, 0.0, (cell.y + size.y * 0.5) * Defs.TILE)
	position.y = game.height_at(position)
	exit_side = 1 if position.x < game.map_size.x * Defs.TILE * 0.5 else -1
	view = BuildingView.new()
	(view as BuildingView).setup(self)
	match kind:
		"hq":
			timer = Defs.HQ_UFO_INTERVAL * 0.5
		"factory":
			timer = production_interval() * 0.7


## What this lab or airfield may build under the mission's rules, in switching order.
func _outputs() -> Array:
	if team == Team.NEUTRAL:
		return []
	return game.lab_units(team) if kind == "lab" else game.planes(team)


## Labs and airfields can build more than one thing, if the mission allows it.
func can_switch() -> bool:
	return (kind == "lab" or kind == "airfield") and _outputs().size() > 1


func _next_output() -> String:
	var options := _outputs()
	return options[(options.find(tank_type if kind == "lab" else plane) + 1) % options.size()]


## Name of what this lab or airfield would build after switch_output().
func next_output_name() -> String:
	if kind == "lab":
		return String(Defs.tank_stats(_next_output(), 1).name)
	return String(Defs.AIRCRAFT[_next_output()].name)


## Move on to the next thing this lab or airfield builds. Work in progress is lost.
func switch_output() -> void:
	timer = 0.0
	if kind == "lab":
		tank_type = _next_output()
	else:
		plane = _next_output()


## Whether this lab or airfield has something it's allowed to build, moving on to it if the current output
## isn't: a captured building keeps what it was set to, which this side may not be able to use.
func _has_output() -> bool:
	var options := _outputs()
	if options.is_empty():
		return false
	if not options.has(tank_type if kind == "lab" else plane):
		switch_output()
	return true


func display_name() -> String:
	if kind == "factory":
		return "%s Factory" % String(Defs.TANKS[tank_type].name)
	if kind == "airfield":
		return "%s Airfield" % String(Defs.AIRCRAFT[plane].name)
	if kind == "lab":
		return "Super Lab (%s)" % String(Defs.tank_stats(tank_type, 1).name)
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


func production_interval() -> float:
	match kind:
		"lab":
			return Defs.LAB_INTERVAL
		"airfield":
			return float(Defs.AIRCRAFT[plane].interval)
		"radar":
			return float(Defs.AIRCRAFT.fighter.interval)
	return float(Defs.TANKS[tank_type].interval) * float(Defs.TIER.build_time[tier - 1])


## Tech points to reach the next tier, or -1 at the top tier.
func upgrade_cost() -> int:
	return int(Defs.UPGRADE_COST[tier - 1]) if tier < Defs.MAX_TIER else -1


## Where this factory's new tanks go: the rally point if one is set, else just outside the door.
func rally_point() -> Vector3:
	return rally if rally != null else Defs.cell_to_world(rally_cell())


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
		"factory", "lab", "airfield", "radar":
			return timer / production_interval()
	return -1.0


func _process(delta: float) -> void:
	if team == Team.NEUTRAL:
		return
	if hp < max_hp and game.time - last_hit_time > Defs.REPAIR_DELAY:
		hp = minf(max_hp, hp + max_hp * Defs.REPAIR_RATE * delta)
		if hp >= max_hp:
			# Fully repaired: the damage tally starts over.
			damage_by.clear()
	# Power Plants speed up everything a side produces.
	var boosted := delta * game.production_speed(team)
	match kind:
		"hq":
			if game.allows_ufo(team) and game.count_ufos_from(self) < Defs.HQ_UFO_CAP:
				timer += boosted
			if timer >= Defs.HQ_UFO_INTERVAL:
				timer = 0.0
				game.spawn_ufo(self)
		"factory":
			# No army cap: every factory keeps producing on its own timer.
			timer += boosted
			if timer >= production_interval():
				timer = 0.0
				game.spawn_tank(self)
		"mine":
			game.add_gold(team, Defs.MINE_INCOME * delta)
		"tech":
			game.tech[team] = float(game.tech[team]) + Defs.TECH_RATE * delta
		"lab":
			if not _has_output():
				return
			if game.count_from(self) < Defs.LAB_CAP:
				timer += boosted
			if timer >= production_interval():
				timer = 0.0
				game.spawn_tank(self)
				if game.ai_for(team) != null and can_switch():
					switch_output()
		"radar", "airfield":
			if kind == "airfield" and not _has_output():
				return
			var k := "fighter" if kind == "radar" else plane
			if kind == "radar" and not game.allows_air(team, k):
				return
			if int(game.air[team][k]) < int(Defs.AIRCRAFT[k].max):
				timer += boosted
			if timer >= production_interval():
				timer = 0.0
				game.air[team][k] = int(game.air[team][k]) + 1
				(view as BuildingView).on_produced()
				if team == Team.PLAYER:
					game.hud.toast("%s ready  [%s]" % [String(Defs.AIRCRAFT[k].name), String(Defs.AIRCRAFT[k].key)], Team.color(team))
				if kind == "airfield" and game.ai_for(team) != null and can_switch():
					switch_output()


func take_damage(amount: float, attacker_team: int, from_air := false) -> void:
	if is_alive() and Team.hostile(team, attacker_team):
		# Only HP actually removed counts, so overkill on the final hit doesn't tip the result.
		damage_by[attacker_team] = float(damage_by.get(attacker_team, 0.0)) + minf(amount, hp)
	super.take_damage(amount, attacker_team, from_air)


## The side that has dealt this building the most damage, or `fallback` if nobody has.
func top_damager(fallback: int) -> int:
	var best := fallback
	var best_d := -1.0
	for t: int in damage_by:
		if Team.hostile(team, t) and float(damage_by[t]) > best_d:
			best_d = float(damage_by[t])
			best = t
	return best


func _on_depleted(attacker_team: int) -> void:
	var old_team := team
	team = top_damager(attacker_team)
	damage_by.clear()
	hp = max_hp * Defs.CAPTURE_HP_FRACTION
	timer = 0.0
	# A captured factory starts over: back to tier 1, no rally point.
	tier = 1
	rally = null
	Fx.explosion(game.world, aim_point(), 2.6, Team.color(team))
	Fx.ring(game.world, global_position + Vector3.UP * 0.2, Team.color(team), maxf(size.x, size.y) * Defs.TILE)
	game.on_building_captured(self, old_team)
