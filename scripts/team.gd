class_name Team
extends RefCounted

const NEUTRAL := -1
const PLAYER := 0
const ENEMY := 1


static func color(team: int) -> Color:
	match team:
		PLAYER:
			# Amber, matching the player's hazard-striped vehicles and buildings.
			return Color(1.0, 0.7, 0.2)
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
