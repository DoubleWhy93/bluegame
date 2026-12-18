class_name Gunship
extends Unit
## A one-use gunship: flies to a point, circles it for a while strafing hostile ground units and turrets
## below, then heads home. Unlike the fighter it's a real aircraft in the fight, so AA turrets,
## flak tanks and elite units can shoot it down.

## Sprite sheet and Defs.AIRCRAFT entry.
var plane := "gunship"
var point := Vector3.ZERO
var loiter := 12.0
var heading := 0.0
var _orbit := 0.0
var _leaving := false
var _home := Vector3.ZERO


func setup_gunship(p_game: Game, p_team: int, p_point: Vector3, p_plane := "gunship") -> void:
	game = p_game
	team = p_team
	is_air = true
	plane = p_plane
	var d: Dictionary = Defs.AIRCRAFT[plane]
	max_hp = d.hp
	hp = max_hp
	speed = d.speed
	attack_range = float(d.get("range", 0.0))
	damage = float(d.get("damage", 0.0))
	fire_interval = float(d.get("cooldown", 1.0))
	loiter = float(d.get("loiter", 0.0))
	radius = 1.2
	bar_height = 1.4
	explosion_size = 2.0
	point = Vector3(p_point.x, 0.0, p_point.z)
	var side := -1.0 if team == Team.PLAYER else 1.0
	_home = point + Vector3(side * 60.0, 0.0, 0.0)
	view = GunshipView.new()
	(view as GunshipView).setup(self)


func aim_point() -> Vector3:
	return global_position


func target_priority(e: Entity) -> float:
	if e.is_air or e is Building:
		return INF
	return 0.0 if e is Unit else -1.0


func _update_movement(delta: float) -> void:
	var goal: Vector3
	if _leaving:
		goal = _home
		if Vector2(goal.x - global_position.x, goal.z - global_position.z).length() < 2.0:
			game.on_entity_destroyed(self)
			view.queue_free()
			queue_free()
			return
	else:
		var flat := Vector2(point.x - global_position.x, point.z - global_position.z)
		if flat.length() < 6.0:
			loiter -= delta
			if loiter <= 0.0:
				_leaving = true
			# Circle the point.
			_orbit += delta * speed / 4.0
			goal = point + Vector3(cos(_orbit), 0.0, sin(_orbit)) * 4.0
		else:
			goal = point
	var to := Vector3(goal.x - global_position.x, 0.0, goal.z - global_position.z)
	var vel := to.normalized() * speed if to.length() > 0.2 else Vector3.ZERO
	if vel.length() > 0.1:
		heading = rotate_toward(heading, atan2(-vel.x, -vel.z), delta * 2.5)
	var pos := global_position + vel * delta
	pos.y = move_toward(global_position.y, 4.5, delta * 3.0)
	global_position = pos


func _fire(target: Entity) -> void:
	var hit := target.aim_point()
	Sfx.at("mg", global_position)
	var c := Team.color(team).lightened(0.4)
	var muzzle := (view as GunshipView).tracer_origin(global_position + Vector3.DOWN * 0.3)
	Fx.tracer(game.world, muzzle, hit, Color(c.r * 2.8, c.g * 2.6, c.b * 1.6), 0.06, 0.08)
	Fx.explosion(game.world, hit, 0.4)
	target.take_damage(damage, team, true)
