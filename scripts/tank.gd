class_name Tank
extends Unit
## Ground unit produced by factories. Follows grid paths and can fire on the move.
##
## Combat works like a WWII RTS: the turret has to traverse onto a target before firing, shells fly
## and can miss, and hits roll penetration against front, side or rear armour depending on where the
## shot came from. Badly damaged tanks lose engine power; destroyed ones leave a burning wreck.

## Blender models (tools/blender/sherman.py, panzer4.py). Their placeholder materials are swapped by name.
## sherman_hd is the high-detail version with baked, weathered textures (tools/blender/sherman_hd.py).
const MODELS := {Team.PLAYER: "res://assets/blender/sherman_hd/sherman_hd.glb", Team.ENEMY: "res://assets/blender/panzer4.glb"}

var pen := 100.0
var armor_front := 110.0
var armor_side := 60.0
var armor_rear := 40.0
var turret_speed := deg_to_rad(70.0)
var _hull: Node3D
var _head: Node3D
var _barrel: Node3D
var _barrel_rest := Vector3.ZERO
var _muzzle: Node3D
var _model: Node3D
var _engine_smoke: GPUParticles3D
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
	_build_visual()
	_make_ring(1.05)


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


func engine_damaged() -> bool:
	return hp < max_hp * Defs.ENGINE_DAMAGE_HP


## Shell hit: which armour plate it struck depends on where the shooter stands relative to the hull.
func receive_shell(amount: float, shell_pen: float, attacker_team: int, from: Vector3) -> void:
	if not is_alive():
		return
	var to_shooter := from - global_position
	to_shooter.y = 0.0
	var forward := -_hull.global_basis.z
	forward.y = 0.0
	var facing := forward.normalized().dot(to_shooter.normalized())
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

	var move_speed := speed * (0.45 if engine_damaged() else 1.0)
	var vel := Vector3.ZERO
	if is_moving():
		var to := waypoints[waypoint_index] - global_position
		to.y = 0.0
		if to.length() < 0.35:
			waypoint_index += 1
		else:
			vel = to.normalized() * move_speed
	var push := game.separation(self) * 3.0
	var next := global_position + (vel + push) * delta
	next.y = 0.0
	# Never let separation shove a tank into rocks, water or buildings.
	if game.is_walkable(Defs.world_to_cell(next)) or not game.is_walkable(Defs.world_to_cell(global_position)):
		global_position = next
	else:
		global_position += vel * delta

	if vel.length() > 0.1:
		_hull.rotation.y = lerp_angle(_hull.rotation.y, atan2(-vel.x, -vel.z), minf(1.0, delta * 5.0))
	# The turret traverses at a fixed rate; it can only fire once it's on target.
	var aim_yaw := _hull.rotation.y
	if is_instance_valid(current_target) and current_target.is_alive():
		var t := current_target.aim_point() - global_position
		aim_yaw = atan2(-t.x, -t.z)
	_head.rotation.y = rotate_toward(_head.rotation.y, aim_yaw, turret_speed * delta)
	_update_engine_smoke()


func _ready_to_fire(target: Entity) -> bool:
	var t := target.aim_point() - global_position
	return absf(angle_difference(_head.rotation.y, atan2(-t.x, -t.z))) < deg_to_rad(4.0)


func _fire(target: Entity) -> void:
	var acc: Dictionary = Defs.ACCURACY
	var d := target.flat_distance_to(global_position)
	var chance := lerpf(float(acc.near), float(acc.far), clampf(d / attack_range, 0.0, 1.0))
	if is_moving():
		chance *= float(acc.moving_shooter)
	if target is Unit and (target as Unit).is_moving():
		chance *= float(acc.moving_target)
	var muzzle := _muzzle.global_position
	Shell.fire(game, team, muzzle, target, damage, pen, randf() < chance)
	Fx.muzzle_flash(game.world, muzzle, 1.1)
	Fx.muzzle_dust(game.world, Vector3(muzzle.x, 0.05, muzzle.z))
	# Barrel recoil.
	var tw := _barrel.create_tween()
	tw.tween_property(_barrel, "position", _barrel_rest + _barrel.basis.z * 0.18, 0.05)
	tw.tween_property(_barrel, "position", _barrel_rest, 0.45).set_trans(Tween.TRANS_SINE)


