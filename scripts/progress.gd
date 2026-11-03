class_name Progress
extends RefCounted
## What survives between runs: the missions cleared and the settings, kept in user://progress.cfg.

const PATH := "user://progress.cfg"

static var _cfg: ConfigFile


static func _file() -> ConfigFile:
	if _cfg == null:
		_cfg = ConfigFile.new()
		_cfg.load(PATH)
	return _cfg


static func cleared(level: String) -> bool:
	return bool(_file().get_value("cleared", level, false))


static func mark_cleared(level: String) -> void:
	_file().set_value("cleared", level, true)
	_file().save(PATH)


static func any_cleared() -> bool:
	return _file().has_section("cleared")


## The first mission not yet cleared, or "" once the whole campaign is done.
static func next_level() -> String:
	for level: String in Game.LEVELS:
		if not cleared(level):
			return level
	return ""


static func reset() -> void:
	if _file().has_section("cleared"):
		_file().erase_section("cleared")
		_file().save(PATH)


static func fullscreen() -> bool:
	return bool(_file().get_value("display", "fullscreen", false))


static func set_fullscreen(on: bool) -> void:
	_file().set_value("display", "fullscreen", on)
	_file().save(PATH)
	apply_display()


## Master volume, 0 to 1.
static func volume() -> float:
	return float(_file().get_value("audio", "volume", 1.0))


static func set_volume(v: float) -> void:
	_file().set_value("audio", "volume", v)
	_file().save(PATH)
	Sfx.apply_volume()


static func apply_display() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen() else DisplayServer.WINDOW_MODE_WINDOWED)
