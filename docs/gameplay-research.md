# State of War (蓝色警戒) — Gameplay Research

Reference game: *State of War* (Cypron Studios, 2001; CN release 2001-08-08 by 万众科技 as 蓝色警戒),
plus the expansion *Warmonger* (2003). Steam re-release bundles 22 + 16 missions.

Status: **draft**. Items marked ❓ are unconfirmed and need input from someone who played it.

## Core identity — how it differs from C&C-style RTS

- **No free base building.** Maps come with pre-placed buildings. You win by **capturing**
  existing buildings, not by constructing new bases.
- **You don't directly build armies.** Factories produce tanks automatically and continuously;
  the HQ continuously spawns UFOs. The player's job is *spending money on defenses* and
  *directing/redirecting* the flow of units.
- **Money buys turrets.** Gold mines generate gold; gold is spent placing turrets on fixed
  **build points** around buildings.
- **Puzzle-like level design.** Each mission is a fixed layout of buildings, chokepoints and
  enemy turrets. Winning is about finding the right order of captures and turret placements —
  closer to a tower-defense/puzzle hybrid than an APM race.
- Some missions are time-limited.

## Buildings

| Building | Function |
|---|---|
| HQ (总部) | Continuously produces UFOs. Usually the main mission objective. |
| Tank factory (坦克工厂) — light / medium / heavy | Auto-produces tanks of its tier. Can be upgraded. |
| Super factory (超级工厂) | Auto-produces robots — stronger than fully upgraded tanks. Several types. |
| Gold mine (金矿) | Generates gold → spent on turrets. |
| Solar collector (太阳能搜集器) | Generates research points → upgrades tanks. |
| Radar (雷达) | Source of **all** air support. Auto-produces air-support charges over time, like a factory. |
| Wind power plant (风能发电站) | Speeds up production of all factories its owner holds. |

Building footprints are multi-tile (2×3, 3×3, 3×4, 3×5).

## Economy

- **Gold** (from gold mines) → buy turrets.
- **Research points** (from solar collectors) → upgrade tank stats.
- Capturing more mines/collectors = more income; this is the main strategic lever.

## Turrets

- Placed on fixed **build points**: 2 tiles out from each corner of a building's footprint.
- If all build points are blocked (e.g. by parked units), nothing can be built there —
  the AI follows the same rule, and players exploit it.
- Types mentioned: anti-air, Gatling, Ray Storm (2-tile), cluster turret. ❓ full list, costs, stats.
- Turrets above 2×3 buildings take splash damage when that building is attacked.

## Units

- Ground: light / medium / heavy tanks (each with offense & defense stats).
- **Advancer** — a unit that captures enemy buildings.
- **UFOs** — spawn from HQ constantly; a persistent pressure source. ❓ stats, targeting.
- Unit AI: a freshly produced unit walks ~3 tiles from the factory before picking a target.
  Blocking that tile with a turret changes when/where it locks on → players use this to steer
  enemy attack routes.

## Air support (limited charges, not built)

Called in as limited-use charges (cheats grant +1 of each, implying a counter):

- **Troop transport / carryall (运兵飞船)** — airlifts light/medium tanks to a target spot.
  Tank types delivered cycle in a fixed order; sometimes it arrives empty.
- **Fighter strike** — precise, small-area, low-damage strike. Cannot be stopped by AA.
- **Heavy bomber (重型轰炸机)**
- **Chain/chrono bomber (连环轰炸机)** — weak armor, two waves of fire rings.
- **Star bomb (星体炸弹)** — can't be intercepted by AA, but lands randomly.

All aircraft except the star bomb can be shot down by AA. ~8 AA turrets are said to stop bombers,
but splitting the attack (first bomber as decoy, second right after) overwhelms them.

## Capture & enemy AI

- Capturing a factory flips its production to your side.
- The enemy AI also builds turrets on build points and upgrades factories (first heavy/medium
  factory captured gets upgraded first).

## Design decisions for BlueGame (answered 2026-10-16)

1. **Money** comes only from gold-mine ticks.
2. **Player controls tanks directly** (select + move/attack).
3. **UFOs** auto-attack AA and can hit buildings from directly above.
4. **Turrets** are our own design. Rule: stronger = more expensive. Must include an AA turret.
5. **Air-support charges** come from radars.
6. **Win/lose** is per-mission; mission design is the core of the game.
7. **Enemy AI**: must use UFOs intelligently. Its tank control can be simple — tanks spawn and
   auto-path to a target location.

### First map scope (milestone 1)

Small map, few building types: HQ, tank factory, gold mine, radar. Turrets: gun, cannon, AA.
Turrets can be placed on any cell touching a friendly building or turret (chains allowed) — a deliberate
change from the original's fixed build points. Each HQ owns exactly one UFO; it respawns only after it
dies and is destroyed if the HQ is captured. UFOs can attack tanks, turrets and buildings.
Capture by depleting a building's HP. Win by capturing the enemy HQ; lose if yours is captured.

## Sources

- [Wikipedia — State of War](https://en.wikipedia.org/wiki/State_of_War_(video_game))
- [Baidu Baike — 蓝色警戒](https://baike.baidu.com/item/%E8%93%9D%E8%89%B2%E8%AD%A6%E6%88%92/7220481) (via search summary)
- [蓝色警戒网 — 冷门知识](https://www.stateofwar.cn/?post=153)
- [游侠网 — 秘籍](https://gl.ali213.net/wenda/42853.html)
- [Codex Gamicus](https://gamicus.gamepedia.com/File:312df223c7bcc0.jpg)
- [Steam community discussion](https://steamcommunity.com/app/748040/discussions/0/1835685838083341320)
