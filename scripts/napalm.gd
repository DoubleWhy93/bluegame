class_name Napalm
extends Node3D
## A patch of burning fuel left by a flame tank's napalm (tier-2 upgrade). Damages hostile ground units,
## turrets and buildings standing in it for a few seconds.

const RADIUS := 1.3
const DURATION := 4.0
const TICK := 0.5

var game: Game
var team := Team.NEUTRAL
var damage_per_tick := 5.0
var _left := DURATION
var _tick := 0.0
var _visual: Node2D


static func spawn(p_game: Game, p_team: int, point: Vector3, dmg: float) -> void:
	var n := Napalm.new()
	n.game = p_game
	n.team = p_team
	n.damage_per_tick = dmg
	p_game.world.add_child(n)
	n.global_position = WorldView.on_ground(point)
	n._visual = Node2D.new()
	n._visual.position = WorldView.to_screen(n.global_position)
	WorldView.current.fx.add_child(n._visual)
	if WorldView.current.river:
		Fx.ground_fire(n._visual, RADIUS, DURATION)
		Fx.scorch(null, n.global_position, RADIUS)
	else:
		Fx.fire_column(n._visual, Vector2.ZERO)
		Fx.fire_light(n._visual, Vector2(0, -10))
		Fx.scorch(null, n.global_position, 0.9)


func _process(delta: float) -> void:
	_left -= delta
	_tick -= delta
	if _tick <= 0.0:
		_tick = TICK
		for list: Array in [game.units.duplicate(), game.turrets.duplicate(), game.buildings]:
			for e: Entity in list:
				if is_instance_valid(e) and e.is_alive() and not e.is_air and Team.hostile(team, e.team) \
						and e.flat_distance_to(global_position) <= RADIUS:
					e.take_damage(damage_per_tick, team)
	if _left <= 0.0:
		_visual.queue_free()
		queue_free()
