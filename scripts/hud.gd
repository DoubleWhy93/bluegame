class_name Hud
extends CanvasLayer
## Screen UI: resources, command bar, hints, toasts, health bars and the end screen.

const PANEL_BG := Color(0.07, 0.065, 0.06, 0.86)
const ACCENT := Color(1.0, 0.7, 0.25)
## Sprite frame used for icons: the unit seen from the front-right.
const ICON_FRAME := 20

var game: Game
var _gold_label: Label
var _income_label: Label
var _selection_label: Label
var _hint: Label
var _toast: Label
var _toast_left := 0.0
var _buttons := {}
## Air reserve buttons: kind -> Button (its label is stored as meta "label").
var _air_buttons := {}
var _ufo_button: Button
var _ufo_label: Label
var _tech_label: Label
var _factory_panel: PanelContainer
var _info_panel: PanelContainer
var _info_title: Label
var _info_owner: Label
var _info_desc: Label
var _factory_title: Label
var _factory_info: Label
var _type_buttons := {}
var _type_icons := {}
var _upgrade_button: Button
var _upgrade_label: Label
var _shown_factory: Building
var _shown_tier := -1
var _end_layer: CenterContainer
var _end_title: Label
var _end_story: Label
var _pause_layer: PauseLayer
var _switch_button: Button
var _end_sub: Label
var _next_button: Button
var _goal_label: Label


