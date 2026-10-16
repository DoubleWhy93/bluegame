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
	var color := Team.color(team).lightened(0.5)
	match kind:
		"gun":
			Fx.tracer(game.world, muzzle, hit, color, 0.06)
		"aa":
			Fx.tracer(game.world, muzzle, hit, Color(1.0, 0.9, 0.5), 0.08)
			Fx.explosion(game.world, hit, 0.7, Color(1.0, 0.8, 0.4))
		"cannon":
			Fx.tracer(game.world, muzzle, hit, color, 0.16, 0.15)
			Fx.explosion(game.world, hit, 1.3)
	target.take_damage(damage, team)


func _build_visual() -> void:
	var steel := Mats.solid(Color(0.4, 0.42, 0.45), 0.6, 0.4)
	var dark := Mats.solid(Color(0.14, 0.15, 0.16), 0.5, 0.5)
	var accent := Mats.team(team)
	_head = Node3D.new()
	add_child(_head)
	match kind:
		"gun":
			Mats.add(self, Mats.cylinder(0.6, 0.75, 0.5), steel, Vector3(0, 0.25, 0))
			_head.position = Vector3(0, 0.75, 0)
			Mats.add(_head, Mats.box(Vector3(0.8, 0.45, 0.8)), accent)
			for x in [-0.15, 0.15]:
				Mats.add(_head, Mats.cylinder(0.06, 0.06, 0.9), dark, Vector3(x, 0.02, -0.75), Vector3(90, 0, 0))
				_muzzles.append(Vector3(x, 0.02, -1.2))
		"aa":
			Mats.add(self, Mats.cylinder(0.6, 0.75, 0.6), steel, Vector3(0, 0.3, 0))
			_head.position = Vector3(0, 0.9, 0)
			Mats.add(_head, Mats.box(Vector3(0.7, 0.35, 0.6)), accent)
			for x in [-0.5, 0.5]:
				Mats.add(_head, Mats.box(Vector3(0.32, 0.36, 0.9)), dark, Vector3(x, 0.05, -0.1))
				Mats.add(_head, Mats.box(Vector3(0.2, 0.2, 0.05)), Mats.glow(Color(1.0, 0.5, 0.2), 3.0), Vector3(x, 0.05, -0.57), Vector3.ZERO, false)
				_muzzles.append(Vector3(x, 0.05, -0.6))
			_head.rotation.x = deg_to_rad(30)
		"cannon":
			Mats.add(self, Mats.cylinder(0.8, 0.95, 0.6), steel, Vector3(0, 0.3, 0))
			_head.position = Vector3(0, 0.95, 0)
			Mats.add(_head, Mats.box(Vector3(1.1, 0.6, 1.2)), accent)
			Mats.add(_head, Mats.cylinder(0.13, 0.16, 1.6), dark, Vector3(0, 0.05, -1.25), Vector3(90, 0, 0))
			Mats.add(_head, Mats.cylinder(0.18, 0.18, 0.25), dark, Vector3(0, 0.05, -2.0), Vector3(90, 0, 0))
			_muzzles.append(Vector3(0, 0.05, -2.15))
