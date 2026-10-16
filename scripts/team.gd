class_name Team
extends RefCounted

const NEUTRAL := -1
const PLAYER := 0
const ENEMY := 1


static func color(team: int) -> Color:
	match team:
		PLAYER:
			return Color(0.22, 0.56, 1.0)
		ENEMY:
			return Color(1.0, 0.3, 0.22)
	return Color(0.62, 0.62, 0.6)


static func hostile(a: int, b: int) -> bool:
	return a != b


static func from_string(s: String) -> int:
	match s:
		"player":
			return PLAYER
		"enemy":
			return ENEMY
	return NEUTRAL
