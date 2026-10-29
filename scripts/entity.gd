class_name Entity
extends Node3D
## Base for everything with a team and hit points: buildings, turrets and units.

var game: Game
var team: int = Team.NEUTRAL
var max_hp := 100.0
var hp := 100.0
var is_air := false
var radius := 0.8
var bar_height := 2.0
var explosion_size := 1.6
var last_hit_time := -100.0
var last_air_hit_time := -100.0
## The 2D sprite view drawing this entity (scripts/view/); it may outlive the entity (wrecks).
var view: Node2D


func is_alive() -> bool:
	return hp > 0.0 and is_inside_tree()


## Horizontal distance from this entity's edge to a point.
func flat_distance_to(p: Vector3) -> float:
	var d := Vector2(global_position.x - p.x, global_position.z - p.z).length()
	return maxf(0.0, d - radius)


func aim_point() -> Vector3:
	return global_position + Vector3.UP * 0.8


func take_damage(amount: float, attacker_team: int, from_air := false) -> void:
	if not is_alive() or not Team.hostile(team, attacker_team):
		return
	hp -= amount
	last_hit_time = game.time
	if from_air:
		last_air_hit_time = game.time
	if hp <= 0.0:
		_on_depleted(attacker_team)


## A shell landed on this entity. Only tanks have armour; everything else takes the full hit.
func receive_shell(amount: float, _pen: float, attacker_team: int, _from: Vector3) -> void:
	Fx.explosion(game.world, aim_point(), 0.6)
	take_damage(amount, attacker_team)


func _on_depleted(_attacker_team: int) -> void:
	hp = 0.0
	Fx.explosion(game.world, aim_point(), explosion_size)
	if is_instance_valid(view) and view.has_method("on_destroyed"):
		view.on_destroyed()
	game.on_entity_destroyed(self)
	queue_free()
