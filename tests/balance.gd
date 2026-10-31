extends SceneTree
## Tank matchup table for balancing: N player tanks of one type against N enemy tanks of another, same
## tier, on the flat test arena (levels/test_arena.json), ordered to fight; reports the winner and the surviving share of HP. Factories build
## tanks for free, so "value" here is strength per production second: each side's count is scaled by how
## many of that type a factory builds in the same time as a battle tank.
##
## Run: Godot_console.exe --headless --path . -s res://tests/balance.gd -- [--tier=N] [--n=4]

var _tier := 1
var _n := 4
var _game: Game


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--tier="):
			_tier = arg.trim_prefix("--tier=").to_int()
		elif arg.begins_with("--n="):
			_n = arg.trim_prefix("--n=").to_int()
	_run.call_deferred()


func _run() -> void:
	Game.level_name = "test_arena"
	change_scene_to_file("res://scenes/main.tscn")
	await process_frame
	await process_frame
	_game = current_scene as Game
	for ai: Node in _game.ais.values():
		ai.queue_free()
	_game.ais.clear()
	for b in _game.buildings:
		b.process_mode = Node.PROCESS_MODE_DISABLED
	for u in _game.units.duplicate():
		u.queue_free()
	_game.units.clear()
	Engine.time_scale = 6.0
	var kinds: Array = Defs.TANK_ORDER
	var header := "%-8s" % "P \\ E"
	for k: String in kinds:
		header += "%12s" % k
	print("tier %d, %d per side (scaled by build time)" % [_tier, _n])
	print(header)
	for a: String in kinds:
		var line := "%-8s" % a
		for b: String in kinds:
			line += "%12s" % await _fight(a, b)
		print(line)
	quit()


func _count(kind: String) -> int:
	var base := float(Defs.TANKS.battle.interval)
	return maxi(1, roundi(_n * base / float(Defs.TANKS[kind].interval)))


## Returns e.g. "P 62%" (player won with 62% of its HP left) or "E 40%".
func _fight(a: String, b: String) -> String:
	var mine: Array[Tank] = []
	var theirs: Array[Tank] = []
	var centre := Vector3(44, 0, 24)
	for i in _count(a):
		mine.append(_spawn(Team.PLAYER, a, centre + Vector3(-9, 0, (i - _n * 0.5) * 2.4)))
	for i in _count(b):
		theirs.append(_spawn(Team.ENEMY, b, centre + Vector3(9, 0, (i - _n * 0.5) * 2.4)))
	for t in mine:
		t.attack(theirs[0])
	for t in theirs:
		t.attack(mine[0])
	var left := 120.0
	while left > 0.0 and _alive(mine) > 0 and _alive(theirs) > 0:
		await create_timer(0.5).timeout
		left -= 0.5
		# Keep everyone on an attack order as targets die.
		for side: Array in [[mine, theirs], [theirs, mine]]:
			for t: Variant in side[0]:
				if is_instance_valid(t) and t.is_alive() and not t.order_valid():
					for o: Variant in side[1]:
						if is_instance_valid(o) and o.is_alive():
							t.attack(o)
							break
	var result := "draw"
	if _alive(theirs) == 0 and _alive(mine) > 0:
		result = "P %d%%" % roundi(_hp_share(mine) * 100.0)
	elif _alive(mine) == 0 and _alive(theirs) > 0:
		result = "E %d%%" % roundi(_hp_share(theirs) * 100.0)
	for t: Variant in mine + theirs:
		if is_instance_valid(t):
			_game.units.erase(t)
			if is_instance_valid(t.view):
				t.view.queue_free()
			t.queue_free()
	await create_timer(1.0).timeout
	return result


func _spawn(team: int, kind: String, p: Vector3) -> Tank:
	var t := Tank.new()
	t.setup(_game, team, kind, _tier)
	_game.world.add_child(t)
	t.global_position = Defs.cell_to_world(_game.nearest_free_cell(Defs.world_to_cell(p)))
	t.face(Vector3(1 if team == Team.PLAYER else -1, 0, 0))
	_game.units.append(t)
	return t


func _alive(list: Array[Tank]) -> int:
	var n := 0
	for t: Variant in list:
		if is_instance_valid(t) and t.is_alive():
			n += 1
	return n


func _hp_share(list: Array[Tank]) -> float:
	var hp := 0.0
	var mx := 0.0
	for t: Variant in list:
		if is_instance_valid(t) and t.is_alive():
			hp += t.hp
			mx = t.max_hp
	# Dead tanks are gone by now but still count: this is the share of the whole side's HP.
	return hp / maxf(mx * list.size(), 1.0)
