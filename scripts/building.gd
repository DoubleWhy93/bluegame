class_name Building
extends Entity
## A fixed map structure. Buildings are never destroyed: at 0 HP they switch to the attacker's team.

var kind := ""
var cell := Vector2i.ZERO
var size := Vector2i.ONE
var timer := 0.0
## +1 if units leave through the east side, -1 for west (always faces the map center).
var exit_side := 1
var _accent: StandardMaterial3D
var _flag_mat: ShaderMaterial
var _dish: Node3D
var _wheel: Node3D
var _label: Label3D
var _smoke: GPUParticles3D
var _fire: GPUParticles3D
var _chimney_smoke: Array[GPUParticles3D] = []


func setup(p_game: Game, p_kind: String, p_cell: Vector2i, p_team: int) -> void:
	game = p_game
	kind = p_kind
	cell = p_cell
	team = p_team
	var def: Dictionary = Defs.BUILDINGS[kind]
	size = def.size
	max_hp = def.hp
	hp = max_hp
	bar_height = float(def.height) + 1.0
	radius = 0.0
	position = Vector3((cell.x + size.x * 0.5) * Defs.TILE, 0.0, (cell.y + size.y * 0.5) * Defs.TILE)
	exit_side = 1 if position.x < game.map_size.x * Defs.TILE * 0.5 else -1
	_accent = Mats.team_accent(_paint_color())
	_build_visual(def)
	_update_team_visuals()
	match kind:
		"hq":
			timer = Defs.HQ_UFO_INTERVAL * 0.5
		"factory":
			timer = Defs.FACTORY_TANK_INTERVAL * 0.7


func display_name() -> String:
	return String(Defs.BUILDINGS[kind].name)


func footprint_rect() -> Rect2:
	return Rect2(Vector2(cell) * Defs.TILE, Vector2(size) * Defs.TILE)


func flat_distance_to(p: Vector3) -> float:
	var r := footprint_rect()
	var dx := maxf(maxf(r.position.x - p.x, 0.0), p.x - r.end.x)
	var dz := maxf(maxf(r.position.y - p.z, 0.0), p.z - r.end.y)
	return sqrt(dx * dx + dz * dz)


func aim_point() -> Vector3:
	return global_position + Vector3.UP * 1.2


func closest_point(p: Vector3, inset := 0.0) -> Vector3:
	var r := footprint_rect().grow(-inset)
	return Vector3(clampf(p.x, r.position.x, r.end.x), 0.0, clampf(p.z, r.position.y, r.end.y))


func occupies(c: Vector2i) -> bool:
	return Rect2i(cell, size).has_point(c)


func exit_cell() -> Vector2i:
	var y := cell.y + floori(size.y * 0.5)
	var x := cell.x + size.x if exit_side > 0 else cell.x - 1
	return Vector2i(x, y)


func rally_cell() -> Vector2i:
	return exit_cell() + Vector2i(3 * exit_side, 0)


## 0..1 progress toward the next thing this building produces, or -1 if it produces nothing.
func production_progress() -> float:
	if team == Team.NEUTRAL:
		return -1.0
	match kind:
		"hq":
			return timer / Defs.HQ_UFO_INTERVAL
		"factory":
			return timer / Defs.FACTORY_TANK_INTERVAL
		"radar":
			return timer / Defs.RADAR_INTERVAL
	return -1.0


func _process(delta: float) -> void:
	if _dish:
		_dish.rotate_y(delta * 1.2)
	if _wheel and team != Team.NEUTRAL:
		_wheel.rotate_z(delta * 2.0)
	_update_damage_effects()
	if team == Team.NEUTRAL:
		return
	match kind:
		"hq":
			if game.count_ufos_from(self) < Defs.HQ_UFO_CAP:
				timer += delta
			if timer >= Defs.HQ_UFO_INTERVAL:
				timer = 0.0
				game.spawn_ufo(self)
		"factory":
			# No army cap: every factory keeps producing on its own timer.
			timer += delta
			if timer >= Defs.FACTORY_TANK_INTERVAL:
				timer = 0.0
				game.spawn_tank(self)
		"mine":
			game.add_gold(team, Defs.MINE_INCOME * delta)
		"radar":
			if int(game.strike_charges[team]) < Defs.RADAR_MAX_CHARGES:
				timer += delta
			if timer >= Defs.RADAR_INTERVAL:
				timer = 0.0
				game.strike_charges[team] = int(game.strike_charges[team]) + 1


