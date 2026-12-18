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
var _fire: Sprite2D
var _fire_light: PointLight2D
var _firebrands: CPUParticles2D
var _breach_uv := Vector2.ZERO
var _damage_origin: Vector2
var _wear := 0.0
var _industrial := false
var _model: MeshInstance3D
var _facade: MeshInstance3D
const RUBBLE := preload("res://assets/blender/building_rubble.png")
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
var _banner: MeshInstance3D
var _apron: Sprite2D
## Factories at work: a beacon by the door and bursts of welding sparks inside.
var _beacon: PointLight2D
var _spark_t := 0.0
var _weld := Vector3.ZERO
const WORK_BAYS := [Vector2(-111,-7),Vector2(-11,11)]


func setup(p_building: Building) -> void:
	building = p_building
	_sheet = sheet_name(building)
	_sprite = Sheet.sprite(_sheet, Sheet.team_variant(building.team))
	_industrial = _sheet in ["factory_battle", "hq"]
	if _industrial:
		_sprite.material = WorldView.current.building_damage
		_sprite.set_instance_shader_parameter("industrial", true)
	add_child(_sprite)
	var river := WorldView.current.river
	if river:
		var asset := "Site_" + building.kind
		if building.kind == "hq":
			asset = "Exchange"
		elif building.kind == "factory":
			asset = "Foundry"
		if river.meshes.has(asset):
			_model = river.spawn(asset,building.position)
			_facade = river.facade(_model,building.kind)
			building.bar_height = {"hq":6.85, "factory":5.44}.get(building.kind,4.70)
			_sprite.hide()
	var m := Sheet.meta(_sheet)
	var roof := float(m.get("height_m", 2.5))
	_damage_origin = Iso.to_screen(Vector2.ZERO, roof * 0.54)
	for p: Array in m.get("smoke", []):
		if _model:
			continue
		var s := Fx.stack_smoke()
		s.position = _model_to_local(p)
		add_child(s)
		_stacks.append(s)
	if _model and building.kind in ["factory","power"]:
		var stacks := [[-1.75,-1.75,5.88],[-1.46,-1.46,5.48]] if building.kind=="factory" else [[-0.59,-0.59,3.56],[0.52,0.52,3.76]]
		for point: Array in stacks:
			var steam := Fx.stack_smoke()
			steam.position = _model_to_local(point)
			add_child(steam)
			_stacks.append(steam)
	for p: Array in m.get("lights", []):
		if _model:
			continue
		var l := Fx.lamp(self, _model_to_local(p))
		if _industrial:
			l.energy *= 0.55
		_lights.append(l)
	if building.kind == "factory":
		_make_sign()
	_make_ambient()
	_make_team_marks(roof)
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
	if _model:
		_model.position = building.position
	if _sign != null and building.tier != _sign_tier:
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
	if f < 0.6 and _smoke == null:
		_damage_origin.x = randf_range(-20, 20)
		if _facade:
			# Project the roof opening into the same canvas as the particles.
			var panel := _facade.mesh as QuadMesh
			_breach_uv = Vector2(0.5+_damage_origin.x/(panel.size.x*Iso.PPM),0.42 if building.kind=="factory" else 0.53)
			var anchor := _facade.position+_facade.basis*Vector3((_breach_uv.x-0.5)*panel.size.x,(0.5-_breach_uv.y)*panel.size.y,0)
			_damage_origin = Iso.to_screen(Vector2(anchor.x,anchor.z),anchor.y)
			_facade.set_instance_shader_parameter("breach",Vector3(_breach_uv.x,_breach_uv.y,0.0))
		_smoke = Fx.smoke_column(self, _damage_origin, 1.2)
	elif f >= 0.6 and _smoke != null:
		_smoke.emitting = false
		var clear := _smoke.create_tween()
		clear.tween_interval(_smoke.lifetime)
		clear.tween_callback(_smoke.queue_free)
		_smoke = null
	if f < 0.3 and _fire == null:
		var source := _damage_origin + Vector2(randf_range(-10, 10), 10)
		if _facade:
			source = _damage_origin+Vector2((source.x-_damage_origin.x)*0.23,0)
			_firebrands = Fx.wreck_embers(self,source)
			_firebrands.amount = 29
			_firebrands.gravity = Vector2(19,-27)
		_fire = Fx.fire_column(self, source)
		_fire_light = Fx.fire_light(self, source + Vector2.UP * 6)
	elif f >= 0.3 and _fire != null:
		_fire.queue_free()
		_fire_light.queue_free()
		_fire = null
		if _facade:
			_firebrands.emitting = false
			var fade := _firebrands.create_tween()
			fade.tween_interval(_firebrands.lifetime)
			fade.tween_callback(_firebrands.queue_free)
			_firebrands = null
			_facade.set_instance_shader_parameter("breach",Vector3(_breach_uv.x,_breach_uv.y,0.0))
	if _facade and _fire:
		_facade.set_instance_shader_parameter("breach",Vector3(_breach_uv.x,_breach_uv.y,_fire_light.energy))
	if wear != _wear:
		_wear = wear
		if _model:
			_model.set_instance_shader_parameter("damage",wear)
		if _facade:
			_facade.set_instance_shader_parameter("damage",wear)
		_sprite.material = WorldView.current.building_damage if _industrial or wear > 0 else null
		var radius := minf(building.size.x, building.size.y) * Defs.TILE * Iso.PPM * 0.46
		var origin := _damage_origin / Iso.SPRITE_SCALE
		_sprite.set_instance_shader_parameter("damage", Vector4(origin.x, origin.y, radius / Iso.SPRITE_SCALE, wear))
		_update_rubble(wear)


