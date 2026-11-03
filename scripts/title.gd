class_name Title
extends Control
## Start screen, the game's main scene. A convoy drives up a mission map behind the menu, the camera
## following it; the map fades and starts over when the column reaches the far edge.

const ACCENT := Color(1.0, 0.7, 0.25)
const TEXT := Color(0.88, 0.86, 0.82)
const DIM := Color(0.66, 0.64, 0.6)
## The map behind the menu, and the column on it, front to back.
const MAP := "level_08"
const COLUMN: Array[String] = ["player_battle_t3", "player_flak_t1", "player_elite_t1", "player_flame_t2", "player_behemoth_t1", "player_siege_t1", "player_battle_t1"]
## Metres per second, and between vehicles.
const SPEED := 3.0
const GAP := 6.5
const EDGE := 25.0
## Where the middle of the column sits on screen, clear of the menu.
const FOCUS := Vector2(1260, 570)

var _stage: Node2D
var _fade: ColorRect
var _pages := {}
var _ground_x := 0.0
var _start_y := 0.0
var _end_y := 0.0
var _y := 0.0
var _looping := false
var _vehicles: Array[Node2D] = []
var _turrets: Array[Sprite2D] = []
var _dropship: Sprite2D
var _shadow: Node2D
var _time := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var args := OS.get_cmdline_user_args()
	var shot := ""
	for arg in args:
		if arg.begins_with("--title-shot="):
			shot = arg.trim_prefix("--title-shot=")
	# Command-line runs of a mission go through the mission menu, which reads the options.
	if shot == "" and not args.is_empty():
		get_tree().change_scene_to_file.call_deferred("res://scenes/menu.tscn")
		return
	Progress.apply_display()
	Sfx.ambient()
	_build_stage()
	_build_shade()
	_build_menu()
	_fade = ColorRect.new()
	_fade.color = Color.BLACK
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fade)
	create_tween().tween_property(_fade, "color:a", 0.0, 1.2)
	if shot != "":
		await get_tree().create_timer(2.5).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(shot)
		get_tree().quit()


func _process(delta: float) -> void:
	if _stage == null:
		return
	_time += delta
	_y -= SPEED * delta
	_stage.position = FOCUS - Iso.to_screen(Vector2(_ground_x, _y))
	for i in _vehicles.size():
		var behind := (float(i) - (_vehicles.size() - 1) * 0.5) * GAP
		_vehicles[i].position = Iso.to_screen(Vector2(_ground_x, _y + behind))
		var heading := sin(_time * 0.2 + i * 1.7) * 0.5
		_turrets[i].frame = Iso.frame_of(heading, _turrets[i].hframes * _turrets[i].vframes)
	var air := Vector2(_ground_x + 1.9 + sin(_time * 0.3) * 1.5, _y - 5.8 + cos(_time * 0.21) * 3.0)
	_dropship.position = Iso.to_screen(air, 8.0 + sin(_time * 0.8) * 0.4)
	_shadow.position = Iso.to_screen(air)
	if _y < _end_y and not _looping:
		_loop()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not _pages.main.visible:
		_open("main")
		get_viewport().set_input_as_handled()


func _loop() -> void:
	_looping = true
	var t := create_tween()
	t.tween_property(_fade, "color:a", 1.0, 1.5)
	t.tween_callback(func() -> void:
		_y = _start_y
		_looping = false)
	t.tween_property(_fade, "color:a", 0.0, 1.5)


