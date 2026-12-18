extends SceneTree
## Run with a rendering window so both cameras can update before comparison.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failures += 1


func _run() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	var game := current_scene as Game
	var view := game.view
	var river := view.river
	_check(river != null, "First Light starts with a real-time world")
	if not river:
		quit(1)
		return
	view.camera.locked = true
	var plot: Vector2i = river.standing_sheaves.keys()[0]
	var bundle_id: int = river.standing_sheaves[plot]
	var stalk := river.sheaves.get_instance_transform(bundle_id)
	river._press_straw(plot,stalk.origin+Vector3.RIGHT*1.8,Vector2.DOWN)
	_check(river.standing_sheaves.has(plot),"passing beside a sheaf leaves it standing")
	river._press_straw(plot,stalk.origin-Vector3.BACK*1.4,Vector2.DOWN)
	_check(not river.standing_sheaves.has(plot),"a direct pass releases the sheaf once")
	await create_timer(0.4).timeout
	var folded := river.sheaves.get_instance_transform(bundle_id)
	_check(folded.basis.y.z>0.5 and folded.basis.y.y<0.12,"straw folds along the tank path")
	var fence_cell := Vector2i(40,101)
	var post := Vector3(80,0,202)
	var field_cell := Vector2i(40,103)
	var terrain := game.terrain_at(fence_cell)
	river.disturb(post,1.5,false)
	_check(river.standing_rails.has(fence_cell),"light impacts leave rails standing")
	river.disturb(post,1.5,true)
	_check(not river.standing_rails.has(fence_cell) and river.standing_rails.has(fence_cell+Vector2i.RIGHT),
		"only rails inside the blast are thrown clear")
	_check(game.terrain_at(fence_cell)==terrain,"debris leaves traversal unchanged")
	_check(river.standing_sheaves.has(field_cell),"distant wheat survives the first blast")
	river.disturb(Vector3(81,0,207),1.4,true)
	_check(not river.standing_sheaves.has(field_cell),"heavy hit clears wheat from the crater")
	_check(river.is_open_water(Vector3(26,0,136)),"open water beside western bridge")
	_check(not river.is_open_water(Vector3(31,0,136)),"bridge deck shields water from impacts")
	_check(not river.is_open_water(Vector3(81,0,194)),"dry fields keep dirt impacts")
	_check(river.meshes.has("Gunship"),"gunship airframe survived import")
	_check(river.meshes.has("Dropship"),"dropship airframe survived import")
	_check(river.meshes.has("Bomber") and river.meshes.has("Bomb"),"bomber and payload survived import")
	_check(river.meshes.has("Fighter"),"fighter survived import")
	_check(river.meshes.has("Drone"),"attack drone survived import")
	_check(river.meshes.has("Saucer"),"UFO survived import")
	_check(river.meshes.has_all(["Rocket","HowitzerRound"]),"artillery and rocket models survived import")
	_check(river.meshes.has_all(["SalvageWheel","SalvageHub","SalvagePlate","SalvageTread"]),"wreck fragments survived import")
	for tier in [1,2,3]:
		_check(river.meshes.has_all(["SlideA"+str(tier),"SlideB"+str(tier)]),"battle tank barrels imported at tier "+str(tier))
	for kind in Defs.TURRETS:
		_check(river.meshes.has("Fort_base_"+kind) and river.meshes.has("Fort_head_"+kind),
			"imported foundation and rotating mount for "+kind)
	var error := 0.0
	for zoom in [0.33, 0.72, 1.18, 2.05]:
		view.camera.zoom = Vector2.ONE * IsoCamera.NATIVE * zoom
		var centre := Vector3(72 + 24 * zoom, 0, 141 - 13 * zoom)
		view.look_at_world(centre)
		await RenderingServer.frame_post_draw
		var cam := river.camera
		var depth := -cam.to_local(centre).z
		var reach := cam.size*0.5/tan(Iso.ELEVATION)
		_check(depth-reach-12.0/sin(Iso.ELEVATION)>cam.near and depth+reach+3.0/sin(Iso.ELEVATION)<cam.far,
			"aircraft and riverbed fit the camera at zoom "+str(zoom))
		for offset in [Vector3.ZERO, Vector3(-2, 1.5, 3), Vector3(4, 0, -3)]:
			var p: Vector3 = centre + offset
			var pixel := river.camera.unproject_position(p)
			error = maxf(error, pixel.distance_to(view.to_viewport(p)))
			if p.y == 0:
				error = maxf(error, view.ground_point(pixel).distance_to(p) * Iso.PPM)
	_check(error < 1.0, "camera and picking agree within one pixel (%.3f)" % error)
	var chart: Minimap
	for child in game.hud.get_children():
		if child is Minimap:
			chart = child
	_check(chart != null and chart._terrain.get_size() == Vector2(game.map_size)*2.0,"field map covers all mission cells")
	if chart:
		var aligned := true
		for site in game.buildings:
			var pixel := chart._map_point(site.global_position)
			var ground := chart._to_map.affine_inverse() * pixel
			aligned = aligned and Rect2(Vector2.ZERO,Minimap.SIZE).has_point(pixel)
			aligned = aligned and ground.distance_to(Vector2(site.position.x,site.position.z)) < 0.001
		_check(aligned,"minimap projection preserves building positions")
	var kinds := {}
	var standards_ok := true
	var yards_ok := true
	for b in game.buildings:
		if not is_instance_valid(b.view._model):
			_check(false, "missing building mesh for " + b.kind)
		elif is_instance_valid(b.view._facade):
			kinds[b.kind] = b.view._facade.get_instance_shader_parameter("region")
			var flag: MeshInstance3D = b.view._banner
			standards_ok = standards_ok and flag.mesh == river.banner and flag.is_visible_in_tree() == (b.team != Team.NEUTRAL)
			yards_ok = yards_ok and b.view._plate.get_child(0).material == river.yard
	_check(standards_ok,"standards visible only at owned sites")
	_check(yards_ok,"site paving uses the terrain overlay")
	_check(kinds.size() == 6, "all six site types have detailed artwork")
	var workshop: Building
	for b in game.buildings:
		if b.kind=="factory" and b.team==Team.PLAYER:
			workshop = b
			break
	if workshop:
		var shop := workshop.view as BuildingView
		var hp := workshop.hp
		workshop.hp = workshop.max_hp*0.16
		await RenderingServer.frame_post_draw
		var breach: Vector3 = shop._facade.get_instance_shader_parameter("breach")
		_check(breach.z>0.0 and shop._firebrands!=null and shop._fire.position.distance_to(shop._smoke.position)<3,
			"factory roof smoke and flame share the glowing breach")
		workshop.hp = hp
		await RenderingServer.frame_post_draw
		_check(shop._facade.get_instance_shader_parameter("breach").z==0.0 and shop._firebrands==null and shop._fire==null,
			"factory repair extinguishes roof lighting and firebrands")
	var quadrants := {}
	for kind in ["power","mine","tech","radar"]:
		quadrants[kinds.get(kind)] = true
	_check(quadrants.size() == 4 and not quadrants.has(null), "utility sites use distinct atlas regions")
	_check(river.bridges.size() == 3, "three river crossings")
	var spans := get_nodes_in_group("river_crossings")
	_check(spans.size() == river.bridges.size(), "one visible bridge batch per crossing")
	for span in spans:
		_check(span.multimesh.use_custom_data and span.material_override.get_shader_parameter("marks")==river.ground_marks.get_texture(),"bridge supports material variation and fresh tread marks")
		var cell := Defs.world_to_cell(span.position)
		_check(is_equal_approx(river.deck_contact(Vector2(span.position.x,span.position.z)),1.0),"chassis rests at deck height")
		_check(game.terrain_at(cell) == "=", "bridge is centred on crossing terrain")
	var house: MeshInstance3D = river.houses.values()[0]
	var intact := house.mesh
	_check(house.has_node("Scenery"), "intact cottage has artwork")
	view.disturb_scenery(house.position, 0.2, true)
	_check(house.mesh != intact, "house swaps to damaged mesh")
	_check(house.get_instance_shader_parameter("damage")>0.0,"ruined cottage has charred masonry")
	var tree: MeshInstance3D = river.woods.values()[0]
	var original := tree.quaternion
	view.disturb_scenery(tree.position, 0.2, true)
	await create_timer(0.95).timeout
	for model in [house,tree]:
		_check(not model.has_node("Scenery") and model.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "damage reveals the 3D model")
	_check(original.angle_to(tree.quaternion) > 1.0, "tree falls on impact")
	_check(river.meshes.has("Stump") and tree.position.y>0.1,"fallen trunk clears the ground beside its stump")
	await _check_movement(game)
	await _check_specialists(game)
	game.queue_free()
	await process_frame
	await process_frame
	quit(failures)


