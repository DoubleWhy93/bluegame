"""Scrapper: the player's salvage tank, built from whatever the wasteland left lying around.

Run:  blender -b --python tools/blender/tank_scrapper.py -- assets/blender/scrapper.glb [preview.png]

Low, wide tracked hull with a dozer ram blade, twin exhaust stacks, welded patch plates and mismatched
skirts; squat wedge turret with a long gun, rangefinder, spotlight and a slat cage on the bustle.
Parts are Hull / Turret / Barrel / Muzzle with named placeholder materials, like the other tank scripts.
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common as c  # noqa: E402

args = c.script_args()
OUT = args[0] if args else "scrapper.glb"
PREVIEW = args[1] if len(args) > 1 else None
random.seed(11)

c.reset_scene()
PAINT = c.material("Paint", (0.45, 0.43, 0.3), 0.3, 0.6)
PATCH = c.material("Patch", (0.3, 0.3, 0.28), 0.5, 0.5)
RUST = c.material("Rust", (0.4, 0.17, 0.08), 0.4, 0.8)
METAL = c.material("Metal", (0.2, 0.2, 0.2), 0.9, 0.45)
TRACK = c.material("Track", (0.16, 0.15, 0.14), 0.8, 0.7)
RUBBER = c.material("Rubber", (0.05, 0.05, 0.05), 0.0, 0.9)
LIGHT = c.material("Light", (1.0, 0.95, 0.8), 0.0, 0.3, emission=(1.0, 0.95, 0.8))
TEAM = c.material("TeamMark", (0.85, 0.62, 0.12), 0.2, 0.5)
DARK = c.material("InsigniaDark", (0.05, 0.05, 0.05), 0.0, 0.7)
CANVAS = c.material("Canvas", (0.36, 0.34, 0.24), 0.0, 0.95)

hull = []
# Hull: long sloped glacis, flat deck, slightly raked rear.
hull.append(c.profile_x("HullBody", [
    (-0.95, 0.3), (-0.97, 0.6), (-0.88, 0.68), (0.4, 0.68), (0.86, 0.44), (0.9, 0.32), (0.8, 0.22), (-0.86, 0.22),
], 0.94, PAINT, bevel=0.02))
# Sponsons over the tracks.
for side in (-1, 1):
    hull.append(c.box(f"Sponson{side}", (0.32, 1.5, 0.12), (0.62 * side, -0.12, 0.62), PAINT, bevel=0.012))
    hull.append(c.box(f"Fender{side}", (0.34, 0.34, 0.02), (0.62 * side, 0.74, 0.5), PAINT, bevel=0.004,
                      rot=(-28, 0, 0)))

# Tracks with five big road wheels a side and a few return rollers.
for side in (-1, 1):
    x = 0.6 * side
    hull.append(c.stadium_x(f"Track{side}", 1.96, 0.17, 0.3, (x, -0.02, 0.17), TRACK))
    for i in range(28):
        hull.append(c.box(f"Cleat{side}{i}", (0.32, 0.026, 0.022), (x, -0.84 + i * 0.062, 0.345), TRACK, bevel=0.0))
    for i in range(5):
        y = -0.66 + i * 0.32
        hull.append(c.cylinder(f"Wheel{side}{i}", 0.13, 0.08, (x + 0.11 * side, y, 0.15), RUBBER, axis="X", segments=18))
        hull.append(c.cylinder(f"Hub{side}{i}", 0.06, 0.09, (x + 0.11 * side, y, 0.15), METAL, axis="X", segments=10))
    hull.append(c.cylinder(f"Sprocket{side}", 0.13, 0.09, (x + 0.1 * side, -0.88, 0.2), METAL, axis="X", segments=14))

# Mismatched skirts: rusty plates on the left, one missing on the right.
for side, plates in ((-1, (0, 1, 2, 3)), (1, (0, 2, 3))):
    for i in plates:
        y = -0.66 + i * 0.4
        mat = RUST if (side, i) in ((-1, 1), (1, 3)) else PAINT
        hull.append(c.box(f"Skirt{side}{i}", (0.025, 0.38, 0.2), (0.79 * side, y, 0.46), mat, bevel=0.004,
                          rot=(random.uniform(-3, 3), 0, 0)))

# Dozer ram blade on push arms, with hazard stripes along its face.
hull.append(c.box("Blade", (1.5, 0.07, 0.3), (0, 1.02, 0.26), METAL, bevel=0.015))
hull.append(c.box("BladeLip", (1.5, 0.1, 0.04), (0, 1.05, 0.12), METAL, bevel=0.008))
for side in (-1, 1):
    hull.append(c.box(f"PushArm{side}", (0.06, 0.4, 0.06), (0.5 * side, 0.82, 0.3), METAL, bevel=0.008,
                      rot=(-18, 0, 0)))
for i in range(9):
    mat = TEAM if i % 2 == 0 else DARK
    hull.append(c.box(f"Hazard{i}", (0.13, 0.012, 0.36), (-0.64 + i * 0.16, 1.06, 0.27), mat, bevel=0.0,
                      rot=(0, 40, 0)))
# Trim the stripes to the blade height with a frame top and bottom.
hull.append(c.box("BladeTop", (1.52, 0.03, 0.04), (0, 1.07, 0.42), METAL, bevel=0.004))
hull.append(c.box("BladeBottom", (1.52, 0.03, 0.04), (0, 1.07, 0.12), METAL, bevel=0.004))
for side in (-1, 1):
    hull.append(c.box(f"BladeEnd{side}", (0.07, 0.05, 0.34), (0.76 * side, 1.06, 0.27), METAL, bevel=0.004))

# Welded patch plates and a spare run of track on the glacis.
for name, size, loc, rot in (("PatchA", (0.3, 0.02, 0.18), (0.22, 0.62, 0.55), (-62, 0, 8)),
                             ("PatchB", (0.22, 0.02, 0.14), (-0.28, 0.7, 0.5), (-62, 0, -5)),
                             ("PatchC", (0.02, 0.3, 0.14), (0.475, -0.4, 0.42), None),
                             ("PatchD", (0.02, 0.22, 0.12), (-0.475, 0.2, 0.38), None)):
    hull.append(c.box(name, size, loc, PATCH, bevel=0.003, rot=rot))
for i in range(4):
    hull.append(c.box(f"SpareTrack{i}", (0.3, 0.06, 0.02), (0, 0.5 + i * 0.065, 0.66 - i * 0.034), TRACK, bevel=0.003,
                      rot=(-28, 0, 0)))

# Engine deck: grille, hatches, twin exhaust stacks belching up from the rear corners.
for i in range(5):
    hull.append(c.box(f"Grille{i}", (0.5, 0.035, 0.02), (0, -0.48 - i * 0.07, 0.69), METAL, bevel=0.003))
hull.append(c.box("DeckHatch", (0.32, 0.26, 0.025), (-0.1, -0.08, 0.69), PATCH, bevel=0.005))
for side in (-1, 1):
    hull.append(c.cylinder(f"Stack{side}", 0.05, 0.5, (0.36 * side, -0.86, 0.9), RUST, segments=12))
    hull.append(c.cylinder(f"StackCap{side}", 0.065, 0.05, (0.36 * side, -0.86, 1.16), METAL, segments=12))
    hull.append(c.box(f"StackBrace{side}", (0.04, 0.12, 0.03), (0.36 * side, -0.8, 0.8), METAL, bevel=0.003))
    hull.append(c.cylinder(f"Headlight{side}", 0.035, 0.05, (0.62 * side, 0.6, 0.72), LIGHT, axis="Y", segments=12))
    hull.append(c.box(f"LightCage{side}", (0.1, 0.02, 0.1), (0.62 * side, 0.65, 0.72), METAL, bevel=0.002))
# Rear: spare road wheel, jerrycans, rolled tarp.
hull.append(c.cylinder("SpareWheel", 0.13, 0.07, (0.0, -0.98, 0.45), RUBBER, axis="Y", segments=18))
hull.append(c.cylinder("SpareHub", 0.06, 0.08, (0.0, -0.99, 0.45), METAL, axis="Y", segments=10))
for side in (-1, 1):
    hull.append(c.box(f"Jerry{side}", (0.12, 0.06, 0.16), (0.3 * side, -0.99, 0.42), RUST if side < 0 else PAINT,
                      bevel=0.01))
hull.append(c.cylinder("Tarp", 0.07, 0.6, (0.0, -0.66, 0.76), CANVAS, axis="X", segments=12))
hull.append(c.box("TeamPanel", (0.26, 0.2, 0.006), (0.18, 0.18, 0.684), TEAM, bevel=0.0))
hull_ob = c.join(hull, "Hull")

TURRET_POS = (0.0, 0.02, 0.68)
tur = []
tur.append(c.poly_z("TurretBody", [
    (-0.36, -0.4), (0.36, -0.4), (0.44, 0.02), (0.22, 0.4), (-0.22, 0.4), (-0.44, 0.02),
], 0.0, 0.24, PAINT, top_scale=0.84, bevel=0.014))
tur.append(c.box("Mantlet", (0.32, 0.12, 0.17), (0, 0.43, 0.12), PAINT, bevel=0.02))
tur.append(c.box("TurretPatch", (0.2, 0.16, 0.012), (0.12, -0.1, 0.245), PATCH, bevel=0.002))
tur.append(c.cylinder("Cupola", 0.11, 0.1, (-0.16, -0.16, 0.28), PAINT, segments=16))
tur.append(c.cylinder("CupolaLid", 0.1, 0.025, (-0.16, -0.2, 0.345), METAL, segments=16, rot=(-25, 0, 0)))
# Rangefinder bar across the turret roof.
tur.append(c.box("Rangefinder", (0.72, 0.07, 0.07), (0, 0.12, 0.27), METAL, bevel=0.01))
for side in (-1, 1):
    tur.append(c.cylinder(f"RFEnd{side}", 0.045, 0.06, (0.37 * side, 0.12, 0.27), METAL, axis="X", segments=12))
# Spotlight on the right.
tur.append(c.cylinder("SpotBody", 0.07, 0.12, (0.2, -0.05, 0.33), METAL, axis="Y", segments=14))
tur.append(c.cylinder("SpotLens", 0.06, 0.02, (0.2, 0.02, 0.33), LIGHT, axis="Y", segments=14))
# Slat cage round the bustle.
for i in range(9):
    x = -0.4 + i * 0.1
    tur.append(c.box(f"Slat{i}", (0.02, 0.02, 0.26), (x, -0.56, 0.12), METAL, bevel=0.0))
for z in (0.0, 0.24):
    tur.append(c.box(f"SlatRail{z}", (0.84, 0.02, 0.02), (0, -0.56, z), METAL, bevel=0.0))
    for side in (-1, 1):
        tur.append(c.box(f"SlatSide{side}{z}", (0.02, 0.2, 0.02), (0.42 * side, -0.47, z), METAL, bevel=0.0))
tur.append(c.box("Antenna", (0.012, 0.012, 0.8), (-0.32, -0.42, 0.5), METAL, bevel=0.0))
tur.append(c.box("Pennant", (0.004, 0.14, 0.08), (-0.32, -0.49, 0.86), TEAM, bevel=0.0))
for side in (-1, 1):
    tur.append(c.box(f"TurretBand{side}", (0.022, 0.24, 0.06), (0.405 * side, 0.02, 0.12), TEAM, bevel=0.0,
                     rot=(0, 0, 0)))
turret_ob = c.join(tur, "Turret")
turret_ob.location = TURRET_POS

barrel = [
    c.cylinder("Tube", 0.036, 1.3, (0, 0.65, 0), METAL, axis="Y", segments=16, radius_top=0.032),
    c.cylinder("Sleeve", 0.055, 0.22, (0, 0.1, 0), METAL, axis="Y", segments=16),
    c.cylinder("Evacuator", 0.05, 0.18, (0, 0.6, 0), METAL, axis="Y", segments=16),
    c.box("MuzzleBrake", (0.12, 0.13, 0.07), (0, 1.32, 0), METAL, bevel=0.012),
]
barrel_ob = c.join(barrel, "Barrel")
barrel_ob.parent = turret_ob
barrel_ob.location = (0, 0.46, 0.12)
c.empty("Muzzle", (0, 1.39, 0), parent=barrel_ob)

if PREVIEW:
    c.render_preview(PREVIEW, target=(0, 0.1, 0.5), distance=4.6, azimuth=-140)
c.export_glb(OUT)
print("EXPORTED", OUT)
