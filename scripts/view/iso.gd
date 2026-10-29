class_name Iso
extends RefCounted
## Projection used by the pre-rendered 2D art (tools/blender/render_setup.py): classic isometric view,
## orthographic camera in the south-east looking north-west, ELEVATION above the ground. Ground
## coordinates are metres, x east and y south; on screen east runs down-right and north up-right.

const ELEVATION := deg_to_rad(30.0)
const SQRT1_2 := 0.70710678
## Screen pixels per metre in game.
const PPM := 48.0
## Pixels per metre the sprites were rendered at; sprites are drawn at PPM / RENDER_PPM.
const RENDER_PPM := 64.0
const SPRITE_SCALE := PPM / RENDER_PPM


static func to_screen(ground: Vector2, height := 0.0) -> Vector2:
	var u := (ground.x - ground.y) * SQRT1_2
	var v := (ground.x + ground.y) * SQRT1_2
	return Vector2(u * PPM, v * PPM * sin(ELEVATION) - height * PPM * cos(ELEVATION))


static func to_ground(screen: Vector2) -> Vector2:
	var u := screen.x / PPM
	var v := screen.y / (PPM * sin(ELEVATION))
	return Vector2(u + v, v - u) * SQRT1_2


## Heading in the sprites' convention: 0 = north, counter-clockwise positive.
static func heading_of(dir: Vector2) -> float:
	return atan2(-dir.x, -dir.y)


static func forward(heading: float) -> Vector2:
	return Vector2(-sin(heading), -cos(heading))


static func frame_of(heading: float, dirs := 32) -> int:
	return posmod(roundi(heading / (TAU / dirs)), dirs)


## Diffuse sheet plus its rendered normal sheet (<name>_n.png), for normal-mapped 2D lighting.
static func lit_texture(path: String) -> CanvasTexture:
	var t := CanvasTexture.new()
	t.diffuse_texture = load(path)
	var n := path.get_basename() + "_n.png"
	if ResourceLoader.exists(n):
		t.normal_texture = load(n)
	return t
