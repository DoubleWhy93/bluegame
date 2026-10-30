class_name CommanderAI
extends Node
## Computer commander for one team.
## Tank control is deliberately simple: new tanks walk to a goal building and fight whatever they meet.
## The thinking goes into turret placement, UFO waves, fighter strikes, factory tank mixes and tech upgrades.

var game: Game
var team := Team.ENEMY
var _turret_timer := 4.0
var _strike_timer := 6.0
var _ufo_timer := 1.0
var _ufo_wait := 0.0
var _tech_timer := 5.0


func opponent() -> int:
	return Team.PLAYER if team == Team.ENEMY else Team.ENEMY


func _process(delta: float) -> void:
	_turret_timer -= delta
	if _turret_timer <= 0.0:
		_turret_timer = 2.5
		_think_turrets()
	_strike_timer -= delta
	if _strike_timer <= 0.0:
		_strike_timer = 3.0
		_think_strike()
	_tech_timer -= delta
	if _tech_timer <= 0.0:
		_tech_timer = 4.0
		_think_tech()
	_ufo_wait += delta
	_ufo_timer -= delta
	if _ufo_timer <= 0.0:
		_ufo_timer = 0.5
		_think_ufos()


func on_tank_spawned(t: Tank) -> void:
	assign_tank(t)


## A factory just finished a tank: choose what it builds next, weighted by what the enemy fields.
func on_factory_produced(f: Building) -> void:
	var weights := {"battle": 4.5, "flame": 2.0, "siege": 2.0, "flak": 1.0}
	if game.count_turrets(opponent()) >= 3:
		weights.siege = 3.5
	var their_air := game.count_units(opponent(), true)
	var my_flak := 0
	for u in game.units:
		if u.team == team and u is Tank and (u as Tank).kind == "flak":
			my_flak += 1
	if their_air > 0 and my_flak < 2:
		weights.flak = 4.0
	var total := 0.0
	for w: float in weights.values():
		total += w
	var r := randf() * total
	for kind: String in weights:
		r -= float(weights[kind])
		if r <= 0.0:
			f.tank_type = kind
			return


## Spend tech points upgrading the factory nearest the front.
func _think_tech() -> void:
	var front := game.team_hq_position(opponent())
	var best: Building = null
	var best_d := INF
	for b in game.buildings:
		if b.team != team or b.kind != "factory" or b.upgrade_cost() < 0:
			continue
		var d := b.flat_distance_to(front) + b.tier * 30.0
		if d < best_d:
			best_d = d
			best = b
	if best != null:
		game.upgrade_factory(team, best)


## Send a tank to the nearest building worth taking. Economy buildings and weakened buildings are preferred.
func assign_tank(t: Tank) -> void:
	var best: Building = null
	var best_s := INF
	for b in game.buildings:
		if b.team == team:
			continue
		var s := b.flat_distance_to(t.global_position)
		if b.kind == "mine" or b.kind == "factory":
			s *= 0.7
		if b.team == Team.NEUTRAL:
			s *= 0.85
		if b.hp < b.max_hp * 0.5:
			s *= 0.7
		if s < best_s:
			best_s = s
			best = b
	if best != null:
		t.attack(best)


## UFOs waiting at home launch together once every healthy UFO is ready (or after a short wait),
## so several HQs' UFOs strike as one group. Damaged UFOs fly home to repair.
## UFOs already out in the field pick a new target on their own.
func _think_ufos() -> void:
	var waiting: Array[Ufo] = []
	var healthy := 0
	for u in game.units:
		if u.team != team or not (u is Ufo):
			continue
		var ufo := u as Ufo
		if not ufo.retreating and ufo.hp < ufo.max_hp * 0.3:
			ufo.retreat()
			continue
		if ufo.retreating:
			continue
		healthy += 1
		if not ufo.is_idle():
			continue
		var hq := game.nearest_own_hq(team, ufo.global_position)
		if hq != null and hq.flat_distance_to(ufo.global_position) < 8.0:
			waiting.append(ufo)
		else:
			var tgt := game.ufo_strategic_target(team, ufo.global_position)
			if tgt != null:
				ufo.attack(tgt)
	if waiting.is_empty():
		_ufo_wait = 0.0
	elif waiting.size() >= healthy or _ufo_wait > 15.0:
		var c := Vector3.ZERO
		for u in waiting:
			c += u.global_position
		c /= waiting.size()
		var tgt := game.ufo_strategic_target(team, c)
		if tgt != null:
			for u in waiting:
				u.attack(tgt)
			_ufo_wait = 0.0


## Spend gold on the build point that is closest to the front, or under attack, and least defended.
func _think_turrets() -> void:
	var g: float = game.gold[team]
	if g < 150.0:
		return
	var front := game.team_hq_position(opponent())
	var best_b: Building = null
	var best_cell := Vector2i.ZERO
	var best_s := -INF
	for b in game.buildings:
		if b.team != team:
			continue
		# Only next to buildings, so the AI doesn't creep turret chains across the map.
		for c in game.cells_around(b):
			if not game.is_build_point_free(c):
				continue
			var p := Defs.cell_to_world(c)
			var s := -p.distance_to(front) * 0.3
			if game.time - b.last_hit_time < 8.0:
				s += 50.0
			s -= game.turrets_near(p, 8.0, team) * 4.0
			if s > best_s:
				best_s = s
				best_b = b
				best_cell = c
	if best_b == null:
		return
	var kind := "gun"
	var enemy_ufos := game.count_units(opponent(), true)
	if game.time - best_b.last_air_hit_time < 10.0 or game.count_turrets(team, "aa") < enemy_ufos + 1:
		kind = "aa"
	elif g >= 450.0 and randf() < 0.4:
		kind = "cannon"
	game.place_turret(team, kind, best_cell)


## Use a fighter strike on the densest cluster of enemy units and turrets.
func _think_strike() -> void:
	if int(game.strike_charges[team]) <= 0:
		return
	var r: float = Defs.STRIKE.radius
	var candidates: Array[Vector3] = []
	for u in game.units:
		if u.team == opponent():
			candidates.append(Vector3(u.global_position.x, 0.0, u.global_position.z))
	for tr in game.turrets:
		if tr.team == opponent():
			candidates.append(tr.global_position)
	var best := Vector3.ZERO
	var best_v := 0.0
	for c in candidates:
		var v := 0.0
		for u in game.units:
			if u.team == opponent() and u.flat_distance_to(c) <= r:
				v += 1.5 if u.is_air else 1.0
		for tr in game.turrets:
			if tr.team == opponent() and tr.flat_distance_to(c) <= r:
				v += tr.cost / 100.0
		if v > best_v:
			best_v = v
			best = c
	if best_v >= 3.0:
		game.call_strike(team, best)
