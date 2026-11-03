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
## Ambient effects that run while the building is owned (steam, pulsing lights...), per kind.
var _ambient: Array[Node] = []
var _pulse: PointLight2D
var _pulse_t := 0.0
## Factories: a sign by the door showing the tank this factory builds.
var _sign: PanelContainer
var _sign_icon: SheetIcon
var _sign_tier := -1
## Ownership: a team-colour outline around the footprint on the ground, and a waving flag at its corner.
var _plate: Node2D
var _flag: Node2D
## Factories at work: a beacon by the door and bursts of welding sparks inside.
var _beacon: PointLight2D
var _spark_t := 0.0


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
	_make_ambient()
	_make_team_marks()
	WorldView.current.units.add_child(self)
	position = WorldView.to_screen(building.position)
	_plate.position = position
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
	_animate_ambient(delta)
	_animate_work(delta)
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


func _make_team_marks() -> void:
	_plate = Node2D.new()
	var half := Vector2(building.size) * Defs.TILE * 0.5 + Vector2.ONE * 0.35
	_plate.draw.connect(func() -> void:
		var c := Team.color(_team)
		var pts := PackedVector2Array()
		for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			pts.append(Iso.to_screen(half * q))
		_plate.draw_colored_polygon(pts, Color(c, 0.22))
		pts.append(pts[0])
		_plate.draw_polyline(pts, Color(c, 1.0), 4.0, true))
	WorldView.current.shadows.add_child(_plate)
	_flag = Node2D.new()
	# Planted at the footprint's west corner, clear of the building.
	_flag.position = Iso.to_screen(Vector2(-half.x, half.y))
	_flag.z_index = 2
	_flag.draw.connect(_draw_flag)
	add_child(_flag)


func _draw_flag() -> void:
	var t := Time.get_ticks_msec() * 0.006 + position.x
	_flag.draw_line(Vector2(0, 0), Vector2(0, -92), Color(0.12, 0.12, 0.12), 3.0)
	var top := PackedVector2Array()
	var bottom := PackedVector2Array()
	for i in 7:
		var x := i * 8.0
		var y := sin(t + i * 0.9) * (0.6 + i * 0.5)
		top.append(Vector2(x, -92.0 + y))
		bottom.insert(0, Vector2(x, -60.0 + y))
	_flag.draw_colored_polygon(top + bottom, Team.color(_team))


func _exit_tree() -> void:
	if is_instance_valid(_plate):
		_plate.queue_free()


## While a factory or lab builds: its door beacon pulses quicker as the vehicle nears completion, and
## welding sparks flash inside. Small on purpose, and it stops when idle or neutral.
func _animate_work(delta: float) -> void:
	_flag.queue_redraw()
	if building.kind != "factory" and building.kind != "lab":
		return
	if _team == Team.NEUTRAL or building.hp <= 0.0:
		_beacon.energy = 0.0
		return
	var progress := clampf(building.production_progress(), 0.0, 1.0)
	_beacon.energy = 0.5 + 0.9 * maxf(0.0, sin(Time.get_ticks_msec() * (0.004 + 0.012 * progress)))
	_spark_t -= delta
	if _spark_t <= 0.0:
		_spark_t = randf_range(0.5, 1.8)
		var half := Vector2(building.size) * Defs.TILE * 0.5
		var at := Vector2(randf_range(0.2, 0.85) * half.x * building.exit_side, randf_range(-0.6, 0.6) * half.y)
		Fx.weld_sparks(position + Iso.to_screen(at, randf_range(0.5, 1.5)))


