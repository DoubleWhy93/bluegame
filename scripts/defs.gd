class_name Defs
extends RefCounted
## Tuning values for the whole game. Edit here to rebalance.

const TILE := 2.0
## Overall game pace: movement, rates of fire, production and income are all scaled by this.
const PACE := 0.5

const BUILDINGS := {
	"hq": {"name": "Headquarters", "size": Vector2i(3, 3), "hp": 3200.0, "height": 3.6, "desc": "Command centre. Launches a UFO; lose every HQ and the side is finished."},
	"factory": {"name": "Tank Factory", "size": Vector2i(3, 3), "hp": 1800.0, "height": 2.8, "desc": "Builds one type of tank without stopping. Tech upgrades its tier."},
	"mine": {"name": "Gold Mine", "size": Vector2i(2, 2), "hp": 1200.0, "height": 2.8, "desc": "Earns gold for its owner, which pays for turrets."},
	"radar": {"name": "Radar", "size": Vector2i(2, 2), "hp": 1200.0, "height": 2.8, "desc": "Builds fighter strikes for its owner's reserve."},
	"tech": {"name": "Tech Center", "size": Vector2i(2, 2), "hp": 1200.0, "height": 2.8, "desc": "Earns tech points, which pay for factory upgrades."},
	"lab": {"name": "Super Lab", "size": Vector2i(3, 3), "hp": 2400.0, "height": 3.2, "desc": "Builds walking war machines, the strongest ground units."},
	"power": {"name": "Power Plant", "size": Vector2i(2, 2), "hp": 1400.0, "height": 3.0, "desc": "Speeds up all its owner's production."},
	"airfield": {"name": "Airfield", "size": Vector2i(3, 3), "hp": 1800.0, "height": 2.4, "desc": "Builds aircraft for its owner's reserve."},
}

## Each Power Plant you own speeds up all your production (factories, labs, airfields, radar, UFOs)
## by this much, up to POWER_MAX plants.
const POWER_BOOST := 0.25
const POWER_MAX := 3
## Super Labs slowly build elite units, a cut above fully upgraded tanks; each lab keeps at most
## LAB_CAP of its elites alive at once.
const LAB_CAP := 2

## One-use aircraft. Radar builds fighters; each airfield builds one of PLANES, and can be switched.
## `interval` is the build time, `max` how many of that kind a side can hold in reserve.
const AIRCRAFT := {
	"fighter": {"name": "Fighter Strike", "key": "F", "interval": 35.0 / PACE, "max": 3},
	"bomber": {"name": "Bomber", "key": "B", "interval": 45.0 / PACE, "max": 2,
		"hp": 130.0, "speed": 10.0, "bombs": 7, "spacing": 1.7, "radius": 2.6, "damage": 140.0},
	"gunship": {"name": "Gunship", "key": "G", "interval": 50.0 / PACE, "max": 2,
		"hp": 420.0, "speed": 10.0 * PACE, "loiter": 12.0, "range": 5.5, "damage": 22.0, "cooldown": 0.35 / PACE},
	# Lands tanks anywhere on the map. Can be shot down on the way in, tanks and all.
	"dropship": {"name": "Dropship", "key": "T", "interval": 60.0 / PACE, "max": 1,
		"hp": 520.0, "speed": 9.0 * PACE, "tanks": 3, "tank": "battle", "tier": 2},
	# Small one-way drones that dive on the target one after another. AA cannot stop them.
	"drone": {"name": "Drone Swarm", "key": "R", "interval": 30.0 / PACE, "max": 3,
		"count": 6, "radius": 1.8, "damage": 55.0, "scatter": 3.0},
}
const AIRCRAFT_ORDER := ["fighter", "bomber", "gunship", "dropship", "drone"]
const PLANES := ["bomber", "gunship", "dropship", "drone"]

const HQ_UFO_INTERVAL := 22.0 / PACE
const LAB_INTERVAL := 70.0 / PACE
## Each HQ owns one UFO. A new one is only built after it dies.
const HQ_UFO_CAP := 1
const MINE_INCOME := 6.0 * PACE

## Tech points per second from each Tech Center. Tech points upgrade factories.
const TECH_RATE := 1.0 * PACE
## Tech points to raise a factory from tier N to N + 1 (index N - 1). Capturing a factory resets it to tier 1.
const UPGRADE_COST := [60, 150]
const MAX_TIER := 3
## Owned buildings repair themselves at this fraction of max HP per second, once they haven't been hit
## for REPAIR_DELAY seconds. Neutral buildings don't repair.
const REPAIR_RATE := 0.006 * PACE
const REPAIR_DELAY := 8.0
## Fraction of max HP a building keeps right after it changes hands.
const CAPTURE_HP_FRACTION := 0.4