func _ready() -> void:
	var overlay := BarOverlay.new()
	overlay.game = game
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	add_child(margin)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(column)

	# Top row: resources, objective.
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(top)
	var res := _panel()
	top.add_child(res)
	var res_box := VBoxContainer.new()
	res.add_child(res_box)
	_gold_label = _label("", 26, Color(1.0, 0.84, 0.3))
	res_box.add_child(_gold_label)
	_income_label = _label("", 14, Color(0.75, 0.8, 0.85))
	res_box.add_child(_income_label)
	_tech_label = _label("", 15, Color(0.55, 0.9, 1.0))
	res_box.add_child(_tech_label)
	top.add_child(_spacer(true))
	var obj := _panel()
	top.add_child(obj)
	var obj_box := VBoxContainer.new()
	obj.add_child(obj_box)
	obj_box.add_child(_label(String(game.level.get("name", "")).to_upper(), 13, ACCENT))
	obj_box.add_child(_label(String(game.level.get("objective", "")), 17, Color.WHITE))
	_goal_label = _label("", 15, Color(1.0, 0.85, 0.5))
	obj_box.add_child(_goal_label)
	top.add_child(_spacer(true))
	var help := _panel()
	top.add_child(help)
	help.add_child(_label("WASD / edges: pan   Wheel: zoom\nDrag: select   Right-click: move / attack\nQ: all tanks   E: UFO   1-6: turrets   F/B/G/T/R: aircraft\nClick a factory: U: upgrade, right-click: rally   Click a lab or airfield: X: switch   Esc / P: pause", 13, Color(0.7, 0.75, 0.8)))

	var toast_row := CenterContainer.new()
	toast_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(toast_row)
	_toast = _label("", 22, Color.WHITE)
	_toast.add_theme_constant_override("outline_size", 8)
	_toast.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_toast.modulate.a = 0.0
	toast_row.add_child(_toast)

	column.add_child(_spacer(false))

	# Factory panel, shown above the command bar while one of your factories is selected. Any other
	# building shows the info panel in the same place.
	var factory_row := CenterContainer.new()
	factory_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(factory_row)
	_info_panel = _panel()
	_info_panel.visible = false
	factory_row.add_child(_info_panel)
	var itext := VBoxContainer.new()
	itext.add_theme_constant_override("separation", 0)
	_info_panel.add_child(itext)
	_info_title = _label("", 15, ACCENT)
	itext.add_child(_info_title)
	_info_owner = _label("", 12, Color.WHITE)
	itext.add_child(_info_owner)
	_info_desc = _label("", 12, Color(0.75, 0.78, 0.8))
	itext.add_child(_info_desc)
	_factory_panel = _panel()
	_factory_panel.visible = false
	factory_row.add_child(_factory_panel)
	# Compact row: the tank this factory builds (with its tier), its name and timer, and a small
	# upgrade button on the right.
	var frow := HBoxContainer.new()
	frow.add_theme_constant_override("separation", 10)
	_factory_panel.add_child(frow)
	var icon_box := PanelContainer.new()
	var isb := StyleBoxFlat.new()
	isb.bg_color = Color(0.13, 0.12, 0.1)
	isb.set_corner_radius_all(4)
	isb.set_content_margin_all(2)
	icon_box.add_theme_stylebox_override("panel", isb)
	frow.add_child(icon_box)
	var fac_icon := SheetIcon.make(44)
	icon_box.add_child(fac_icon)
	_type_icons["now"] = fac_icon
	var tier_badge := _label("", 11, Color(1, 0.85, 0.5))
	tier_badge.add_theme_constant_override("outline_size", 4)
	tier_badge.add_theme_color_override("font_outline_color", Color.BLACK)
	tier_badge.size_flags_vertical = Control.SIZE_SHRINK_END
	tier_badge.size_flags_horizontal = Control.SIZE_SHRINK_END
	icon_box.add_child(tier_badge)
	_type_buttons["badge"] = tier_badge
	var ftext := VBoxContainer.new()
	ftext.alignment = BoxContainer.ALIGNMENT_CENTER
	ftext.add_theme_constant_override("separation", 0)
	frow.add_child(ftext)
	_factory_title = _label("", 15, ACCENT)
	ftext.add_child(_factory_title)
	_factory_info = _label("", 12, Color(0.75, 0.78, 0.8))
	ftext.add_child(_factory_info)
	var up := VBoxContainer.new()
	up.alignment = BoxContainer.ALIGNMENT_CENTER
	up.add_theme_constant_override("separation", 0)
	frow.add_child(up)
	_upgrade_button = _button("▲")
	_upgrade_button.custom_minimum_size = Vector2(34, 30)
	_upgrade_button.add_theme_font_size_override("font_size", 14)
	_upgrade_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_upgrade_button.pressed.connect(func() -> void:
		if game.selected_building != null and not game.upgrade_factory(Team.PLAYER, game.selected_building):
			toast("Not enough tech points.", Color(1, 0.6, 0.4)))
	up.add_child(_upgrade_button)
	_upgrade_label = _label("", 10, Color(0.55, 0.9, 1.0))
	_upgrade_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	up.add_child(_upgrade_label)

	var hint_row := CenterContainer.new()
	hint_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(hint_row)
	_hint = _label("", 16, Color(0.75, 0.95, 1.0))
	_hint.add_theme_constant_override("outline_size", 6)
	_hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	hint_row.add_child(_hint)

	# Bottom row: selection info, command bar.
	var bottom := HBoxContainer.new()
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(bottom)
	var sel := _panel()
	sel.custom_minimum_size = Vector2(220, 0)
	bottom.add_child(sel)
	var sel_box := VBoxContainer.new()
	sel.add_child(sel_box)
	_selection_label = _label("", 15, Color(0.8, 0.85, 0.9))
	sel_box.add_child(_selection_label)
	_switch_button = _button("")
	_switch_button.add_theme_font_size_override("font_size", 13)
	_switch_button.custom_minimum_size = Vector2(0, 34)
	_switch_button.pressed.connect(switch_selected)
	sel_box.add_child(_switch_button)
	bottom.add_child(_spacer(true))
	var bar := _panel()
	bottom.add_child(bar)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 4)
	bar.add_child(buttons)
	for kind: String in Defs.TURRET_ORDER:
		if not game.allows_turret(Team.PLAYER, kind):
			continue
		var def: Dictionary = Defs.TURRETS[kind]
		var sheet := "turret_" + kind
		var icon := SheetIcon.make(54)
		icon.add_layer(sheet, sheet + "_base", "", 0, "base_frame", "base_anchor")
		icon.add_layer(sheet, sheet + "_head", "player", ICON_FRAME)
		var b := _icon_button(icon, "%s\n$%d   [%d]" % [def.name, def.cost, Defs.TURRET_ORDER.find(kind) + 1])
		b.pressed.connect(game.begin_build.bind(kind))
		buttons.add_child(b)
		_buttons[kind] = b
	_ufo_button = _icon_button(SheetIcon.make(54).add_layer("ufo", "ufo", "player", 0), "")
	_ufo_label = _ufo_button.get_meta("label")
	_ufo_button.pressed.connect(game.select_ufo)
	_ufo_button.visible = game.allows_ufo(Team.PLAYER)
	buttons.add_child(_ufo_button)
	for kind: String in Defs.AIRCRAFT_ORDER:
		if not game.allows_air(Team.PLAYER, kind):
			continue
		var sheet := kind if not Sheet.meta(kind).is_empty() else "fighter"
		var ab := _icon_button(SheetIcon.make(54).add_layer(sheet, sheet, "player", 26), "")
		ab.pressed.connect(game.begin_air.bind(kind))
		buttons.add_child(ab)
		_air_buttons[kind] = ab
	bottom.add_child(_spacer(true))
	var balance := Control.new()
	balance.custom_minimum_size = Vector2(16.0 + Minimap.SIZE.x, 0)
	balance.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom.add_child(balance)

	var minimap := Minimap.new()
	minimap.setup(game)
	minimap.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	minimap.offset_left = -16.0 - Minimap.SIZE.x
	minimap.offset_top = -16.0 - Minimap.SIZE.y
	minimap.offset_right = -16.0
	minimap.offset_bottom = -16.0
	add_child(minimap)

	_build_end_screen()
	_build_pause_menu()