func _update_engine_smoke() -> void:
	if engine_damaged() and _engine_smoke == null:
		_engine_smoke = Fx.smoke_emitter(_hull, Vector3(0, 0.75, 0.6), 0.6, true)
		_engine_smoke.emitting = true


func _on_depleted(attacker_team: int) -> void:
	_leave_wreck()
	super._on_depleted(attacker_team)


## A burnt-out hulk that burns for a while, then sinks away.
func _leave_wreck() -> void:
	var wreck := (load(MODELS[team]) as PackedScene).instantiate() as Node3D
	game.world.add_child(wreck)
	wreck.global_position = global_position
	(wreck.get_node("Hull") as Node3D).rotation.y = _hull.rotation.y
	var turret := wreck.get_node("Turret") as Node3D
	turret.rotation = Vector3(randf_range(-0.15, 0.15), _head.rotation.y + randf_range(-0.6, 0.6), randf_range(-0.12, 0.12))
	var burnt := Assets.painted_metal(Color(0.09, 0.08, 0.07), 1.6, 0.6)
	for mi: MeshInstance3D in wreck.find_children("*", "MeshInstance3D", true, false):
		mi.material_override = burnt
	var fire := Fx.fire_emitter(wreck, Vector3(0, 0.8, 0), 0.9)
	fire.emitting = true
	var smoke := Fx.smoke_emitter(wreck, Vector3(0, 1.0, 0), 1.0, true)
	smoke.emitting = true
	var tw := wreck.create_tween()
	tw.tween_interval(12.0)
	tw.tween_callback(func() -> void: fire.emitting = false)
	tw.tween_interval(30.0)
	tw.tween_callback(func() -> void: smoke.emitting = false)
	tw.tween_property(wreck, "position:y", -1.2, 8.0)
	tw.tween_callback(wreck.queue_free)


## Camouflage per side: olive drab for the player, dark yellow for the enemy. Team colour stays on the markings.
func _camo() -> Color:
	return Color(0.32, 0.34, 0.22) if team == Team.PLAYER else Color(0.62, 0.53, 0.34)


func _build_visual() -> void:
	var mats := {
		"Paint": Assets.painted_metal(_camo(), 1.6),
		"Metal": Assets.pbr("rusty_metal_02", 2.0, Color(0.3, 0.29, 0.28), 1.0),
		"Track": Assets.pbr("metal_grate_rusty", 3.0, Color(0.28, 0.26, 0.24), 1.0),
		# High-detail models bake most surfaces into a "Baked" material (kept as imported); only small
		# repeated pieces use these tiling materials.
		"TrackTiled": Assets.pbr("metal_grate_rusty", 4.0, Color(0.22, 0.19, 0.16), 0.8),
		"MetalTiled": Assets.pbr("rusty_metal_02", 3.0, Color(0.3, 0.29, 0.28), 1.0),
		"Rubber": Mats.solid(Color(0.06, 0.06, 0.06), 0.0, 0.9),
		"Canvas": Mats.solid(Color(0.36, 0.34, 0.24), 0.0, 1.0),
		"Wood": Mats.solid(Color(0.34, 0.25, 0.16), 0.0, 0.85),
		"Insignia": Mats.solid(Color(0.85, 0.85, 0.8), 0.0, 0.7),
		"InsigniaDark": Mats.solid(Color(0.04, 0.04, 0.04), 0.0, 0.7),
		"Light": Mats.glow(Color(1.0, 0.95, 0.8), 2.0),
		"TeamMark": Mats.team(team),
	}
	_model = (load(MODELS[team]) as PackedScene).instantiate() as Node3D
	add_child(_model)
	_hull = _model.get_node("Hull")
	_head = _model.get_node("Turret")
	_barrel = _head.find_child("Barrel")
	_barrel_rest = _barrel.position
	_muzzle = _barrel.find_child("Muzzle")
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i)
			if src != null and mats.has(src.resource_name):
				mi.set_surface_override_material(i, mats[src.resource_name])
