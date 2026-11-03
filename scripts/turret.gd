class_name Turret
extends Entity
## A defensive structure bought with gold and placed on a building's build point.
## Ground guns shoot enemy units first, then enemy turrets, then enemy buildings in range; AA shoots air only.
## The mortar lobs splash shells and can't hit anything close; the flame bunker burns a cone in front of it.

var kind := ""
var cell := Vector2i.ZERO
var cost := 0
var attack_range := 9.0
var damage := 10.0
var fire_interval := 1.0
var hits_air := false
var hits_ground := true
var pen := 0.0
var min_range := 0.0
var splash := 0.0
var cone := 30.0
var cooldown := 0.0
var target: Entity = null
## Head heading (radians, 0 = north, counter-clockwise), drawn by TurretView.
var yaw := 0.0
var _next_muzzle := 0
var _retarget := 0.0


func setup(p_game: Game, p_kind: String, p_cell: Vector2i, p_team: int) -> void:
	game = p_game
	kind = p_kind
	cell = p_cell
	team = p_team
	var def: Dictionary = Defs.TURRETS[kind]
	cost = def.cost
	max_hp = def.hp
	hp = max_hp
	attack_range = def.range
	damage = def.damage
	fire_interval = def.cooldown
	hits_air = def.air
	hits_ground = def.ground
	pen = def.pen
	min_range = float(def.get("min_range", 0.0))
	splash = float(def.get("splash", 0.0))
	cone = float(def.get("cone", 30.0))
	radius = 0.8
	bar_height = 2.4
	position = Defs.cell_to_world(cell)
	position.y = game.height_at(position)
	# Face the map centre until there's something to shoot at.
	var centre := Vector3(game.map_size.x, 0.0, game.map_size.y) * Defs.TILE * 0.5
	yaw = atan2(-(centre.x - position.x), -(centre.z - position.z))
	view = TurretView.new()
	(view as TurretView).setup(self)


func _process(delta: float) -> void:
	cooldown -= delta
	_retarget -= delta
	if not _valid(target):
		target = null
	# Re-scan while shooting at a structure, so a unit that comes into range takes priority.
	if (target == null or not target is Unit) and _retarget <= 0.0:
		_retarget = 0.4
		var unit := _find_unit()
		if unit != null:
			target = unit
		elif target == null and hits_ground:
			target = _find_structure()
	if target == null:
		return
	var to := target.aim_point() - global_position
	var want := atan2(-to.x, -to.z)
	yaw = lerp_angle(yaw, want, minf(1.0, delta * 10.0))
	if cooldown <= 0.0 and absf(angle_difference(yaw, want)) < 0.35:
		cooldown = fire_interval
		_fire()


## Nearest hostile unit this turret can reach.
func _find_unit() -> Unit:
	if min_range <= 0.0:
		return game.find_hostile_unit(team, global_position, attack_range, hits_air, hits_ground)
	var best: Unit = null
	var best_d := INF
	for u in game.units:
		if u.is_air or not u.is_alive() or not Team.hostile(team, u.team):
			continue
		var d := u.flat_distance_to(global_position)
		if d >= min_range and d <= attack_range and d < best_d:
			best_d = d
			best = u
	return best


## Nearest enemy turret in range, else the nearest enemy (not neutral) building.
func _find_structure() -> Entity:
	var best: Entity = null
	var best_d := INF
	for list: Array in [game.turrets, game.buildings]:
		for e: Entity in list:
			if e.team == team or e.team == Team.NEUTRAL or not e.is_alive():
				continue
			var d := e.flat_distance_to(global_position)
			if d >= min_range and d <= attack_range and d < best_d:
				best_d = d
				best = e
		if best != null:
			return best
	return null


func _valid(u: Variant) -> bool:
	if not is_instance_valid(u) or not u.is_alive() or not Team.hostile(team, u.team):
		return false
	var d: float = u.flat_distance_to(global_position)
	return d >= min_range and d <= attack_range


func _fire() -> void:
	var m := TurretView.muzzle(kind)
	var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var side := Vector3(-forward.z, 0.0, forward.x) * (0.1 if _next_muzzle == 0 else -0.1)
	_next_muzzle = 1 - _next_muzzle
	var muzzle := global_position + forward * m.x + Vector3.UP * m.y + (side if kind != "cannon" else Vector3.ZERO)
	(view as TurretView).on_fired()
	var hit := target.aim_point()
	match kind:
		"gun":
			Fx.muzzle_flash(game.world, muzzle, 0.7)
			_shoot_shell(muzzle)
			return
		"aa":
			Fx.muzzle_flash(game.world, muzzle, 0.7)
			var scatter := Vector3(randf_range(-0.6, 0.6), randf_range(-0.3, 0.5), randf_range(-0.6, 0.6))
			Fx.tracer(game.world, muzzle, hit + scatter, Color(3.0, 2.2, 1.0), 0.07, 0.1)
			Fx.flak_burst(game.world, hit + scatter)
		"cannon":
			Fx.muzzle_flash(game.world, muzzle, 1.5)
			Fx.muzzle_dust(game.world, Vector3(muzzle.x, 0.05, muzzle.z))
			_shoot_shell(muzzle)
			return
		"mortar":
			var d := target.flat_distance_to(global_position)
			var a := randf() * TAU
			var spread := randf() * 1.4 * d / attack_range
			var point := Vector3(target.global_position.x, 0.0, target.global_position.z) + Vector3(cos(a), 0.0, sin(a)) * spread
			if target is Building:
				point = (target as Building).closest_point(global_position, 0.8)
			Shell.lob(game, team, muzzle, point, damage, splash)
			Fx.muzzle_blast(game.world, muzzle, forward, 0.9)
			return
		"flame":
			Fx.flame_jet(game.world, muzzle, forward, attack_range)
			game.burn_cone(team, global_position, forward, attack_range, cone, damage)
			return
		"missile":
			Shell.missile(game, team, muzzle, target, damage).pen = pen
			Fx.muzzle_blast(game.world, muzzle, forward, 0.5)
			return
	target.take_damage(damage, team)


## Emplaced guns are steadier than tanks: same falloff with range, no penalty for their own movement.
func _shoot_shell(muzzle: Vector3) -> void:
	var acc: Dictionary = Defs.ACCURACY
	var chance := lerpf(float(acc.near), float(acc.far), clampf(target.flat_distance_to(global_position) / attack_range, 0.0, 1.0))
	if target is Unit and (target as Unit).is_moving():
		chance *= float(acc.moving_target)
	Shell.fire(game, team, muzzle, target, damage, pen, randf() < chance)
