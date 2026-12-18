class_name Tank
extends Unit
## Ground unit produced by factories. Follows grid paths and can fire on the move (except siege tanks).
##
## Every tank has a type (Defs.TANKS: battle, flame, siege, flak, arc) and a tier (1-3) set by the factory
## that built it. The turret has to traverse onto a target before firing. Battle tank shells fly and can
## miss, and hits roll penetration against front, side or rear armour depending on where the shot came
## from. Badly damaged tanks lose engine power; destroyed ones leave a burning wreck.

## How far the gun kicks back when it fires (metres), per weapon.
const RECOIL := {"shell": 0.14, "artillery": 0.32, "flak": 0.05, "flame": 0.0, "arc": 0.0}
## Overload (arc tier 3): how long, in seconds, everything a bolt hits holds its fire.
const OVERLOAD_STUN := 1.2 / Defs.PACE

var kind := "battle"
## The factory or lab that built this tank.
var source: Building
var tier := 1
var weapon := "shell"
const TWIN_OFFSET := 0.1
var pen := 100.0
var min_range := 0.0
var splash := 0.0
var cone := 30.0
var arc_jumps := 0
var jump_range := 0.0
var jump_factor := 1.0
var deploy_time := 0.0
var ground_factor := 1.0
var unit_factor := 1.0
var armor_front := 110.0
var armor_side := 60.0
var armor_rear := 40.0
var turret_speed := deg_to_rad(70.0)
## How fast the hull turns (radians/second): a steady rate, so the sprite steps through its directions.
var hull_turn := deg_to_rad(100.0)
## Headings (radians, 0 = north, counter-clockwise), drawn by TankView.
var hull_yaw := 0.0
var turret_yaw := 0.0
var _repath := 0.0
var _ai_timer := 0.0
## Seconds a siege tank has been standing still (it must stop before it can fire).
var _still := 0.0
## Set by a move order: siege tanks drive to the destination instead of stopping to shell targets on the way.
var _move_order := false


func setup(p_game: Game, p_team: int, p_kind := "battle", p_tier := 1) -> void:
	game = p_game
	team = p_team
	kind = p_kind
	tier = p_tier
	var d := Defs.tank_stats(kind, tier)
	weapon = d.weapon
	min_range = float(d.get("min_range", 0.0))
	splash = float(d.get("splash", 0.0))
	cone = float(d.get("cone", 30.0))
	arc_jumps = int(d.get("jumps", 0))
	jump_range = float(d.get("jump_range", 0.0))
	jump_factor = float(d.get("jump_factor", 1.0))
	deploy_time = float(d.get("deploy", 0.0))
	ground_factor = float(d.get("ground_factor", 1.0))
	unit_factor = float(d.get("unit_factor", 1.0))
	max_hp = d.hp
	hp = max_hp
	speed = d.speed
	attack_range = d.range
	damage = d.damage
	fire_interval = d.cooldown
	pen = d.pen
	armor_front = d.armor_front
	armor_side = d.armor_side
	armor_rear = d.armor_rear
	turret_speed = deg_to_rad(float(d.turret_speed))
	hull_turn = deg_to_rad(110.0 - 15.0 * tier) * Defs.PACE * 1.6
	# Upgrade abilities that change stats (see Defs.ABILITIES).
	if kind == "battle" and tier >= 3:
		pen *= 1.7
	if kind == "flame" and tier >= 3:
		attack_range += 1.5
	if kind == "flak" and tier >= 2:
		attack_range += 2.5
	if kind == "arc" and tier >= 2:
		arc_jumps += 2
	radius = 0.6 + 0.08 * tier
	bar_height = 1.7 + 0.15 * tier
	explosion_size = 1.4 + 0.2 * tier
	view = TankView.new()
	(view as TankView).setup(self)


var _flame_shots := 0
var _missile_cooldown := 0.0


func display_name() -> String:
	return "%s T%d" % [String(Defs.tank_stats(kind, tier).name), tier]


## Lower = preferred, INF = can't attack. Each type has its favourite targets.
func target_priority(e: Entity) -> float:
	if kind == "elite":
		# Elites shoot everything; aircraft get its missiles.
		if e.is_air:
			return 0.5
		return 0.0 if e is Unit else (1.0 if e is Turret else 8.0)
	match weapon:
		"flak":
			if e.is_air:
				return -10.0
			return 2.0 if e is Unit else (4.0 if e is Turret else 12.0)
		"artillery":
			if e.is_air:
				return INF
			return -2.0 if e is Turret else (0.0 if e is Building else 4.0)
		"flame":
			if e.is_air:
				return INF
			return 0.0 if e is Unit else (0.5 if e is Turret else 6.0)
		"arc":
			if e.is_air:
				return INF
			return 0.0 if e is Unit else (0.5 if e is Turret else 8.0)
	if e.is_air:
		return INF
	if e is Unit:
		return 0.0
	if e is Turret:
		return 1.5
	return 12.0 if e.team == Team.NEUTRAL else 10.0


