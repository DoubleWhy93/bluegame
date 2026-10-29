class_name Ufo
extends Unit
## Air unit owned by an HQ (one each). Flies straight over obstacles and attacks tanks, turrets and
## buildings from almost directly above. Only AA turrets can hit it. Repairs while hovering over its HQ.
## The player's UFO only acts on orders; it still fires at anything that comes within reach.

var home: Building
var retreating := false
var altitude := 5.0
var dest: Variant = null
var _bob := 0.0


func setup(p_game: Game, p_team: int, p_home: Building) -> void:
	game = p_game
	team = p_team
	home = p_home
	is_air = true
	var d: Dictionary = Defs.UFO
	max_hp = d.hp
	hp = max_hp
	speed = d.speed
	attack_range = d.range
	damage = d.damage
	fire_interval = d.cooldown
	altitude = d.altitude
	radius = 1.2
	bar_height = 1.4
	explosion_size = 2.2
	_bob = randf() * TAU
	view = UfoView.new()
	(view as UfoView).setup(self)


func aim_point() -> Vector3:
	return global_position


## AA turrets first, then tanks, other turrets, buildings. UFOs can't hit other air units.
func target_priority(e: Entity) -> float:
	if e.is_air:
		return INF
	if e is Turret:
		return -6.0 if (e as Turret).hits_air else 0.0
	if e is Unit:
		return -1.0
	return 3.0


func move_to(p: Vector3) -> void:
	order_target = null
	retreating = false
	dest = Vector3(p.x, 0.0, p.z)


func attack(e: Entity) -> void:
	order_target = e
	retreating = false
	dest = null


func is_idle() -> bool:
	return not retreating and not order_valid() and dest == null


func retreat() -> void:
	if is_instance_valid(home) and home.team == team:
		retreating = true
		order_target = null
		dest = null


func _update_movement(delta: float) -> void:
	var goal: Variant = null
	if retreating:
		if not is_instance_valid(home) or home.team != team or hp >= max_hp * 0.9:
			retreating = false
		else:
			goal = home.global_position
	elif order_valid():
		if order_target.flat_distance_to(global_position) > attack_range * 0.6:
			goal = _attack_spot(order_target)
	elif dest != null:
		var dv: Vector3 = dest
		goal = dv
		if Vector2(dv.x - global_position.x, dv.z - global_position.z).length() < 0.5:
			dest = null

	var vel := Vector3.ZERO
	if goal != null:
		var g: Vector3 = goal
		var to := Vector3(g.x - global_position.x, 0.0, g.z - global_position.z)
		var dist := to.length()
		if dist > 0.3:
			vel = to / dist * minf(speed, dist / maxf(delta, 0.001))
	vel += game.separation(self) * 2.0
	_bob += delta * 2.0
	var pos := global_position + vel * delta
	pos.y = move_toward(global_position.y, altitude + sin(_bob) * 0.25, delta * 3.0)
	global_position = pos

	var hq := game.nearest_own_hq(team, global_position)
	if hq != null and hq.flat_distance_to(global_position) < 3.0:
		hp = minf(max_hp, hp + 10.0 * delta)


func _attack_spot(e: Entity) -> Vector3:
	if e is Building:
		return (e as Building).closest_point(global_position, 1.0)
	return e.global_position


func _fire(target: Entity) -> void:
	var c := Team.color(team).lightened(0.3)
	var hit := target.aim_point()
	Fx.tracer(game.world, global_position + Vector3.DOWN * 0.45, hit, Color(c.r * 2.5, c.g * 2.5, c.b * 2.5), 0.07, 0.12)
	Fx.explosion(game.world, hit, 0.6)
	target.take_damage(damage, team, true)
