extends SceneTree
## Renders a close-up of units for checking new art.
## Run (needs a window): Godot.exe --path . -s res://tools/showcase.gd -- --shot=PATH [--zoom=9] [--boom=0.5]
## --boom=T sets off explosions next to the tanks and takes the shot T seconds later.
## --fight=T lets the tanks shoot at each other for T seconds before the shot.
## --compare shows the old low-detail Sherman (top right) next to the high-detail one (top left).

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var shot := "showcase.png"
	var zoom := 9.0
	var boom := -1.0
	var compare := false
	var fight := -1.0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			shot = arg.trim_prefix("--shot=")
		elif arg.begins_with("--zoom="):
			zoom = arg.trim_prefix("--zoom=").to_float()
		elif arg.begins_with("--boom="):
			boom = arg.trim_prefix("--boom=").to_float()
		elif arg == "--compare":
			compare = true
		elif arg.begins_with("--fight="):
			fight = arg.trim_prefix("--fight=").to_float()
	change_scene_to_file("res://scenes/main.tscn")
	await process_frame
	await process_frame
	var game := current_scene as Game
	# Freeze the battle so the shot is stable.
	for ai: Node in game.ais.values():
		ai.process_mode = Node.PROCESS_MODE_DISABLED
	var center := Vector3(26, 0, 30)
	var spots := [Vector3(-2.2, 0, -1.2), Vector3(0.6, 0, -1.6), Vector3(-1.0, 0, 1.4), Vector3(2.0, 0, 1.0)]
	for i in spots.size():
		var t := Tank.new()
		t.setup(game, Team.PLAYER if i < 2 else Team.ENEMY)
		if compare and i == 1:
			# Swap in the previous low-detail Sherman next to the new one.
			t.remove_child(t._model)
			t._model.queue_free()
			t._model = (load("res://assets/blender/sherman.glb") as PackedScene).instantiate()
			t.add_child(t._model)
			t._hull = t._model.get_node("Hull")
			t._head = t._model.get_node("Turret")
			t._barrel = t._head.find_child("Barrel")
			t._muzzle = t._barrel.find_child("Muzzle")
			for mi: MeshInstance3D in t._model.find_children("*", "MeshInstance3D", true, false):
				mi.material_override = Assets.painted_metal(Color(0.32, 0.34, 0.22), 1.6)
		game.world.add_child(t)
		t.global_position = center + spots[i]
		t.face(Vector3(1, 0, -0.4 + i * 0.3))
		game.units.append(t)
	game.camera_rig.position = center
	game.camera_rig.zoom = zoom
	game.camera_rig.target_zoom = zoom
	# Lock the camera: edge-panning would follow wherever the real mouse happens to be.
	game.camera_rig._apply_zoom()
	game.camera_rig.process_mode = Node.PROCESS_MODE_DISABLED
	await create_timer(0.5).timeout
	if fight >= 0.0:
		await create_timer(fight).timeout
	elif boom >= 0.0:
		Fx.explosion(game.world, center + Vector3(0.5, 0.3, 0.2), 1.6)
		Fx.explosion(game.world, center + Vector3(-3.0, 0.3, 2.5), 1.0)
		await create_timer(boom).timeout
	else:
		game.world.process_mode = Node.PROCESS_MODE_DISABLED
		await create_timer(0.5).timeout
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(shot)
	print("[showcase] saved ", shot)
	quit()