func _process(delta: float) -> void:
	var g := int(game.gold[Team.PLAYER])
	_gold_label.text = "$ %d" % g
	_income_label.text = "+%.1f / sec from gold mines" % game.income(Team.PLAYER)
	var goal := game.objective()
	if String(goal.get("type", "")) == "survive":
		var left := maxf(0.0, float(goal.seconds) - game.time)
		_goal_label.text = "Hold out: %d:%02d left" % [int(left) / 60, int(left) % 60]
	_goal_label.visible = _goal_label.text != ""
	_tech_label.text = "Tech %d   (+%.1f / sec from tech centers)" % [int(game.tech[Team.PLAYER]), game.tech_rate(Team.PLAYER)]
	for kind: String in _buttons:
		var b: Button = _buttons[kind]
		b.disabled = g < int(Defs.TURRETS[kind].cost)
		b.modulate = Color(0.6, 1.0, 1.0) if game.build_mode == kind else Color.WHITE
	for kind: String in _air_buttons:
		var ab: Button = _air_buttons[kind]
		var d: Dictionary = Defs.AIRCRAFT[kind]
		var n := int(game.air[Team.PLAYER][kind])
		(ab.get_meta("label") as Label).text = "%s\n%d ready   [%s]" % [d.name, n, d.key]
		ab.disabled = n <= 0
		ab.modulate = Color(0.6, 1.0, 1.0) if game.air_mode == kind else Color.WHITE

	var my_ufos := 0
	for u in game.units:
		if u is Ufo and u.team == Team.PLAYER:
			my_ufos += 1
	_ufo_label.text = "UFO\n%s   [E]" % ("ready" if my_ufos > 0 else "rebuilding")
	_ufo_button.disabled = my_ufos == 0
	_update_factory_panel()

	var tanks := 0
	var ufos := 0
	for u in game.selection:
		if u.is_air:
			ufos += 1
		else:
			tanks += 1
	var sb := game.selected_building
	if tanks + ufos == 0 and sb != null:
		_selection_label.text = "%s\nHP %d / %d" % [sb.display_name(), int(sb.hp), int(sb.max_hp)]
	elif tanks + ufos == 0:
		_selection_label.text = "Nothing selected\nYour army: %d tanks, %d UFOs" % [game.count_units(Team.PLAYER, false), game.count_units(Team.PLAYER, true)]
	else:
		_selection_label.text = "Selected\n%d tanks, %d UFOs" % [tanks, ufos]

	var own_switch := sb != null and sb.team == Team.PLAYER and sb.can_switch() and tanks + ufos == 0
	_switch_button.visible = own_switch
	if own_switch:
		_switch_button.text = "Build %s  [X]" % sb.next_output_name()

	if _toast_left > 0.0:
		_toast_left -= delta / maxf(Engine.time_scale, 0.001)
		_toast.modulate.a = clampf(_toast_left, 0.0, 1.0)