func _check_specialists(game: Game) -> void:
	var roster: Array[Tank] = []
	for kind in ["flame","flak","siege","arc"]:
		for faction in [Team.PLAYER,Team.ENEMY]:
			for level in range(1,4):
				var unit := Tank.new()
				unit.setup(game,faction,kind,level)
				game.world.add_child(unit)
				unit.position = Vector3(81,0,194)
				unit.process_mode = Node.PROCESS_MODE_DISABLED
				roster.append(unit)
	await process_frame
	await RenderingServer.frame_post_draw
	var distinct := {}
	var bodies := {}
	var attached := true
	for unit in roster:
		var v := unit.view as TankView
		if v._crest and v._body:
			distinct[v._crest.mesh] = true
			bodies[v._body.mesh] = true
			var motion: Vector4 = v._body.get_instance_shader_parameter("running")
			var uv: PackedVector2Array = v._body.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
			var wheels := false
			var links := false
			for tag in uv:
				wheels = wheels or (tag.x > 0.01 and tag.x < 0.5)
				links = links or tag.x > 0.5
			attached = attached and motion.x > 0.0 and wheels and links == (unit.team == Team.PLAYER)
			attached = attached and is_equal_approx(v._crest.position.y-v._body.position.y,v._deck_height)
			attached = attached and v._crest.visible and not v._hull.visible and not v._turret.visible
		unit.queue_free()
	_check(distinct.size() == 24,"specialist variants use their original 24 distinct tops")
	_check(bodies.size() == 24,"each specialist has its own chassis")
	_check(attached,"specialist pivots, wheel and belt tags match the imported hulls")


