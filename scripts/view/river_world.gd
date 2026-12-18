extends Node3D
## Orthographic world for First Light. Camera2D remains the authority for input and overlays.

var game: Game
var camera := Camera3D.new()
var meshes := {}
var running_gear := {}
var surface := ShaderMaterial.new()
var contact := PlaneMesh.new()
var works := ShaderMaterial.new()
var yard := ShaderMaterial.new()
var banner := QuadMesh.new()
var sites: ShaderMaterial
const SITE_QUADRANTS := {"power":0,"mine":1,"tech":2,"radar":3}
var woods := {}
var houses := {}
var random := RandomNumberGenerator.new()
var bridges: Array[Rect2] = []
var ground_marks := SubViewport.new()
var _field_mask: Image
var _water_material: ShaderMaterial
var fence_mesh := MultiMesh.new()
var standing_rails := {}
var sheaves := MultiMesh.new()
var standing_sheaves := {}
var _verge_batches := {}


func setup(mission: Game) -> void:
	game = mission
	random.seed = 214
	ground_marks.disable_3d = true
	ground_marks.transparent_bg = true
	ground_marks.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(ground_marks)
	# A newly loaded mission can draw before its first process tick.
	RenderingServer.frame_pre_draw.connect(_sync_camera)
	var kit := preload("res://assets/river/river.glb").instantiate()
	for item in kit.get_children():
		meshes[item.name] = item.mesh
		var extras: Dictionary = item.get_meta("extras",{})
		if extras.has("rolling"):
			running_gear[item.name] = extras.rolling
	kit.free()
	surface.shader = preload("res://shaders/river_surface.gdshader")
	var contact_material := ShaderMaterial.new()
	contact_material.shader = preload("res://shaders/river_contact.gdshader")
	contact.size = Vector2.ONE * 3.56
	contact.material = contact_material
	yard.shader = preload("res://shaders/river_court.gdshader")
	yard.set_shader_parameter("concrete",preload("res://assets/textures/concrete_floor_worn_001/concrete_floor_worn_001_diff_1k.jpg"))
	yard.set_shader_parameter("earth",preload("res://assets/textures/dirt_aerial_02/dirt_aerial_02_diff_1k.jpg"))
	var cloth := ShaderMaterial.new()
	cloth.shader = preload("res://shaders/river_standard.gdshader")
	cloth.set_shader_parameter("weather",preload("res://assets/textures/rusty_metal_02/rusty_metal_02_diff_1k.jpg"))
	banner.size = Vector2(1.11,0.69)
	banner.subdivide_width = 35
	banner.subdivide_depth = 10
	banner.material = cloth
	works.shader = preload("res://shaders/river_works.gdshader")
	works.set_shader_parameter("works",preload("res://assets/river/works.png"))
	works.set_shader_parameter("ash",preload("res://assets/textures/rusty_metal_02/rusty_metal_02_diff_1k.jpg"))
	sites = works.duplicate()
	sites.set_shader_parameter("works",preload("res://assets/river/sites.png"))
	surface.set_shader_parameter("plaster", preload("res://assets/textures/concrete_wall_008/concrete_wall_008_diff_1k.jpg"))
	surface.set_shader_parameter("orchard",preload("res://assets/river/orchard.png"))
	surface.set_shader_parameter("patina", preload("res://assets/textures/rusty_metal_02/rusty_metal_02_diff_1k.jpg"))
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.rotation = Vector3(-Iso.ELEVATION, PI * 0.25, 0)
	add_child(camera)
	camera.make_current()
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-26,-118,0)
	sun.light_color = Color("ffd39f")
	sun.light_energy = 1.93
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.88
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	# The orthographic camera bounds the shadow volume at every zoom.
	sun.directional_shadow_max_distance = 0.0
	sun.shadow_blur = 2.25
	sun.shadow_bias = 0.012
	sun.shadow_normal_bias = 0.55
	sun.light_angular_distance = 0.0
	add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("768881")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d8d8de")
	env.ambient_light_energy = 0.49
	env.tonemap_exposure = 0.84
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ssao_enabled = true
	env.ssao_radius = 0.65
	env.ssao_intensity = 2.8
	env.ssao_light_affect = 0.48
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.04
	camera.environment = env
	_landscape()
	_villages()
	_verges()


func _sync_camera() -> void:
	var vp := get_viewport()
	var screen := vp.get_visible_rect().size
	var canvas := vp.get_canvas_transform()
	if ground_marks.size != Vector2i(screen):
		ground_marks.size = Vector2i(screen)
	ground_marks.canvas_transform = canvas
	var target := Iso.to_ground(canvas.affine_inverse() * (screen * 0.5))
	camera.size = screen.y / (canvas.x.length() * Iso.PPM)
	# Fit the sun's shadow map to the visible terrain. At either horizontal
	# screen edge the depth is unchanged, while the lower edge is closest.
	# Reserve 18 m overhead for aircraft and 5 m below for the riverbed.
	var half_depth := 0.5*camera.size/tan(Iso.ELEVATION)
	var distance := half_depth+18.0/sin(Iso.ELEVATION)
	camera.far = distance+half_depth+5.0/sin(Iso.ELEVATION)
	camera.position = Vector3(target.x,0,target.y) + camera.basis.z * distance


func spawn(key: String, at: Vector3) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	item.mesh = meshes[key]
	item.material_override = surface
	item.position = at
	add_child(item)
	return item


func scatter_salvage(origin: Vector3, yaw: float, team: int, size: float) -> void:
	# An independent stream keeps visual variation out of combat rolls.
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(origin)
	var tracked := team == Team.PLAYER
	var parts := ["Hub","Plate","Tread","Plate"] if tracked else ["Wheel","Plate","Plate"]
	var side := -1.0 if rng.randf() < 0.5 else 1.0
	for i in parts.size():
		# Fan the two fragments on each side apart so their flat faces
		# won't overlap and flicker once they settle.
		var angle := yaw + (PI if i%2 else 0.0) + (0.51 if i<2 else -0.51) + rng.randf_range(-0.26,0.26)
		var out := Vector3.RIGHT.rotated(Vector3.UP,angle)*side
		var start := origin+out*0.51*size
		var end := origin+out*rng.randf_range(1.85,3.1)*size
		if game.terrain_at(Defs.world_to_cell(end)) in ["~","#"]:
			continue
		end.y = game.height_at(end)+0.006
		var piece := spawn("Salvage"+str(parts[i]),start)
		piece.set_instance_shader_parameter("vehicle",true)
		piece.set_instance_shader_parameter("paint",Team.color(team))
		piece.set_instance_shader_parameter("damage",0.71)
		var flight := rng.randf_range(0.52,0.85)
		var spin := rng.randf_range(-PI,PI)
		var arc := _tumble.bind(piece,start,end,flight,spin,size)
		arc.call(0.0)
		var life := piece.create_tween()
		life.tween_method(arc,0.0,1.5,flight*1.5)
		life.parallel().tween_callback(_landing_dust.bind(start.lerp(end,0.77),size)).set_delay(flight)
		life.tween_interval(37.0-flight*1.5)
		life.tween_property(piece,"transparency",1.0,6.0)
		life.tween_callback(piece.queue_free)


