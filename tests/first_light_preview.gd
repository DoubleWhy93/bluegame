extends SceneTree
## Staged First Light art review with AI and HUD disabled. Use --fixed-fps 60.
## Writes five PNGs in .godot/. Pass -- --frames for 20 fps WebP frames.
func _initialize():
	run.call_deferred()

func run():
	seed(523)
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	var game = current_scene
	game.hud.visible = false
	for ai in game.ais.values():
		ai.process_mode = Node.PROCESS_MODE_DISABLED
	for b in game.buildings:
		b.process_mode = Node.PROCESS_MODE_DISABLED
	var centre = Vector3(81,0,194)
	var tanks = []
	for side in [Team.PLAYER,Team.ENEMY]:
		var sign_x = 1 if side == Team.PLAYER else -1
		for i in 3:
			var t = Tank.new()
			t.setup(game,side,"battle",i+1)
			game.world.add_child(t)
			t.global_position = centre + Vector3(-sign_x*5.5+(i-1)*3.5,0,sign_x*4+(i-1)*3.5)
			t.face(Vector3(sign_x*11,0,-sign_x*8))
			t.process_mode = Node.PROCESS_MODE_DISABLED
			game.units.append(t)
			tanks.append(t)
	game.view.look_at_world(centre)
	game.view.camera.locked = true
	game.view.camera.zoom = Vector2.ONE * IsoCamera.NATIVE * 1.0
	var prefix = "first_light_preview"
	for n in 245:
		if n < 114:
			for i in 6:
				var t = tanks[i]
				var shift = (1.0 if i < 3 else -1.0) * (n - 113) * 0.052
				t.global_position += Vector3(1,0,-0.73) * (shift if n == 0 else (0.052 if i < 3 else -0.052))
		if n == 67:
			Fx.ground_hit(centre + Vector3(-3,0,-1))
		if n == 106:
			Fx.heavy_impact(game.world,centre + Vector3(1,0,1),1.55)
		if n == 124:
			tanks[3].take_damage(99999,Team.PLAYER)
		if n == 145:
			tanks[2]._fire(tanks[5])
		await RenderingServer.frame_post_draw
		if n in [92,114,138,180,240]:
			root.get_texture().get_image().save_png("res://.godot/%s_%03d.png" % [prefix,n])
		if OS.get_cmdline_user_args().has("--frames") and n % 3 == 0:
			root.get_texture().get_image().save_webp("res://.godot/%s_%03d.webp" % [prefix,n],true,0.83)
	print("track batches ",game.view.tracks.get_child_count()," decals ",game.view.decals.get_child_count())
	quit()
