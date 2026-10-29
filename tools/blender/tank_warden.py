"""Warden: the enemy's six-wheeled armoured car, fast and angular, with twin autocannons and a missile pod.

Run:  blender -b --python tools/blender/tank_warden.py -- assets/blender/warden.glb [preview.png]

Faceted wedge hull on six big tyres, bull bar and winch at the front, cargo rack at the back; a tall
prism turret with twin cannons, a side missile pod and a sensor mast. Parts are Hull / Turret / Barrel /
Muzzle with named placeholder materials, like the other tank scripts.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common as c  # noqa: E402

args = c.script_args()
OUT = args[0] if args else "warden.glb"
PREVIEW = args[1] if len(args) > 1 else None

c.reset_scene()
PAINT = c.material("Paint", (0.25, 0.27, 0.3), 0.3, 0.6)
PATCH = c.material("Patch", (0.3, 0.3, 0.28), 0.5, 0.5)
RUST = c.material("Rust", (0.4, 0.17, 0.08), 0.4, 0.8)
METAL = c.material("Metal", (0.2, 0.2, 0.2), 0.9, 0.45)
RUBBER = c.material("Rubber", (0.05, 0.05, 0.05), 0.0, 0.9)
LIGHT = c.material("Light", (1.0, 0.95, 0.8), 0.0, 0.3, emission=(1.0, 0.95, 0.8))
TEAM = c.material("TeamMark", (0.75, 0.12, 0.08), 0.2, 0.5)
DARK = c.material("InsigniaDark", (0.05, 0.05, 0.05), 0.0, 0.7)
CANVAS = c.material("Canvas", (0.36, 0.34, 0.24), 0.0, 0.95)
WOOD = c.material("Wood", (0.35, 0.25, 0.15), 0.0, 0.85)

hull = []
# Lower body between the wheels, then a faceted upper hull with sloped sides.
hull.append(c.profile_x("LowerBody", [
    (-0.98, 0.3), (-0.98, 0.52), (0.92, 0.52), (0.98, 0.4), (0.86, 0.28), (-0.9, 0.26),
], 0.78, PAINT, bevel=0.015))
hull.append(c.poly_z("UpperHull", [
    (-0.5, -0.98), (0.5, -0.98), (0.56, -0.7), (0.56, 0.42), (0.3, 0.98), (-0.3, 0.98), (-0.56, 0.42), (-0.56, -0.7),
], 0.5, 0.24, PAINT, top_scale=0.82, bevel=0.012))
# Six tyres under arched fenders.
for side in (-1, 1):
    for i, y in enumerate((-0.66, -0.06, 0.6)):
        hull.append(c.cylinder(f"Tyre{side}{i}", 0.21, 0.17, (0.56 * side, y, 0.21), RUBBER, axis="X", segments=22))
        hull.append(c.cylinder(f"Rim{side}{i}", 0.11, 0.18, (0.56 * side, y, 0.21), METAL, axis="X", segments=8))
        for j in range(6):
            a = j * math.pi / 3
            hull.append(c.box(f"Lug{side}{i}{j}", (0.172, 0.04, 0.03),
                              (0.56 * side, y + math.cos(a) * 0.205, 0.21 + math.sin(a) * 0.205), RUBBER,
                              bevel=0.0, rot=(-math.degrees(a), 0, 0)))
        hull.append(c.box(f"Fender{side}{i}", (0.22, 0.5, 0.025), (0.58 * side, y, 0.47), PAINT, bevel=0.005))
    hull.append(c.box(f"SideStripe{side}", (0.012, 0.9, 0.05), (0.5 * side, 0.0, 0.6), TEAM, bevel=0.0,
                      rot=(0, 18 * side, 0)))
    hull.append(c.box(f"Vision{side}", (0.012, 0.12, 0.03), (0.49 * side, 0.55, 0.66), DARK, bevel=0.0,
                      rot=(0, 18 * side, 0)))
# Front: bull bar, winch drum, headlights in cages.
for side in (-1, 1):
    hull.append(c.box(f"BullPost{side}", (0.05, 0.05, 0.32), (0.32 * side, 1.04, 0.38), METAL, bevel=0.006))
    hull.append(c.cylinder(f"Headlight{side}", 0.04, 0.05, (0.4 * side, 0.98, 0.6), LIGHT, axis="Y", segments=12))
    hull.append(c.box(f"LightCage{side}", (0.11, 0.02, 0.11), (0.4 * side, 1.02, 0.6), METAL, bevel=0.002))
hull.append(c.box("BullBar", (0.8, 0.05, 0.05), (0, 1.06, 0.52), METAL, bevel=0.008))
hull.append(c.box("BullBarLow", (0.8, 0.05, 0.05), (0, 1.06, 0.32), METAL, bevel=0.008))
hull.append(c.cylinder("Winch", 0.06, 0.4, (0, 0.98, 0.42), RUST, axis="X", segments=14))
# Deck: hatches, an armoured engine louvre, a patch plate.
for i in range(4):
    hull.append(c.box(f"Louvre{i}", (0.5, 0.04, 0.02), (0, -0.52 - i * 0.08, 0.745), METAL, bevel=0.003,
                      rot=(20, 0, 0)))
hull.append(c.box("DriverHatch", (0.3, 0.22, 0.025), (0, 0.6, 0.745), PATCH, bevel=0.005))
hull.append(c.box("PatchPlate", (0.012, 0.3, 0.16), (-0.53, -0.4, 0.62), RUST, bevel=0.002, rot=(0, -18, 0)))
# Rear cargo rack with crates and a tarp.
hull.append(c.box("RackFloor", (0.9, 0.3, 0.025), (0, -1.1, 0.5), METAL, bevel=0.003))
for side in (-1, 1):
    hull.append(c.box(f"RackPost{side}", (0.025, 0.025, 0.2), (0.44 * side, -1.24, 0.6), METAL, bevel=0.0))
hull.append(c.box("RackRail", (0.9, 0.025, 0.025), (0, -1.24, 0.7), METAL, bevel=0.0))
hull.append(c.box("Crate", (0.3, 0.22, 0.18), (-0.22, -1.1, 0.6), WOOD, bevel=0.01))
hull.append(c.box("Tarp", (0.34, 0.24, 0.14), (0.2, -1.1, 0.58), CANVAS, bevel=0.04))
hull_ob = c.join(hull, "Hull")

TURRET_POS = (0.0, -0.08, 0.74)
tur = []
tur.append(c.poly_z("TurretBody", [
    (-0.3, -0.36), (0.3, -0.36), (0.36, 0.12), (0.14, 0.4), (-0.14, 0.4), (-0.36, 0.12),
], 0.0, 0.28, PAINT, top_scale=0.78, bevel=0.012))
tur.append(c.box("Mantlet", (0.3, 0.1, 0.13), (0, 0.42, 0.13), PAINT, bevel=0.015))
# Missile pod on the left: a box with a 2x2 grid of tube mouths.
tur.append(c.box("Pod", (0.2, 0.42, 0.2), (-0.48, 0.0, 0.18), PAINT, bevel=0.012))
for i in range(2):
    for j in range(2):
        tur.append(c.cylinder(f"PodTube{i}{j}", 0.035, 0.03, (-0.53 + i * 0.1, 0.215, 0.13 + j * 0.1), DARK,
                              axis="Y", segments=10))
tur.append(c.box("PodArm", (0.14, 0.12, 0.05), (-0.36, 0.0, 0.15), METAL, bevel=0.006))
tur.append(c.box("PodStripe", (0.205, 0.08, 0.205), (-0.48, -0.12, 0.18), TEAM, bevel=0.0))
# Sensor mast with a lamp, a hatch, and a periscope block.
tur.append(c.box("Mast", (0.03, 0.03, 0.42), (0.22, -0.24, 0.48), METAL, bevel=0.0))
tur.append(c.box("Sensor", (0.14, 0.08, 0.07), (0.22, -0.22, 0.7), METAL, bevel=0.01))
tur.append(c.cylinder("SensorLens", 0.025, 0.02, (0.22, -0.17, 0.7), LIGHT, axis="Y", segments=10))
tur.append(c.box("Hatch", (0.2, 0.18, 0.025), (-0.06, -0.12, 0.29), PATCH, bevel=0.004))
tur.append(c.box("Periscope", (0.08, 0.06, 0.06), (0.1, 0.18, 0.3), DARK, bevel=0.004))
tur.append(c.box("TurretStripe", (0.62, 0.012, 0.05), (0, -0.365, 0.14), TEAM, bevel=0.0))
turret_ob = c.join(tur, "Turret")
turret_ob.location = TURRET_POS

barrel = []
for side in (-1, 1):
    barrel.append(c.cylinder(f"Tube{side}", 0.022, 1.1, (0.06 * side, 0.55, 0), METAL, axis="Y", segments=12))
    barrel.append(c.cylinder(f"Flash{side}", 0.032, 0.12, (0.06 * side, 1.08, 0), METAL, axis="Y", segments=12))
    barrel.append(c.cylinder(f"Recoil{side}", 0.035, 0.25, (0.06 * side, 0.12, 0), METAL, axis="Y", segments=12))
barrel.append(c.box("Yoke", (0.2, 0.06, 0.05), (0, 0.4, 0), METAL, bevel=0.006))
barrel_ob = c.join(barrel, "Barrel")
barrel_ob.parent = turret_ob
barrel_ob.location = (0, 0.45, 0.13)
c.empty("Muzzle", (0, 1.15, 0), parent=barrel_ob)

if PREVIEW:
    c.render_preview(PREVIEW, target=(0, 0.0, 0.5), distance=4.8, azimuth=-140)
c.export_glb(OUT)
print("EXPORTED", OUT)