var _rubble: Node2D
var _rubble_wear := -1.0


## Reveal more of the same debris as damage accumulates.
func _update_rubble(wear: float) -> void:
	var step := snappedf(wear, 0.25)
	if step == _rubble_wear:
		return
	_rubble_wear = step
	if _rubble == null:
		_rubble = Node2D.new()
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(building.cell)
		var half := Vector2(building.size) * Defs.TILE * 0.5
		# Scatter along the two near edges, leaving the front corner free for signs.
		for i in 8:
			var along := [0.22, -0.73, -0.26, 0.61][i / 2] as float
			along += rng.randf_range(-0.09, 0.09)
			var corner := Vector2(along, 0.94) if i % 2 == 0 else Vector2(0.94, along)
			var pile := Sprite2D.new()
			pile.texture = RUBBLE
			pile.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			pile.hframes = 4
			pile.vframes = 2
			pile.frame = rng.randi_range(0, 7)
			pile.position = Iso.to_screen(corner * half)
			pile.scale = Vector2.ONE * rng.randf_range(0.45, 0.67) * minf(1.0, half.x / 3.0)
			pile.modulate = Color(0.75, 0.69, 0.62)
			_rubble.add_child(pile)
		add_child(_rubble)
		move_child(_rubble, _sprite.get_index() + 1)
	for i in _rubble.get_child_count():
		_rubble.get_child(i).visible = i < step * 8


func _make_sign() -> void:
	_sign = PanelContainer.new()
	_sign.z_index = 7 # Keep the production icon readable through smoke.
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.085, 0.078, 0.065, 0.76)
	sb.set_corner_radius_all(4)
	sb.set_border_width_all(1)
	sb.set_content_margin_all(2)
	_sign.add_theme_stylebox_override("panel", sb)
	_sign_icon = SheetIcon.make(60)
	_sign.add_child(_sign_icon)
	_sign.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# On the ground by the tank door (east side), just in front of the building.
	var corner := Vector2(float(building.size.x) * Defs.TILE * 0.5 + 0.4, float(building.size.y) * Defs.TILE * 0.5 - 0.4)
	if _facade:
		corner = Vector2(4.65,1.24)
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


func _make_team_marks(roof: float) -> void:
	_plate = Node2D.new()
	var half := Vector2(building.size) * Defs.TILE * 0.5 + Vector2.ONE * 0.35
	if _facade:
		var river := WorldView.current.river
		var span := 12.0 if building.kind in ["hq","factory"] else 9.0
		var apron := Sprite2D.new()
		_apron = apron
		apron.texture = WorldView.current.soft
		apron.scale = Vector2(1.0,sin(Iso.ELEVATION))*span*Iso.PPM/apron.texture.get_width()
		apron.material = river.yard
		apron.set_instance_shader_parameter("span",span)
		apron.set_instance_shader_parameter("half_width",3.65 if span > 10.0 else 2.41)
		apron.set_instance_shader_parameter("toe",0.39 if span > 10.0 else 0.0)
		apron.set_instance_shader_parameter("factory",building.kind == "factory")
		apron.set_instance_shader_parameter("origin",Vector2(building.position.x,building.position.z))
		_plate.add_child(apron)
		river.ground_marks.add_child(_plate)
		_banner = river.add_standard(_model,half)
		return
	if WorldView.current.foundation_shadow.shader != null:
		var footprint := Vector2(building.size) * Defs.TILE * 0.5
		var reach := minf(roof * 0.47, footprint.x * 0.72)
		if _model:
			reach = 0.0
		var width := 2.0 * (footprint.length() + reach + 0.7)
		var shadow := Sprite2D.new()
		shadow.texture = WorldView.current.soft
		shadow.scale = Vector2(1.0, sin(Iso.ELEVATION)) * width * Iso.PPM / shadow.texture.get_width()
		shadow.material = WorldView.current.foundation_shadow
		shadow.set_instance_shader_parameter("half_size", footprint)
		shadow.set_instance_shader_parameter("reach", reach)
		shadow.set_instance_shader_parameter("width_m", width)
		shadow.show_behind_parent = true
		_plate.add_child(shadow)
	_plate.draw.connect(func() -> void:
		if _model:
			return
		var c := Team.color(_team)
		var pts := PackedVector2Array()
		for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			pts.append(Iso.to_screen(half * q))
		_plate.draw_colored_polygon(pts, Color(c, 0.08))
		pts.append(pts[0])
		_plate.draw_polyline(pts, Color(0.09, 0.07, 0.05, 0.38), 4.0, true)
		_plate.draw_polyline(pts, Color(c, 0.68), 2.2, true))
	if _model:
		WorldView.current.river.ground_marks.add_child(_plate)
	else:
		WorldView.current.shadows.add_child(_plate)
	_flag = Node2D.new()
	# Planted at the footprint's west corner, clear of the building.
	_flag.position = Iso.to_screen(Vector2(-half.x, half.y))
	_flag.z_index = 2
	_flag.draw.connect(_draw_flag)
	add_child(_flag)