## Stronger turrets cost more. Gun, cannon, mortar and flame only hit ground units, AA only hits air, the
## missile rack hits both. The mortar can't reach anything inside `min_range`.
const TURRETS := {
	"gun": {"name": "Gun Turret", "cost": 150, "hp": 380.0, "range": 10.0, "damage": 24.0, "cooldown": 1.4 / PACE, "pen": 70.0, "air": false, "ground": true},
	"aa": {"name": "AA Turret", "cost": 200, "hp": 320.0, "range": 13.0, "damage": 26.0, "cooldown": 0.55 / PACE, "pen": 0.0, "air": true, "ground": false},
	"cannon": {"name": "Cannon", "cost": 400, "hp": 650.0, "range": 14.0, "damage": 75.0, "cooldown": 3.2 / PACE, "pen": 170.0, "air": false, "ground": true},
	"mortar": {"name": "Mortar Pit", "cost": 300, "hp": 340.0, "range": 18.0, "min_range": 5.0, "damage": 60.0, "cooldown": 4.0 / PACE, "pen": 0.0, "air": false, "ground": true, "splash": 2.4},
	"flame": {"name": "Flame Bunker", "cost": 250, "hp": 700.0, "range": 5.5, "damage": 8.0, "cooldown": 0.3 / PACE, "pen": 0.0, "air": false, "ground": true, "cone": 38.0},
	"missile": {"name": "Missile Rack", "cost": 500, "hp": 420.0, "range": 15.0, "damage": 60.0, "cooldown": 2.4 / PACE, "pen": 150.0, "air": true, "ground": true},
}
const TURRET_ORDER := ["gun", "aa", "cannon", "mortar", "flame", "missile"]

## Tank types a factory can build. Weapons:
##   shell     - aimed cannon; hits roll penetration against front / side / rear armour
##   flame     - short-range flamethrower; burns everything in a cone, ignores armour
##   artillery - long-range lobbed shell with splash; has a minimum range and must stop to fire
##   flak      - rapid-fire anti-air; also hits ground targets for a fraction of its damage
##   arc       - lightning that ignores armour and jumps from its target to others close by; ground only
## `interval` is the factory's production time for that type. Stats are for tier 1; see TIER.
const TANKS := {
	"battle": {
		"name": "Battle Tank", "weapon": "shell", "interval": 11.0 / PACE,
		"hp": 280.0, "speed": 3.6 * PACE, "range": 11.0, "damage": 42.0, "cooldown": 2.2 / PACE, "pen": 115.0,
		"armor_front": 120.0, "armor_side": 65.0, "armor_rear": 40.0, "turret_speed": 70.0 * PACE,
	},
	"flame": {
		"name": "Flame Tank", "weapon": "flame", "interval": 13.0 / PACE,
		"hp": 250.0, "speed": 3.4 * PACE, "range": 4.5, "damage": 9.5, "cooldown": 0.3 / PACE, "pen": 0.0,
		"armor_front": 100.0, "armor_side": 60.0, "armor_rear": 40.0, "turret_speed": 90.0 * PACE,
		"cone": 32.0,
	},
	"siege": {
		"name": "Siege Tank", "weapon": "artillery", "interval": 16.0 / PACE,
		"hp": 190.0, "speed": 2.6 * PACE, "range": 19.0, "min_range": 5.0, "damage": 85.0, "cooldown": 5.0 / PACE, "pen": 0.0,
		"armor_front": 90.0, "armor_side": 50.0, "armor_rear": 35.0, "turret_speed": 35.0 * PACE,
		"splash": 2.2, "deploy": 1.2 / PACE,
		# Shells are built for buildings and dug-in turrets; against tanks they do this fraction.
		"unit_factor": 0.45,
	},
	"flak": {
		"name": "Flak Tank", "weapon": "flak", "interval": 12.0 / PACE,
		"hp": 200.0, "speed": 3.8 * PACE, "range": 12.0, "damage": 20.0, "cooldown": 0.5 / PACE, "pen": 0.0,
		"armor_front": 90.0, "armor_side": 55.0, "armor_rear": 35.0, "turret_speed": 110.0 * PACE,
		"ground_factor": 0.2,
	},
	"arc": {
		"name": "Arc Tank", "weapon": "arc", "interval": 14.0 / PACE,
		"hp": 220.0, "speed": 3.4 * PACE, "range": 9.0, "damage": 30.0, "cooldown": 1.6 / PACE, "pen": 0.0,
		"armor_front": 95.0, "armor_side": 55.0, "armor_rear": 40.0, "turret_speed": 120.0 * PACE,
		# How many extra enemies each bolt jumps to, how far a jump reaches, and what each jump keeps.
		"jumps": 2, "jump_range": 5.0, "jump_factor": 0.7,
	},
}
const TANK_ORDER := ["battle", "flame", "siege", "flak", "arc"]
## Built by Super Labs only: a walking heavy weapons platform with twin cannons and anti-air missiles.
const ELITE := {
	"name": "Juggernaut", "weapon": "shell", "interval": LAB_INTERVAL,
	"hp": 600.0, "speed": 2.5 * PACE, "range": 13.0, "damage": 80.0, "cooldown": 3.0 / PACE, "pen": 210.0,
	"armor_front": 215.0, "armor_side": 130.0, "armor_rear": 80.0, "turret_speed": 60.0 * PACE,
}
## The Super Lab's other unit: a crawling heavy howitzer. Outranges everything, but slow, and helpless up close.
const BEHEMOTH := {
	"name": "Behemoth", "weapon": "artillery", "interval": LAB_INTERVAL,
	"hp": 520.0, "speed": 2.2 * PACE, "range": 24.0, "min_range": 6.0, "damage": 170.0, "cooldown": 6.0 / PACE, "pen": 0.0,
	"armor_front": 170.0, "armor_side": 110.0, "armor_rear": 70.0, "turret_speed": 30.0 * PACE,
	"splash": 3.2, "deploy": 1.5 / PACE, "unit_factor": 0.7,
}
const LAB_UNITS := ["elite", "behemoth"]
## What each upgrade unlocks, on top of the per-tier stat boosts (TIER). Implemented in tank.gd.
const ABILITIES := {
	"battle": {
		2: {"name": "Twin cannon", "desc": "A second barrel: every shot is a two-shell salvo."},
		3: {"name": "Sabot rounds", "desc": "Much better armour penetration."},
	},
	"flame": {
		2: {"name": "Napalm", "desc": "Leaves burning ground that keeps damaging."},
		3: {"name": "Fuel bomb", "desc": "Longer reach; explodes on death, burning everything nearby."},
	},
	"siege": {
		2: {"name": "Cluster shells", "desc": "Each shell scatters bomblets around the impact."},
		3: {"name": "Rocket barrage", "desc": "Fires a salvo of four rockets."},
	},
	"flak": {
		2: {"name": "Proximity fuze", "desc": "Bursts also hit nearby aircraft; longer range."},
		3: {"name": "SAM battery", "desc": "Adds heavy homing missiles against aircraft."},
	},
	"arc": {
		2: {"name": "Forked lightning", "desc": "Each bolt jumps to two more enemies."},
		3: {"name": "Overload", "desc": "Everything the bolt hits stops firing for a moment."},
	},
}

