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
## Artillery: lands on a ground point and damages everything within `splash` metres.
var splash := 0.0
## Cluster shells: this many bomblets scatter from the impact.
var cluster := 0
## Artillery: fraction of damage dealt to units (vs. full damage to structures).
var unit_factor := 1.0
var _streak: Line2D
## The model's muzzle can differ from the ballistic origin in the sprite data.
var streak_offset := Vector3.ZERO
var _round: Node2D
const RoundView := preload("res://scripts/view/round_view.gd")
var _model: RoundView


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
		s._to = WorldView.on_ground(s._to + miss)
	var dist := from.distance_to(s._to)
	s._duration = maxf(dist / Defs.SHELL_SPEED, 0.05)
	s._arc = dist * 0.03
	p_game.world.add_child(s)
	s.global_position = from
	s._streak = Fx.streak()
	return s


## An artillery round: a high arc onto a ground point, with splash damage where it lands.
static func lob(p_game: Game, p_team: int, from: Vector3, point: Vector3, p_damage: float, p_splash: float, rocket := false) -> Shell:
	var s := Shell.new()
	s.game = p_game
	s.team = p_team
	s.damage = p_damage
	s.splash = p_splash
	s.hit = false
	s._from = from
	s._to = WorldView.on_ground(point)
	var dist := from.distance_to(point)
	# Slow and high, so the round visibly hangs in the air before it comes down.
	s._duration = maxf(0.9 + dist * 0.06, 0.6)
	s._arc = 2.0 + dist * 0.45
	p_game.world.add_child(s)
	s.global_position = from
	s._show_round(rocket)
	return s


## A homing anti-air missile (flak tier 3): fast, always hits, smoke trail.
static func missile(p_game: Game, p_team: int, from: Vector3, p_target: Entity, p_damage: float) -> Shell:
	var s := Shell.fire(p_game, p_team, from, p_target, p_damage, 0.0, true)
	s._duration = maxf(from.distance_to(p_target.aim_point()) / 22.0, 0.2)
	s._arc = 0.8
	s._streak.queue_free()
	s._show_round(true)
	return s


func _show_round(rocket: bool) -> void:
	if WorldView.current.river:
		_model = RoundView.new()
		_model.setup(_from,rocket)
		_model.place(_from,_to-_from+Vector3.UP*PI*_arc)
	else:
		_round = Fx.artillery_round()
		Fx.place_round(_round,_from)


func _process(delta: float) -> void:
	_t += delta
	if hit and is_instance_valid(target) and target.is_alive():
		_to = target.aim_point()
	var f := clampf(_t / _duration, 0.0, 1.0)
	var pos := _from.lerp(_to, f) + Vector3.UP * sin(f * PI) * _arc
	global_position = pos
	if _model:
		_model.place(pos,_to-_from+Vector3.UP*PI*cos(f*PI)*_arc)
	elif _round != null:
		Fx.place_round(_round, pos)
	else:
		# Sample a fixed slice of the existing arc so the trail stays stable across frame rates.
		var past := maxf(0.0, f - 0.055 / _duration)
		var tail := _from.lerp(_to, past) + Vector3.UP * sin(past * PI) * _arc
		tail += streak_offset*(1.0-past)
		_streak.points = PackedVector2Array([WorldView.to_screen(tail), WorldView.to_screen(pos+streak_offset*(1.0-f))])
	if f >= 1.0:
		_impact()


func _exit_tree() -> void:
	if is_instance_valid(_model) and not _model.spent:
		_model.impact()


func _impact() -> void:
	if splash > 0.0:
		game.damage_area(team, _to, splash, damage, unit_factor)
		Fx.heavy_impact(game.world, Vector3(_to.x, 0.0, _to.z), 1.2 + splash * 0.3)
		_scatter_bomblets()
	elif hit and is_instance_valid(target) and target.is_alive():
		target.receive_shell(damage, pen, team, _from)
	else:
		Fx.ground_hit(WorldView.on_ground(_to))
	if _model:
		_model.impact()
	elif _round != null:
		Fx.end_round(_round)
	elif is_instance_valid(_streak):
		_streak.queue_free()
	queue_free()


func _scatter_bomblets() -> void:
	for i in cluster:
		var a := randf() * TAU
		var p := _to + Vector3(cos(a), 0.0, sin(a)) * randf_range(1.2, 2.8)
		var g := game
		var t := team
		var dmg := damage * 0.3
		var uf := unit_factor
		game.get_tree().create_timer(0.15 + i * 0.1).timeout.connect(func() -> void:
			g.damage_area(t, p, 1.2, dmg, uf)
			Fx.explosion(g.world, p + Vector3.UP * 0.2, 0.7))