func _in_range(e: Entity) -> bool:
	var d := e.flat_distance_to(global_position)
	return d <= effective_range(e) and d >= min_range


## Attack range against `e`, with the high-ground bonus when this tank is well above it.
func effective_range(e: Entity) -> float:
	if not e.is_air and global_position.y - e.global_position.y > Defs.HIGH_GROUND * 0.6:
		return attack_range + Defs.HIGH_RANGE_BONUS
	return attack_range


func move_to(p: Vector3) -> void:
	order_target = null
	_move_order = true
	_set_path(Defs.world_to_cell(p))


func attack(e: Entity) -> void:
	order_target = e
	_move_order = false
	_repath = 1.0
	_set_path(game.approach_cell(e, global_position))


func face(dir: Vector3) -> void:
	hull_yaw = atan2(-dir.x, -dir.z)
	turret_yaw = hull_yaw


func engine_damaged() -> bool:
	return hp < max_hp * Defs.ENGINE_DAMAGE_HP


## Shell hit: which armour plate it struck depends on where the shooter stands relative to the hull.
func receive_shell(amount: float, shell_pen: float, attacker_team: int, from: Vector3) -> void:
	if not is_alive():
		return
	var to_shooter := from - global_position
	to_shooter.y = 0.0
	var forward := Vector3(-sin(hull_yaw), 0.0, -cos(hull_yaw))
	var facing := forward.dot(to_shooter.normalized())
	var armor := armor_side
	var where := "side"
	if facing > 0.5:
		armor = armor_front
		where = "front"
	elif facing < -0.5:
		armor = armor_rear
		where = "rear"
	var chance := clampf(shell_pen / armor, 0.05, 1.0)
	var hit_pos := aim_point()
	if randf() < chance:
		Fx.tank_hit(hit_pos, where == "rear", view as TankView, -to_shooter.normalized())
		take_damage(amount, attacker_team)
	else:
		Fx.ricochet(game.world, hit_pos, (hit_pos - from).normalized(), view as TankView)
		take_damage(amount * Defs.DEFLECT_DAMAGE, attacker_team)


func _set_path(c: Vector2i) -> void:
	waypoints = game.find_path(global_position, game.claim_cell(self, c))
	waypoint_index = 0


func _update_movement(delta: float) -> void:
	if order_valid():
		if order_target.flat_distance_to(global_position) <= attack_range * 0.85:
			waypoints.clear()
			waypoint_index = 0
		elif not is_moving():
			_repath -= delta
			if _repath <= 0.0:
				_repath = 1.0
				_set_path(game.approach_cell(order_target, global_position))
	else:
		var ai := game.ai_for(team)
		if ai != null:
			_ai_timer -= delta
			if _ai_timer <= 0.0:
				_ai_timer = 1.5
				ai.assign_tank(self)

	var move_speed := speed * (0.45 if engine_damaged() else 1.0) * (Defs.WOODS_SPEED if game.in_woods(global_position) else 1.0)
	var vel := Vector3.ZERO
	if not is_moving():
		_move_order = false
	# Siege tanks stop and dig in while they have something in range, unless ordered to move.
	var holding := weapon == "artillery" and current_target != null and not _move_order
	if is_moving() and not holding:
		var to := waypoints[waypoint_index] - global_position
		to.y = 0.0
		if to.length() < 0.35:
			waypoint_index += 1
		else:
			# Slow down while the hull still faces away from the way it's going, so tanks turn
			# on the spot instead of sliding sideways.
			var facing := cos(angle_difference(hull_yaw, atan2(-to.x, -to.z)))
			vel = to.normalized() * move_speed * clampf(facing, 0.15, 1.0)
	var push := game.separation(self) * 6.0
	var next := global_position + (vel + push) * delta
	next.y = game.height_at(next)
	# Never let separation shove a tank into rocks, water or buildings.
	if game.is_walkable(Defs.world_to_cell(next)) or not game.is_walkable(Defs.world_to_cell(global_position)):
		global_position = next
	else:
		global_position += vel * delta
		global_position.y = game.height_at(global_position)

	if is_moving() and not holding and waypoint_index < waypoints.size():
		var want := waypoints[waypoint_index] - global_position
		hull_yaw = rotate_toward(hull_yaw, atan2(-want.x, -want.z), hull_turn * delta)
	elif vel.length() > 0.1:
		hull_yaw = rotate_toward(hull_yaw, atan2(-vel.x, -vel.z), hull_turn * delta)
	# The turret traverses at a fixed rate; it can only fire once it's on target.
	var aim_yaw := hull_yaw
	if is_instance_valid(current_target) and current_target.is_alive():
		var t := current_target.aim_point() - global_position
		aim_yaw = atan2(-t.x, -t.z)
	turret_yaw = rotate_toward(turret_yaw, aim_yaw, turret_speed * delta)
	_still = _still + delta if vel.length() < 0.1 else 0.0


