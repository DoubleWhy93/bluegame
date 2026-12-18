extends SceneTree
## Headless smoke test for player-facing rules: turret placement, factory upgrades / types / rally
## points, the one-UFO-per-HQ rule and UFO attack orders.
## Run: Godot_console.exe --headless --path . -s res://tests/smoke_test.gd

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(cond: bool, what: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + what)
	if not cond:
		_failures += 1


func _run() -> void:
	# Reproduce shot scatter and targeting across headless runs.
	seed(523)
	change_scene_to_file("res://scenes/main.tscn")
	await process_frame
	await process_frame
	var game := current_scene as Game
	Engine.time_scale = 4.0
	game.gold[Team.PLAYER] = 5000.0

	# Turrets: next to a friendly building, then chained off that turret, never off in the open.
	var hq: Building
	for b in game.buildings:
		if b.kind == "hq" and b.team == Team.PLAYER:
			hq = b
	var c1 := hq.cell + Vector2i(hq.size.x, 0)
	var c2 := c1 + Vector2i(1, 0)
	var c3 := c2 + Vector2i(1, 0)
	_check(game.place_turret(Team.PLAYER, "gun", c1), "turret next to own HQ")
	_check(game.place_turret(Team.PLAYER, "aa", c2), "turret chained next to own turret")
	_check(game.place_turret(Team.PLAYER, "gun", c3), "second link in the chain")
	_check(not game.place_turret(Team.PLAYER, "gun", c3 + Vector2i(3, 3)), "no turret out in the open")

	# Factories: tech upgrades, build type, rally point, reset on capture.
	var fac: Building
	for b in game.buildings:
		if b.kind == "factory" and b.team == Team.PLAYER:
			fac = b
	game.tech[Team.PLAYER] = 100.0
	_check(game.upgrade_factory(Team.PLAYER, fac) and fac.tier == 2, "factory upgrades to tier 2 with tech")
	_check(is_equal_approx(float(game.tech[Team.PLAYER]), 40.0), "upgrade spends its tech cost")
	_check(not game.upgrade_factory(Team.PLAYER, fac), "can't upgrade without enough tech")
	game.set_rally(fac, fac.global_position + Vector3(0, 0, 12))
	var before := game.units.size()
	game.spawn_tank(fac)
	var made := game.units[before] as Tank
	_check(made.kind == fac.tank_type and made.tier == 2, "factory builds its own tank type at its tier")
	_check(made.waypoints.size() > 0 and made.waypoints[made.waypoints.size() - 1].distance_to(fac.rally) < 4.5, "new tank heads to the rally point")

	# Exercise the chain while the field is clear, before the long UFO
	# wait can bring higher-priority enemy units into gun range.
	var enemy_tr := Turret.new()
	enemy_tr.setup(game, "gun", c3 + Vector2i(3, 0), Team.ENEMY)
	game.world.add_child(enemy_tr)
	game.turrets.append(enemy_tr)
	enemy_tr.process_mode = Node.PROCESS_MODE_DISABLED
	await create_timer(4.0).timeout
	_check(not is_instance_valid(enemy_tr) or enemy_tr.hp < enemy_tr.max_hp, "gun turrets attack enemy turrets in range")
	if is_instance_valid(enemy_tr):
		game.turrets.erase(enemy_tr)
		enemy_tr.queue_free()

	# One UFO per HQ.
	await create_timer(26.0).timeout
	_check(game.count_ufos_from(hq) == 1, "player HQ has its UFO")
	await create_timer(30.0).timeout
	_check(game.count_ufos_from(hq) == 1, "still exactly one UFO after a long wait")

	# Manual UFO attack order on an enemy tank.
	var ufo: Ufo
	for u in game.units:
		if u is Ufo and u.team == Team.PLAYER:
			ufo = u
	var tank := Tank.new()
	tank.setup(game, Team.ENEMY)
	game.world.add_child(tank)
	tank.global_position = hq.global_position + Vector3(10, 0, 8)
	game.units.append(tank)
	ufo.attack(tank)
	await create_timer(10.0).timeout
	_check(not is_instance_valid(tank) or tank.hp < tank.max_hp, "player UFO damages an enemy tank it was ordered to attack")
	_check(ufo.is_idle() or ufo.order_target == tank, "UFO doesn't wander off to another target")

	if is_instance_valid(tank):
		game.units.erase(tank)
		tank.queue_free()
		await process_frame

	# A siege tank ordered to move drives there even with an enemy in range.
	var siege := Tank.new()
	siege.setup(game, Team.PLAYER, "siege", 1)
	game.world.add_child(siege)
	var start := hq.global_position + Vector3(8, 0, 6)
	siege.global_position = start
	game.units.append(siege)
	var bait := Tank.new()
	bait.setup(game, Team.ENEMY, "battle", 1)
	game.world.add_child(bait)
	bait.global_position = start + Vector3(12, 0, 0)
	bait.process_mode = Node.PROCESS_MODE_DISABLED
	game.units.append(bait)
	await create_timer(1.0).timeout
	siege.move_to(start + Vector3(0, 0, 8))
	await create_timer(6.0).timeout
	_check(siege.global_position.distance_to(start) > 2.0, "siege tank moves when ordered, even with an enemy in range")
	bait.queue_free()
	game.units.erase(bait)

	# One-use aircraft: each kind can be called once per reserve slot, and gunships leave afterwards.
	for k: String in Defs.AIRCRAFT_ORDER:
		game.air[Team.PLAYER][k] = 1
		_check(game.call_air(Team.PLAYER, k, hq.global_position + Vector3(20, 0, 0)), "can call a %s" % k)
		_check(not game.call_air(Team.PLAYER, k, hq.global_position), "a %s is used up" % k)
	await create_timer(50.0).timeout
	var ships := 0
	for u in game.units:
		if u is Gunship:
			ships += 1
	_check(ships == 0, "gunship flies home after its loiter time")

	# Capture goes to whoever dealt the most damage, not the last hit.
	var mine: Building
	for b in game.buildings:
		if b.kind == "mine" and b.team == Team.NEUTRAL:
			mine = b
			break
	mine.take_damage(mine.max_hp * 0.7, Team.PLAYER)
	mine.take_damage(mine.max_hp, Team.ENEMY)
	_check(mine.team == Team.PLAYER, "building goes to the side that dealt the most damage")
	_check(mine.damage_by.is_empty(), "damage tally resets after a capture")

	var kinds := {}
	for name: String in Game.LEVELS:
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://levels/%s.json" % name))
		for d: Dictionary in data.buildings:
			if d.type == "factory":
				kinds[d.tank] = true
	_check(kinds.size() == Defs.TANK_ORDER.size(), "the campaign has a factory for every tank type")

	# Mission rules limit what each side can use.
	game.level["rules"] = {"player": {"turrets": ["gun"], "aircraft": ["gunship", "drone"], "lab": ["behemoth"], "ufo": false}}
	_check(not game.allows_turret(Team.PLAYER, "cannon") and game.allows_turret(Team.ENEMY, "cannon"), "turret rules are per side")
	_check(game.planes(Team.PLAYER) == ["gunship", "drone"], "airfields only offer allowed aircraft")
	_check(game.lab_units(Team.PLAYER) == ["behemoth"], "labs only offer allowed units")
	_check(not game.allows_ufo(Team.PLAYER) and game.allows_ufo(Team.ENEMY), "UFOs can be banned for one side")
	game.level.erase("rules")
	var was := fac.tank_type
	fac._on_depleted(Team.ENEMY)
	_check(fac.tier == 1 and fac.tank_type == was and fac.rally == null, "captured factory keeps its type, resets tier and rally")

	print("SMOKE TEST: %s" % ("OK" if _failures == 0 else "%d FAILED" % _failures))
	quit(1 if _failures > 0 else 0)
