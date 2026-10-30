class_name BuildingView
extends Node2D
## Draws a Building from its pre-rendered sheet (tools/blender/buildings.py): team-coloured variant that
## changes on capture, looping machinery animation while owned, smokestacks, lamps, and damage smoke/fire.

var building: Building
## Sprite sheet: the building kind, or factory_<tank type> for factories that have their own model.
var _sheet := ""
var _sprite: Sprite2D
var _team := -99
var _stacks: Array[CPUParticles2D] = []
var _lights: Array[PointLight2D] = []
var _smoke: CPUParticles2D
var _fire: CPUParticles2D
var _fire_light: PointLight2D
var _anim := 0.0
## Factories: a sign by the door showing the tank this factory builds.
var _sign: PanelContainer
var _sign_icon: SheetIcon
var _sign_tier := -1


func setup(p_building: Building) -> void:
	building = p_building
	_sheet = sheet_name(building)
	_sprite = Sheet.sprite(_sheet, Sheet.team_variant(building.team))
	add_child(_sprite)
	var m := Sheet.meta(_sheet)
	for p: Array in m.get("smoke", []):
		var s := Fx.stack_smoke()
		s.position = _model_to_local(p)
		add_child(s)
		_stacks.append(s)
	for p: Array in m.get("lights", []):
		var l := Fx.lamp(self, _model_to_local(p))
		_lights.append(l)
	if building.kind == "factory":
		_make_sign()
	WorldView.current.units.add_child(self)
	position = WorldView.to_screen(building.position)
	_anim = randf() * 10.0
	_update_team()


## Stand-in art for buildings whose own sheets haven't been rendered yet.
const FALLBACK := {"lab": "factory_siege", "airfield": "factory_flak", "power": "tech"}


static func sheet_name(b: Building) -> String:
	var n := b.kind
	if b.kind == "factory":
		n = "factory_" + b.tank_type
	elif b.kind == "airfield":
		n = "airfield_" + b.plane
	for candidate: String in [n, b.kind, String(FALLBACK.get(b.kind, "factory"))]:
		if Sheet.meta(candidate).has("frame") and ResourceLoader.exists(Sheet.DIR + candidate + "_neutral.png"):
			return candidate
	return "factory"


## Model metres (x east, y north, z up) to this node's local pixels.
func _model_to_local(p: Array) -> Vector2:
	return Iso.to_screen(Vector2(float(p[0]), -float(p[1])), float(p[2]))


func _process(delta: float) -> void:
	if not is_instance_valid(building):
		return
	if building.team != _team:
		_update_team()
	elif _sign != null and building.tier != _sign_tier:
		_update_sign()
	var m := Sheet.meta(_sheet)
	var frames := int(m.get("frames", 1))
	if frames > 1 and building.team != Team.NEUTRAL:
		_anim += delta * float(m.get("fps", 8.0))
		_sprite.frame = int(_anim) % frames
	var f := building.hp / building.max_hp
	# Below half health the building looks battered: soot-darkened, more so the worse it gets.
	var wear := clampf((0.5 - f) / 0.5, 0.0, 1.0)
	_sprite.modulate = Color.WHITE.lerp(Color(0.55, 0.5, 0.46), wear)
	_update_rubble(wear)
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


var _rubble: Node2D
var _rubble_wear := -1.0


## Scorch marks and rubble scattered over the footprint, growing with the damage.
func _update_rubble(wear: float) -> void:
	var step := snappedf(wear, 0.25)
	if step == _rubble_wear:
		return
	_rubble_wear = step
	if _rubble == null:
		_rubble = Node2D.new()
		_rubble.z_index = 1
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(building.cell)
		var spots: Array = []
		var half := Vector2(building.size) * Defs.TILE * 0.5
		# Rubble piles: a few small, irregular chunks each, in concrete and rust tones.
		for i in 10:
			var pile: Array = []
			for j in rng.randi_range(3, 6):
				pile.append([Vector2(rng.randf_range(-7, 7), rng.randf_range(-4, 3)), Vector2(rng.randf_range(2, 5), rng.randf_range(2, 4)),
					[Color(0.32, 0.3, 0.28), Color(0.22, 0.2, 0.19), Color(0.35, 0.2, 0.12)][rng.randi_range(0, 2)]])
			spots.append([Vector2(rng.randf_range(-half.x, half.x) * 0.9, rng.randf_range(-half.y, half.y) * 0.9), pile, rng.randf()])
		_rubble.draw.connect(func() -> void:
			for s: Array in spots:
				if float(s[2]) < _rubble_wear:
					var at := Iso.to_screen(s[0] as Vector2, 0.3)
					Fx.draw_ellipse(_rubble, at, 0.22, Color(0.03, 0.03, 0.03, 0.3))
					for chunk: Array in s[1]:
						_rubble.draw_rect(Rect2(at + (chunk[0] as Vector2), chunk[1] as Vector2), chunk[2] as Color))
		add_child(_rubble)
	_rubble.queue_redraw()


func _make_sign() -> void:
	_sign = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.055, 0.05, 0.85)
	sb.set_corner_radius_all(4)
	sb.set_border_width_all(2)
	sb.set_content_margin_all(2)
	_sign.add_theme_stylebox_override("panel", sb)
	_sign_icon = SheetIcon.make(60)
	_sign.add_child(_sign_icon)
	_sign.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# On the ground by the tank door (east side), just in front of the building.
	var corner := Vector2(float(building.size.x) * Defs.TILE * 0.5 + 0.4, float(building.size.y) * Defs.TILE * 0.5 - 0.4)
	_sign.position = Iso.to_screen(corner, 1.4) - Vector2(32, 32)
	_sign.light_mask = 0
	_sign_icon.light_mask = 0
	add_child(_sign)


func _update_sign() -> void:
	_sign_tier = building.tier
	var faction := Team.ENEMY if _team == Team.ENEMY else Team.PLAYER
	var sheet := TankView.sheet_name(faction, building.tank_type, building.tier)
	_sign_icon.clear()
	_sign_icon.add_layer(sheet, sheet + "_hull", "", 20)
	_sign_icon.add_layer(sheet, sheet + "_turret", "", 20)
	(_sign.get_theme_stylebox("panel") as StyleBoxFlat).border_color = Team.color(_team)


func _update_team() -> void:
	_team = building.team
	if _sign != null:
		_update_sign()
	Sheet.set_variant(_sprite, _sheet, Sheet.team_variant(_team))
	for s in _stacks:
		s.emitting = _team != Team.NEUTRAL
	for l in _lights:
		l.enabled = _team != Team.NEUTRAL
		l.color = Team.color(_team).lerp(Color(1, 0.85, 0.6), 0.5)