## Per-kind working animation, on top of the sprite sheet's own frames.
func _make_ambient() -> void:
	var half := Vector2(building.size) * Defs.TILE * 0.5
	if building.kind == "factory" or building.kind == "lab":
		_beacon = Fx.light(Color(1.0, 0.65, 0.2), 0.0, 3.0)
		_beacon.position = Iso.to_screen(Vector2(half.x * building.exit_side, half.y * 0.5), 1.8)
		add_child(_beacon)
	match building.kind:
		"power":
			# Cooling towers vent white steam (their tops come from the sheet's "smoke" list) and hum.
			for s in _stacks:
				s.color_ramp = Fx._ramp([Color(0.85, 0.85, 0.82, 0.0), Color(0.9, 0.9, 0.88, 0.5), Color(1, 1, 1, 0.0)], [0.0, 0.15, 1.0])
			_pulse = Fx.light(Color(0.55, 0.85, 1.0), 0.0, 3.0)
			_pulse.position = Iso.to_screen(Vector2.ZERO, 1.5)
			add_child(_pulse)
		"lab":
			_pulse = Fx.light(Color(0.6, 0.45, 1.0), 0.0, 4.5)
			_pulse.position = Iso.to_screen(Vector2.ZERO, 2.0)
			add_child(_pulse)
		"airfield":
			# Runway edge lights chasing toward the runway's end.
			var lights := Node2D.new()
			var state := {"t": 0.0}
			lights.draw.connect(func() -> void:
				for i in 8:
					var on := int(state.t * 6.0) % 8 == i
					var p := Iso.to_screen(Vector2(-half.x + 0.5 + i * (half.x * 2.0 - 1.0) / 7.0, half.y - 0.3), 0.1)
					lights.draw_circle(p, 3.0 if on else 1.8, Color(1.0, 0.85, 0.4) if on else Color(0.6, 0.35, 0.15)))
			lights.set_meta("state", state)
			add_child(lights)
			_ambient.append(lights)


## Called when this building finishes producing something (a tank, an aircraft, a UFO).
func on_produced() -> void:
	match building.kind:
		"factory", "lab":
			# Door lights up and dust kicks out as the vehicle rolls out (the door is on the east side).
			var door := Iso.to_screen(Vector2(float(building.size.x) * Defs.TILE * 0.5 * building.exit_side, 0.0), 0.8)
			var l := Fx.light(Color(1.0, 0.8, 0.45), 2.2, 3.5)
			l.position = door
			add_child(l)
			var tw := l.create_tween()
			tw.tween_property(l, "energy", 0.0, 1.2)
			tw.tween_callback(l.queue_free)
			Fx.muzzle_dust(null, building.global_position + Vector3(float(building.size.x) * Defs.TILE * 0.5 * building.exit_side, 0.0, 0.0))
		"airfield", "radar", "hq":
			if _pulse == null:
				_pulse = Fx.light(Team.color(_team), 0.0, 4.0)
				_pulse.position = Iso.to_screen(Vector2.ZERO, 1.5)
				add_child(_pulse)
			_pulse_t = 1.0


func _animate_ambient(delta: float) -> void:
	var on := _team != Team.NEUTRAL
	for n in _ambient:
		if n is CPUParticles2D:
			(n as CPUParticles2D).emitting = on
		elif n.has_meta("state"):
			n.visible = on
			n.get_meta("state").t += delta
			(n as Node2D).queue_redraw()
	if _pulse != null:
		_pulse_t = maxf(0.0, _pulse_t - delta)
		var base := 0.0
		if on and (building.kind == "power" or building.kind == "lab"):
			base = 0.5 + 0.35 * sin(Time.get_ticks_msec() * 0.0017)
		_pulse.energy = base + _pulse_t * 2.0


func _update_team() -> void:
	_team = building.team
	if _sign != null:
		_update_sign()
	Sheet.set_variant(_sprite, _sheet, Sheet.team_variant(_team))
	_plate.queue_redraw()
	_flag.visible = _team != Team.NEUTRAL
	for s in _stacks:
		s.emitting = _team != Team.NEUTRAL
	for l in _lights:
		l.enabled = _team != Team.NEUTRAL
		l.color = Team.color(_team).lerp(Color(1, 0.85, 0.6), 0.5)