## Change what the selected lab or airfield builds.
func switch_selected() -> void:
	var sb := game.selected_building
	if sb != null and sb.team == Team.PLAYER and sb.can_switch():
		sb.switch_output()


## What a building is and who holds it, for anything but your own factories.
func _update_info_panel(b: Building) -> void:
	_info_title.text = b.display_name()
	var side: String = {Team.PLAYER: "Yours", Team.ENEMY: "Enemy", Team.NEUTRAL: "Unoccupied"}[b.team]
	var details := "%s  ·  HP %d / %d" % [side, int(b.hp), int(b.max_hp)]
	if b.kind == "factory":
		details += "  ·  Tier %d" % b.tier
	_info_owner.text = details
	_info_owner.add_theme_color_override("font_color", Color.WHITE if b.team == Team.NEUTRAL else Team.color(b.team).lightened(0.35))
	var how := "" if b.team == Team.PLAYER else "  At 0 HP it goes to whoever dealt the most damage."
	_info_desc.text = String(Defs.BUILDINGS[b.kind].desc) + how


func _update_factory_panel() -> void:
	var f := game.selected_building
	var show := f != null and f.kind == "factory" and f.team == Team.PLAYER
	_factory_panel.visible = show
	_info_panel.visible = f != null and not show and game.selection.is_empty()
	if _info_panel.visible:
		_update_info_panel(f)
	if not show:
		_shown_factory = null
		return
	if f != _shown_factory or f.tier != _shown_tier:
		_shown_factory = f
		_shown_tier = f.tier
		var icon: SheetIcon = _type_icons["now"]
		var sheet := TankView.sheet_name(Team.PLAYER, f.tank_type, f.tier)
		icon.clear()
		icon.add_layer(sheet, sheet + "_hull", "", ICON_FRAME)
		icon.add_layer(sheet, sheet + "_turret", "", ICON_FRAME)
		(_type_buttons["badge"] as Label).text = "T%d" % f.tier
	_factory_title.text = f.display_name()
	var cost := f.upgrade_cost()
	var info := "Next tank in %ds" % int(ceilf(f.production_interval() - f.timer))
	if f.tier >= 2:
		var abs_now: Array[String] = []
		for t in range(2, f.tier + 1):
			abs_now.append(String(Defs.ABILITIES[f.tank_type][t].name))
		info += "  ·  " + ", ".join(abs_now)
	elif f.upgrade_cost() > 0:
		info += "  ·  next: " + String(Defs.ABILITIES[f.tank_type][2].name)
	_factory_info.text = info + "  ·  right-click ground: rally"
	if cost < 0:
		_upgrade_label.text = "max"
		_upgrade_button.disabled = true
		_upgrade_button.tooltip_text = "Top tier"
	else:
		_upgrade_label.text = "%d tech" % cost
		_upgrade_button.disabled = float(game.tech[Team.PLAYER]) < cost
		var ab: Dictionary = Defs.ABILITIES[f.tank_type][f.tier + 1]
		_upgrade_button.tooltip_text = "Upgrade to tier %d for %d tech  [U]\nUnlocks %s: %s" % [f.tier + 1, cost, ab.name, ab.desc]


