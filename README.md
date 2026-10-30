# BlueGame

A modern take on *State of War* (蓝色警戒): a puzzle-like RTS where you capture buildings,
spend gold on turrets, and redirect auto-produced armies instead of building bases.

- Engine: Godot 4.7+, GDScript; art pre-rendered in Blender 5.2
- Design notes: [docs/gameplay-research.md](docs/gameplay-research.md)

![Battle overview](docs/screenshots/overview.png)

## Running

Open the folder in Godot 4.7+ (Project Manager → Import → select `project.godot`) and press F5.

## How to play

- **Goal:** capture the enemy HQ (red, east). You lose if yours is captured.
- **Capturing:** buildings are never destroyed. When one hits 0 HP it goes to whichever side dealt it the most
  damage since it last changed hands (not whoever landed the final hit), and restarts at 40% HP.
- **Buildings:** HQ spawns UFOs · Tank Factory spawns tanks · Gold Mine earns gold · Radar earns fighter strikes ·
  Tech Center earns tech points.
- **Factories:** each factory builds one tank type, shown on the sign by its door (the starting factories build
  Battle Tanks; capture the neutral ones for the others). Click one of yours to upgrade it, and right-click the ground
  to set its rally point (集结点), where new tanks gather.
  - Tank types: **Battle** (cannon, armour penetration), **Flame** (short-range cone that ignores armour, great
    against turrets and buildings), **Siege** (long-range lobbed shells with splash; has a minimum range and must
    stop to fire), **Flak** (rapid-fire anti-air that also chips at ground targets).
  - Tiers 1–3: spend tech points to upgrade a factory; higher tiers build tougher, harder-hitting tanks.
    A captured factory drops back to tier 1.
- **Turrets** go on any open cell touching one of your buildings or turrets, so you can chain them outward.
  Gun and Cannon hit ground only, AA hits air only. A cell with a parked tank can't be built on.
- **Tank combat:** turrets must traverse onto a target before firing; shells fly and can miss
  (worse at range and on the move); hits roll penetration against front / side / rear armour, so flanking pays off.
  Below 30% HP a tank's engine is damaged (slow, smoking); destroyed tanks leave burning wrecks.
- **UFOs:** each HQ has exactly one. A new one is built only after it dies, and it is destroyed if its HQ is captured.
  UFOs fly over everything, hit tanks, turrets and buildings from above (AA first), and repair over their HQ.
  Yours only moves when you order it; right-click an enemy to attack it.

| Input | Action |
|---|---|
| WASD / arrows / screen edge / middle-drag | Pan |
| Mouse wheel | Zoom |
| Left-click / drag | Select units (Shift adds) |
| Right-click | Move, or attack what's under the cursor |
| Q | Select all tanks |
| E | Select your UFO |
| Click a factory, then U | Upgrade it (tech points) |
| Click a factory, then right-click | Set its rally point |
| 1 / 2 / 3 | Place Gun / AA / Cannon turret |
| F | Fighter strike (from radar) |
| Esc | Cancel / deselect |

## Layout

| Folder | Contents |
|---|---|
| `scenes/` | `main.tscn` entry point |
| `scripts/` | GDScript: `game.gd` (mission root), `commander_ai.gd`, entities, HUD; `view/` draws them in 2D |
| `levels/` | Mission files (JSON: ASCII map + building list) |
| `shaders/` | Full-screen colour grade |
| `tests/` | Headless smoke test |
| `assets/` | CC0 Poly Haven textures, models and HDRI sky — see [assets/CREDITS.md](assets/CREDITS.md) |

Balance numbers all live in [scripts/defs.gd](scripts/defs.gd).

## Graphics

Art direction: late-90s pre-rendered isometric RTS (in the spirit of *D.O.R.F.* and the Tiberian Sun era) set in a
polluted rust-belt wasteland — washed-out colour, film grain, and dynamic lights from explosions, muzzle flashes and fires.

Everything is modelled and rendered in Blender, then drawn in Godot as 2D sprites:

- **Projection** ([scripts/view/iso.gd](scripts/view/iso.gd), [tools/blender/render_setup.py](tools/blender/render_setup.py)):
  orthographic camera from the south-east, 30° above the ground; sprites are rendered at 64 px/m and drawn at 48 px/m.
- **Lighting**: every sheet has a matching screen-space normal sheet (`*_n.png`), so `PointLight2D`s light the
  pre-rendered art. A `CanvasModulate` sets the ambient level and [shaders/grit_grade.gdshader](shaders/grit_grade.gdshader)
  grades the frame (desaturation, split toning, grain, vignette).
- **View layer** ([scripts/view/](scripts/view/)): game logic still runs on invisible Node3D entities in world metres;
  `WorldView` draws the map, and `TankView` / `TurretView` / `BuildingView` / `UfoView` mirror each entity.
  [scripts/fx.gd](scripts/fx.gd) has the 2D effects: explosion flipbook, smoke, fire, dust, tracers, scorch marks, lights.

### Blender assets

Scripts in [tools/blender/](tools/blender/) (Blender 5.2, background mode: `blender -b --python <script> -- <args>`):

| Script | Output |
|---|---|
| `level_map.py <level.json> <out.png>` | Whole-map render from the ASCII level (ground, river, bridges, rock outcrops, junk) + normals + origin json |
| `tank_scrapper.py`, `tank_warden.py` | Player salvage tank and enemy six-wheeled armoured car (`assets/blender/*.glb`) |
| `sprites.py <model.glb> <out_dir> <name> <paint>` | 32-direction hull + turret sheets for a tank model |
| `buildings.py <out_dir>` | HQ, factory, gold mine, radar — neutral/player/enemy variants, animated where they move |
| `turrets.py`, `ufo.py`, `fighter.py` | Gun / AA / cannon turrets (base + 32-direction head), UFO spin, strike jet (shared renderer: `unit_sheets.py`) |
| `explosion.py` | Mantaflow fire/smoke simulation rendered to an 8×8 flipbook |
| `terrain_patch.py` | Small terrain test patch |

Each sheet has a `<name>.json` with its frame grid and the anchor pixel where the model origin lands
(read by [scripts/view/sheet.gd](scripts/view/sheet.gd)). Textures and props used in the renders are CC0 Poly Haven
scans in `assets/textures` and `assets/models`.

## Testing without playing

Run both sides as AI at 3× speed and print a status report every 30 game-seconds:

```
Godot_v4.7.2-stable_win64_console.exe --headless --path . -- --autoplay
```

Rules smoke test (turret placement, UFO cap, UFO attack orders):

```
Godot_v4.7.2-stable_win64_console.exe --headless --path . -s res://tests/smoke_test.gd
```

Weapon effects against their sprites (needs a window): lines up every tank type and tier, or the turrets,
marks each muzzle, fires everything and saves screenshots; `--duel=<type>[:tier]` films one live fight instead.

```
Godot.exe --path . -s res://tools/weapon_review.gd -- --out=DIR [--side=player|enemy|turrets] [--duel=siege:2]
```

Other options after `--`: `--quit-at=SECONDS`, `--shot=PATH --shot-at=SECONDS` (save a screenshot; needs a window, so drop `--headless`),
`--zoom=N --look=X,Z` (camera framing for screenshots; zoom 1 draws sprites as rendered).
