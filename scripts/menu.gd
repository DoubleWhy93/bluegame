class_name Menu
extends Control
## Mission select and briefing. Lists the campaign's missions; picking one shows its briefing (story,
## goal, what you start with and what the enemy has) and a Start button.

const PANEL_BG := Color(0.07, 0.065, 0.06, 0.92)
const ACCENT := Color(1.0, 0.7, 0.25)

## When set (e.g. by "Next mission"), the menu opens straight on this mission's briefing.
static var open_briefing := ""

var _list: VBoxContainer
var _title: Label
var _body: RichTextLabel
var _start: Button
var _chosen := ""


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := TextureRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	for art: String in ["res://assets/sprites/level_01.jpg", "res://assets/sprites/level_01.png"]:
		if ResourceLoader.exists(art):
			bg.texture = load(art)
			break
	bg.modulate = Color(0.45, 0.42, 0.4)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 60)
	add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	margin.add_child(row)

	var left := _panel()
	left.custom_minimum_size = Vector2(420, 0)
	row.add_child(left)
	var lbox := VBoxContainer.new()
	lbox.add_theme_constant_override("separation", 10)
	left.add_child(lbox)
	lbox.add_child(_label("BLUEGAME", 40, ACCENT))
	lbox.add_child(_label("Select a mission", 16, Color(0.75, 0.75, 0.72)))
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 8)
	lbox.add_child(_list)
	for i in Game.LEVELS.size():
		var name: String = Game.LEVELS[i]
		var data := load_level(name)
		if data.is_empty():
			continue
		var b := _button("%d.  %s%s" % [i + 1, String(data.get("name", name)), "   (cleared)" if Progress.cleared(name) else ""])
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(_show.bind(name))
		_list.add_child(b)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lbox.add_child(spacer)
	var back := _button("Back")
	back.pressed.connect(_back)
	lbox.add_child(back)

	var right := _panel()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(right)
	var rbox := VBoxContainer.new()
	rbox.add_theme_constant_override("separation", 14)
	right.add_child(rbox)
	_title = _label("", 32, ACCENT)
	rbox.add_child(_title)
	_body = RichTextLabel.new()
	_body.bbcode_enabled = true
	_body.fit_content = false
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_theme_font_size_override("normal_font_size", 17)
	_body.add_theme_font_size_override("bold_font_size", 17)
	_body.add_theme_color_override("default_color", Color(0.86, 0.85, 0.82))
	rbox.add_child(_body)
	_start = _button("Start mission")
	_start.custom_minimum_size = Vector2(240, 56)
	_start.size_flags_horizontal = Control.SIZE_SHRINK_END
	_start.pressed.connect(_begin)
	rbox.add_child(_start)
	_show(open_briefing if open_briefing != "" else String(Game.LEVELS[0]))
	open_briefing = ""
	# Command-line runs: --menu-shot=PATH [--level=NAME] screenshots a briefing; any game option
	# (--autoplay, --shot=, --level=, ...) skips the menu and starts that mission directly.
	var args := OS.get_cmdline_user_args()
	var menu_shot := ""
	for arg in args:
		if arg.begins_with("--menu-shot="):
			menu_shot = arg.trim_prefix("--menu-shot=")
	for arg in args:
		if arg.begins_with("--level="):
			_show(arg.trim_prefix("--level="))
	if menu_shot == "" and not args.is_empty():
		_begin.call_deferred()
		return
	if menu_shot != "":
		var path := menu_shot
		await get_tree().create_timer(0.8).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(path)
		get_tree().quit()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_back()


func _back() -> void:
	get_tree().change_scene_to_file("res://scenes/title.tscn")


static func load_level(name: String) -> Dictionary:
	var path := "res://levels/%s.json" % name
	if not FileAccess.file_exists(path):
		return {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}


func _show(name: String) -> void:
	_chosen = name
	var d := load_level(name)
	_title.text = String(d.get("name", name)).to_upper()
	var t := ""
	if d.has("story"):
		t += "[i][color=#d8c8a0]%s[/color][/i]\n\n" % String(d.story)
	for p: String in d.get("briefing", []):
		t += p + "\n\n"
	t += "[b][color=#ffb347]Objective:[/color][/b] " + String(d.get("objective", "")) + "\n\n"
	var yours: Array = d.get("you_have", [])
	if not yours.is_empty():
		t += "[b][color=#ffb347]You start with:[/color][/b]\n"
		for line: String in yours:
			t += "  •  " + line + "\n"
		t += "\n"
	var theirs: Array = d.get("enemy_has", [])
	if not theirs.is_empty():
		t += "[b][color=#ff6650]Enemy intelligence:[/color][/b]\n"
		for line: String in theirs:
			t += "  •  " + line + "\n"
	var limits := _rule_lines(d)
	if not limits.is_empty():
		t += "\n[b][color=#ffb347]Mission rules:[/color][/b]\n"
		for line: String in limits:
			t += "  •  " + line + "\n"
	_body.text = t


func _rule_lines(d: Dictionary) -> Array[String]:
	var r: Dictionary = d.get("rules", {}).get("player", {})
	var lines: Array[String] = []
	if r.has("turrets"):
		lines.append("Turrets: " + _names(r.turrets, Defs.TURRETS))
	if r.has("aircraft"):
		lines.append("Aircraft: " + _names(r.aircraft, Defs.AIRCRAFT))
	if not bool(r.get("ufo", true)):
		lines.append("No UFOs")
	return lines


func _names(kinds: Array, defs: Dictionary) -> String:
	if kinds.is_empty():
		return "none"
	var names: Array[String] = []
	for k: String in kinds:
		names.append(String(defs[k].name))
	return ", ".join(names)


func _begin() -> void:
	Game.level_name = _chosen
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func _panel() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL_BG
	sb.set_corner_radius_all(8)
	sb.border_width_bottom = 2
	sb.border_color = Color(ACCENT, 0.6)
	sb.set_content_margin_all(22)
	p.add_theme_stylebox_override("panel", sb)
	return p


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(Sfx.ui.bind("click"))
	b.custom_minimum_size = Vector2(0, 46)
	b.add_theme_font_size_override("font_size", 17)
	for state: String in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = {"normal": Color(0.16, 0.15, 0.13), "hover": Color(0.28, 0.24, 0.17), "pressed": Color(0.42, 0.31, 0.12)}[state]
		sb.set_corner_radius_all(6)
		sb.set_content_margin_all(10)
		b.add_theme_stylebox_override(state, sb)
	return b