func _landing_dust(at: Vector3, size: float) -> void:
	var dust := CPUParticles2D.new()
	dust.texture = WorldView.current.smoke_puff
	dust.position = Iso.to_screen(Vector2(at.x,at.z),at.y)
	dust.amount = 7
	dust.one_shot = true
	dust.explosiveness = 0.93
	dust.lifetime = 0.38
	dust.direction = Vector2.UP
	dust.spread = 85.0
	dust.gravity = Vector2(17,8)
	dust.initial_velocity_min = 13.0
	dust.initial_velocity_max = 43.0
	dust.scale_amount_max = Iso.PPM*size*0.56/dust.texture.get_width()
	dust.scale_amount_min = dust.scale_amount_max*0.62
	dust.color_ramp = Fx._ramp([Color(0.56,0.38,0.23,0.62),Color(0.76,0.63,0.44,0.0)],[0.0,1.0])
	dust.finished.connect(dust.queue_free)
	ground_marks.add_child(dust)


static func _tumble(t: float, piece: MeshInstance3D, start: Vector3, end: Vector3, flight: float, spin: float, size: float) -> void:
	# A ballistic flight and two successively shorter hops. Lose horizontal
	# speed at each contact and settle with the broad face on the ground.
	var hop := 0 if t<1.0 else (1 if t<1.37 else 2)
	var span: float = [1.0,0.37,0.13][hop]
	var f := clampf((t-float([0.0,1.0,1.37][hop]))/span,0.0,1.0)
	var distance := lerpf([0.0,0.77,0.96][hop],[0.77,0.96,1.0][hop],f)
	var p := start.lerp(end,distance)
	p.y += (0.56*size*(1.0-f) if hop == 0 else 0.0) + 7.8*flight*flight*span*span*f*(1.0-f)
	var roll := (TAU*(1.0-f) if hop == 0 else span*sin(f*PI))*signf(spin)
	var twist := Basis(Vector3.UP,spin+distance*PI)*Basis(Vector3.RIGHT,roll)
	piece.transform = Transform3D(twist.scaled(Vector3.ONE*size),p)


func facade(model: MeshInstance3D, kind: String) -> MeshInstance3D:
	var front := MeshInstance3D.new()
	var panel := QuadMesh.new()
	var small := SITE_QUADRANTS.has(kind)
	var region := Vector4(0.5 if kind == "factory" else 0.0,0.0,0.5,1.0)
	if small:
		var cell: int = SITE_QUADRANTS[kind]
		panel.size = Vector2(5.21,4.68)
		region = Vector4((cell%2)*0.5,(cell/2)*0.5,0.5,0.5)
	else:
		panel.size = Vector2(7.65,6.28) if kind == "factory" else Vector2(7.84,6.69)
	front.mesh = panel
	front.material_override = sites if small else works
	front.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	front.basis = camera.basis
	front.position = Vector3(1,0,1).normalized()*(1.91 if small else 2.25) + camera.basis.y*(panel.size.y*0.5)
	model.add_child(front)
	model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	front.set_instance_shader_parameter("region",region)
	return front


func add_standard(model: MeshInstance3D, half: Vector2) -> MeshInstance3D:
	var post := MeshInstance3D.new()
	post.mesh = meshes.Standard
	post.material_override = surface
	post.position = Vector3(-half.x,0,half.y)
	model.add_child(post)
	var cloth := MeshInstance3D.new()
	cloth.mesh = banner
	cloth.rotation.y = PI*0.25
	cloth.position = cloth.basis.x*0.586 + Vector3.UP*2.14
	post.add_child(cloth)
	return cloth


func reflect_light(source: PointLight2D, radius: float, height: float) -> void:
	var glow := OmniLight3D.new()
	glow.omni_range = radius
	glow.omni_attenuation = 1.28
	add_child(glow)
	var update := func(_t: float) -> void:
		var flat := Iso.to_ground(source.global_position - Iso.to_screen(Vector2.ZERO,height))
		glow.position = Vector3(flat.x,height,flat.y)
		glow.light_color = source.color
		glow.light_energy = source.energy * 3.2
	update.call(0.0)
	source.tree_exiting.connect(glow.queue_free)
	source.create_tween().set_loops().tween_method(update,0.0,1.0,1.0)


func _landscape() -> void:
	var extent := Vector2(game.map_size) * Defs.TILE
	var normal := preload("res://assets/textures/dirt_aerial_02/dirt_aerial_02_nor_1k.jpg")
	for water in [false,true]:
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/river_water.gdshader") if water else preload("res://shaders/river_land.gdshader")
		mat.set_shader_parameter("fields", preload("res://assets/river/fields.png"))
		mat.set_shader_parameter("extent", extent)
		if water:
			_water_material = mat
			mat.set_shader_parameter("waves", normal)
			mat.set_shader_parameter("bed",preload("res://assets/textures/aerial_rocks_02/aerial_rocks_02_diff_1k.jpg"))
		else:
			mat.set_shader_parameter("marks",ground_marks.get_texture())
			mat.set_shader_parameter("grass_n", preload("res://assets/textures/grass_ground/grass_ground_nor_1k.jpg"))
			mat.set_shader_parameter("soil_n", normal)
			mat.set_shader_parameter("meadow", preload("res://assets/textures/grass_ground/grass_ground_diff_1k.jpg"))
			mat.set_shader_parameter("pasture", preload("res://assets/river/pasture.png"))
			mat.set_shader_parameter("lane", preload("res://assets/river/lane.png"))
			mat.set_shader_parameter("flow", preload("res://assets/river/flow.png"))
			mat.set_shader_parameter("dirt", preload("res://assets/textures/mud_forest/mud_forest_diff_1k.jpg"))
			mat.set_shader_parameter("mud_n", preload("res://assets/textures/mud_forest/mud_forest_nor_1k.jpg"))
			mat.set_shader_parameter("stubble", preload("res://assets/river/harvest.png"))
		var plane := PlaneMesh.new()
		plane.size = extent + Vector2.ONE * 160
		if not water:
			plane.subdivide_width = 719
			plane.subdivide_depth = 839
		var land := MeshInstance3D.new()
		land.mesh = plane
		land.material_override = mat
		land.position = Vector3(extent.x*0.5,-0.28 if water else -0.03,extent.y*0.5)
		land.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(land)


