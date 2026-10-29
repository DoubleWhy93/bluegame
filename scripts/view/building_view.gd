class_name BuildingView
extends Node2D
## Draws a Building from its pre-rendered sheet (tools/blender/buildings.py): team-coloured variant that
## changes on capture, looping machinery animation while owned, smokestacks, lamps, and damage smoke/fire.

var building: Building
var _sprite: Sprite2D
var _team := -99
var _stacks: Array[CPUParticles2D] = []
var _lights: Array[PointLight2D] = []
var _smoke: CPUParticles2D
var _fire: CPUParticles2D
var _fire_light: PointLight2D
var _anim := 0.0


func setup(p_building: Building) -> void:
	building = p_building
	_sprite = Sheet.sprite(building.kind, Sheet.team_variant(building.team))
	add_child(_sprite)
	var m := Sheet.meta(building.kind)
	for p: Array in m.get("smoke", []):
		var s := Fx.stack_smoke()
		s.position = _model_to_local(p)
		add_child(s)
		_stacks.append(s)
	for p: Array in m.get("lights", []):
		var l := Fx.lamp(self, _model_to_local(p))
		_lights.append(l)
	WorldView.current.units.add_child(self)
	position = WorldView.to_screen(building.position)
	_anim = randf() * 10.0
	_update_team()


## Model metres (x east, y north, z up) to this node's local pixels.
func _model_to_local(p: Array) -> Vector2:
	return Iso.to_screen(Vector2(float(p[0]), -float(p[1])), float(p[2]))


func _process(delta: float) -> void:
	if not is_instance_valid(building):
		return
	if building.team != _team:
		_update_team()
	var m := Sheet.meta(building.kind)
	var frames := int(m.get("frames", 1))
	if frames > 1 and building.team != Team.NEUTRAL:
		_anim += delta * float(m.get("fps", 8.0))
		_sprite.frame = int(_anim) % frames
	var f := building.hp / building.max_hp
	if f < 0.6 and _smoke == null:
		_smoke = Fx.smoke_column(self, Vector2(randf_range(-20, 20), -60), 1.2)
	elif f >= 0.6 and _smoke != null:
		_smoke.queue_free()
		_smoke = null
	if f < 0.3 and _fire == null:
		_fire = Fx.fire_column(self, Vector2(randf_range(-24, 24), -30))
		_fire_light = Fx.fire_light(self, Vector2(_fire.position.x, -36))
	elif f >= 0.3 and _fire != null:
		_fire.queue_free()
		_fire_light.queue_free()
		_fire = null


func _update_team() -> void:
	_team = building.team
	Sheet.set_variant(_sprite, building.kind, Sheet.team_variant(_team))
	for s in _stacks:
		s.emitting = _team != Team.NEUTRAL
	for l in _lights:
		l.enabled = _team != Team.NEUTRAL
		l.color = Team.color(_team).lerp(Color(1, 0.85, 0.6), 0.5)
