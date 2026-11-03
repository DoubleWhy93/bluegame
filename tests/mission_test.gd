extends SceneTree
## Headless test for mission rules: capture goals, timed and capture-triggered
## arrivals, factory tiers from the level file, AI doctrines and arc tanks.
## Run: Godot_console.exe --headless --path . -s res://tests/mission_test.gd

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(cond: bool, what: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + what)
	if not cond:
		_failures += 1


func _load(level_name: String) -> Game:
	Game.level_name = level_name
	change_scene_to_file("res://scenes/main.tscn")
	await process_frame
	await process_frame
	await process_frame
	return current_scene as Game


func _tank(game: Game, team: int, kind: String, tier: int, at: Vector3) -> Tank:
	var t := Tank.new()
	t.setup(game, team, kind, tier)
	game.world.add_child(t)
	t.global_position = at
	t.process_mode = Node.PROCESS_MODE_DISABLED
	game.units.append(t)
	return t


func _run() -> void:
	# Clicking shows any building's info, without giving control of it.
	var seen := await _load("level_01")
	seen.hud._process(0.0)
	for team: int in [Team.ENEMY, Team.NEUTRAL, Team.PLAYER]:
		for kind: String in ["factory", "mine"]:
			var picked: Building = null
			for b in seen.buildings:
				if b.team == team and b.kind == kind:
					picked = b
			if picked == null:
				continue
			seen._drag_start = seen.view.to_viewport(picked.aim_point())
			seen._finish_selection(seen._drag_start, false)
			seen.hud._process(0.0)
			_check(seen.selected_building == picked, "click selects %s %d" % [kind, team])
			var own_factory := team == Team.PLAYER and kind == "factory"
			_check(seen.hud._info_panel.visible != own_factory, "info panel for %s %d" % [kind, team])
			_check(seen.hud._factory_panel.visible == own_factory, "factory controls only on your factory")
			if not own_factory:
				_check(seen.hud._info_title.text == picked.display_name(), "info names the building")
	for b in seen.buildings:
		if b.team == Team.ENEMY and b.kind == "factory":
			seen.tech[Team.PLAYER] = 9999.0
			seen.selected_building = b
			_check(not seen.upgrade_factory(Team.PLAYER, b) and b.tier == 1, "enemy factory can't be upgraded")
			var rally: Variant = b.rally
			seen._issue_order(seen.view.to_viewport(b.aim_point()) + Vector2(300, 0))
			_check(b.rally == rally, "enemy factory can't be given a rally point")

	# Capturing the plateau's two buildings ends the mission at once.
	var game := await _load("level_02")
	var tier2 := game.buildings.filter(func(b: Building) -> bool: return b.kind == "factory" and b.team == Team.ENEMY and b.tier == 2)
	_check(tier2.size() == 2, "level_02: enemy factories keep the level's tier")
	_check(game.ai_for(Team.ENEMY).doctrine == "waves", "level_02: enemy fights in waves")
	for b in game.buildings:
		if b.id.begins_with("plateau"):
			b.team = Team.PLAYER
			game.on_building_captured(b, Team.ENEMY)
	_check(game.game_over, "level_02: owning both plateau buildings wins")

	# Waves: tanks wait until enough have gathered.
	game = await _load("level_04")
	var ai := game.ai_for(Team.ENEMY)
	for b in game.buildings:
		if b.kind == "factory" and b.team == Team.ENEMY:
			for i in ai.wave - 1:
				game.spawn_tank(b)
			break
	var tanks := game.units.filter(func(u: Unit) -> bool: return u is Tank and u.team == Team.ENEMY)
	await create_timer(4.0).timeout
	_check(not tanks.any(func(t: Unit) -> bool: return t.has_meta("sent")), "level_04: a short wave stays home")
	for b in game.buildings:
		if b.kind == "factory" and b.team == Team.ENEMY:
			game.spawn_tank(b)
			break
	await create_timer(4.0).timeout
	_check(tanks.all(func(t: Unit) -> bool: return t.has_meta("sent") and is_instance_valid(t.order_target)), "level_04: a full wave attacks together")

	# Timed columns, growing on each repeat, and reinforcements for the player.
	game = await _load("level_05")
	var count := game.units.size()
	game.time = 179.9
	await create_timer(0.5).timeout
	_check(game.units.size() == count + 4, "level_05: first enemy column arrives")
	game.time = 359.9
	count = game.units.size()
	await create_timer(0.5).timeout
	_check(game.units.size() == count + 15, "level_05: the next columns are bigger, and the player's scouts arrive")

	# Triggered: losing the forward HQ releases the Citadel guard.
	game = await _load("level_08")
	count = game.units.size()
	for b in game.buildings:
		if b.id == "forward":
			b.team = Team.PLAYER
			game.on_building_captured(b, Team.ENEMY)
	await process_frame
	_check(game.units.size() >= count + 11, "level_08: capturing the forward HQ releases the guard")
	_check(not game.game_over, "level_08: the Citadel still has to fall")

	# Arc tanks: lightning jumps on from the target, more with upgrades, and overload stops return fire.
	game = await _load("level_01")
	for spec: Array in [[1, 3], [2, 5], [3, 5]]:
		var arc := _tank(game, Team.PLAYER, "arc", spec[0], Vector3(60, 0, 100))
		var line: Array[Tank] = []
		for i in 7:
			line.append(_tank(game, Team.ENEMY, "battle", 3, Vector3(64 + i * 1.5, 0, 100)))
		arc._fire_arc(line[0])
		var hurt := line.filter(func(t: Tank) -> bool: return t.hp < t.max_hp)
		_check(hurt.size() == spec[1], "arc T%d: a bolt hits %d enemies" % [spec[0], spec[1]])
		_check(line[0].max_hp - line[0].hp == arc.damage, "arc T%d: armour doesn't stop the bolt" % spec[0])
		_check(line[1].max_hp - line[1].hp < arc.damage, "arc T%d: each jump is weaker" % spec[0])
		_check((line[0].cooldown > 1.0) == (spec[0] == 3), "arc T%d: only overload stops the target firing" % spec[0])
		for t: Tank in line + [arc]:
			game.units.erase(t)
			t.queue_free()

	print("mission test: %d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)