# The fixed orthographic camera lets us draw fine scenery on a depth-tested
# plane. Keep the matching volume for shadows and the transition to debris.
func _dress(model: MeshInstance3D, index: int, profile := Vector2.ONE) -> Sprite3D:
	var regions := [Rect2(0,0,607,602),Rect2(614,0,640,602),
		Rect2(0,620,634,634),Rect2(661,610,593,644),
		Rect2(0,0,627,600),Rect2(630,0,624,549),Rect2(0,640,625,550)]
	var card := Sprite3D.new()
	card.name = "Scenery"
	card.texture = preload("res://assets/river/orchard.png")
	if index == 6:
		card.texture = preload("res://assets/river/bank.png")
	elif index >= 4:
		card.texture = preload("res://assets/river/verge.png")
	card.region_enabled = true
	card.region_rect = regions[index]
	card.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	card.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	card.alpha_scissor_threshold = 0.38
	card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	card.pixel_size = [0.0073,0.0075,0.0064,0.0069,0.0039,0.0045,0.0043][index]
	card.modulate = Color(0.84,0.85,0.89) if index < 2 else Color(0.78,0.80,0.82)
	model.add_child(card)
	var size := model.scale.x if index < 4 else 0.64 + model.scale.x * 0.22
	card.global_basis = camera.basis * Basis.from_scale(Vector3(profile.x,profile.y,1.0) * size)
	var forward := Vector3(1,0,1).normalized()
	var foot: Vector3 = model.position + forward * [0.65,0.64,0.26,0.26,0.66,0.62,0.68][index]
	card.global_position = foot + card.global_basis.y * (card.pixel_size * (card.region_rect.size.y*0.5-18.0))
	model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	return card


func _uncover(model: MeshInstance3D) -> void:
	model.get_node("Scenery").queue_free()
	model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _villages() -> void:
	var layout: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/sprites/level_01_cottages.json"))
	var occupied := {}
	for i in layout.centres.size():
		var xy: Array = layout.centres[i]
		var pos := Vector3(xy[0],0,xy[1])
		var home := spawn("House%d" % (i%3),pos)
		home.set_instance_shader_parameter("cottage",true)
		home.set_meta("style",i%3)
		_dress(home, 1 if i%3 == 0 else 0)
		houses[Vector2(pos.x,pos.z)] = home
		for dx in [-1.0,1.0]:
			occupied[Defs.world_to_cell(pos+Vector3.RIGHT*dx)] = true
	var crossings := {}
	var detail := RandomNumberGenerator.new()
	detail.seed = 4267
	var scree := {}
	for y in game.map_size.y:
		for x in game.map_size.x:
			var cell := Vector2i(x,y)
			var pos := Defs.cell_to_world(cell)
			match game.terrain_at(cell):
				"T":
					var tree := spawn("Tree%d" % random.randi_range(0,2),pos)
					tree.rotation.y = random.randf_range(-PI,PI)
					tree.scale = Vector3.ONE * random.randf_range(0.77,1.26)
					var tone := random.randf_range(0.32,1.0)
					woods[cell] = tree
					var autumn := sin(pos.x * 0.54 + pos.z * 0.37) + cos(pos.z * 0.66)
					var profile := Vector2(detail.randf_range(0.81,1.15),detail.randf_range(0.89,1.09))
					var crown := _dress(tree, 3 if detail.randf() < 0.23 + autumn*0.17 else 2, profile)
					# Keep the falling canopy in the same colour family as the standing oak.
					tree.set_instance_shader_parameter("leaf",tone*0.44+(0.56 if crown.region_rect.position.x>0 else 0.0))
					crown.flip_h = detail.randf() < 0.38
					crown.modulate *= Color(1.1,0.87,0.73).lerp(Color(0.82,1.07,1.01),detail.randf())
					crown.global_position += camera.basis.x * detail.randf_range(-0.31,0.31)
				"#":
					if occupied.has(cell):
						continue
					for j in 2:
						var chunk := spawn("Crag%d" % random.randi_range(0,2),pos)
						chunk.set_instance_shader_parameter("rock",true)
						chunk.scale = Vector3(random.randf_range(1.15,2.13),random.randf_range(0.39,1.19),random.randf_range(1.1,1.91))
						chunk.position = pos + Vector3(random.randf_range(-0.56,0.56),0,random.randf_range(-0.54,0.54))
						chunk.rotation = Vector3(random.randf_range(-0.26,0.26),random.randf()*PI,0.26)
						if j == 0:
							var relief := sin(x*1.41 + y*0.83)*0.28 + detail.randf_range(-0.23,0.27)
							var profile := Vector2(detail.randf_range(0.89,1.35),1.05 + relief)
							var style := detail.randi_range(4,5) if (x*3 + y*7)%5 else 6
							var ridge := _dress(chunk,style,profile)
							ridge.flip_h = detail.randf() < 0.4
							ridge.modulate *= Color(0.86,0.89,0.92).lerp(Color(1.08,1.06,1.01),detail.randf())
						else:
							chunk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
							_rock_foot(scree,pos,detail)
				"=":
					var key := 0 if x < 30 else (1 if x < 70 else 2)
					var rect: Rect2 = crossings.get(key,Rect2(Vector2(x,y),Vector2.ONE))
					crossings[key] = rect.merge(Rect2(Vector2(x,y),Vector2.ONE))
	_scatter_bank(scree)
	for rect: Rect2 in crossings.values():
		bridges.append(rect.grow(0.6))
		var size := rect.size * Defs.TILE
		var centre := rect.get_center()*Defs.TILE
		_crossing(Vector3(centre.x,0,centre.y),size)