func _draw_flag() -> void:
	var t := Time.get_ticks_msec() * 0.006 + position.x * 0.011
	_flag.draw_line(Vector2(0, 0), Vector2(0, -92), Color(0.12, 0.12, 0.12), 3.0)
	var cloth := Team.color(_team)
	var prev_top := Vector2(0, -92)
	var prev_bottom := Vector2(0, -60)
	var prev_color := cloth.darkened(0.32)
	for i in range(1, 13):
		var u := i / 12.0
		var wave := u * 7.0 - t
		var top := Vector2(46.0 * u, -92.0 + u * (3.0 + 4.0 * sin(wave)))
		var bottom := top + Vector2(2.0 * u * sin(wave), 32.0 + 1.6 * u * cos(wave))
		var shade := cloth.darkened(0.21 + 0.16 * cos(wave) + 0.05 * sin(2.0 * wave))
		_flag.draw_polygon(PackedVector2Array([prev_top, top, bottom, prev_bottom]),
			PackedColorArray([prev_color, shade, shade.darkened(0.18), prev_color.darkened(0.18)]))
		prev_top = top
		prev_bottom = bottom
		prev_color = shade


func _exit_tree() -> void:
	if is_instance_valid(_model):
		_model.queue_free()
	if is_instance_valid(_plate):
		_plate.queue_free()


## While a factory or lab builds: its door beacon pulses quicker as the vehicle nears completion, and
## welding sparks flash inside. Small on purpose, and it stops when idle or neutral.
func _animate_work(delta: float) -> void:
	if _flag:
		_flag.queue_redraw()
	if building.kind != "factory" and building.kind != "lab":
		return
	if _team == Team.NEUTRAL or building.hp <= 0.0:
		_beacon.energy = 0.0
		if _facade:
			_facade.set_instance_shader_parameter("workshop",0.0)
		return
	var progress := clampf(building.production_progress(), 0.0, 1.0)
	_beacon.energy = 0.5 + 0.9 * maxf(0.0, sin(Time.get_ticks_msec() * (0.004 + 0.012 * progress)))
	if _facade:
		_facade.set_instance_shader_parameter("workshop",0.24 + _beacon.energy*0.19)
		_weld.z = maxf(0.0,_weld.z - delta*7.5)
	_spark_t -= delta
	if _spark_t <= 0.0:
		_spark_t = randf_range(0.5, 1.8)
		var half := Vector2(building.size) * Defs.TILE * 0.5
		var at := Vector2(randf_range(0.2, 0.85) * half.x * building.exit_side, randf_range(-0.6, 0.6) * half.y)
		var height := randf_range(0.5, 1.5)
		if _facade:
			var bay: Vector2 = WORK_BAYS[0 if at.y < 0.0 else 1]
			var point := bay + Vector2(at.y*7,(1.0-height)*17)
			Fx.weld_sparks(position + point)
			# Local canvas pixels to the projected factory panel.
			var panel := _facade.mesh as QuadMesh
			var uv := Vector2(0.5,1.0) + (point/Iso.PPM - Vector2(0,2.25*sin(Iso.ELEVATION))) / panel.size
			_weld = Vector3(uv.x,uv.y,1.0)
		else:
			Fx.weld_sparks(position + Iso.to_screen(at,height))
	if _facade:
		_facade.set_instance_shader_parameter("weld",_weld)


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
	if _model:
		_model.set_instance_shader_parameter("paint",Team.color(_team))
	if _facade:
		_facade.set_instance_shader_parameter("paint",Team.color(_team))
	if _sign != null:
		_update_sign()
	Sheet.set_variant(_sprite, _sheet, Sheet.team_variant(_team))
	_plate.queue_redraw()
	if _banner:
		_apron.set_instance_shader_parameter("owned",_team != Team.NEUTRAL)
		_banner.get_parent().visible = _team != Team.NEUTRAL
		_banner.set_instance_shader_parameter("paint",Team.color(_team))
	else:
		_flag.visible = _team != Team.NEUTRAL
	for s in _stacks:
		s.emitting = _team != Team.NEUTRAL
	for l in _lights:
		l.enabled = _team != Team.NEUTRAL
		l.color = Team.color(_team).lerp(Color(1, 0.85, 0.6), 0.5)