func _on_depleted(attacker_team: int) -> void:
	var old_team := team
	team = attacker_team
	hp = max_hp * Defs.CAPTURE_HP_FRACTION
	timer = 0.0
	_update_team_visuals()
	Fx.explosion(game.world, aim_point(), 2.6, Team.color(team))
	Fx.ring(game.world, global_position + Vector3.UP * 0.2, Team.color(team), maxf(size.x, size.y) * Defs.TILE)
	game.on_building_captured(self, old_team)


# --- Visuals ---------------------------------------------------------------

func _paint_color() -> Color:
	if team == Team.NEUTRAL:
		return Color(0.55, 0.55, 0.52)
	return Team.color(team).darkened(0.15)


func _update_team_visuals() -> void:
	Mats.set_team_color(_accent, _paint_color())
	_accent.emission_energy_multiplier = 0.05
	if _flag_mat:
		_flag_mat.set_shader_parameter("color", _paint_color())
	if _label:
		_label.modulate = Team.color(team).lightened(0.35)
	for s in _chimney_smoke:
		s.emitting = team != Team.NEUTRAL


func _update_damage_effects() -> void:
	var f := hp / max_hp
	if _smoke:
		_smoke.emitting = f < 0.6
	if _fire:
		_fire.emitting = f < 0.3


func _build_visual(def: Dictionary) -> void:
	var w := size.x * Defs.TILE
	var d := size.y * Defs.TILE
	var pad := Assets.pbr("concrete_floor_worn_001", 0.3)
	Mats.add(self, Mats.box(Vector3(w - 0.15, 0.25, d - 0.15)), pad, Vector3(0, 0.1, 0))
	# Painted team lines along the pad edges.
	for sz in [-1.0, 1.0]:
		Mats.add(self, Mats.box(Vector3(w - 0.6, 0.02, 0.12)), _accent, Vector3(0, 0.235, sz * (d * 0.5 - 0.3)), Vector3.ZERO, false)
	for sx in [-1.0, 1.0]:
		Mats.add(self, Mats.box(Vector3(0.12, 0.02, d - 0.6)), _accent, Vector3(sx * (w * 0.5 - 0.3), 0.235, 0), Vector3.ZERO, false)
	match kind:
		"hq":
			_build_hq()
		"factory":
			_build_factory()
		"mine":
			_build_mine()
		"radar":
			_build_radar()
	_smoke = Fx.smoke_emitter(self, Vector3(0.3, float(def.height) * 0.8, -0.2), 1.3, true)
	_smoke.emitting = false
	_fire = Fx.fire_emitter(self, Vector3(-0.4, float(def.height) * 0.6, 0.4), 1.0)
	_fire.emitting = false
	_label = Label3D.new()
	_label.text = String(def.name).to_upper()
	_label.font_size = 34
	_label.outline_size = 10
	_label.pixel_size = 0.012
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.position = Vector3(0, bar_height + 0.7, 0)
	add_child(_label)


func _prop(id: String, pos: Vector3, scale: float, yaw := 0.0) -> void:
	Assets.place(self, id, pos, scale, yaw)


func _flag(pos: Vector3, pole_height: float) -> void:
	Mats.add(self, Mats.cylinder(0.03, 0.04, pole_height), Assets.pbr("metal_plate", 1.0, Color(0.8, 0.8, 0.82), 1.0), pos + Vector3(0, pole_height * 0.5, 0))
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 0.62)
	quad.subdivide_width = 10
	quad.subdivide_depth = 4
	_flag_mat = ShaderMaterial.new()
	_flag_mat.shader = load("res://shaders/flag.gdshader")
	Mats.add(self, quad, _flag_mat, pos + Vector3(0.5, pole_height - 0.35, 0))


## Four-legged steel lattice tower with cross braces.
func _lattice(base: Vector3, height: float, width: float, mat: Material) -> void:
	var half := width * 0.5
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			Mats.add(self, Mats.box(Vector3(0.07, height, 0.07)), mat, base + Vector3(sx * half, height * 0.5, sz * half))
	var levels := maxi(2, int(height / 0.7))
	for i in range(1, levels + 1):
		var y := height * i / levels
		for sz in [-1.0, 1.0]:
			Mats.add(self, Mats.box(Vector3(width, 0.04, 0.04)), mat, base + Vector3(0, y, sz * half))
			Mats.add(self, Mats.box(Vector3(0.04, 0.04, width)), mat, base + Vector3(sz * half, y, 0))
		# One diagonal per face and level.
		var seg := height / levels
		var diag := sqrt(width * width + seg * seg)
		var ang := rad_to_deg(atan2(seg, width))
		Mats.add(self, Mats.box(Vector3(diag, 0.03, 0.03)), mat, base + Vector3(0, y - seg * 0.5, half), Vector3(0, 0, ang))
		Mats.add(self, Mats.box(Vector3(diag, 0.03, 0.03)), mat, base + Vector3(0, y - seg * 0.5, -half), Vector3(0, 0, -ang))


