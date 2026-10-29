class_name Tank2D
extends Node2D
## Tank drawn from pre-rendered sprite sheets: a 32-direction hull layer and a 32-direction turret layer,
## each with a rendered normal sheet so explosions, muzzle flashes and fires light it.

const PER_ROW := 8
const DIRS := 32
const SHEETS := {
	Team.PLAYER: ["res://assets/sprites/scrapper_hull.png", "res://assets/sprites/scrapper_turret.png"],
	Team.ENEMY: ["res://assets/sprites/warden_hull.png", "res://assets/sprites/warden_turret.png"],
}
## Turret pivot from tools/blender/*.txt: metres forward of the hull origin, and height.
const PIVOT := {Team.PLAYER: Vector2(0.02, 0.68), Team.ENEMY: Vector2(-0.08, 0.74)}
## Muzzle distance forward of the turret pivot, metres.
const BARREL := {Team.PLAYER: 1.85, Team.ENEMY: 1.6}
## Exhaust stack tops in model space (x right, y forward, z up), metres.
const EXHAUST := {Team.PLAYER: [Vector3(0.36, -0.86, 1.2), Vector3(-0.36, -0.86, 1.2)], Team.ENEMY: []}

## The owning test scene (provides fire, explode, smoke_column, fire_column).
var scene
var team := Team.PLAYER
var ground := Vector2.ZERO
var heading := 0.0
var turret_heading := 0.0
var hp := 240.0
var max_hp := 240.0
var speed := 2.6
var target: Tank2D
var waypoint := Vector2.ZERO
var cooldown := 0.0
var _hull: Sprite2D
var _turret: Sprite2D
var _smoke: CPUParticles2D
var _exhaust: Array[CPUParticles2D] = []


func setup(p_scene, p_team: int, p_ground: Vector2, p_heading: float) -> void:
	scene = p_scene
	team = p_team
	ground = p_ground
	heading = p_heading
	turret_heading = p_heading
	waypoint = p_ground
	_hull = _sprite(SHEETS[team][0])
	_turret = _sprite(SHEETS[team][1])
	cooldown = randf_range(0.5, 2.0)
	for i in EXHAUST[team].size():
		_exhaust.append(scene.exhaust(self))
	_update_visual()


func _sprite(path: String) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = Iso.lit_texture(path)
	s.hframes = PER_ROW
	s.vframes = DIRS / PER_ROW
	s.scale = Vector2.ONE * Iso.SPRITE_SCALE
	add_child(s)
	return s


func alive() -> bool:
	return hp > 0.0


func muzzle_screen() -> Vector2:
	var piv: Vector2 = PIVOT[team]
	var pivot: Vector2 = ground + Iso.forward(heading) * piv.x
	var tip: Vector2 = pivot + Iso.forward(turret_heading) * float(BARREL[team])
	return Iso.to_screen(tip, piv.y + 0.1)


func _process(delta: float) -> void:
	if not alive():
		return
	# Drive towards the waypoint, turning the hull first.
	var to := waypoint - ground
	if to.length() > 0.3:
		var want := Iso.heading_of(to)
		heading = rotate_toward(heading, want, deg_to_rad(80) * delta)
		if absf(angle_difference(heading, want)) < 0.3:
			ground += Iso.forward(heading) * speed * (0.5 if hp < max_hp * 0.3 else 1.0) * delta
	# Turret traverses onto the target; fires when aligned.
	var aim := heading
	if is_instance_valid(target) and target.alive():
		aim = Iso.heading_of(target.ground - ground)
	turret_heading = rotate_toward(turret_heading, aim, deg_to_rad(70) * delta)
	cooldown -= delta
	if is_instance_valid(target) and target.alive() and cooldown <= 0.0 \
			and absf(angle_difference(turret_heading, aim)) < 0.07 and ground.distance_to(target.ground) < 11.0:
		cooldown = randf_range(2.6, 3.4)
		scene.fire(self, target)
	_update_visual()


func _update_visual() -> void:
	position = Iso.to_screen(ground)
	_hull.frame = Iso.frame_of(heading, DIRS)
	_turret.frame = Iso.frame_of(turret_heading, DIRS)
	var piv: Vector2 = PIVOT[team]
	var pivot_offset: Vector2 = Iso.forward(heading) * piv.x
	_turret.position = Iso.to_screen(pivot_offset)
	var stacks: Array = EXHAUST[team]
	for i in _exhaust.size():
		var p: Vector3 = stacks[i]
		var g := Iso.forward(heading) * p.y + Iso.forward(heading - PI / 2) * p.x
		_exhaust[i].position = Iso.to_screen(g, p.z)
		# Stacks behind the turret draw under it, stacks in front over it.
		var behind := Iso.to_screen(g).y < 0.0
		move_child(_exhaust[i], _turret.get_index() if behind else get_child_count() - 1)


func take_hit(amount: float) -> void:
	if not alive():
		return
	hp -= amount
	if hp < max_hp * 0.6 and _smoke == null:
		_smoke = scene.smoke_column(self, Vector2(0, -22), 0.8)
	if hp <= 0.0:
		_die()


## Burnt-out hulk: darkened sprites, a burning engine deck and a tall smoke column.
func _die() -> void:
	scene.explode(Iso.to_screen(ground, 0.5), 1.8)
	# Darken only the tank sprites, not the fire and smoke attached to it.
	_hull.modulate = Color(0.28, 0.25, 0.23)
	_turret.modulate = Color(0.28, 0.25, 0.23)
	_turret.position += Vector2(randf_range(-6, 6), randf_range(-4, 2))
	for e in _exhaust:
		e.emitting = false
	scene.fire_column(self, Vector2(0, -16))
	scene.fire_light(self, Vector2(0, -20))
	if _smoke:
		_smoke.queue_free()
	_smoke = scene.smoke_column(self, Vector2(0, -26), 1.4)