## Per-tier multipliers (index = tier - 1).
const TIER := {
	"hp": [1.0, 1.4, 1.85],
	"damage": [1.0, 1.3, 1.7],
	"armor": [1.0, 1.2, 1.45],
	"speed": [1.08, 1.0, 0.9],
	"cooldown": [1.0, 0.92, 0.85],
	# Bigger tanks take longer to build.
	"build_time": [1.0, 1.3, 1.6],
}
## Terrain. High ground ('^') is a raised plateau: units up there shoot further and more accurately at
## targets below. Woods ('T', dead thickets) slow tanks and make them harder to hit.
const HIGH_GROUND := 2.4
const HIGH_RANGE_BONUS := 2.5
const HIGH_ACCURACY := 1.2
const WOODS_SPEED := 0.6
const WOODS_COVER := 0.7

## Chance to hit: from `near` at point blank to `far` at max range, reduced when either side is moving.
const ACCURACY := {"near": 0.92, "far": 0.6, "moving_shooter": 0.65, "moving_target": 0.85}
const SHELL_SPEED := 45.0 * 0.75
## Fraction of damage a shell still does when it bounces off.
const DEFLECT_DAMAGE := 0.1
## Below this HP fraction a tank's engine is damaged: it slows down and smokes.
const ENGINE_DAMAGE_HP := 0.3
const UFO := {"hp": 260.0, "speed": 5.5 * PACE, "range": 3.5, "damage": 32.0, "cooldown": 1.1 / PACE, "altitude": 5.0}

const STRIKE := {"radius": 3.5, "damage": 140.0, "delay": 1.4}

## How much a UFO wants to hit each building type (higher = more attractive).
const UFO_VALUE := {"hq": 12.0, "mine": 24.0, "factory": 20.0, "radar": 16.0, "tech": 18.0, "lab": 22.0,
	"power": 20.0, "airfield": 18.0}


## Stats for a tank type at a tier (1-3), with the tier multipliers applied.
## True when a tank of this tier has the ability unlocked at `at_tier` (abilities stack upward).
static func has_ability(tier: int, at_tier: int) -> bool:
	return tier >= at_tier


static func tank_stats(kind: String, tier: int) -> Dictionary:
	if kind == "elite":
		return ELITE.duplicate()
	if kind == "behemoth":
		return BEHEMOTH.duplicate()
	var d: Dictionary = TANKS[kind].duplicate()
	var i := clampi(tier, 1, MAX_TIER) - 1
	d.hp = float(d.hp) * float(TIER.hp[i])
	d.damage = float(d.damage) * float(TIER.damage[i])
	d.speed = float(d.speed) * float(TIER.speed[i])
	d.cooldown = float(d.cooldown) * float(TIER.cooldown[i])
	for k: String in ["armor_front", "armor_side", "armor_rear"]:
		d[k] = float(d[k]) * float(TIER.armor[i])
	return d


static func cell_to_world(cell: Vector2i) -> Vector3:
	return Vector3((cell.x + 0.5) * TILE, 0.0, (cell.y + 0.5) * TILE)


static func world_to_cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / TILE), floori(p.z / TILE))