func _crossing(centre: Vector3, size: Vector2) -> void:
	# One instanced timber and iron batch per crossing, including the end piers.
	var beams: Array[Transform3D] = []
	var colours: Array[Color] = []
	var finish: Array[Color] = []
	var detail := RandomNumberGenerator.new()
	detail.seed = hash(centre)
	var beam := func(at: Vector3, dimensions: Vector3, tint: Color, tilt := 0.0, kind := 0) -> void:
		beams.append(Transform3D(Basis(Vector3.RIGHT,tilt)*Basis.from_scale(dimensions),at))
		colours.append(tint.srgb_to_linear())
		# Kind, direction of the grain, per-piece offset and top-face wear.
		var axis := dimensions.max_axis_index()
		finish.append(Color(kind,axis,detail.randf(),float(at.y<0.085 and at.y>0.0)))
	var iron := Color("51483e")
	var wood := Color("897051")
	var length := size.y + 1.0
	var spans := ceili(length/1.85)
	var step := length/spans
	# One wake per pair of pilings. Share their measured spacing with the water.
	var lane := "crossing_"+str(bridges.size()-1)
	_water_material.set_shader_parameter(lane,Vector4(centre.x,centre.z-length*0.5,size.x*0.5+0.08,step*2.0))
	_water_material.set_shader_parameter(lane+"_length",length)
	beam.call(Vector3(0,-0.16,0),Vector3(size.x,0.29,length),Color("42362b"),0,1)
	var count := int(length)*3
	for j in count:
		var z := (j+0.5)/3.0-length*0.5
		var tone := wood.darkened(random.randf_range(0.0,0.25))
		var lift := detail.randf_range(-0.006,0.006)
		beam.call(Vector3(0,0.015+lift,z),Vector3(size.x,0.07,detail.randf_range(0.301,0.324)),tone,detail.randf_range(-0.02,0.02))
		for side in [-1.0,1.0]:
			beam.call(Vector3(side*(size.x*0.5-0.36),0.053+lift,z),Vector3(0.06,0.021,0.06),iron,0,1)
	for side in [-1.0,1.0]:
		var x: float = side*(size.x*0.5-0.11)
		beam.call(Vector3(x,0.59,0),Vector3(0.14,0.11,length),wood)
		beam.call(Vector3(x,0.14,0),Vector3(0.19,0.17,length),iron,0,1)
		beam.call(Vector3(x,-0.16,0),Vector3(0.32,0.32,length),wood.darkened(0.31))
		# Two narrower longitudinal runners with staggered scarf joints.
		for k in 2:
			var run_x: float = side*(0.71+k*0.268)
			var joint := detail.randf_range(-0.18,0.18)*length
			for end in [-1.0,1.0]:
				var section: float = length*0.5-joint*end
				beam.call(Vector3(run_x,0.054,joint+section*0.5*end),Vector3(0.254,0.04,section-0.034),Color("82694c").darkened(detail.randf()*0.13))
				beam.call(Vector3(run_x,0.077,joint+0.12*end),Vector3(0.049,0.018,0.049),iron,0,1)
		for j in spans+1:
			var z := j*step-length*0.5
			var pier := j%2 == 0 or j == spans
			beam.call(Vector3(x,0.0 if pier else 0.32,z),Vector3(0.22,1.42 if pier else 0.74,0.21),wood.darkened(0.26))
			beam.call(Vector3(x,0.71,z),Vector3(0.25,0.07,0.25),iron,0,1)
			for h in [0.18,0.585]:
				beam.call(Vector3(x,h,z),Vector3(0.249,0.108,0.245),iron,0,1)
				beam.call(Vector3(x+side*0.13,h,z),Vector3(0.049,0.057,0.057),Color("a58a64"),0,1)
			if pier:
				beam.call(Vector3(x+side*0.19,-0.22,z),Vector3(0.21,0.94,0.23),wood.darkened(0.32))
				beam.call(Vector3(x+side*0.19,0.19,z),Vector3(0.24,0.079,0.254),iron,0,1)
			if j < spans:
				var angle := atan2(0.4,step)
				beam.call(Vector3(x,0.39,z+step*0.5),Vector3(0.09,0.092,step/cos(angle)),wood,angle if j%2 else -angle)
			if j == 0 or j == spans:
				beam.call(Vector3(x,0.023,z),Vector3(0.73,0.26,0.76),Color("82715a"),0,2)
				for level in 4:
					var h := level*0.153+0.216
					for offset in [-0.146,0.146]:
						var shift := Vector3(offset,0,0) if level%2 else Vector3(0,0,offset)
						var dims := Vector3(0.276,0.145,0.578) if level%2 else Vector3(0.578,0.145,0.276)
						beam.call(Vector3(x,h,z)+shift,dims,Color("a59378").darkened(detail.randf()*0.23),0,2)
				beam.call(Vector3(x,0.77,z),Vector3(0.63,0.064,0.65),Color("776550"),0,2)
				beam.call(Vector3(x,0.846,z),Vector3(0.71,0.088,0.73),Color("a79678"),0,2)
				beam.call(Vector3(x,0.908,z),Vector3(0.63,0.042,0.65),Color("b2a183"),0,2)
				# Wrought-iron anchor plate and exposed bolt heads on the bank side.
				var outward := signf(z)
				beam.call(Vector3(x,0.517,z+outward*0.299),Vector3(0.32,0.184,0.032),iron,0,1)
				beam.call(Vector3(x,0.517,z+outward*0.329),Vector3(0.092,0.09,0.052),iron.lightened(0.23),0,1)
				for dx in [-0.12,0.12]:
					beam.call(Vector3(x+dx,0.517,z+outward*0.321),Vector3(0.038,0.04,0.03),iron.lightened(0.32),0,1)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = true
	batch.mesh = BoxMesh.new()
	batch.instance_count = beams.size()
	for i in beams.size():
		batch.set_instance_transform(i,beams[i])
		batch.set_instance_color(i,colours[i])
		batch.set_instance_custom_data(i,finish[i])
	var bridge := MultiMeshInstance3D.new()
	bridge.add_to_group("river_crossings")
	bridge.position = centre
	bridge.multimesh = batch
	var deck := _timber()
	deck.set_shader_parameter("wear",preload("res://assets/textures/concrete_floor_worn_001/concrete_floor_worn_001_diff_1k.jpg"))
	deck.set_shader_parameter("span",Vector4(centre.x,centre.z,size.x*0.5,length*0.5))
	deck.set_shader_parameter("marks",ground_marks.get_texture())
	deck.set_shader_parameter("mud",preload("res://assets/textures/muddy_tracks/muddy_tracks_diff_1k.jpg"))
	bridge.material_override = deck
	add_child(bridge)


func _timber() -> ShaderMaterial:
	var timber := ShaderMaterial.new()
	timber.shader = preload("res://shaders/river_bridge.gdshader")
	timber.set_shader_parameter("grain",preload("res://assets/textures/concrete_wall_008/concrete_wall_008_diff_1k.jpg"))
	timber.set_shader_parameter("patina",preload("res://assets/textures/rusty_metal_02/rusty_metal_02_diff_1k.jpg"))
	return timber