func toast(text: String, color := Color.WHITE) -> void:
	_toast.text = text
	_toast.add_theme_color_override("font_color", color.lightened(0.3))
	_toast_left = 3.0


func set_hint(text: String) -> void:
	_hint.text = text


func show_end(victory: bool) -> void:
	Sfx.ui("victory" if victory else "defeat")
	if victory:
		Progress.mark_cleared(Game.level_name)
	_end_story.text = String(game.level.get("outro", "")) if victory else ""
	_end_story.visible = _end_story.text != ""
	_end_title.text = "VICTORY" if victory else "DEFEAT"
	_end_title.add_theme_color_override("font_color", Team.color(Team.PLAYER).lightened(0.3) if victory else Team.color(Team.ENEMY).lightened(0.2))
	var goal := game.objective()
	var won_text: Variant = {"capture_hq": "The enemy HQ is yours.", "capture": "The objective is yours.",
		"survive": "You held the line."}.get(String(goal.get("type", "capture_hq")), "Mission accomplished.")
	_end_sub.text = (String(won_text) if victory else "Your HQ has fallen.") + "  Time: %d:%02d" % [int(game.time) / 60, int(game.time) % 60]
	var idx := Game.LEVELS.find(Game.level_name)
	_next_button.visible = victory and idx >= 0 and idx + 1 < Game.LEVELS.size()
	_end_layer.visible = true


## Freezes the game behind a dimmed menu. Esc or P closes it again.
func toggle_pause() -> void:
	_pause_layer.visible = not _pause_layer.visible
	get_tree().paused = _pause_layer.visible


func _build_pause_menu() -> void:
	_pause_layer = PauseLayer.new()
	_pause_layer.hud = self
	_pause_layer.color = Color(0, 0, 0, 0.55)
	_pause_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	_pause_layer.visible = false
	add_child(_pause_layer)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_layer.add_child(center)
	var p := _panel()
	center.add_child(p)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	p.add_child(box)
	var title := _label("PAUSED", 44, Color.WHITE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	box.add_child(_label(String(game.level.get("objective", "")), 16, Color(0.8, 0.85, 0.9)))
	var entries := [
		["Resume", toggle_pause],
		["Restart mission", func() -> void:
			get_tree().paused = false
			get_tree().reload_current_scene()],
		["Mission select", func() -> void:
			get_tree().paused = false
			get_tree().change_scene_to_file("res://scenes/menu.tscn")],
		["Quit to desktop", func() -> void: get_tree().quit()],
	]
	for e: Array in entries:
		var b := _button(String(e[0]))
		b.pressed.connect(e[1] as Callable)
		box.add_child(b)


class PauseLayer:
	extends ColorRect

	var hud: Hud

	func _unhandled_key_input(event: InputEvent) -> void:
		var k := event as InputEventKey
		if visible and k.pressed and not k.echo and (k.keycode == KEY_ESCAPE or k.keycode == KEY_P):
			get_viewport().set_input_as_handled()
			hud.toggle_pause()


func _build_end_screen() -> void:
	_end_layer = CenterContainer.new()
	_end_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_end_layer.visible = false
	add_child(_end_layer)
	var p := _panel()
	_end_layer.add_child(p)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 14)
	p.add_child(box)
	_end_title = _label("", 64, Color.WHITE)
	_end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_end_title)
	_end_story = _label("", 18, Color(0.86, 0.85, 0.82))
	_end_story.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_end_story.custom_minimum_size = Vector2(640, 0)
	_end_story.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_end_story)
	_end_sub = _label("", 18, Color(0.8, 0.85, 0.9))
	_end_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_end_sub)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	var restart := _button("Restart mission")
	restart.pressed.connect(func() -> void: get_tree().reload_current_scene())
	row.add_child(restart)
	_next_button = _button("Next mission")
	_next_button.pressed.connect(func() -> void:
		var idx := Game.LEVELS.find(Game.level_name)
		Menu.open_briefing = Game.LEVELS[idx + 1]
		get_tree().change_scene_to_file("res://scenes/menu.tscn"))
	row.add_child(_next_button)
	var menu := _button("Mission select")
	menu.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://scenes/menu.tscn"))
	row.add_child(menu)