func _build_hq() -> void:
	var concrete := Assets.pbr("concrete_wall_008", 0.35)
	var dark_concrete := Assets.pbr("concrete_wall_008", 0.35, Color(0.62, 0.62, 0.6))
	var rust := Assets.pbr("rusty_metal_02", 0.7, Color.WHITE, 1.0)
	var plate := Assets.pbr("metal_plate", 0.8, Color(0.85, 0.86, 0.88), 1.0)
	var glass := Mats.solid(Color(0.08, 0.11, 0.14), 0.6, 0.08)
	# Main bunker block, upper command level and roof trims.
	Mats.add(self, Mats.box(Vector3(4.2, 1.8, 3.4)), concrete, Vector3(0, 1.15, -0.4))
	Mats.add(self, Mats.box(Vector3(4.3, 0.14, 3.5)), dark_concrete, Vector3(0, 2.1, -0.4))
	Mats.add(self, Mats.box(Vector3(4.24, 0.22, 3.44)), _accent, Vector3(0, 1.75, -0.4))
	Mats.add(self, Mats.box(Vector3(2.4, 1.0, 2.0)), concrete, Vector3(-0.6, 2.65, -0.7))
	Mats.add(self, Mats.box(Vector3(2.5, 0.1, 2.1)), dark_concrete, Vector3(-0.6, 3.18, -0.7))
	# Window bands.
	Mats.add(self, Mats.box(Vector3(3.4, 0.3, 0.04)), glass, Vector3(0, 1.35, 1.32))
	Mats.add(self, Mats.box(Vector3(2.0, 0.3, 0.04)), glass, Vector3(-0.6, 2.75, 0.32))
	for sx in [-1.0, 1.0]:
		Mats.add(self, Mats.box(Vector3(0.04, 0.3, 2.6)), glass, Vector3(sx * 2.12, 1.35, -0.4))
	# Door with a small porch roof.
	Mats.add(self, Mats.box(Vector3(0.9, 1.05, 0.06)), rust, Vector3(1.3, 0.78, 1.33))
	Mats.add(self, Mats.box(Vector3(1.3, 0.06, 0.5)), plate, Vector3(1.3, 1.4, 1.55))
	# Roof: comms mast, satellite dish, AC units, UFO landing pad.
	_lattice(Vector3(-1.3, 3.2, -1.3), 2.2, 0.32, rust)
	Mats.add(self, Mats.sphere(0.07), Mats.glow(Color(1, 0.15, 0.1), 6.0), Vector3(-1.3, 5.45, -1.3), Vector3.ZERO, false)
	Mats.add(self, Mats.cylinder(0.55, 0.1, 0.18), plate, Vector3(0.25, 3.55, -1.0), Vector3(-55, 30, 0))
	Mats.add(self, Mats.cylinder(0.04, 0.05, 0.5), rust, Vector3(0.25, 3.35, -1.0))
	_prop("utility_box_01", Vector3(-0.2, 3.23, -0.1), 0.45, 90)
	Mats.add(self, Mats.cylinder(0.8, 0.8, 0.05), Assets.pbr("concrete_floor_worn_001", 0.5, Color(0.5, 0.5, 0.5)), Vector3(1.3, 2.2, 0.6))
	Mats.add(self, Mats.torus(0.6, 0.68), _accent, Vector3(1.3, 2.23, 0.6), Vector3.ZERO, false)
	# Flag, lamps and supplies around the pad.
	_flag(Vector3(-2.55, 0.22, 2.5), 2.6)
	_prop("street_lamp_01", Vector3(2.65, 0.22, 2.6), 0.5, 180)
	_prop("street_lamp_01", Vector3(2.65, 0.22, -2.6), 0.5, 180)
	_prop("portable_generator", Vector3(-2.2, 0.22, -2.4), 0.55, 30)
	for i in 3:
		_prop("Barrel_01", Vector3(2.0 + (i % 2) * 0.28, 0.22, 1.8 - i * 0.26), 0.42, i * 40.0)
	_prop("metal_jerrycan_green", Vector3(1.6, 0.22, 2.4), 0.5, 15)
	_prop("metal_jerrycan_green", Vector3(1.75, 0.22, 2.42), 0.5, -10)


