class_name SheetIcon
extends Control
## A UI icon drawn straight from the game's sprite sheets: one or more frames stacked on their shared
## anchor point (e.g. a turret base plus its head), scaled to fit the control.

## Each layer: {texture, region (Rect2 in the sheet), anchor (Vector2 inside the frame), used (the
## frame's opaque pixels, relative to the frame)}.
var _layers: Array[Dictionary] = []

## Opaque-pixel rect per texture + frame region, so icons fill their box regardless of sheet margins.
static var _used_cache := {}


static func make(size_px: float) -> SheetIcon:
	var icon := SheetIcon.new()
	icon.custom_minimum_size = Vector2(size_px, size_px)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon


## Adds frame `frame` of sheet `tex_name`[_variant], laid out by <meta_name>.json.
func add_layer(meta_name: String, tex_name: String, variant := "", frame := 0, frame_key := "frame", anchor_key := "anchor") -> SheetIcon:
	var m := Sheet.meta(meta_name)
	if m.is_empty():
		return self
	var size_arr: Array = m.get(frame_key, m.get("frame", [64, 64]))
	var fsize := Vector2(float(size_arr[0]), float(size_arr[1]))
	var per_row := int(m.get("per_row", 8))
	var frames := int(m.get("frames", 1)) if frame_key == "frame" else 1
	var f := clampi(frame, 0, frames - 1)
	var a: Array = m.get(anchor_key, m.get("anchor", [fsize.x / 2, fsize.y / 2]))
	var tex := Sheet.texture(tex_name, variant).diffuse_texture
	if tex == null:
		return self
	var region := Rect2(Vector2(f % per_row, f / per_row) * fsize, fsize)
	_layers.append({
		"texture": tex,
		"region": region,
		"anchor": Vector2(float(a[0]), float(a[1])),
		"used": _used_rect(tex, region),
	})
	queue_redraw()
	return self


func clear() -> void:
	_layers.clear()
	queue_redraw()


func _draw() -> void:
	if _layers.is_empty():
		return
	# Bounds of all layers around the shared anchor, trimmed of the sheets' empty margins.
	var bounds := Rect2()
	for i in _layers.size():
		var l: Dictionary = _layers[i]
		var used: Rect2 = l.used
		var r := Rect2(used.position - (l.anchor as Vector2), used.size)
		bounds = r if i == 0 else bounds.merge(r)
	var k := minf(size.x / bounds.size.x, size.y / bounds.size.y)
	var origin := size * 0.5 - bounds.get_center() * k
	for l: Dictionary in _layers:
		var region: Rect2 = l.region
		var dest := Rect2(origin - (l.anchor as Vector2) * k, region.size * k)
		draw_texture_rect_region(l.texture, dest, region)


static func _used_rect(tex: Texture2D, region: Rect2) -> Rect2:
	var key := "%s|%s" % [tex.resource_path, region]
	if not _used_cache.has(key):
		var used := Rect2(Vector2.ZERO, region.size)
		var img := tex.get_image()
		if img != null:
			if img.is_compressed():
				img.decompress()
			var r := _visible_rect(img.get_region(Rect2i(region)))
			if r.size.x > 0:
				used = Rect2(r)
		_used_cache[key] = used
	return _used_cache[key]


## Bounding box of clearly visible pixels (alpha > 0.25), ignoring faint shadow and denoise fringes.
static func _visible_rect(img: Image) -> Rect2i:
	var w := img.get_width()
	var h := img.get_height()
	var lo := Vector2i(w, h)
	var hi := Vector2i(-1, -1)
	for y in range(0, h, 2):
		for x in range(0, w, 2):
			if img.get_pixel(x, y).a > 0.25:
				lo = Vector2i(mini(lo.x, x), mini(lo.y, y))
				hi = Vector2i(maxi(hi.x, x), maxi(hi.y, y))
	if hi.x < 0:
		return Rect2i()
	return Rect2i(lo, hi - lo + Vector2i(2, 2))
