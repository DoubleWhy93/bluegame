class_name Defs
extends RefCounted
## Tuning values for the whole game. Edit here to rebalance.

const TILE := 2.0

const BUILDINGS := {
	"hq": {"name": "Headquarters", "size": Vector2i(3, 3), "hp": 3200.0, "height": 3.6},
	"factory": {"name": "Tank Factory", "size": Vector2i(3, 3), "hp": 1800.0, "height": 2.8},
	"mine": {"name": "Gold Mine", "size": Vector2i(2, 2), "hp": 1200.0, "height": 2.8},
	"radar": {"name": "Radar", "size": Vector2i(2, 2), "hp": 1200.0, "height": 2.8},
}

const HQ_UFO_INTERVAL := 22.0
## Each HQ owns one UFO. A new one is only built after it dies.
const HQ_UFO_CAP := 1
const FACTORY_TANK_INTERVAL := 11.0
const MINE_INCOME := 6.0
const RADAR_INTERVAL := 35.0
const RADAR_MAX_CHARGES := 3
## Fraction of max HP a building keeps right after it changes hands.
const CAPTURE_HP_FRACTION := 0.4

## Stronger turrets cost more. Gun/cannon only hit ground units, AA only hits air.
const TURRETS := {
	"gun": {"name": "Gun Turret", "cost": 150, "hp": 380.0, "range": 10.0, "damage": 24.0, "cooldown": 1.4, "pen": 70.0, "air": false, "ground": true},
	"aa": {"name": "AA Turret", "cost": 200, "hp": 320.0, "range": 13.0, "damage": 26.0, "cooldown": 0.55, "pen": 0.0, "air": true, "ground": false},
	"cannon": {"name": "Cannon", "cost": 400, "hp": 650.0, "range": 14.0, "damage": 75.0, "cooldown": 3.2, "pen": 170.0, "air": false, "ground": true},
}
const TURRET_ORDER := ["gun", "aa", "cannon"]

## Tank combat. Penetration is rolled against the armour of the side that was hit (pen / armour = chance).
const TANK := {
	"hp": 240.0, "speed": 3.6, "range": 11.0, "damage": 42.0, "cooldown": 3.0, "pen": 100.0,
	"armor_front": 120.0, "armor_side": 65.0, "armor_rear": 40.0, "turret_speed": 70.0,
}
## Chance to hit: from `near` at point blank to `far` at max range, reduced when either side is moving.
const ACCURACY := {"near": 0.92, "far": 0.6, "moving_shooter": 0.65, "moving_target": 0.85}
const SHELL_SPEED := 45.0
## Fraction of damage a shell still does when it bounces off.
const DEFLECT_DAMAGE := 0.1
## Below this HP fraction a tank's engine is damaged: it slows down and smokes.
const ENGINE_DAMAGE_HP := 0.3
const UFO := {"hp": 260.0, "speed": 5.5, "range": 3.5, "damage": 32.0, "cooldown": 1.1, "altitude": 5.0}

const STRIKE := {"radius": 3.5, "damage": 140.0, "delay": 1.4}

## How much a UFO wants to hit each building type (higher = more attractive).
const UFO_VALUE := {"hq": 12.0, "mine": 24.0, "factory": 20.0, "radar": 16.0}


static func cell_to_world(cell: Vector2i) -> Vector3:
	return Vector3((cell.x + 0.5) * TILE, 0.0, (cell.y + 0.5) * TILE)


static func world_to_cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / TILE), floori(p.z / TILE))
