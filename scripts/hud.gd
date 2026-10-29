class_name Hud
extends CanvasLayer
## Screen UI: resources, command bar, hints, toasts, health bars and the end screen.

const PANEL_BG := Color(0.05, 0.08, 0.12, 0.84)
const ACCENT := Color(0.3, 0.65, 1.0)

var game: Game
var _gold_label: Label
var _income_label: Label
var _selection_label: Label
var _hint: Label
var _toast: Label
var _toast_left := 0.0
var _buttons := {}
var _strike_button: Button
var _end_layer: CenterContainer
var _end_title: Label
var _end_sub: Label


func _ready() -> void:
	var vignette := ColorRect.new()
	vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vmat := ShaderMaterial.new()
	vmat.shader = load("res://shaders/vignette.gdshader")
	vignette.material = vmat
	add_child(vignette)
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
	top.add_child(_spacer(true))
	var obj := _panel()
	top.add_child(obj)
	var obj_box := VBoxContainer.new()
	obj.add_child(obj_box)
	obj_box.add_child(_label(String(game.level.get("name", "")).to_upper(), 13, ACCENT))
	obj_box.add_child(_label(String(game.level.get("objective", "")), 17, Color.WHITE))
	top.add_child(_spacer(true))
	var help := _panel()
	top.add_child(help)
	help.add_child(_label("WASD / edges: pan   Wheel: zoom\nDrag: select   Right-click: move / attack\nQ: all tanks   1-3: turrets   F: strike", 13, Color(0.7, 0.75, 0.8)))

	var toast_row := CenterContainer.new()
	toast_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(toast_row)
	_toast = _label("", 22, Color.WHITE)
	_toast.add_theme_constant_override("outline_size", 8)
	_toast.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_toast.modulate.a = 0.0
	toast_row.add_child(_toast)

	column.add_child(_spacer(false))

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
	_selection_label = _label("", 15, Color(0.8, 0.85, 0.9))
	sel.add_child(_selection_label)
	bottom.add_child(_spacer(true))
	var bar := _panel()
	bottom.add_child(bar)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	bar.add_child(buttons)
	var i := 1
	for kind: String in Defs.TURRET_ORDER:
		var def: Dictionary = Defs.TURRETS[kind]
		var b := _button("%s\n$%d   [%d]" % [def.name, def.cost, i])
		b.pressed.connect(game.begin_build.bind(kind))
		buttons.add_child(b)
		_buttons[kind] = b
		i += 1
	_strike_button = _button("")
	_strike_button.pressed.connect(game.begin_strike)
	buttons.add_child(_strike_button)
	bottom.add_child(_spacer(true))
	var balance := Control.new()
	balance.custom_minimum_size = Vector2(220, 0)
	balance.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom.add_child(balance)

	_build_end_screen()


func _process(delta: float) -> void:
	var g := int(game.gold[Team.PLAYER])
	_gold_label.text = "$ %d" % g
	_income_label.text = "+%d / sec from gold mines" % int(game.income(Team.PLAYER))
	for kind: String in _buttons:
		var b: Button = _buttons[kind]
		b.disabled = g < int(Defs.TURRETS[kind].cost)
		b.modulate = Color(0.6, 1.0, 1.0) if game.build_mode == kind else Color.WHITE
	var charges := int(game.strike_charges[Team.PLAYER])
	_strike_button.text = "Fighter Strike\n%d ready   [F]" % charges
	_strike_button.disabled = charges <= 0
	_strike_button.modulate = Color(0.6, 1.0, 1.0) if game.strike_mode else Color.WHITE

	var tanks := 0
	var ufos := 0
	for u in game.selection:
		if u.is_air:
			ufos += 1
		else:
			tanks += 1
	if tanks + ufos == 0:
		_selection_label.text = "Nothing selected\nYour army: %d tanks, %d UFOs" % [game.count_units(Team.PLAYER, false), game.count_units(Team.PLAYER, true)]
	else:
		_selection_label.text = "Selected\n%d tanks, %d UFOs" % [tanks, ufos]

	if _toast_left > 0.0:
		_toast_left -= delta / maxf(Engine.time_scale, 0.001)
		_toast.modulate.a = clampf(_toast_left, 0.0, 1.0)


func toast(text: String, color := Color.WHITE) -> void:
	_toast.text = text
	_toast.add_theme_color_override("font_color", color.lightened(0.3))
	_toast_left = 3.0


