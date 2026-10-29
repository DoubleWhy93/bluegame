class_name Sheet
extends RefCounted
## Pre-rendered sprite sheets from tools/blender/: a colour sheet per team variant, one shared normal
## sheet, and a <name>.json describing the frame grid and the anchor pixel (where the model origin lands).

const DIR := "res://assets/sprites/"

static var _meta := {}
static var _textures := {}


static func meta(name: String) -> Dictionary:
	if not _meta.has(name):
		var path := DIR + name + ".json"
		_meta[name] = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}
	return _meta[name]


## `variant` picks <name>_<variant>.png ("" for <name>.png); the normal sheet is always <name>_n.png.
static func texture(name: String, variant := "") -> CanvasTexture:
	var key := name + "|" + variant
	if not _textures.has(key):
		var t := CanvasTexture.new()
		t.diffuse_texture = load(DIR + (name + "_" + variant if variant != "" else name) + ".png")
		var n := DIR + name + "_n.png"
		if ResourceLoader.exists(n):
			t.normal_texture = load(n)
		_textures[key] = t
	return _textures[key]


static func team_variant(team: int) -> String:
	match team:
		Team.PLAYER:
			return "player"
		Team.ENEMY:
			return "enemy"
	return "neutral"


## A sprite showing frame 0 of a sheet, positioned so the sheet's anchor sits on the node's origin.
## `frame_key` / `anchor_key` let one json describe several sheets (e.g. a turret's base and head).
static func sprite(name: String, variant := "", frame_key := "frame", anchor_key := "anchor", tex_name := "") -> Sprite2D:
	var m := meta(name)
	var s := Sprite2D.new()
	s.texture = texture(tex_name if tex_name != "" else name, variant)
	s.centered = false
	var frames := int(m.get("frames", 1)) if frame_key == "frame" else 1
	var per_row := int(m.get("per_row", 8))
	s.hframes = mini(frames, per_row)
	s.vframes = ceili(float(frames) / per_row)
	var a: Array = m.get(anchor_key, m.get("anchor", [0, 0]))
	s.offset = -Vector2(float(a[0]), float(a[1]))
	s.scale = Vector2.ONE * Iso.SPRITE_SCALE
	return s


static func set_variant(s: Sprite2D, name: String, variant: String) -> void:
	s.texture = texture(name, variant)