# --- Widget helpers --------------------------------------------------------

func _panel() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL_BG
	sb.set_corner_radius_all(8)
	sb.border_width_bottom = 2
	sb.border_color = Color(ACCENT, 0.6)
	if game.view.river:
		sb.bg_color = Color("161d1bed")
		sb.set_corner_radius_all(5)
		sb.set_border_width_all(1)
		sb.border_color = Color("af9466")
		sb.shadow_size = 5
		sb.shadow_offset = Vector2(0,2)
		sb.shadow_color = Color(0,0,0,0.44)
	sb.set_content_margin_all(12)
	p.add_theme_stylebox_override("panel", sb)
	return p


func _label(text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	if game.view.river and font_size <= 15:
		l.add_theme_color_override("font_color",color.lerp(Color("fff2d9"),0.17))
	return l


func _spacer(horizontal: bool) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if horizontal:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


## A command button with a sprite icon above its label (the label is stored as meta "label").
func _icon_button(icon: Control, text: String) -> Button:
	var b := _button("")
	b.custom_minimum_size = Vector2(106, 104 if icon != null else 58)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 2)
	b.add_child(box)
	if icon != null:
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		box.add_child(icon)
	var l := _label(text, 12, Color(0.9, 0.9, 0.88))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(l)
	b.set_meta("label", l)
	return b


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(Sfx.ui.bind("click"))
	b.custom_minimum_size = Vector2(140, 58)
	b.add_theme_font_size_override("font_size", 15)
	var states := {
		"normal": Color(0.16, 0.15, 0.13),
		"hover": Color(0.26, 0.23, 0.18),
		"pressed": Color(0.4, 0.3, 0.12),
		"disabled": Color(0.1, 0.1, 0.09),
	}
	for state: String in states:
		var sb := StyleBoxFlat.new()
		sb.bg_color = states[state]
		sb.set_corner_radius_all(6)
		sb.border_width_top = 1
		sb.border_color = Color(ACCENT, 0.35 if state != "disabled" else 0.1)
		if game.view.river:
			sb.set_corner_radius_all(3)
			sb.set_border_width_all(1)
			sb.bg_color = states[state].lerp(Color("23312c"),0.35)
			sb.border_color = Color("b39b6c") if state in ["hover","pressed"] else Color("625a46")
		sb.set_content_margin_all(8)
		b.add_theme_stylebox_override(state, sb)
	b.add_theme_color_override("font_disabled_color", Color(0.45, 0.47, 0.5))
	return b


