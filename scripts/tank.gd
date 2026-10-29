class_name Tank
extends Unit
## Ground unit produced by factories. Follows grid paths and can fire on the move.
##
## Combat works like a WWII RTS: the turret has to traverse onto a target before firing, shells fly
## and can miss, and hits roll penetration against front, side or rear armour depending on where the
## shot came from. Badly damaged tanks lose engine power; destroyed ones leave a burning wreck.

var pen := 100.0
var armor_front := 110.0
var armor_side := 60.0
var armor_rear := 40.0
var turret_speed := deg_to_rad(70.0)
## Headings (radians, 0 = north, counter-clockwise), drawn by TankView.
var hull_yaw := 0.0
var turret_yaw := 0.0
var _repath := 0.0
var _ai_timer := 0.0


func setup(p_game: Game, p_team: int) -> void:
	game = p_game
	team = p_team
	var d: Dictionary = Defs.TANK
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
	radius = 0.7
	bar_height = 1.9
	explosion_size = 1.6
	view = TankView.new()
	(view as TankView).setup(self)


func target_priority(e: Entity) -> float:
	if e.is_air:
		return INF
	if e is Unit:
		return 0.0
	if e is Turret:
		return 1.5
	return 12.0 if e.team == Team.NEUTRAL else 10.0


func move_to(p: Vector3) -> void:
	order_target = null
	_set_path(Defs.world_to_cell(p))


func attack(e: Entity) -> void:
	order_target = e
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
		Fx.explosion(game.world, hit_pos, 0.6)
		Fx.popup(game.world, hit_pos + Vector3.UP * 0.8, "Rear hit!" if where == "rear" else "Penetrated", Color(1.0, 0.55, 0.35))
		take_damage(amount, attacker_team)
	else:
		Fx.ricochet(game.world, hit_pos, (hit_pos - from).normalized())
		Fx.popup(game.world, hit_pos + Vector3.UP * 0.8, "Deflected", Color(0.8, 0.85, 0.9))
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

	var move_speed := speed * (0.45 if engine_damaged() else 1.0)
	var vel := Vector3.ZERO
	if is_moving():
		var to := waypoints[waypoint_index] - global_position
		to.y = 0.0
		if to.length() < 0.35:
			waypoint_index += 1
		else:
			vel = to.normalized() * move_speed
	var push := game.separation(self) * 6.0
	var next := global_position + (vel + push) * delta
	next.y = 0.0
	# Never let separation shove a tank into rocks, water or buildings.
	if game.is_walkable(Defs.world_to_cell(next)) or not game.is_walkable(Defs.world_to_cell(global_position)):
		global_position = next
	else:
		global_position += vel * delta

	if vel.length() > 0.1:
		hull_yaw = lerp_angle(hull_yaw, atan2(-vel.x, -vel.z), minf(1.0, delta * 5.0))
	# The turret traverses at a fixed rate; it can only fire once it's on target.
	var aim_yaw := hull_yaw
	if is_instance_valid(current_target) and current_target.is_alive():
		var t := current_target.aim_point() - global_position
		aim_yaw = atan2(-t.x, -t.z)
	turret_yaw = rotate_toward(turret_yaw, aim_yaw, turret_speed * delta)


func _ready_to_fire(target: Entity) -> bool:
	var t := target.aim_point() - global_position
	return absf(angle_difference(turret_yaw, atan2(-t.x, -t.z))) < deg_to_rad(4.0)


func _fire(target: Entity) -> void:
	var acc: Dictionary = Defs.ACCURACY
	var d := target.flat_distance_to(global_position)
	var chance := lerpf(float(acc.near), float(acc.far), clampf(d / attack_range, 0.0, 1.0))
	if is_moving():
		chance *= float(acc.moving_shooter)
	if target is Unit and (target as Unit).is_moving():
		chance *= float(acc.moving_target)
	var muzzle := muzzle_position()
	Shell.fire(game, team, muzzle, target, damage, pen, randf() < chance)
	Fx.muzzle_flash(game.world, muzzle, 1.1)
	Fx.muzzle_dust(game.world, Vector3(muzzle.x, 0.05, muzzle.z))
	(view as TankView).on_fired()


## Muzzle tip in world space, from the sprite sheet's turret pivot and gun length.
func muzzle_position() -> Vector3:
	var d := TankView.data(team)
	var piv: Array = d.get("pivot", [0, 0, 0.7])
	var m: Array = d.get("muzzle", [1.6, 0.8])
	var pivot := global_position + Vector3(-sin(hull_yaw), 0.0, -cos(hull_yaw)) * float(piv[1])
	return pivot + Vector3(-sin(turret_yaw), 0.0, -cos(turret_yaw)) * float(m[0]) + Vector3.UP * float(m[1])