func _build_stage() -> void:
	var meta := Sheet.meta(MAP)
	var ppm := float(meta.ppm)
	var size: Array = meta.size
	var origin: Array = meta.origin
	_stage = Node2D.new()
	add_child(_stage)
	var map := Sprite2D.new()
	map.texture = load(Sheet.DIR + MAP + ".jpg")
	map.centered = false
	map.offset = -Vector2(float(origin[0]), float(origin[1]))
	map.scale = Vector2.ONE * Iso.PPM / ppm
	_stage.add_child(map)
	# The ground runs from the origin; its depth and width follow from the corners of the diamond.
	_ground_x = (float(size[0]) - float(origin[0])) / ppm / Iso.SQRT1_2 * 0.5
	_start_y = float(origin[0]) / ppm / Iso.SQRT1_2 - EDGE
	_end_y = EDGE
	_y = _start_y
	_shadow = Node2D.new()
	_shadow.draw.connect(func() -> void: Fx.draw_ellipse(_shadow, Vector2.ZERO, 1.7, Color(0, 0, 0, 0.2)))
	_stage.add_child(_shadow)
	for sheet: String in COLUMN:
		var v := Node2D.new()
		_stage.add_child(v)
		var hull := Sheet.sprite(sheet, "", "frame", "anchor", sheet + "_hull")
		v.add_child(hull)
		var turret := Sheet.sprite(sheet, "", "frame", "anchor", sheet + "_turret")
		v.add_child(turret)
		_vehicles.append(v)
		_turrets.append(turret)
	_dropship = Sheet.sprite("dropship", "player")
	_stage.add_child(_dropship)


## Darkens the left for the menu and closes in the top and bottom of the frame.
func _build_shade() -> void:
	var side := TextureRect.new()
	var grad := GradientTexture2D.new()
	grad.gradient = Gradient.new()
	grad.gradient.set_color(0, Color(0.03, 0.028, 0.025, 0.96))
	grad.gradient.set_color(1, Color(0.03, 0.028, 0.025, 0.0))
	grad.gradient.add_point(0.5, Color(0.03, 0.028, 0.025, 0.82))
	grad.fill_to = Vector2(1, 0)
	side.texture = grad
	side.set_anchors_preset(Control.PRESET_FULL_RECT)
	side.anchor_right = 0.62
	side.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(side)
	for bottom: bool in [false, true]:
		var band := TextureRect.new()
		var g := GradientTexture2D.new()
		g.gradient = Gradient.new()
		g.gradient.set_color(0, Color(0, 0, 0, 0.6))
		g.gradient.set_color(1, Color(0, 0, 0, 0))
		g.fill_from = Vector2(0, 1) if bottom else Vector2.ZERO
		g.fill_to = Vector2.ZERO if bottom else Vector2(0, 1)
		band.texture = g
		band.set_anchors_preset(Control.PRESET_BOTTOM_WIDE if bottom else Control.PRESET_TOP_WIDE)
		band.offset_top = -180.0 if bottom else 0.0
		band.offset_bottom = 0.0 if bottom else 180.0
		band.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		band.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(band)


func _build_menu() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	margin.offset_right = 720.0
	margin.add_theme_constant_override("margin_left", 110)
	margin.add_theme_constant_override("margin_top", 120)
	margin.add_theme_constant_override("margin_bottom", 90)
	add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	margin.add_child(col)
	var title := _label("BLUEGAME", 92, Color.WHITE)
	title.add_theme_constant_override("outline_size", 2)
	title.add_theme_color_override("font_outline_color", Color.WHITE)
	col.add_child(title)
	var rule := ColorRect.new()
	rule.color = ACCENT
	rule.custom_minimum_size = Vector2(96, 5)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(rule)
	col.add_child(_spaced(_label("The Convoy against the Directorate", 21, DIM), 14))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 64)
	col.add_child(gap)
	_pages.main = _main_page()
	_pages.settings = _settings_page()
	_pages.credits = _credits_page()
	for page: VBoxContainer in _pages.values():
		col.add_child(page)
	_open("main")


