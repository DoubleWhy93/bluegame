class_name Turret
extends Entity
## A defensive structure bought with gold and placed on a building's build point.

var kind := ""
var cell := Vector2i.ZERO
var cost := 0
var attack_range := 9.0
var damage := 10.0
var fire_interval := 1.0
var hits_air := false
var hits_ground := true
var pen := 0.0
var cooldown := 0.0
var target: Unit = null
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
	radius = 0.8
	bar_height = 2.4
	position = Defs.cell_to_world(cell)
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
	if target == null and _retarget <= 0.0:
		_retarget = 0.2
		target = game.find_hostile_unit(team, global_position, attack_range, hits_air, hits_ground)
	if target == null:
		return
	var to := target.aim_point() - global_position
	var want := atan2(-to.x, -to.z)
	yaw = lerp_angle(yaw, want, minf(1.0, delta * 10.0))
	if cooldown <= 0.0 and absf(angle_difference(yaw, want)) < 0.35:
		cooldown = fire_interval
		_fire()


func _valid(u: Variant) -> bool:
	return is_instance_valid(u) and u.is_alive() and u.flat_distance_to(global_position) <= attack_range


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
			Fx.tracer(game.world, muzzle, hit, Color(2.0, 1.3, 0.6), 0.05)
			Fx.explosion(game.world, hit, 0.6)
		"cannon":
			Fx.muzzle_flash(game.world, muzzle, 1.5)
			Fx.muzzle_dust(game.world, Vector3(muzzle.x, 0.05, muzzle.z))
			_shoot_shell(muzzle)
			return
	target.take_damage(damage, team)


## Emplaced guns are steadier than tanks: same falloff with range, no penalty for their own movement.
func _shoot_shell(muzzle: Vector3) -> void:
	var acc: Dictionary = Defs.ACCURACY
	var chance := lerpf(float(acc.near), float(acc.far), clampf(target.flat_distance_to(global_position) / attack_range, 0.0, 1.0))
	if target.is_moving():
		chance *= float(acc.moving_target)
	Shell.fire(game, team, muzzle, target, damage, pen, randf() < chance)