func _verges() -> void:
	var mask := preload("res://assets/river/fields.png").get_image()
	if mask.is_compressed():
		mask.decompress()
	_field_mask = mask
	_field_rails(mask)
	_harvest(mask)
	_shoreline(mask)
	# Batch by small map regions so distant meadows can be culled.
	var patches := {}
	var borders := {}
	var clumps := RandomNumberGenerator.new()
	clumps.seed = 2307
	for i in 155000:
		var x := random.randi_range(0,mask.get_width()-1)
		var y := random.randi_range(0,mask.get_height()-1)
		var m := mask.get_pixel(x,y)
		var cell := Vector2i(x/16,y/16)
		var cover := game.terrain_at(cell)
		if m.a > 0.42 or m.r > 0.66 or cover == "=":
			continue
		if _on_bridge(Vector2(x,y)/16.0):
			continue
		var edge := m.a>0.06 or m.r>0.03 or (m.b>0.03 and m.b<0.96)
		if not edge and cover=="." and random.randf()>0.065:
			continue
		var p := Vector3(x/8.0,0,y/8.0)
		p.y = -0.074 + 0.065*sin(p.x*0.92)*cos(p.z*1.2)
		var scale_factor := random.randf_range(0.56,1.19) * (1.23 if edge else 1.0)
		var key := Vector2i(x/160,y/160)
		if (edge or cover == "T" or cover == "#") and i%5 == 0:
			var berry := (cover != "." or i%9 == 0) and m.r < 0.12
			var group_id := Vector3i(key.x,key.y,int(berry))
			if not borders.has(group_id):
				borders[group_id] = []
			var width := scale_factor * (1.12 if berry else 0.75)
			var height := width * (0.69 if berry else 0.76)
			var basis := camera.basis * Basis.from_scale(Vector3(width,height,1))
			borders[group_id].append(Transform3D(basis,p + basis.y*0.35))
			continue
		if not patches.has(key):
			patches[key] = []
		var turn := random.randf()*TAU
		var growth := 0.5+0.25*sin(p.x*1.19+p.z*0.78)+0.25*cos(p.x*0.71-p.z*1.67)
		var size := Vector3(1.13,0.65+0.52*growth,0.79)*scale_factor
		patches[key].append(Transform3D(Basis(Vector3.UP,turn)*Basis.from_scale(size),p))
		if edge and growth>0.53 and m.r<0.36 and m.a<0.2:
			# Extend patches along the verge without spilling into wheel ruts.
			for j in 2:
				var angle := turn+PI*j
				var q := p+Vector3(cos(angle),0,sin(angle))*clumps.randf_range(0.32,0.68)
				var pixel := Vector2i(q.x*8,q.z*8)
				if not Rect2i(Vector2i.ZERO,mask.get_size()).has_point(pixel):
					continue
				var neighbour := mask.get_pixelv(pixel)
				if neighbour.r>0.43 or neighbour.a>0.28 or _on_bridge(Vector2(pixel)/16.0):
					continue
				q.y = -0.046+0.065*sin(q.x*0.92)*cos(q.z*1.2)
				var tuft := Basis(Vector3.UP,angle+0.76)*Basis.from_scale(size*clumps.randf_range(0.49,0.84))
				patches[key].append(Transform3D(tuft,q))
	var flowers := _hedge_quad(false)
	var brambles := _hedge_quad(true)
	for key: Vector3i in borders:
		_register_verge(Vector2i(key.x,key.y),_scatter(brambles if key.z else flowers,borders[key]))
	var grass := ShaderMaterial.new()
	grass.shader = preload("res://shaders/river_grass.gdshader")
	for key: Vector2i in patches:
		_register_verge(key,_scatter(meshes["Grasses"],patches[key],grass))


func _register_verge(key: Vector2i, batch: MultiMesh) -> void:
	if not _verge_batches.has(key):
		_verge_batches[key] = []
	_verge_batches[key].append(batch)


func _rock_foot(groups: Dictionary, centre: Vector3, detail: RandomNumberGenerator) -> void:
	# Loose stones and undergrowth break up the base of adjoining rock faces.
	var side := 1.0 if detail.randf() < 0.5 else -1.0
	for i in detail.randi_range(2,4):
		var w := detail.randf_range(1.22,2.09) if i == 0 else detail.randf_range(0.35,0.94)
		var p := centre + camera.basis.x * side * detail.randf_range(0.30,0.92)
		p += Vector3(1,0,1) * detail.randf_range(0.24,0.63)
		var basis := camera.basis * Basis.from_scale(Vector3(w,w*detail.randf_range(0.57,0.86),1))
		var key := Vector3i(int(p.x/32),int(p.z/32),2 if detail.randf() < 0.66 else 3)
		if not groups.has(key):
			groups[key] = []
		groups[key].append(Transform3D(basis,p + 0.38*basis.y))
		side *= -1.0


func _shoreline(mask: Image) -> void:
	# Place grouped stones in the water and reeds just above the wet edge.
	var rng := RandomNumberGenerator.new()
	rng.seed = 1239
	var patches := {}
	for y in range(0,mask.get_height()-4,4):
		for x in range(0,mask.get_width()-4,4):
			var at := Vector2i(x+rng.randi_range(0,3),y+rng.randi_range(0,3))
			var depth := mask.get_pixelv(at).a
			if depth < 0.19 or depth > 0.57 or _on_bridge(Vector2(at)/16.0):
				continue
			var p := Vector3(at.x/8.0,0,at.y/8.0)
			var cluster := sin(p.x*0.74+p.z*0.51)+cos(p.z*1.63-p.x*0.64)
			if rng.randf() > 0.42 + 0.31*cluster:
				continue
			var variety := 2 if depth > 0.42 else (3 if depth < 0.26 else int(cluster < 0.57))
			var w := rng.randf_range(0.57,1.36) * (1.24 if variety>=2 else 0.92)
			var h := w * (0.49 if variety>=2 else 0.97)
			p.y = maxf(-0.36,-0.11-0.81*smoothstep(0.18,0.79,depth))
			var basis := camera.basis * Basis.from_scale(Vector3(w,h,1))
			var key := Vector3i(x/256,y/256,variety)
			if not patches.has(key):
				patches[key] = []
			patches[key].append(Transform3D(basis,p+0.45*basis.y))
	_scatter_bank(patches)


func _scatter_bank(patches: Dictionary) -> void:
	var cutouts := []
	for i in 4:
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = preload("res://assets/river/bank.png")
		mat.uv1_scale = Vector3(0.49,0.49,1)
		mat.uv1_offset = Vector3(0.005+0.5*(i%2),0.005+0.5*(i/2),0)
		mat.albedo_color = Color(0.77,0.78,0.82)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.alpha_scissor_threshold = 0.41
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var quad := QuadMesh.new()
		quad.material = mat
		cutouts.append(quad)
	for key: Vector3i in patches:
		_scatter(cutouts[key.z],patches[key])


func _hedge_quad(berry: bool) -> QuadMesh:
	var mesh := QuadMesh.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = preload("res://assets/river/verge.png")
	mat.uv1_scale = Vector3(0.49,0.35,1)
	mat.uv1_offset = Vector3(0.506 if berry else 0.005,0.56,0)
	mat.albedo_color = Color(0.72,0.74,0.75)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = 0.51
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = mat
	return mesh


func _scatter(mesh: Mesh, group: Array, material: Material = null) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = group.size()
	for i in group.size():
		batch.set_instance_transform(i, group[i])
	var patch := MultiMeshInstance3D.new()
	patch.multimesh = batch
	patch.material_override = material
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(patch)
	return batch


func _harvest(mask: Image) -> void:
	var crop := RandomNumberGenerator.new()
	crop.seed = 862
	var bundles: Array[Transform3D] = []
	for y in range(8,mask.get_height(),16):
		for x in range(8,mask.get_width(),16):
			var cell := Vector2i(x/16,y/16)
			var sample := mask.get_pixel(x,y)
			if sample.b < 0.94 or sample.r > 0.01 or sample.a > 0.05:
				continue
			if game.terrain_at(cell) != "." or crop.randf() > (0.31 if cell.y%2 else 0.07):
				continue
			var p := Defs.cell_to_world(cell)
			p.x += crop.randf_range(-0.29,0.29)
			p.z += crop.randf_range(-0.23,0.23)
			p.y = -0.03 + 0.065*sin(p.x*0.92)*cos(p.z*1.2)
			var basis := Basis(Vector3.UP,crop.randf()*TAU).scaled(Vector3.ONE*crop.randf_range(0.72,1.12))
			standing_sheaves[cell] = bundles.size()
			bundles.append(Transform3D(basis,p))
	sheaves.transform_format = MultiMesh.TRANSFORM_3D
	sheaves.mesh = meshes["Sheaf"]
	sheaves.instance_count = bundles.size()
	for i in bundles.size():
		sheaves.set_instance_transform(i,bundles[i])
	var wheat := MultiMeshInstance3D.new()
	wheat.multimesh = sheaves
	wheat.material_override = surface
	add_child(wheat)