func _main_page() -> VBoxContainer:
	var box := _page()
	var next := Progress.next_level()
	if Progress.any_cleared() and next != "":
		var data := Menu.load_level(next)
		var cont := _item("Continue", "Mission %d: %s" % [Game.LEVELS.find(next) + 1, String(data.get("name", next))])
		cont.pressed.connect(_briefing.bind(next))
		box.add_child(cont)
	var fresh := _item("New Campaign")
	fresh.pressed.connect(_briefing.bind(String(Game.LEVELS[0])))
	box.add_child(fresh)
	var select := _item("Mission Select")
	select.pressed.connect(_briefing.bind(next))
	box.add_child(select)
	var settings := _item("Settings")
	settings.pressed.connect(_open.bind("settings"))
	box.add_child(settings)
	var credits := _item("Credits")
	credits.pressed.connect(_open.bind("credits"))
	box.add_child(credits)
	var quit := _item("Quit")
	quit.pressed.connect(func() -> void: get_tree().quit())
	box.add_child(quit)
	return box


func _settings_page() -> VBoxContainer:
	var box := _page()
	box.add_child(_label("SETTINGS", 30, ACCENT))
	var screen := _item("Fullscreen: " + ("On" if Progress.fullscreen() else "Off"))
	screen.pressed.connect(func() -> void:
		Progress.set_fullscreen(not Progress.fullscreen())
		screen.text = "Fullscreen: " + ("On" if Progress.fullscreen() else "Off"))
	box.add_child(screen)
	var sound := _item("Sound: %d%%" % roundi(Progress.volume() * 100.0))
	sound.pressed.connect(func() -> void:
		# Steps down a quarter at a time, then from silent back to full.
		var v := Progress.volume() - 0.25
		Progress.set_volume(1.0 if v < 0.0 else v)
		sound.text = "Sound: %d%%" % roundi(Progress.volume() * 100.0))
	box.add_child(sound)
	var wipe := _item("Reset campaign progress")
	wipe.disabled = not Progress.any_cleared()
	wipe.pressed.connect(func() -> void:
		if wipe.text != "Press again to erase":
			wipe.text = "Press again to erase"
			return
		Progress.reset()
		get_tree().reload_current_scene())
	box.add_child(wipe)
	box.add_child(_back())
	return box


func _credits_page() -> VBoxContainer:
	var box := _page()
	box.add_child(_label("CREDITS", 30, ACCENT))
	var text := _label("Made with Godot and Blender.\nTextures, models and the sky are CC0 from Poly Haven.\nVehicles, buildings and maps were modelled and rendered for this game.", 19, TEXT)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size = Vector2(520, 0)
	box.add_child(_spaced(text, 12))
	box.add_child(_back())
	return box


func _back() -> Button:
	var b := _item("Back")
	b.pressed.connect(_open.bind("main"))
	return b


func _open(page: String) -> void:
	for key: String in _pages:
		_pages[key].visible = key == page
	for child in (_pages[page] as VBoxContainer).get_children():
		if child is Button and not (child as Button).disabled:
			(child as Button).grab_focus()
			break


## Opens the mission menu on `level`'s briefing.
func _briefing(level: String) -> void:
	Menu.open_briefing = level
	get_tree().change_scene_to_file("res://scenes/menu.tscn")


func _page() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.visible = false
	return box


func _spaced(c: Control, top: int) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_top", top)
	m.add_child(c)
	return m


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


## A menu line: plain text that lights up with an accent bar on hover or keyboard focus.
func _item(text: String, note := "") -> Button:
	var b := Button.new()
	b.text = text if note == "" else "%s   -   %s" % [text, note]
	b.pressed.connect(Sfx.ui.bind("click"))
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(520, 54)
	b.add_theme_font_size_override("font_size", 25)
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", ACCENT)
	b.add_theme_color_override("font_focus_color", ACCENT)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color(0.42, 0.41, 0.39))
	var plain := StyleBoxEmpty.new()
	plain.content_margin_left = 20.0
	var lit := StyleBoxFlat.new()
	lit.bg_color = Color(ACCENT, 0.1)
	lit.border_color = ACCENT
	lit.border_width_left = 4
	lit.content_margin_left = 20.0
	for state: String in ["normal", "disabled"]:
		b.add_theme_stylebox_override(state, plain)
	for state: String in ["hover", "focus", "pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(state, lit)
	b.mouse_entered.connect(func() -> void:
		if not b.disabled:
			b.grab_focus())
	return b