func set_hint(text: String) -> void:
	_hint.text = text


func show_end(victory: bool) -> void:
	_end_title.text = "VICTORY" if victory else "DEFEAT"
	_end_title.add_theme_color_override("font_color", Team.color(Team.PLAYER).lightened(0.3) if victory else Team.color(Team.ENEMY).lightened(0.2))
	_end_sub.text = ("The enemy HQ is yours." if victory else "Your HQ has fallen.") + "  Time: %d:%02d" % [int(game.time) / 60, int(game.time) % 60]
	_end_layer.visible = true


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
	_end_sub = _label("", 18, Color(0.8, 0.85, 0.9))
	_end_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_end_sub)
	var restart := _button("Restart mission")
	restart.pressed.connect(func() -> void: get_tree().reload_current_scene())
	box.add_child(restart)


# --- Widget helpers --------------------------------------------------------

func _panel() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL_BG
	sb.set_corner_radius_all(8)
	sb.border_width_bottom = 2
	sb.border_color = Color(ACCENT, 0.6)
	sb.set_content_margin_all(12)
	p.add_theme_stylebox_override("panel", sb)
	return p


func _label(text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l


func _spacer(horizontal: bool) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if horizontal:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(140, 58)
	b.add_theme_font_size_override("font_size", 15)
	var states := {
		"normal": Color(0.12, 0.18, 0.26),
		"hover": Color(0.17, 0.27, 0.4),
		"pressed": Color(0.1, 0.35, 0.55),
		"disabled": Color(0.1, 0.11, 0.13),
	}
	for state: String in states:
		var sb := StyleBoxFlat.new()
		sb.bg_color = states[state]
		sb.set_corner_radius_all(6)
		sb.border_width_top = 1
		sb.border_color = Color(ACCENT, 0.35 if state != "disabled" else 0.1)
		sb.set_content_margin_all(8)
		b.add_theme_stylebox_override(state, sb)
	b.add_theme_color_override("font_disabled_color", Color(0.45, 0.47, 0.5))
	return b


## Draws health and production bars over 3D entities, plus the drag-selection box.
class BarOverlay:
	extends Control

	var game: Game

	func _process(_delta: float) -> void:
		queue_redraw()

	func _draw() -> void:
		if game == null or game.camera_rig == null:
			return
		var cam := game.camera_rig.camera
		for b in game.buildings:
			_bar(cam, b, 70.0, 7.0, Team.color(b.team), b.production_progress())
		for t in game.turrets:
			if t.hp < t.max_hp:
				_bar(cam, t, 32.0, 4.0, _hp_color(t), -1.0)
		for u in game.units:
			if u.hp < u.max_hp or u.selected:
				_bar(cam, u, 30.0, 4.0, _hp_color(u), -1.0)
		if game.drag_active and game.drag_rect.size.length() > 8.0:
			draw_rect(game.drag_rect, Color(0.4, 1.0, 0.6, 0.12), true)
			draw_rect(game.drag_rect, Color(0.4, 1.0, 0.6, 0.8), false, 1.5)

	func _hp_color(e: Entity) -> Color:
		return Color(1.0, 0.25, 0.2).lerp(Color(0.35, 1.0, 0.4), clampf(e.hp / e.max_hp, 0.0, 1.0))

	func _bar(cam: Camera3D, e: Entity, w: float, h: float, color: Color, progress: float) -> void:
		var p3 := e.global_position + Vector3.UP * e.bar_height
		if cam.is_position_behind(p3):
			return
		var p := cam.unproject_position(p3)
		var rect := Rect2(p - Vector2(w * 0.5, h * 0.5), Vector2(w, h))
		draw_rect(rect.grow(1.5), Color(0, 0, 0, 0.7))
		var f := clampf(e.hp / e.max_hp, 0.0, 1.0)
		draw_rect(Rect2(rect.position, Vector2(w * f, h)), color)
		if progress >= 0.0:
			var pr := Rect2(rect.position + Vector2(0, h + 3.0), Vector2(w, 3.0))
			draw_rect(pr.grow(1.0), Color(0, 0, 0, 0.6))
			draw_rect(Rect2(pr.position, Vector2(w * clampf(progress, 0.0, 1.0), 3.0)), Color(1.0, 0.9, 0.5, 0.9))