func _process(delta: float) -> void:
	_missile_cooldown -= delta
	super._process(delta)


func _ready_to_fire(target: Entity) -> bool:
	if weapon == "artillery" and (_move_order or _still < deploy_time):
		return false
	if weapon == "arc":
		return true  # the coil throws lightning in any direction
	var t := target.aim_point() - global_position
	var tolerance := 15.0 if weapon == "flame" or weapon == "flak" or target.is_air else 4.0
	return absf(angle_difference(turret_yaw, atan2(-t.x, -t.z))) < deg_to_rad(tolerance)


func _fire(target: Entity) -> void:
	if kind == "elite" and target.is_air:
		Shell.missile(game, team, muzzle_position(), target, damage * 1.4)
		(view as TankView).on_fired(0.05)
		return
	match weapon:
		"flame":
			_fire_flame()
		"artillery":
			_fire_artillery(target)
		"flak":
			_fire_flak(target)
		"arc":
			_fire_arc(target)
		_:
			_fire_shell(target)
	(view as TankView).on_fired(RECOIL.get(weapon, 0.1))


## Burns every hostile ground entity in a cone in front of the nozzle. Ignores armour.
func _fire_flame() -> void:
	var muzzle := muzzle_position()
	var forward := Vector3(-sin(turret_yaw), 0.0, -cos(turret_yaw))
	Fx.flame_jet(game.world, muzzle, forward, attack_range, view as TankView)
	game.burn_cone(team, global_position, forward, attack_range, cone, damage)
	_flame_shots += 1
	if tier >= 2 and _flame_shots % 3 == 0:
		Napalm.spawn(game, team, global_position + forward * attack_range * 0.8, damage * 0.6)


## A bolt to the target that jumps on to the nearest enemy units and turrets, weaker each time. Ignores armour.
func _fire_arc(target: Entity) -> void:
	var from := (view as TankView).arc_origin(muzzle_position())
	var hit: Array[Entity] = []
	var next := target
	var amount := damage
	for i in arc_jumps + 1:
		var to := next.aim_point()
		var at := next.global_position
		Fx.arc_bolt(from, to, i == 0)
		hit.append(next)
		next.take_damage(amount, team)
		if tier >= 3 and (next is Unit or next is Turret):
			next.cooldown = maxf(next.cooldown, OVERLOAD_STUN)
		next = game.chain_target(team, at, jump_range, hit)
		if next == null:
			return
		from = to
		amount *= jump_factor


## Lobs a shell at the target's position; it scatters more at long range and splashes on landing.
func _fire_artillery(target: Entity) -> void:
	var muzzle := muzzle_position()
	var d := target.flat_distance_to(global_position)
	var a := randf() * TAU
	var spread := randf() * 1.6 * d / attack_range
	var point := Vector3(target.global_position.x, 0.0, target.global_position.z)
	if target is Building:
		point = (target as Building).closest_point(global_position, 0.8)
	point += Vector3(cos(a), 0.0, sin(a)) * spread
	var forward := Vector3(-sin(turret_yaw), 0.0, -cos(turret_yaw))
	if tier >= 3:
		# Rocket barrage: four rockets in quick succession, scattered around the aim point.
		for i in 4:
			var p := point + Vector3(randf_range(-2.0, 2.0), 0.0, randf_range(-2.0, 2.0))
			var delay := i * 0.18
			get_tree().create_timer(delay).timeout.connect(func() -> void:
				if not is_instance_valid(self) or not is_alive():
					return
				var m := muzzle_position()
				var s := Shell.lob(game, team, m, p, damage * 0.45, splash * 0.8, true)
				s.cluster = 3
				s.unit_factor = unit_factor
				Fx.muzzle_blast(game.world, m, Vector3(-sin(turret_yaw), 0.0, -cos(turret_yaw)), 0.7))
		return
	var shell := Shell.lob(game, team, muzzle, point, damage, splash)
	shell.unit_factor = unit_factor
	if tier >= 2 or kind == "behemoth":
		shell.cluster = 4
	Fx.muzzle_blast(game.world, muzzle, forward, 1.3)


