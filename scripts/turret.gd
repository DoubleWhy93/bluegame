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
var _head: Node3D
var _muzzles: Array[Vector3] = []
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
	_build_visual()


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
	var to := target.aim_point() - _head.global_position
	var yaw := atan2(-to.x, -to.z)
	var turn := minf(1.0, delta * 10.0)
	_head.rotation.y = lerp_angle(_head.rotation.y, yaw, turn)
	if hits_air:
		var pitch := atan2(to.y, Vector2(to.x, to.z).length())
		_head.rotation.x = lerp_angle(_head.rotation.x, pitch, turn)
	if cooldown <= 0.0 and absf(angle_difference(_head.rotation.y, yaw)) < 0.35:
		cooldown = fire_interval
		_fire()


func _valid(u: Variant) -> bool:
	return is_instance_valid(u) and u.is_alive() and u.flat_distance_to(global_position) <= attack_range


func _fire() -> void:
	var muzzle := _head.to_global(_muzzles[_next_muzzle])
	_next_muzzle = (_next_muzzle + 1) % _muzzles.size()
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


func _build_visual() -> void:
	var concrete := Assets.pbr("concrete_wall_008", 0.5)
	var armor := Assets.painted_metal(Color(0.42, 0.43, 0.4), 0.9, 0.7)
	var dark := Assets.pbr("rusty_metal_02", 1.2, Color(0.35, 0.35, 0.35), 1.0)
	var accent := Mats.team(team)
	var big := kind == "cannon"
	var r := 0.85 if big else 0.7
	Mats.add(self, Mats.cylinder(r, r + 0.1, 0.45), concrete, Vector3(0, 0.22, 0))
	# Ring of sandbags around the emplacement.
	var bag := Mats.solid(Color(0.56, 0.49, 0.37), 0.0, 1.0)
	var bags := 12 if big else 10
	var ring_r := r + 0.22
	for i in bags:
		var a := TAU * i / bags
		var caps := CapsuleMesh.new()
		caps.radius = 0.13
		caps.height = 0.5
		caps.radial_segments = 8
		caps.rings = 2
		Mats.add(self, caps, bag, Vector3(cos(a) * ring_r, 0.12, sin(a) * ring_r), Vector3(90, -rad_to_deg(a), 0))
	_head = Node3D.new()
	add_child(_head)
	match kind:
		"gun":
			_head.position = Vector3(0, 0.75, 0)
			Mats.add(_head, Mats.cylinder(0.32, 0.38, 0.2), dark, Vector3(0, -0.2, 0))
			Mats.add(_head, Mats.box(Vector3(0.75, 0.4, 0.7)), armor)
			Mats.add(_head, Mats.box(Vector3(0.9, 0.5, 0.06)), armor, Vector3(0, 0.05, -0.38), Vector3(-12, 0, 0))
			Mats.add(_head, Mats.box(Vector3(0.77, 0.05, 0.14)), accent, Vector3(0, 0.2, 0.18))
			for x in [-0.14, 0.14]:
				Mats.add(_head, Mats.cylinder(0.045, 0.05, 0.95), dark, Vector3(x, 0.02, -0.8), Vector3(90, 0, 0))
				_muzzles.append(Vector3(x, 0.02, -1.28))
		"aa":
			_head.position = Vector3(0, 0.9, 0)
			Mats.add(_head, Mats.cylinder(0.3, 0.36, 0.25), dark, Vector3(0, -0.25, 0))
			Mats.add(_head, Mats.box(Vector3(0.6, 0.38, 0.55)), armor)
			Mats.add(_head, Mats.box(Vector3(0.62, 0.05, 0.12)), accent, Vector3(0, 0.2, 0.15))
			for x in [-0.48, 0.48]:
				Mats.add(_head, Mats.box(Vector3(0.34, 0.36, 0.85)), armor, Vector3(x, 0.05, -0.1))
				for t in 4:
					var off := Vector3(x + (t % 2 - 0.5) * 0.15, 0.05 + (t / 2 - 0.5) * 0.15, -0.53)
					Mats.add(_head, Mats.cylinder(0.055, 0.055, 0.04), Mats.solid(Color(0.05, 0.05, 0.05)), off, Vector3(90, 0, 0), false)
				_muzzles.append(Vector3(x, 0.05, -0.6))
			Mats.add(_head, Mats.cylinder(0.22, 0.05, 0.08), armor, Vector3(0, 0.38, 0.15), Vector3(-30, 0, 0))
			_head.rotation.x = deg_to_rad(30)
		"cannon":
			_head.position = Vector3(0, 0.95, 0)
			Mats.add(_head, Mats.cylinder(0.45, 0.5, 0.25), dark, Vector3(0, -0.3, 0))
			Mats.add(_head, Mats.box(Vector3(1.1, 0.55, 1.2)), armor)
			Mats.add(_head, Mats.prism(Vector3(1.1, 0.4, 0.55)), armor, Vector3(0, 0.0, -0.7), Vector3(-90, 0, 0))
			Mats.add(_head, Mats.box(Vector3(1.12, 0.05, 0.18)), accent, Vector3(0, 0.28, 0.3))
			Mats.add(_head, Mats.cylinder(0.12, 0.15, 1.7), dark, Vector3(0, 0.05, -1.4), Vector3(90, 0, 0))
			Mats.add(_head, Mats.cylinder(0.17, 0.17, 0.28), dark, Vector3(0, 0.05, -2.25), Vector3(90, 0, 0))
			_muzzles.append(Vector3(0, 0.05, -2.4))