## Draws health and production bars over entities, plus the drag-selection box.
class BarOverlay:
	extends Control

	var game: Game

	func _process(_delta: float) -> void:
		queue_redraw()

	func _draw() -> void:
		if game == null or game.view == null:
			return
		# Buildings always show their bar; turrets and units only when hurt or selected.
		for b in game.buildings:
			_bar(b, 64.0, 6.0, b.production_progress(), Team.color(b.team))
			_damage_share(b, 64.0)
		for t in game.turrets:
			if t.hp < t.max_hp:
				_bar(t, 30.0, 4.0, -1.0, Team.color(t.team))
			_team_pip(t)
		for u in game.units:
			if u.hp < u.max_hp or u.selected:
				_bar(u, 28.0, 4.0, -1.0, Team.color(u.team))
			_team_pip(u)
		if game.drag_active and game.drag_rect.size.length() > 8.0:
			draw_rect(game.drag_rect, Color(0.4, 1.0, 0.6, 0.12), true)
			draw_rect(game.drag_rect, Color(0.4, 1.0, 0.6, 0.8), false, 1.5)

	## A small marker above a unit, always on: blue diamond for yours, red down-pointing triangle for the
	## enemy, so ownership reads by shape as well as colour.
	func _team_pip(e: Entity) -> void:
		var p := game.view.to_viewport(e.global_position + Vector3.UP * e.bar_height) + Vector2(0.0, -13.0)
		var pts := PackedVector2Array([p + Vector2(0, -9), p + Vector2(9, 0), p + Vector2(0, 9), p + Vector2(-9, 0)])
		if e.team == Team.ENEMY:
			pts = PackedVector2Array([p + Vector2(-10, -7), p + Vector2(10, -7), p + Vector2(0, 9)])
		var edge := pts.duplicate()
		edge.append(pts[0])
		if game.view.river:
			draw_polyline(edge,Color(0.06,0.06,0.05,0.8),4.0,true)
		draw_colored_polygon(pts, Team.color(e.team))
		draw_polyline(edge, Color("f4ebcf") if game.view.river else Color(0.03, 0.03, 0.03, 0.9), 1.5, true)

	## Green while healthy, amber when hurt, red when critical.
	func _hp_color(f: float) -> Color:
		if f > 0.5:
			return Color(0.36, 0.86, 0.36)
		if f > 0.25:
			return Color(0.95, 0.75, 0.2)
		return Color(0.95, 0.28, 0.2)

	## Below a contested building's health bar: who has dealt it how much damage, split by side colour.
	## The bigger share captures it at 0 HP; the tick marks halfway.
	func _damage_share(b: Building, w: float) -> void:
		var total := 0.0
		for t: int in b.damage_by:
			total += float(b.damage_by[t])
		if total <= 0.0 or b.hp >= b.max_hp:
			return
		var p := game.view.to_viewport(b.global_position + Vector3.UP * b.bar_height)
		var rect := Rect2(p + Vector2(-w * 0.5, 6.0), Vector2(w, 3.0))
		draw_rect(rect.grow(1.0), Color(0.05, 0.05, 0.05, 0.75))
		var x := rect.position.x
		for t: int in [Team.PLAYER, Team.ENEMY]:
			var share := float(b.damage_by.get(t, 0.0)) / total
			if share > 0.0:
				draw_rect(Rect2(Vector2(x, rect.position.y), Vector2(w * share, rect.size.y)), Team.color(t))
				x += w * share
		var mid := rect.position.x + w * 0.5
		draw_line(Vector2(mid, rect.position.y - 1.0), Vector2(mid, rect.end.y + 1.0), Color(1, 1, 1, 0.9), 1.0)

	## A slim health bar with a dark frame and a small team-colour tab on its left; production progress,
	## if any, runs as a thin pale line along its bottom edge.
	func _bar(e: Entity, w: float, h: float, progress: float, team_color: Color) -> void:
		var p := game.view.to_viewport(e.global_position + Vector3.UP * e.bar_height)
		var rect := Rect2(p - Vector2(w * 0.5, h * 0.5), Vector2(w, h))
		if game.view.river:
			draw_rect(rect.grow(2.0),Color("151913ef"))
			draw_rect(Rect2(rect.position-Vector2(8,2),Vector2(7,h+4)),Color("151913ef"))
			draw_rect(Rect2(rect.position-Vector2(7,1),Vector2(5,h+2)),team_color)
		else:
			draw_rect(rect.grow(2.0), team_color)
		draw_rect(rect, Color(0.05, 0.05, 0.05, 0.9))
		var f := clampf(e.hp / e.max_hp, 0.0, 1.0)
		var fill := _hp_color(f)
		if game.view.river:
			fill = fill.lerp(Color("dcc78e"),0.23)
		draw_rect(Rect2(rect.position, Vector2(w * f, h)), fill)
		# Subtle segment ticks every quarter, so health reads at a glance.
		for q in [0.25, 0.5, 0.75]:
			var x: float = rect.position.x + w * q
			draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), Color(0, 0, 0, 0.35), 1.0)
		if progress >= 0.0:
			draw_rect(Rect2(Vector2(rect.position.x, rect.end.y - 1.5), Vector2(w * clampf(progress, 0.0, 1.0), 1.5)),
				Color(0.75, 0.92, 1.0, 0.95))
