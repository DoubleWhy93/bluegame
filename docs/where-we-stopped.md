# Where we stopped (3 Nov 2026)

All eight maps are re-rendered and imported. Nothing since commit 81d9e46 is committed:
the mission redesign, the CC0 sounds and the earlier fixes are all uncommitted on `bigger-maps-and-new-units`.

## Done

- All eight maps redesigned in `tools/make_levels.py`, with different start positions and terrain.
- Enemy doctrines (`scripts/commander_ai.gd`) and timed or capture-triggered reinforcements (`scripts/game.gd`).
- Fixed: factories in a level file were reset to tier 1 at mission start, so level tiers never applied.
- `tests/mission_test.gd` and `tests/smoke_test.gd` pass. The README mission table is updated.
- Clicking any building, including enemy and unoccupied ones, shows an info panel.
- Buildings were remodelled in `tools/blender/buildings.py` so they read apart from afar by shape and colour. Decision:
  no map icons or in-game tints, the difference must be in the models.
- New unit: the Arc Tank, with its own factory model. It first appears in Last Stand, and the Directorate has it in The Gauntlet.
- Story reviewed for all eight missions. Crossfire's layout was fixed so each side holds two opposite corners.
- `tests/smoke_test.gd` has one intermittent check, "gun turrets attack enemy turrets in range".
- Decision: no "capture it, then keep it for N minutes" missions. That goal type was removed.

## Map art

All eight maps are rendered at 24 px/m and match their levels. Maps 5 to 8 took about 1.5 to 2 hours each, two at a
time. Buildings sit correctly on the terrain in every mission, and the title screen (map 8's art) looks right.

## To resume

1. Play the missions and judge difficulty, the sounds and the Arc Tank's balance. So far only AI autoplay has tested
   them, and nobody has listened to the recordings. Last Stand lasted about 5 minutes against an autoplay side that
   doesn't defend, and that was before its waves went from 8 to 10 tanks.
2. Commit once it looks right.
