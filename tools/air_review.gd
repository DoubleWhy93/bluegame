extends SceneTree
## Visual check of the one-use aircraft: on the test arena, calls a fighter strike, a bomber and a gunship
## onto a column of enemy tanks and saves a screenshot every half second.
##
## Run (needs a window): Godot.exe --path . -s res://tools/air_review.gd -- --out=DIR

var _out := "."


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	_run.call_deferred()


func _run() -> void:
	Game.level_name = "test_arena"
	change_scene_to_file("res://scenes/main.tscn")
	await process_frame
	await process_frame
	var game := current_scene as Game
	for ai: Node in game.ais.values():
		ai.queue_free()
	game.ais.clear()
	game.hud.visible = false
	var centre := Vector3(44, 0, 24)
	for i in 6:
		var t := Tank.new()
		t.setup(game, Team.ENEMY, ["battle", "siege", "flame"][i % 3], 2)
		game.world.add_child(t)
		t.global_position = centre + Vector3((i - 2.5) * 2.2, 0, 0)
		t.face(Vector3(-1, 0, 0))
		t.process_mode = Node.PROCESS_MODE_DISABLED
		game.units.append(t)
	game.view.look_at_world(centre)
	game.view.camera.locked = true
	game.view.camera.zoom = Vector2.ONE * IsoCamera.NATIVE * 0.8
	for k: String in ["bomber", "gunship", "fighter"]:
		game.air[Team.PLAYER][k] = 1
	game.call_air(Team.PLAYER, "bomber", centre)
	get_root().get_tree().create_timer(4.0).timeout.connect(func() -> void: game.call_air(Team.PLAYER, "gunship", centre + Vector3(0, 0, 3)))
	get_root().get_tree().create_timer(9.0).timeout.connect(func() -> void: game.call_air(Team.PLAYER, "fighter", centre + Vector3(-4, 0, 0)))
	for n in 28:
		await create_timer(0.5).timeout
		await RenderingServer.frame_post_draw
		root.get_viewport().get_texture().get_image().save_png("%s/air_%02d.png" % [_out, n])
	print("[air] done")
	quit()
