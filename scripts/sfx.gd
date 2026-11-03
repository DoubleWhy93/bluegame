class_name Sfx
extends RefCounted
## Sound playback. World sounds come from a pool of 2D players, so they pan and fade with the camera; a
## sound already playing often enough is skipped, so a big battle doesn't turn into noise. The pool hangs
## off the scene root and outlives scene changes. Files come from tools/import_sounds.py and make_sounds.py.

const DIR := "res://assets/audio/"
const VOICES := 24
## Screen pixels at which a world sound has faded out (about 55 m at the default zoom).
const REACH := 2600.0
## Seconds before the same sound may start again. Default 0.05.
const GAPS := {"mg": 0.12, "flak": 0.1, "flame": 0.25, "zap": 0.14, "hit": 0.08, "explosion_s": 0.09, "explosion_m": 0.12, "explosion_l": 0.15}
## Mix level (dB) of each sound.
const LEVELS := {"mg": -9.0, "flak": -9.0, "flame": -7.0, "zap": -8.0, "gun": -6.0, "cannon": -3.0, "hit": -11.0, "ricochet": -14.0,
	"explosion_s": -3.0, "explosion_m": -3.0, "jet": -4.0, "bomber": -3.0, "rotor": -7.0,
	"click": -13.0, "ack": -14.0, "ack_attack": -14.0, "denied": -10.0, "build": -7.0,
	"capture": -7.0, "alert": -7.0, "victory": -4.0, "defeat": -4.0, "wind": -18.0}

const PITCH_SPREAD := {"bomber": 0.0, "jet": 0.0, "rotor": 0.0, "explosion_s": 0.14, "explosion_m": 0.14, "explosion_l": 0.12}

static var _root: Node
static var _world: Array[AudioStreamPlayer2D] = []
static var _ui: AudioStreamPlayer
static var _ambient: AudioStreamPlayer
static var _streams := {}
static var _last := {}


static func _ready_pool() -> bool:
	if is_instance_valid(_root):
		return true
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return false
	_root = Node.new()
	_root.name = "Sfx"
	_root.process_mode = Node.PROCESS_MODE_ALWAYS
	tree.root.add_child.call_deferred(_root)
	_world.clear()
	for i in VOICES:
		var p := AudioStreamPlayer2D.new()
		p.max_distance = REACH
		p.attenuation = 1.3
		p.panning_strength = 0.6
		_root.add_child(p)
		_world.append(p)
	_ui = AudioStreamPlayer.new()
	_root.add_child(_ui)
	_ambient = AudioStreamPlayer.new()
	_root.add_child(_ambient)
	apply_volume()
	return true


static func _stream(name: String) -> AudioStream:
	if not _streams.has(name):
		var path := DIR + name + ".wav"
		_streams[name] = load(path) if ResourceLoader.exists(path) else null
	return _streams[name]


## False while `name` played too recently; otherwise notes that it's playing now.
static func _due(name: String) -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_last.get(name, -100.0)) < float(GAPS.get(name, 0.05)):
		return false
	_last[name] = now
	return true


## A sound at a world position. Returns its player, null if it was skipped, for sounds that move or stop.
static func at(name: String, pos: Vector3) -> AudioStreamPlayer2D:
	return at_screen(name, WorldView.to_screen(pos))


## A sound at a position on the 2D world layer.
static func at_screen(name: String, screen: Vector2) -> AudioStreamPlayer2D:
	if not _ready_pool() or not _due(name):
		return null
	var s := _stream(name)
	if s == null:
		return null
	var voice: AudioStreamPlayer2D = null
	for p in _world:
		if not p.playing:
			voice = p
			break
	if voice == null:
		return null
	voice.stream = s
	voice.global_position = screen
	voice.volume_db = float(LEVELS.get(name, 0.0))
	# Aircraft clips are timed to their flight; explosions vary most, so a salvo doesn't repeat itself.
	var spread: float = PITCH_SPREAD.get(name, 0.07)
	voice.pitch_scale = randf_range(1.0 - spread, 1.0 + spread)
	voice.play()
	return voice


## An interface sound: same level everywhere, ignores the camera.
static func ui(name: String) -> void:
	if not _ready_pool() or not _due(name):
		return
	var s := _stream(name)
	if s != null:
		_ui.stream = s
		_ui.volume_db = float(LEVELS.get(name, 0.0))
		_ui.play()


## Starts the wind loop unless it is already running. Restarted when it ends rather than set to loop,
## since the file's start and end are made to meet.
static func ambient() -> void:
	if not _ready_pool() or _ambient.playing:
		return
	var s := _stream("wind")
	if s == null:
		return
	_ambient.stream = s
	_ambient.volume_db = float(LEVELS.wind)
	if not _ambient.finished.is_connected(_ambient.play):
		_ambient.finished.connect(_ambient.play.bind(0.0))
	_ambient.play.call_deferred()


static func apply_volume() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(Progress.volume(), 0.0001)))