func _field_rails(mask: Image) -> void:
	# Sample the north border of each plot. Keep breaks at lanes and obstacles.
	var rails := []
	var boards := RandomNumberGenerator.new()
	boards.seed = 417
	for y in range(16, mask.get_height()-16, 16):
		for x in range(16, mask.get_width()-16, 16):
			if mask.get_pixel(x+8,y+6).b < 0.8 or mask.get_pixel(x+8,y-4).b > 0.1:
				continue
			if game.terrain_at(Vector2i(x/16,y/16)) != "." or boards.randf() < 0.19:
				continue
			var clear := true
			for offset in [0,4,8,12,16]:
				var lane := mask.get_pixel(x+offset,y)
				if lane.r > 0.12 or lane.a > 0.1:
					clear = false
			if not clear:
				continue
			var root := Vector3(x/8.0,0,y/8.0)
			var tilt := boards.randf_range(-0.08,0.08)
			standing_rails[Vector2i(x/16,y/16)] = Vector2i(rails.size(),-1)
			rails.append(Transform3D(Basis(Vector3.RIGHT,tilt*0.4) * Basis.from_scale(Vector3(0.138,0.87+tilt,0.13)),root+Vector3.UP*0.31))
			for h in [0.26,0.53]:
				rails.append(Transform3D(Basis(Vector3.BACK,tilt*0.49) * Basis.from_scale(Vector3(1.99,0.115,0.055)),root+Vector3(1,h,0.087)))
	# Adjacent spans share a post. Give each open end its own support.
	var ends := rails.size()
	for cell: Vector2i in standing_rails:
		if standing_rails.has(cell + Vector2i.RIGHT):
			continue
		var span: Vector2i = standing_rails[cell]
		var post: Transform3D = rails[span.x]
		post.origin.x += Defs.TILE
		standing_rails[cell] = Vector2i(span.x,rails.size())
		rails.append(post)
	fence_mesh.transform_format = MultiMesh.TRANSFORM_3D
	fence_mesh.use_colors = true
	fence_mesh.use_custom_data = true
	fence_mesh.mesh = BoxMesh.new()
	fence_mesh.instance_count = rails.size()
	for i in rails.size():
		fence_mesh.set_instance_transform(i,rails[i])
		var wood := Color("886848").lerp(Color("bda784"),boards.randf())
		var upright := i >= ends or i % 3 == 0
		if upright:
			wood = wood.darkened(0.12)
		fence_mesh.set_instance_custom_data(i,Color(0.0,1.0 if upright else 0.0,boards.randf(),0.0))
		fence_mesh.set_instance_color(i,wood.srgb_to_linear())
	var fence := MultiMeshInstance3D.new()
	fence.multimesh = fence_mesh
	fence.material_override = _timber()
	add_child(fence)


func _process(_delta: float) -> void:
	if standing_rails.is_empty() and standing_sheaves.is_empty():
		return
	for unit in game.units:
		if not is_instance_valid(unit) or not unit is Tank:
			continue
		var pos: Vector3 = unit.position
		var plot := Defs.world_to_cell(pos)
		if not standing_sheaves.is_empty():
			var heading := Iso.forward(unit.hull_yaw)
			for dz in range(-1,2):
				for dx in range(-1,2):
					var cell := plot+Vector2i(dx,dz)
					if standing_sheaves.has(cell):
						_press_straw(cell,pos,heading)
		# Start the fall at the bow so the rails clear the tracks.
		var reach := 1.05+0.47*absf(Iso.forward(unit.hull_yaw).y)
		for row in range(ceili((pos.z-reach)/Defs.TILE),floori((pos.z+reach)/Defs.TILE)+1):
			_push_rails(pos,row)


func _press_straw(cell: Vector2i, pos: Vector3, heading: Vector2) -> void:
	var id: int = standing_sheaves[cell]
	var bundle := sheaves.get_instance_transform(id)
	var gap := Vector2(bundle.origin.x-pos.x,bundle.origin.z-pos.z)
	if absf(gap.dot(heading)) > 1.76 or absf(gap.cross(heading)) > 1.13:
		return
	standing_sheaves.erase(cell)
	var push := Vector3(heading.x,0,heading.y)
	if gap.dot(heading)<0:
		push = -push
	_scatter_fragments(bundle.origin,push,true,id)
	create_tween().tween_method(_fold_straw.bind(id,bundle,push),0.0,1.0,0.32)


func _fold_straw(t: float, id: int, bundle: Transform3D, push: Vector3) -> void:
	# Shear the tops forward while the stalks remain rooted.
	var angle := (1.0-(1.0-t)*(1.0-t))*1.49
	var fold := Basis.IDENTITY
	fold.y = Vector3.UP*cos(angle)+push*sin(angle)
	bundle.basis = fold*bundle.basis
	bundle.origin.y = lerpf(bundle.origin.y,0.012,t)
	sheaves.set_instance_transform(id,bundle)


func _scatter_fragments(at: Vector3, push: Vector3, straw: bool, index: int) -> void:
	# Local seeds keep scenery effects independent of the combat RNG.
	var rng := RandomNumberGenerator.new()
	rng.seed = index+759
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	var chip := BoxMesh.new()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.96
	chip.material = mat
	batch.mesh = chip
	batch.instance_count = 46 if straw else 13
	var cloud := MultiMeshInstance3D.new()
	cloud.multimesh = batch
	cloud.position = at
	cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(cloud)
	var flights: Array[Vector4] = []
	var lateral := push.cross(Vector3.UP)
	for i in batch.instance_count:
		var direction := push*rng.randf_range(0.36,2.12)+lateral*rng.randf_range(-1.94,1.94)
		flights.append(Vector4(direction.x,rng.randf_range(0.32,1.36),direction.z,rng.randf_range(0.48,1.08)))
		var tint := Color("ffda76") if straw else Color("cf985e")
		batch.set_instance_color(i,tint.darkened(rng.randf_range(0.0,0.45)).srgb_to_linear())
	var tw := cloud.create_tween()
	tw.tween_method(_fly_fragments.bind(batch,flights,straw),0.0,1.1,1.1)
	tw.tween_interval(6.0)
	tw.tween_property(cloud,"position:y",at.y-0.16,2.0)
	tw.tween_callback(cloud.queue_free)