func _fire_flak(target: Entity) -> void:
	var muzzle := muzzle_position()
	var hit := target.aim_point()
	var side := Vector3(-cos(turret_yaw), 0.0, sin(turret_yaw)) * 0.12
	Fx.muzzle_flash(game.world, muzzle, 0.7)
	# Twin tracer streams; bursts scatter around the target.
	for s: Vector3 in [side, -side]:
		var scatter := Vector3(randf_range(-0.7, 0.7), randf_range(-0.4, 0.6), randf_range(-0.7, 0.7))
		Fx.tracer(game.world, muzzle + s, hit + scatter, Color(3.0, 2.2, 1.0), 0.07, 0.1)
		if target.is_air:
			Fx.flak_burst(game.world, hit + scatter)
		else:
			Fx.explosion(game.world, hit + scatter * 0.4, 0.35)
	target.take_damage(damage * (1.0 if target.is_air else ground_factor), team, false)
	if target.is_air and tier >= 2:
		# Proximity fuze: the burst also catches other aircraft close by.
		for u in game.units.duplicate():
			if u != target and u.is_air and u.is_alive() and Team.hostile(team, u.team) and u.global_position.distance_to(hit) < 2.8:
				u.take_damage(damage * 0.5, team, false)
	if target.is_air and tier >= 3 and _missile_cooldown <= 0.0:
		_missile_cooldown = 3.5 / Defs.PACE
		Shell.missile(game, team, muzzle, target, damage * 3.0)


func _fire_shell(target: Entity) -> void:
	var acc: Dictionary = Defs.ACCURACY
	var d := target.flat_distance_to(global_position)
	var chance := lerpf(float(acc.near), float(acc.far), clampf(d / attack_range, 0.0, 1.0))
	if is_moving():
		chance *= float(acc.moving_shooter)
	if target is Unit and (target as Unit).is_moving():
		chance *= float(acc.moving_target)
	if global_position.y - target.global_position.y > Defs.HIGH_GROUND * 0.6:
		chance *= Defs.HIGH_ACCURACY
	if game.in_woods(target.global_position):
		chance *= Defs.WOODS_COVER
	chance = minf(chance, 0.97)
	var twin := tier >= 2 or kind == "elite"
	var muzzle := muzzle_position(-TWIN_OFFSET if twin else 0.0)
	var shell := Shell.fire(game, team, muzzle, target, damage, pen, randf() < chance)
	var tip := (view as TankView).fire_cannon(muzzle,0)
	shell.streak_offset = tip-muzzle
	Fx.tank_flash(tip, turret_yaw)
	Fx.muzzle_dust(game.world, Vector3(tip.x, 0.05, tip.z))
	if twin:
		# Twin cannon: the second barrel fires a moment later.
		get_tree().create_timer(0.3).timeout.connect(func() -> void:
			if not is_instance_valid(self) or not is_alive() or not is_instance_valid(target) or not target.is_alive():
				return
			var m := muzzle_position(TWIN_OFFSET)
			var second := Shell.fire(game, team, m, target, damage, pen, randf() < chance)
			var other_tip := (view as TankView).fire_cannon(m,1)
			second.streak_offset = other_tip-m
			Fx.tank_flash(other_tip, turret_yaw)
			(view as TankView).on_fired(RECOIL.get(weapon, 0.1)))


## Muzzle tip in world space, from the sprite sheet's turret pivot and gun length; `side` metres to the
## right of the gun's axis picks one barrel of a twin mount.
func muzzle_position(side := 0.0) -> Vector3:
	var d := TankView.data(team, kind, tier)
	var piv: Array = d.get("pivot", [0, 0, 0.7])
	# "muzzle_override" corrects sheets whose model muzzle doesn't match what's drawn.
	var m: Array = d.get("muzzle_override", d.get("muzzle", [1.6, 0.8]))
	var pivot := global_position + Vector3(-sin(hull_yaw), 0.0, -cos(hull_yaw)) * float(piv[1])
	return pivot + Vector3(-sin(turret_yaw), 0.0, -cos(turret_yaw)) * float(m[0]) + Vector3(cos(turret_yaw), 0.0, -sin(turret_yaw)) * side + Vector3.UP * float(m[1])


func _on_depleted(attacker_team: int) -> void:
	if kind == "flame" and tier >= 3:
		# Fuel bomb: the tanks go up, burning everything around.
		game.damage_area(team, global_position, 3.2, damage * 9.0)
		Fx.heavy_impact(game.world, global_position, 2.4)
		Napalm.spawn(game, team, global_position, damage * 0.8)
	super._on_depleted(attacker_team)