func _build_factory() -> void:
	var s := float(exit_side)
	var walls := Assets.pbr("factory_wall", 0.35, Color(0.85, 0.85, 0.82), 0.6)
	var roof := Assets.pbr("corrugated_iron", 0.55, Color.WHITE, 0.9)
	var rust := Assets.pbr("rusty_metal_02", 0.6, Color.WHITE, 1.0)
	var concrete := Assets.pbr("concrete_wall_008", 0.35)
	Mats.add(self, Mats.box(Vector3(4.6, 0.4, 4.4)), concrete, Vector3(0, 0.42, 0))
	Mats.add(self, Mats.box(Vector3(4.5, 1.7, 4.3)), walls, Vector3(0, 1.45, 0))
	Mats.add(self, Mats.box(Vector3(4.56, 0.2, 4.36)), _accent, Vector3(0, 2.2, 0))
	# Sawtooth roof.
	for i in 3:
		var z := -1.47 + i * 1.47
		Mats.add(self, Mats.prism(Vector3(1.47, 0.75, 4.6)), roof, Vector3(0, 2.68, z), Vector3(0, 90, 0))
		Mats.add(self, Mats.box(Vector3(4.6, 0.5, 0.04)), Mats.solid(Color(0.15, 0.2, 0.24), 0.5, 0.15), Vector3(0, 2.6, z + 0.7), Vector3(-25, 0, 0))
	# Roller door facing the exit, with a hazard-painted frame.
	var door_x := 2.27 * s
	Mats.add(self, Mats.box(Vector3(0.08, 1.5, 2.4)), rust, Vector3(door_x, 1.05, 0))
	Mats.add(self, Mats.box(Vector3(0.12, 0.14, 2.7)), _accent, Vector3(door_x, 1.88, 0))
	Mats.add(self, Mats.box(Vector3(0.12, 1.6, 0.14)), _accent, Vector3(door_x, 1.05, 1.27))
	Mats.add(self, Mats.box(Vector3(0.12, 1.6, 0.14)), _accent, Vector3(door_x, 1.05, -1.27))
	Mats.add(self, Mats.box(Vector3(0.1, 0.08, 1.6)), Mats.glow(Color(1.0, 0.75, 0.35), 3.0), Vector3(door_x + 0.05 * s, 2.0, 0), Vector3.ZERO, false)
	# Chimneys with light smoke while the factory is running.
	for z in [-1.5, -0.7]:
		Mats.add(self, Mats.cylinder(0.24, 0.3, 2.6), rust, Vector3(-1.6 * s, 3.0, z))
		var smoke := Fx.smoke_emitter(self, Vector3(-1.6 * s, 4.35, z), 0.8, false)
		_chimney_smoke.append(smoke)
	# Supplies by the door.
	_prop("wooden_military_crate", Vector3(2.4 * s, 0.22, 2.35), 0.5, 90)
	_prop("wooden_military_crate", Vector3(2.4 * s, 0.43, 2.35), 0.5, 95)
	_prop("old_military_crate", Vector3(1.8 * s, 0.22, 2.55), 0.55, 10)
	_prop("rusted_wheel_rim_01", Vector3(-2.5 * s, 0.32, 2.4), 0.9, 80)
	_prop("propane_tank", Vector3(-2.55 * s, 0.22, -2.5), 0.6)
	_prop("propane_tank", Vector3(-2.3 * s, 0.22, -2.55), 0.6)