func _fly_fragments(time: float, batch: MultiMesh, flights: Array[Vector4], straw: bool) -> void:
	for i in flights.size():
		var f := flights[i]
		var t := minf(time/f.w,1.0)
		var offset := Vector3(f.x,0,f.z)*(0.12+0.88*t)
		offset.y = lerpf(0.41,0.034,t)+f.y*t*(1.0-t)*(3.1 if straw else 1.86)
		var basis := Basis(Vector3.UP,i*2.41+4.0*t)*Basis(Vector3.BACK,PI*(1+i%3)*t)
		var width := 0.022 if straw else 0.034
		basis = basis*Basis.from_scale(Vector3(0.07+0.13*f.w,width,width*0.71))
		batch.set_instance_transform(i,Transform3D(basis,offset))


func _push_rails(pos: Vector3, row: int, blast := 0.0) -> void:
	var col := floori(pos.x / Defs.TILE)
	var reach := maxi(1,ceili(blast/Defs.TILE))
	for x in range(col-reach,col+reach+1):
		var cell := Vector2i(x,row)
		if not standing_rails.has(cell):
			continue
		var origin := Vector3(x*Defs.TILE,0,row*Defs.TILE)
		var gap := absf(pos.x-origin.x-1.0)
		if blast>0.0:
			if Vector2(maxf(0.0,gap-1.0),pos.z-origin.z).length()>blast:
				continue
		elif gap > 2.1:
			continue
		var span: Vector2i = standing_rails[cell]
		standing_rails.erase(cell)
		# Keep the shared post standing until both spans have gone down.
		var pieces := [span.x+1,span.x+2]
		if standing_rails.has(cell-Vector2i.RIGHT):
			var left: Vector2i = standing_rails[cell-Vector2i.RIGHT]
			standing_rails[cell-Vector2i.RIGHT] = Vector2i(left.x,span.x)
		else:
			pieces.append(span.x)
		if span.y >= 0:
			pieces.append(span.y)
		var side := 1.0 if pos.z < origin.z else -1.0
		_scatter_fragments(origin+Vector3.RIGHT,Vector3.BACK*side,false,span.x)
		for i in pieces:
			var piece := fence_mesh.get_instance_transform(i)
			var kick := fence_mesh.get_instance_custom_data(i).b
			if blast>0.0:
				var away := (piece.origin-pos)*Vector3(1,0,1)
				away.z += side*(0.24+kick)
				var flight := away.normalized()*blast*(0.87+kick)
				fence_mesh.set_instance_color(i,fence_mesh.get_instance_color(i).darkened(0.57))
				create_tween().tween_method(_fling_board.bind(i,piece,flight,kick),0.0,1.0,0.71+0.52*kick)
			else:
				create_tween().tween_method(_topple_board.bind(i,piece,origin,side,kick),0.0,1.0,0.29+0.18*kick)


func _fling_board(t: float, index: int, piece: Transform3D, flight: Vector3, kick: float) -> void:
	var path := minf(t/0.79,1.0)
	var bounce := sin(PI*maxf(t-0.79,0.0)/0.21)
	var turn := Basis(Vector3.UP,(kick-0.5)*5.4*t)*Basis(Vector3.RIGHT,path*PI*1.5-0.21*bounce)
	var at := piece.origin+flight*(path*0.9+t*0.1)
	at.y = lerpf(piece.origin.y,0.052,path)+(4.8+5.2*kick)*path*(1.0-path)+0.16*bounce
	fence_mesh.set_instance_transform(index,Transform3D(turn*piece.basis,at))


func _topple_board(t: float, index: int, board: Transform3D, root: Vector3, side: float, kick: float) -> void:
	var fall := minf(t/0.78,1.0)
	var bounce := sin(PI*maxf(0.0,t-0.78)/0.22)
	var turn := Basis(Vector3.RIGHT,side*(fall*PI*0.5-0.11*bounce))
	var yaw := Basis(Vector3.UP,(kick-0.5)*0.68*fall)
	var end := root+turn*(board.origin-root)
	end.z += side*kick*0.47*fall
	end.y += (0.056+side*(board.origin.z-root.z))*fall+0.045*bounce
	fence_mesh.set_instance_transform(index,Transform3D(yaw*turn*board.basis,end))


func deck_contact(ground: Vector2) -> float:
	# Ease the visual chassis onto the raised timbers over one wheelbase.
	for rect in bridges:
		var delta := (ground-rect.get_center()*Defs.TILE).abs()
		var half := (rect.size-Vector2.ONE*1.2)*Defs.TILE*0.5
		if delta.x <= half.x:
			return 1.0-smoothstep(half.y-0.45,half.y+1.45,delta.y)
	return 0.0


func rut_depth(p: Vector2) -> float:
	var pixel := Vector2i(p*8.0)
	if not Rect2i(Vector2i.ZERO,_field_mask.get_size()).has_point(pixel):
		return 0.0
	var field := _field_mask.get_pixelv(pixel)
	return smoothstep(0.03,0.31,field.r)*smoothstep(0.02,0.64,field.g)


func is_open_water(pos: Vector3) -> bool:
	var p := Vector2(pos.x,pos.z)
	var pixel := Vector2i(p*8.0)
	if not _field_mask or not Rect2i(Vector2i.ZERO,_field_mask.get_size()).has_point(pixel):
		return false
	for rect in bridges:
		# Undo the verge clearance used when placing vegetation.
		if rect.grow(-0.6).grow_individual(0,0.25,0,0.25).has_point(p/Defs.TILE):
			return false
	return _field_mask.get_pixelv(pixel).a > 0.43


func splash(pos: Vector3, size: float) -> void:
	var pool := MeshInstance3D.new()
	var patch := PlaneMesh.new()
	patch.size = Vector2.ONE*7.6*size
	pool.mesh = patch
	pool.position = Vector3(pos.x,-0.263,pos.z)
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var foam := ShaderMaterial.new()
	foam.shader = preload("res://shaders/splash_rings.gdshader")
	foam.set_shader_parameter("waves",preload("res://assets/textures/dirt_aerial_02/dirt_aerial_02_nor_1k.jpg"))
	pool.material_override = foam
	add_child(pool)
	# The spray is one instanced draw. Each drop has an independent launch
	# angle, speed, delay and size, without advancing the battle RNG.
	var drops := MultiMeshInstance3D.new()
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = QuadMesh.new()
	batch.instance_count = int(260*size)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(pos)
	for i in batch.instance_count:
		batch.set_instance_transform(i,Transform3D.IDENTITY)
		batch.set_instance_custom_data(i,Color(rng.randf(),rng.randf(),rng.randf(),rng.randf()))
	drops.multimesh = batch
	drops.custom_aabb = AABB(Vector3(-5,0,-5)*size,Vector3(10,5,10)*size)
	drops.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var spray := ShaderMaterial.new()
	spray.shader = preload("res://shaders/river_spray.gdshader")
	spray.set_shader_parameter("size",size)
	drops.material_override = spray
	pool.add_child(drops)
	var mist := CPUParticles2D.new()
	mist.texture = WorldView.current.smoke_puff
	mist.position = Iso.to_screen(Vector2(pos.x,pos.z),pool.position.y)
	mist.amount = 26
	mist.one_shot = true
	mist.explosiveness = 0.93
	mist.lifetime = 1.03*sqrt(size)
	mist.direction = Vector2.UP
	mist.spread = 38
	mist.gravity = Vector2(29,114)
	mist.initial_velocity_min = 98.0*sqrt(size)
	mist.initial_velocity_max = 198.0*sqrt(size)
	mist.scale_amount_min = 0.36*size
	mist.scale_amount_max = 0.86*size
	mist.scale_amount_curve = Fx._grow_curve(0.38,1.95)
	mist.color_ramp = Fx._ramp([Color(0.62,0.81,0.83,0.47),Color(0.86,0.93,0.94,0.25),Color(0.8,0.86,0.87,0.0)],[0.0,0.43,1.0])
	mist.finished.connect(mist.queue_free)
	WorldView.current.air.add_child(mist)
	var life := pool.create_tween()
	life.tween_method(func(age: float) -> void:
		foam.set_shader_parameter("age",age)
		spray.set_shader_parameter("age",age)
		drops.visible = age<1.45,0.0,2.4,2.4*sqrt(size))
	life.tween_callback(pool.queue_free)


