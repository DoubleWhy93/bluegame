# BlueGame

A modern take on *State of War* (蓝色警戒): a puzzle-like RTS where you capture buildings,
spend gold on turrets, and redirect auto-produced armies instead of building bases.

- Engine: Godot 4.7+ (Forward+ renderer), GDScript
- Design notes: [docs/gameplay-research.md](docs/gameplay-research.md)

## Running

Open the folder in Godot 4.7+ (Project Manager → Import → select `project.godot`) and press F5.

## How to play (milestone 1)

- **Goal:** capture the enemy HQ (red, east). You lose if yours is captured.
- **Capturing:** bring a building to 0 HP and it switches to your side.
- **Buildings:** HQ spawns UFOs · Tank Factory spawns tanks · Gold Mine earns gold · Radar earns fighter strikes.
- **Turrets** go on any open cell touching one of your buildings or turrets, so you can chain them outward.
  Gun and Cannon hit ground only, AA hits air only. A cell with a parked tank can't be built on.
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
| 1 / 2 / 3 | Place Gun / AA / Cannon turret |
| F | Fighter strike (from radar) |
| Esc | Cancel / deselect |

## Layout

| Folder | Contents |
|---|---|
| `scenes/` | `main.tscn` entry point |
| `scripts/` | GDScript: `game.gd` (mission root), `commander_ai.gd`, entities, HUD |
| `levels/` | Mission files (JSON: ASCII map + building list) |
| `shaders/` | Ground and water shaders |
| `tests/` | Headless smoke test |
| `assets/` | Models, textures, audio (empty for now — everything is built from primitives) |

Balance numbers all live in [scripts/defs.gd](scripts/defs.gd).

## Testing without playing

Run both sides as AI at 3× speed and print a status report every 30 game-seconds:

```
Godot_v4.7.2-stable_win64_console.exe --headless --path . -- --autoplay
```

Rules smoke test (turret placement, UFO cap, UFO attack orders):

```
Godot_v4.7.2-stable_win64_console.exe --headless --path . -s res://tests/smoke_test.gd
```

Other options after `--`: `--quit-at=SECONDS`, `--shot=PATH --shot-at=SECONDS` (save a screenshot; needs a window, so drop `--headless`).