func _check_movement(game: Game) -> void:
	var actors: Array[Tank] = []
	for team in [Team.PLAYER,Team.ENEMY]:
		var t := Tank.new()
		t.setup(game,team,"battle",2)
		game.world.add_child(t)
		t.position = Vector3(81,0,194 + actors.size()*4)
		t.face(Vector3.FORWARD)
		t.process_mode = Node.PROCESS_MODE_DISABLED
		t.selected = team == Team.PLAYER
		actors.append(t)
	# The timer resumes after processing. Allow new views their first tick.
	await process_frame
	await RenderingServer.frame_post_draw
	for t in actors:
		var v := t.view as TankView
		var uv: PackedVector2Array = v._body.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
		var wheel := false
		var belt := false
		for tag in uv:
			wheel = wheel or (tag.x > 0.01 and tag.x < 0.5)
			belt = belt or tag.x > 0.5
		_check(wheel and belt == (t.team == Team.PLAYER), "vehicle motion tags survived import")
		var finishes := {}
		for model in [v._body,v._crest]:
			var colors: PackedColorArray = model.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
			var edges := false
			var panels := false
			for color in colors:
				finishes[roundi(color.a*100)] = true
				edges = edges or color.a < 0.01
				panels = panels or absf(color.a - 0.5) < 0.01
			_check(edges and panels, "weathering masks survived import")
		_check(finishes.has_all([61,71,81,91]), "metal, rubber, fabric and glass survived import")
		_check(v._contact.get_instance_shader_parameter("highlighted") == t.selected, "ground highlight follows selection")
		_check(v._slides.size()==2,"two independently moving guns on tier 2")
		var muzzle := v.fire_cannon(Vector3.ZERO,0)
		_check(muzzle.distance_to(v._crest.global_position)>1.5,"flash starts at the rendered muzzle")
		v.on_fired(0.14)
		t.position += Vector3.FORWARD * 0.6
	await RenderingServer.frame_post_draw
	for t in actors:
		var v := t.view as TankView
		_check(v._rolling.distance_to(Vector2.ONE * (0.6 / v._body.scale.x)) < 0.001, "wheel travel accounts for model scale")
		_check(v._slides[0].position.z>0 and is_zero_approx(v._slides[1].position.z),"only the firing gun recoils")
		_check(v._crest.basis.z.y<0 and is_zero_approx(v._body.basis.z.y),"firing raises the bore while the tracks stay grounded")
		var early := v._rock
		v._suspension(0.17)
		_check(early.dot(v._rock)<0,"suspension rebounds after the first compression")
		v._suspension(1.0)
		_check(v._body.get_instance_shader_parameter("suspension")==Vector3.ZERO,"recoil settles without residual tilt")
		_check(v._slides[0].get_instance_shader_parameter("bore").y>0 and v._slides[1].get_instance_shader_parameter("bore").y==0,"only the firing bore glows")
		var remainder := Iso.to_ground(v.position - v._last_print).length()
		_check(absf(remainder - (0.6 - 3 * 0.165 * v._body.scale.x)) < 0.001, "three tread stamps retain the fractional step")
		_check(v._dust.emission_points.size() == 2, "dust follows both wheel paths")
		t.face(Vector3.LEFT)
	await RenderingServer.frame_post_draw
	for t in actors:
		var v := t.view as TankView
		_check(v._rolling.x < 0 and v._rolling.y > 0, "inside and outside wheels turn independently")
		var right := v.impact_anchor(Vector3.ZERO,false,Vector3.LEFT)
		var shove := v._rock_impulse
		var left := v.impact_anchor(Vector3.ZERO,false,Vector3.RIGHT)
		_check(right.x>v._crest.global_position.x and left.x<v._crest.global_position.x,"scars face the incoming shells")
		_check(shove.z>0 and v._rock_impulse.is_zero_approx(),"equal opposing strikes cancel the visual shove")
		v.impact_anchor(Vector3.ZERO,true,Vector3.LEFT)
		_check(v._rock_impulse.length()<shove.length(),"a glancing strike rocks the hull less")
		var crest := v._crest
		for param in [&"scar_a",&"scar_b",&"glint"]:
			var mark: Vector4 = crest.get_instance_shader_parameter(param)
			_check(mark.y > 0.0 and mark.w > 0.0, "independent impact effect " + str(param))
		t.hp = t.max_hp * 0.75
		v._update_damage(0.0)
		_check(v._leak == null, "light damage leaves engine intact")
		t.hp = t.max_hp * Defs.ENGINE_DAMAGE_HP * 0.5
		v._update_damage(0.016)
		var leak := v._leak
		_check(is_instance_valid(leak) and leak.emitting and not leak.local_coords, "engine leaks on ground")
		t.hp = t.max_hp
		v._update_damage(0.016)
		_check(is_instance_valid(leak) and not leak.emitting and v._engine_light == null and v._sparks == null, "repair stops engine effects")
		_check(crest.get_instance_shader_parameter("scar_a") == Vector4.ZERO and crest.get_instance_shader_parameter("scar_b") == Vector4.ZERO,"repairs clear both marks")
		t.position += Vector3.RIGHT * 0.17
	await RenderingServer.frame_post_draw
	for t in actors:
		var v := t.view as TankView
		_check(v._dust.emitting and v._dust.position.x < 0.0, "reversing leaves dust behind the direction of travel")
		t.position += Vector3.RIGHT * 3.0
	await RenderingServer.frame_post_draw
	for t in actors:
		var v := t.view as TankView
		_check(not v._dust.emitting, "teleports do not spawn dust")
		# Place the negative-X track in a furrow while the other runs on grass.
		t.face(Vector3.FORWARD)
		t.position = Vector3(75.04+v._half_track*v._body.scale.x,0,194)
	await RenderingServer.frame_post_draw
	for t in actors:
		var v := t.view as TankView
		v._mud_load = Vector2.ZERO
		v._throw_mud(0.6,1.0)
		_check(v._mud_load.x>0.1 and v._mud_load.y==0.0, "mud coats only the tread in the rut")
		var wet := v._mud_load.x
		t.position = Vector3(81,0,194)
		v._throw_mud(1.0,1.0)
		_check(v._mud_load.x<wet and v._mud_load.x>0.0 and v._clods[0]!=null and not v._clods[0].emitting, "mud sheds gradually on grass and stops spraying")
		t.queue_free()
