class_name CommanderAI
extends Node
## Computer commander for one team.
## Tank control is deliberately simple: new tanks walk to a goal building and fight whatever they meet.
## The thinking goes into turret placement, UFO waves, fighter strikes and tech upgrades.
## The level's "ai" entry sets its doctrine, which decides where tanks go:
##   expand  grab whatever is nearest and worth having (the default)
##   rush    straight for the opponent's HQs, ignoring neutral buildings
##   raid    after mines and power plants, the opponent's first
##   waves   hold tanks at the front until "wave" of them have gathered, then send them together
## "focus" lists building ids the tanks go for ahead of everything else while the team doesn't own them.

var game: Game
var team := Team.ENEMY
var _turret_timer := 4.0
var _strike_timer := 6.0
var _ufo_timer := 1.0
var _ufo_wait := 0.0
var _tech_timer := 5.0
var _wave_timer := 3.0
var _wave_wait := 0.0
var doctrine := "expand"
var wave := 6
var focus: Array = []


func _ready() -> void:
	# The autoplay stand-in for the player keeps the default doctrine.
	if team == Team.ENEMY:
		var cfg: Dictionary = game.level.get("ai", {})
		doctrine = String(cfg.get("doctrine", doctrine))
		wave = int(cfg.get("wave", wave))
		focus = cfg.get("focus", focus)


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
	if doctrine == "waves":
		_wave_wait += delta
		_wave_timer -= delta
		if _wave_timer <= 0.0:
			_wave_timer = 3.0
			_think_waves()
	_ufo_wait += delta
	_ufo_timer -= delta
	if _ufo_timer <= 0.0:
		_ufo_timer = 0.5
		_think_ufos()


func on_tank_spawned(t: Tank) -> void:
	assign_tank(t)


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
	if doctrine == "waves" and not t.has_meta("sent"):
		var m := _muster()
		if t.flat_distance_to(m) > 10.0:
			t.move_to(m)
		return
	var best := _target_from(t.global_position)
	if best != null:
		t.attack(best)


## Waves gather beside the team's building nearest the opponent.
func _muster() -> Vector3:
	var front := game.team_hq_position(opponent())
	var best: Building = null
	var best_d := INF
	for b in game.buildings:
		if b.team == team and b.flat_distance_to(front) < best_d:
			best_d = b.flat_distance_to(front)
			best = b
	if best == null:
		return front
	var p := best.global_position + (front - best.global_position).normalized() * 9.0
	return Defs.cell_to_world(game.nearest_free_cell(Defs.world_to_cell(p)))


## Launch once enough tanks have gathered, or whatever is there after a long wait.
func _think_waves() -> void:
	var gathered: Array[Tank] = []
	for u in game.units:
		if u.team == team and u is Tank and not u.has_meta("sent"):
			gathered.append(u as Tank)
	if gathered.size() < wave and (_wave_wait < 120.0 or gathered.size() < 2):
		return
	_wave_wait = 0.0
	var tgt := _target_from(_muster())
	for t in gathered:
		t.set_meta("sent", true)
		if tgt != null:
			t.attack(tgt)


func _target_from(p: Vector3) -> Building:
	var best: Building = null
	var best_s := INF
	for b in game.buildings:
		if b.team == team:
			continue
		var s := b.flat_distance_to(p)
		# Prize buildings: closer counts for more the more valuable the building.
		s *= float({"mine": 0.7, "factory": 0.7, "lab": 0.6, "power": 0.75, "airfield": 0.8, "tech": 0.8}.get(b.kind, 1.0))
		if b.team == Team.NEUTRAL:
			s *= 0.85
		if b.hp < b.max_hp * 0.5:
			s *= 0.7
		s *= _bias(b)
		if s < best_s:
			best_s = s
			best = b
	return best


## How this doctrine shifts a building's appeal; lower is more attractive.
func _bias(b: Building) -> float:
	if focus.has(b.id):
		return 0.15
	match doctrine:
		"rush":
			return 0.25 if b.kind == "hq" else (2.5 if b.team == Team.NEUTRAL else 1.0)
		"raid":
			var prize := b.kind == "mine" or b.kind == "power"
			return (0.4 if prize else 1.8) * (1.0 if b.team == Team.NEUTRAL else 0.7)
	return 1.0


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
	elif g >= 500.0 and randf() < 0.25:
		kind = "missile"
	elif g >= 450.0 and randf() < 0.4:
		kind = "cannon"
	elif g >= 300.0 and randf() < 0.35:
		kind = "mortar"
	elif g >= 250.0 and randf() < 0.3:
		kind = "flame"
	if not game.allows_turret(team, kind):
		var options: Array = Defs.TURRET_ORDER.filter(func(k: String) -> bool: return game.allows_turret(team, k))
		if options.is_empty():
			return
		kind = options[0]
	game.place_turret(team, kind, best_cell)


## Use reserve aircraft: fighters and bombers on the densest cluster of enemy units and turrets,
## gunships on enemy ground forces that have little AA cover.
func _think_strike() -> void:
	if int(game.air[team].gunship) > 0:
		var tgt := _gunship_target()
		if tgt != Vector3.INF:
			game.call_air(team, "gunship", tgt)
	if int(game.air[team].dropship) > 0:
		var drop := _dropship_target()
		if drop != Vector3.INF:
			game.call_air(team, "dropship", drop)
	var kind := ""
	for k: String in ["bomber", "drone", "fighter"]:
		if kind == "" and int(game.air[team][k]) > 0:
			kind = k
	if kind == "":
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
	# Bombers don't survive a heavily defended target; fighters and drones can't be stopped.
	if kind == "bomber" and game.aa_threat(best, team) >= 3:
		for k: String in ["drone", "fighter"]:
			if kind == "bomber" and int(game.air[team][k]) > 0:
				kind = k
		if kind == "bomber":
			return
	if best_v >= 3.0:
		game.call_air(team, kind, best)


## Next to an enemy mine or factory with no AA over it, a soft spot behind the lines.
func _dropship_target() -> Vector3:
	for b in game.buildings:
		if b.team == opponent() and (b.kind == "mine" or b.kind == "factory") and game.aa_threat(b.global_position, team) == 0:
			return b.global_position + Vector3(6.0, 0.0, 0.0)
	return Vector3.INF


func _gunship_target() -> Vector3:
	for u in game.units:
		if u.team == opponent() and not u.is_air and game.aa_threat(u.global_position, team) == 0:
			var near := 0
			for o in game.units:
				if o.team == opponent() and not o.is_air and o.flat_distance_to(u.global_position) < 5.0:
					near += 1
			if near >= 3:
				return Vector3(u.global_position.x, 0.0, u.global_position.z)
	return Vector3.INF
