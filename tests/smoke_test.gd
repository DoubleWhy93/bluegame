extends SceneTree
## Headless smoke test for player-facing rules.
## Run: Godot_console.exe --headless --path . -s res://tests/smoke_test.gd

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(cond: bool, what: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + what)
	if not cond:
		_failures += 1


func _run() -> void:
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

	# One UFO per HQ.
	await create_timer(16.0).timeout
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

	print("SMOKE TEST: %s" % ("OK" if _failures == 0 else "%d FAILED" % _failures))
	quit(1 if _failures > 0 else 0)
