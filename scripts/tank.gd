class_name Tank
extends Unit
## Ground unit produced by factories. Follows grid paths and shoots while moving.

var _hull: Node3D
var _head: Node3D
var _muzzle: Node3D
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
	radius = 0.7
	bar_height = 1.9
	explosion_size = 1.4
	_build_visual()
	_make_ring(1.0)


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
	var yaw := atan2(-dir.x, -dir.z)
	_hull.rotation.y = yaw
	_head.rotation.y = yaw


func _set_path(c: Vector2i) -> void:
	waypoints = game.find_path(global_position, c)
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

	var vel := Vector3.ZERO
	if is_moving():
		var to := waypoints[waypoint_index] - global_position
		to.y = 0.0
		if to.length() < 0.35:
			waypoint_index += 1
		else:
			vel = to.normalized() * speed
	var push := game.separation(self) * 3.0
	var next := global_position + (vel + push) * delta
	next.y = 0.0
	# Never let separation shove a tank into rocks, water or buildings.
	if game.is_walkable(Defs.world_to_cell(next)) or not game.is_walkable(Defs.world_to_cell(global_position)):
		global_position = next
	else:
		global_position += vel * delta

	var turn := minf(1.0, delta * 8.0)
	if vel.length() > 0.1:
		_hull.rotation.y = lerp_angle(_hull.rotation.y, atan2(-vel.x, -vel.z), turn)
	var aim_yaw := _hull.rotation.y
	if is_instance_valid(current_target) and current_target.is_alive():
		var t := current_target.aim_point() - global_position
		aim_yaw = atan2(-t.x, -t.z)
	_head.rotation.y = lerp_angle(_head.rotation.y, aim_yaw, turn)


func _fire(target: Entity) -> void:
	var muzzle := _muzzle.global_position
	var hit := target.aim_point()
	Fx.muzzle_flash(game.world, muzzle, 0.9)
	Fx.tracer(game.world, muzzle, hit)
	Fx.explosion(game.world, hit, 0.5)
	target.take_damage(damage, team)


## Camouflage paint per side; team colour is kept for markings so the two sides stay readable.
func _camo() -> Color:
	return Color(0.36, 0.4, 0.28) if team == Team.PLAYER else Color(0.66, 0.55, 0.38)


## Blender model (tools/blender/tank.py). Its placeholder materials are swapped by name for PBR ones here.
const MODEL := "res://assets/blender/tank.glb"


func _build_visual() -> void:
	var mats := {
		"Paint": Assets.painted_metal(_camo(), 1.6),
		"Metal": Assets.pbr("rusty_metal_02", 2.0, Color(0.32, 0.31, 0.3), 1.0),
		"Track": Assets.pbr("metal_grate_rusty", 3.0, Color(0.3, 0.28, 0.26), 1.0),
		"Rubber": Mats.solid(Color(0.06, 0.06, 0.06), 0.0, 0.9),
		"Canvas": Mats.solid(Color(0.32, 0.31, 0.22), 0.0, 1.0),
		"Light": Mats.glow(Color(1.0, 0.95, 0.8), 2.0),
		"TeamMark": Mats.team(team),
	}
	var model := (load(MODEL) as PackedScene).instantiate() as Node3D
	add_child(model)
	_hull = model.get_node("Hull")
	_head = model.get_node("Turret")
	_muzzle = _head.find_child("Muzzle")
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i)
			if src != null and mats.has(src.resource_name):
				mi.set_surface_override_material(i, mats[src.resource_name])