func _build_mine() -> void:
	var rust := Assets.pbr("rusty_metal_02", 0.7, Color.WHITE, 1.0)
	var roof := Assets.pbr("corrugated_iron", 0.6, Color.WHITE, 0.9)
	var ore := Assets.pbr("aerial_rocks_02", 1.5, Color(0.95, 0.78, 0.5), 0.35)
	var nugget := Mats.solid(Color(0.85, 0.66, 0.3), 1.0, 0.3)
	# Headframe over the shaft with a winding wheel.
	_lattice(Vector3(-0.55, 0.22, -0.55), 2.9, 0.9, rust)
	Mats.add(self, Mats.box(Vector3(1.1, 0.12, 1.1)), _accent, Vector3(-0.55, 3.15, -0.55))
	_wheel = Node3D.new()
	_wheel.position = Vector3(-0.55, 3.45, -0.55)
	add_child(_wheel)
	Mats.add(_wheel, Mats.torus(0.32, 0.4), rust, Vector3.ZERO, Vector3(90, 0, 0))
	for i in 3:
		Mats.add(_wheel, Mats.box(Vector3(0.64, 0.03, 0.03)), rust, Vector3.ZERO, Vector3(0, 0, i * 60))
	# Conveyor down to the ore pile.
	Mats.add(self, Mats.box(Vector3(0.28, 0.06, 2.0)), rust, Vector3(0.25, 1.3, 0.3), Vector3(-38, 45, 0))
	for i in 5:
		var a := float(i) / 5.0 * TAU
		Assets.place(self, "rock_07", Vector3(0.95 + cos(a) * 0.35, 0.18, 0.9 + sin(a) * 0.35), randf_range(2.0, 2.8), randf() * 360.0, ore)
	Assets.place(self, "rock_07", Vector3(0.95, 0.2, 0.9), 3.0, 0.0, ore)
	for i in 6:
		Assets.place(self, "rock_09", Vector3(0.95 + randf_range(-0.5, 0.5), 0.3, 0.9 + randf_range(-0.5, 0.5)), randf_range(1.2, 2.0), randf() * 360.0, nugget)
	# Site shed with team-painted roof.
	Mats.add(self, Mats.box(Vector3(1.1, 0.75, 0.9)), Assets.pbr("concrete_wall_008", 0.4), Vector3(1.0, 0.6, -1.1))
	Mats.add(self, Mats.box(Vector3(1.25, 0.08, 1.05)), _accent, Vector3(1.0, 1.02, -1.1), Vector3(0, 0, 4))
	Mats.add(self, Mats.box(Vector3(1.0, 0.04, 0.8)), roof, Vector3(1.0, 1.07, -1.1), Vector3(0, 0, 4))
	_prop("barrel_03", Vector3(-1.45, 0.22, 1.3), 0.45, 20)
	_prop("barrel_03", Vector3(-1.2, 0.22, 1.45), 0.45, 70)
	_prop("wooden_crate_01", Vector3(-1.4, 0.22, 0.75), 0.6, 85)


func _build_radar() -> void:
	var concrete := Assets.pbr("concrete_wall_008", 0.4)
	var rust := Assets.pbr("rusty_metal_02", 0.7, Color.WHITE, 1.0)
	var plate := Assets.pbr("metal_plate", 0.6, Color(0.92, 0.93, 0.95), 1.0)
	Mats.add(self, Mats.box(Vector3(1.5, 0.95, 1.3)), concrete, Vector3(0.75, 0.7, 0.8))
	Mats.add(self, Mats.box(Vector3(1.56, 0.16, 1.36)), _accent, Vector3(0.75, 1.1, 0.8))
	Mats.add(self, Mats.box(Vector3(0.04, 0.22, 0.9)), Mats.solid(Color(0.08, 0.11, 0.14), 0.6, 0.08), Vector3(1.51, 0.8, 0.8))
	_lattice(Vector3(-0.55, 0.22, -0.55), 1.9, 0.6, rust)
	_dish = Node3D.new()
	_dish.position = Vector3(-0.55, 2.2, -0.55)
	add_child(_dish)
	Mats.add(_dish, Mats.cylinder(0.12, 0.18, 0.3), rust, Vector3(0, 0.1, 0))
	Mats.add(_dish, Mats.cylinder(1.2, 0.2, 0.32), plate, Vector3(0, 0.55, 0.15), Vector3(-60, 0, 0))
	Mats.add(_dish, Mats.cylinder(0.03, 0.03, 1.0), rust, Vector3(0, 0.75, -0.3), Vector3(-60, 0, 0))
	Mats.add(_dish, Mats.sphere(0.08), Mats.glow(Color(0.4, 1.0, 0.7), 4.0), Vector3(0, 1.15, -0.55), Vector3.ZERO, false)
	_prop("utility_box_01", Vector3(1.55, 0.22, -0.9), 0.55, -90)
	_prop("portable_generator", Vector3(0.6, 0.22, -1.4), 0.5, 10)