func _on_bridge(cell: Vector2) -> bool:
	for rect in bridges:
		if rect.has_point(cell):
			return true
	return false


func _blast_field(pos: Vector3, radius: float) -> void:
	var point := Vector2(pos.x,pos.z)
	var cell := Defs.world_to_cell(pos)
	var reach := ceili(radius/Defs.TILE)+1
	for y in range(cell.y-reach,cell.y+reach+1):
		if absf(pos.z-y*Defs.TILE)<=radius:
			_push_rails(pos,y,radius)
		for x in range(cell.x-reach,cell.x+reach+1):
			var key := Vector2i(x,y)
			if not standing_sheaves.has(key):
				continue
			var id: int = standing_sheaves[key]
			var bundle := sheaves.get_instance_transform(id)
			var delta := (bundle.origin-pos)*Vector3(1,0,1)
			if delta.length()>radius+0.28:
				continue
			standing_sheaves.erase(key)
			_scatter_fragments(bundle.origin,delta.normalized() if delta.length()>0.01 else Vector3.RIGHT,true,id)
			bundle.origin.y = -2.0
			sheaves.set_instance_transform(id,bundle)
	# Look only at the 20 m verge batches intersecting the crater. Include
	# a margin for the smaller tufts scattered beside each parent plant.
	var low := Vector2i(((point-Vector2.ONE*(radius+0.8))/20.0).floor())
	var high := Vector2i(((point+Vector2.ONE*(radius+0.8))/20.0).floor())
	for y in range(low.y,high.y+1):
		for x in range(low.x,high.x+1):
			for batch: MultiMesh in _verge_batches.get(Vector2i(x,y),[]):
				for i in batch.instance_count:
					var plant := batch.get_instance_transform(i)
					if plant.origin.y < -1.0 or point.distance_squared_to(Vector2(plant.origin.x,plant.origin.z))>radius*radius:
						continue
					plant.origin.y = -2.0
					batch.set_instance_transform(i,plant)


func disturb(pos: Vector3, radius: float, heavy: bool) -> bool:
	var point := Vector2(pos.x,pos.z)
	if heavy and not is_open_water(pos):
		_blast_field(pos,radius)
	for centre: Vector2 in houses:
		var edge := ((point-centre).abs()-Vector2(2,1)).max(Vector2.ZERO)
		if edge.length() <= radius and heavy:
			var house: MeshInstance3D = houses[centre]
			var ruined: Mesh = meshes["Ruins%d" % house.get_meta("style")]
			if house.mesh != ruined:
				_uncover(house)
				house.mesh = ruined
				house.set_instance_shader_parameter("damage",0.22)
				var ash := Fx._soil_mark(Iso.to_screen(centre),3,5.8)
				ash.modulate.a = 0.77
				Fx.roof_dust(Iso.to_screen(centre,0.99))
				# Eject fragments along the ridge, then let gravity carry them
				# below the visible surface. Each emitter owns its lifetime.
				var shards := CPUParticles3D.new()
				var tile := BoxMesh.new()
				tile.size = Vector3(0.147,0.047,0.214)
				var clay := StandardMaterial3D.new()
				clay.albedo_color = Color("99533a")
				tile.material = clay
				shards.mesh = tile
				shards.position = Vector3(centre.x,1.74,centre.y)
				shards.one_shot = true
				shards.explosiveness = 0.91
				shards.amount = 38
				shards.lifetime = 1.25
				shards.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
				shards.emission_box_extents = Vector3(1.44,0.33,0.69)
				shards.direction = Vector3.UP
				shards.spread = 78
				shards.initial_velocity_min = 1.6
				shards.initial_velocity_max = 5.7
				shards.angular_velocity_min = -680
				shards.angular_velocity_max = 680
				shards.scale_amount_min = 0.41
				shards.scale_amount_max = 1.28
				shards.gravity = Vector3(0,-17.0,0)
				shards.finished.connect(shards.queue_free)
				add_child(shards)
	var cell := Defs.world_to_cell(pos)
	var reach := ceili((radius+1.27)/Defs.TILE)
	for x in range(cell.x-reach,cell.x+reach+1):
		for y in range(cell.y-reach,cell.y+reach+1):
			var key := Vector2i(x,y)
			if not woods.has(key):
				continue
			var tree: MeshInstance3D = woods[key]
			var base := Vector2(tree.position.x,tree.position.z)
			if tree.has_meta("fallen") or point.distance_to(base)>radius+tree.scale.x:
				continue
			Fx.scatter_leaves(Iso.to_screen(base,2.24*tree.scale.x))
			if heavy:
				tree.set_meta("fallen",true)
				_uncover(tree)
				var dir := (base-point).normalized()
				if dir == Vector2.ZERO:
					dir = Vector2.RIGHT
				var axis := Vector3(dir.y,0,-dir.x)
				var scale_factor := tree.scale.x
				var trunk := spawn("Stump",tree.position)
				trunk.rotation.y = tree.rotation.y
				trunk.scale = tree.scale
				var pose := tree.quaternion
				var landing := base+dir*2.46*scale_factor
				var root := tree.position + Vector3(dir.x*0.31,0.21,dir.y*0.31)*scale_factor
				var duration := 0.62+0.091*scale_factor
				var tw := tree.create_tween()
				tw.tween_property(tree,"quaternion",Quaternion(axis,1.505)*pose,duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
				tw.parallel().tween_property(tree,"position",root,duration).set_trans(Tween.TRANS_SINE)
				tw.tween_callback(Fx.tree_landing.bind(Iso.to_screen(landing)))
				tw.tween_callback(Fx.scatter_leaves.bind(Iso.to_screen(landing,0.53)))
				tw.tween_property(tree,"quaternion",Quaternion(axis,1.359)*pose,0.105).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
				tw.tween_property(tree,"quaternion",Quaternion(axis,1.463)*pose,0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
				tree.set_instance_shader_parameter("damage",0.48)
	return game.terrain_at(cell)=="#" or woods.has(cell)
