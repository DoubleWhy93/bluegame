class_name FighterStrike
extends Node3D
## Radar air support: a jet flies in and hits a small area. AA cannot stop it.

var game: Game
var team := Team.PLAYER
var point := Vector3.ZERO
var _marker: MeshInstance3D


func _ready() -> void:
	var color := Team.color(team)
	var r: float = Defs.STRIKE.radius
	var delay: float = Defs.STRIKE.delay
	_marker = Mats.add(self, Mats.torus(r - 0.2, r), Mats.glow(color, 3.0), point + Vector3.UP * 0.1, Vector3.ZERO, false)
	var pulse := _marker.create_tween().set_loops()
	pulse.tween_property(_marker, "scale", Vector3(0.85, 1.0, 0.85), 0.2)
	pulse.tween_property(_marker, "scale", Vector3.ONE, 0.2)

	var jet := _build_jet(color)
	# Jets come in from their own side of the map.
	var side := -1.0 if team == Team.PLAYER else 1.0
	jet.position = point + Vector3(side * 70.0, 10.0, 0.0)
	jet.basis = Basis.looking_at(Vector3(-side, 0.0, 0.0), Vector3.UP)
	var tw := create_tween()
	tw.tween_property(jet, "position", point + Vector3(0.0, 7.0, 0.0), delay)
	tw.tween_callback(_impact)
	tw.tween_property(jet, "position", point + Vector3(-side * 70.0, 14.0, 0.0), 1.6)
	tw.tween_callback(queue_free)


func _impact() -> void:
	var r: float = Defs.STRIKE.radius
	game.damage_area(team, point, r, Defs.STRIKE.damage)
	Fx.explosion(game.world, point + Vector3.UP * 0.5, 2.4)
	for i in 4:
		var a := randf() * TAU
		var off := Vector3(cos(a), 0.0, sin(a)) * randf_range(0.8, r)
		Fx.explosion(game.world, point + off + Vector3.UP * 0.4, randf_range(1.0, 1.6))
	_marker.queue_free()


func _build_jet(color: Color) -> Node3D:
	var jet := Node3D.new()
	add_child(jet)
	var metal := Assets.pbr("metal_plate", 1.5, Color(0.55, 0.58, 0.6), 0.8)
	Mats.add(jet, Mats.box(Vector3(0.35, 0.3, 2.2)), metal)
	Mats.add(jet, Mats.prism(Vector3(2.6, 0.06, 0.9)), metal, Vector3(0, 0, 0.2), Vector3(-90, 0, 0))
	Mats.add(jet, Mats.box(Vector3(0.9, 0.06, 0.35)), metal, Vector3(0, 0.05, 0.95))
	Mats.add(jet, Mats.box(Vector3(0.06, 0.5, 0.4)), Mats.team(team), Vector3(0, 0.3, 0.95))
	Mats.add(jet, Mats.sphere(0.14), Mats.glow(color, 6.0), Vector3(0, 0, 1.15), Vector3.ZERO, false)
	return jet
