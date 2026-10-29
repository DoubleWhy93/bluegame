class_name Shell
extends Node3D
## A visible tank or gun shell in flight. Whether it hits was rolled when it was fired:
## hits follow the target and resolve armour on impact, misses land in the dirt nearby.

var game: Game
var team := Team.NEUTRAL
var target: Entity
var damage := 0.0
var pen := 0.0
var hit := true
var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _t := 0.0
var _duration := 0.1
var _arc := 0.0


static func fire(p_game: Game, p_team: int, from: Vector3, p_target: Entity, p_damage: float, p_pen: float, p_hit: bool) -> Shell:
	var s := Shell.new()
	s.game = p_game
	s.team = p_team
	s.target = p_target
	s.damage = p_damage
	s.pen = p_pen
	s.hit = p_hit
	s._from = from
	s._to = p_target.aim_point()
	if not p_hit:
		var a := randf() * TAU
		var miss := Vector3(cos(a), 0.0, sin(a)) * randf_range(1.0, 2.6)
		s._to = Vector3(s._to.x, 0.0, s._to.z) + miss
	var dist := from.distance_to(s._to)
	s._duration = maxf(dist / Defs.SHELL_SPEED, 0.05)
	s._arc = dist * 0.03
	p_game.world.add_child(s)
	s.global_position = from
	Mats.add(s, Mats.box(Vector3(0.05, 0.05, 0.7)), Fx.tracer_material(), Vector3(0, 0, 0.35), Vector3.ZERO, false)
	return s


func _process(delta: float) -> void:
	_t += delta
	if hit and is_instance_valid(target) and target.is_alive():
		_to = target.aim_point()
	var f := clampf(_t / _duration, 0.0, 1.0)
	var pos := _from.lerp(_to, f) + Vector3.UP * sin(f * PI) * _arc
	var step := pos - global_position
	if step.length() > 0.001:
		look_at(global_position + step, Vector3.UP if absf(step.normalized().y) < 0.95 else Vector3.RIGHT)
	global_position = pos
	if f >= 1.0:
		_impact()


func _impact() -> void:
	if hit and is_instance_valid(target) and target.is_alive():
		target.receive_shell(damage, pen, team, _from)
	else:
		Fx.explosion(game.world, Vector3(_to.x, 0.2, _to.z), 0.55)
		Fx.scorch(game.world, _to, 0.6)
	queue_free()
