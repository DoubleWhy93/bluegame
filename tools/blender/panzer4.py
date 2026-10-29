"""Axis medium tank in the style of a late Panzer IV.

Run:  blender -b --python tools/blender/panzer4.py -- assets/blender/panzer4.glb [preview.png]

Parts and material names match tools/blender/sherman.py so scripts/tank.gd can treat both the same way.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common as c  # noqa: E402

args = c.script_args()
OUT = args[0] if args else "panzer4.glb"
PREVIEW = args[1] if len(args) > 1 else None

c.reset_scene()
PAINT = c.material("Paint", (0.62, 0.52, 0.32), 0.3, 0.6)
METAL = c.material("Metal", (0.2, 0.2, 0.2), 0.9, 0.45)
TRACK = c.material("Track", (0.16, 0.15, 0.14), 0.8, 0.7)
RUBBER = c.material("Rubber", (0.05, 0.05, 0.05), 0.0, 0.9)
LIGHT = c.material("Light", (1.0, 0.95, 0.8), 0.0, 0.3, emission=(1.0, 0.95, 0.8))
INSIGNIA = c.material("Insignia", (0.9, 0.9, 0.86), 0.0, 0.7)
INSIGNIA_DARK = c.material("InsigniaDark", (0.05, 0.05, 0.05), 0.0, 0.7)
TEAM = c.material("TeamMark", (0.85, 0.25, 0.2), 0.2, 0.5)
CANVAS = c.material("Canvas", (0.36, 0.34, 0.24), 0.0, 0.95)
WOOD = c.material("Wood", (0.35, 0.25, 0.15), 0.0, 0.85)


def cross(name, center, size, mat_outer, mat_inner):
    """Flat white-outlined cross on the hull side (normal along X)."""
    parts = []
    s = size
    for (w, h, m, off) in ((s, s * 0.3, mat_outer, 0.0), (s * 0.3, s, mat_outer, 0.0),
                           (s * 0.8, s * 0.16, mat_inner, 0.003), (s * 0.16, s * 0.8, mat_inner, 0.003)):
        parts.append(c.box(f"{name}{len(parts)}", (0.004, w, h), (center[0] + off * (1 if center[0] > 0 else -1), center[1], center[2]), m, bevel=0.0))
    return parts


hull = []
# Boxy hull with a flat front plate and a short angled lower glacis.
hull.append(c.profile_x("HullBody", [
    (-0.92, 0.3), (-0.92, 0.6), (-0.86, 0.66), (0.66, 0.66), (0.72, 0.6), (0.72, 0.44), (0.9, 0.36), (0.88, 0.27), (0.76, 0.22), (-0.82, 0.22),
], 0.9, PAINT, bevel=0.015))
# Superstructure overhanging the tracks.
hull.append(c.box("Superstructure", (1.24, 1.2, 0.08), (0, -0.05, 0.62), PAINT, bevel=0.01))
hull.append(c.box("FrontPlate", (0.86, 0.06, 0.2), (0, 0.7, 0.55), PAINT, bevel=0.01))
hull.append(c.box("DriverVisor", (0.14, 0.03, 0.04), (0.22, 0.735, 0.58), METAL, bevel=0.003))
hull.append(c.cylinder("HullMG", 0.012, 0.16, (-0.22, 0.78, 0.57), METAL, axis="Y", segments=8))
for side in (-1, 1):
    x = 0.58 * side
    hull.append(c.stadium_x(f"Track{side}", 1.92, 0.14, 0.26, (x, 0.0, 0.15), TRACK))
    for i in range(26):
        hull.append(c.box(f"Cleat{side}{i}", (0.28, 0.025, 0.02), (x, -0.86 + i * 0.069, 0.29), TRACK, bevel=0.0))
    # Eight small road wheels in pairs, four return rollers.
    for i in range(8):
        y = -0.66 + i * 0.19
        hull.append(c.cylinder(f"Wheel{side}{i}", 0.085, 0.07, (x + 0.12 * side, y, 0.11), RUBBER, axis="X", segments=16))
        hull.append(c.cylinder(f"Hub{side}{i}", 0.035, 0.08, (x + 0.12 * side, y, 0.11), METAL, axis="X", segments=10))
    for i in range(4):
        hull.append(c.cylinder(f"Roller{side}{i}", 0.035, 0.05, (x + 0.1 * side, -0.55 + i * 0.37, 0.27), METAL, axis="X", segments=10))
    hull.append(c.cylinder(f"Sprocket{side}", 0.11, 0.08, (x + 0.12 * side, 0.84, 0.2), METAL, axis="X", segments=14))
    hull.append(c.cylinder(f"Idler{side}", 0.1, 0.07, (x + 0.12 * side, -0.85, 0.2), METAL, axis="X", segments=14))
    # Armour skirts (Schurzen) hanging from rails, with gaps between plates.
    hull.append(c.box(f"SkirtRail{side}", (0.03, 1.7, 0.02), (0.74 * side, -0.02, 0.6), METAL, bevel=0.003))
    for i in range(5):
        y = -0.7 + i * 0.35
        hull.append(c.box(f"Skirt{side}{i}", (0.02, 0.33, 0.3), (0.76 * side, y, 0.43), PAINT, bevel=0.004,
                          rot=(0, 0, 0)))
    hull.append(c.cylinder(f"Headlight{side}", 0.03, 0.05, (0.36 * side, 0.74, 0.68), LIGHT, axis="Y", segments=12))
    hull.extend(cross(f"Cross{side}", (0.775 * side, 0.15, 0.43), 0.18, INSIGNIA, INSIGNIA_DARK))
# Engine deck: hatches, grilles, jerrycans, spare wheels on the rear.
for i in range(4):
    hull.append(c.box(f"Grille{i}", (0.44, 0.03, 0.02), (0, -0.55 - i * 0.06, 0.672), METAL, bevel=0.003))
hull.append(c.box("EngineHatch", (0.5, 0.3, 0.02), (0, -0.25, 0.672), PAINT, bevel=0.005))
hull.append(c.box("RecognitionPanel", (0.3, 0.18, 0.006), (0, -0.25, 0.684), TEAM, bevel=0.0))
for side in (-1, 1):
    hull.append(c.box(f"Jerry{side}", (0.1, 0.05, 0.14), (0.4 * side, -0.88, 0.6), PAINT, bevel=0.01))
    hull.append(c.cylinder(f"Exhaust{side}", 0.035, 0.18, (0.18 * side, -0.95, 0.45), METAL, axis="X", segments=10))
hull.append(c.box("Tools", (0.05, 0.7, 0.03), (0.45, -0.1, 0.68), WOOD, bevel=0.004))

hull_ob = c.join(hull, "Hull")

TURRET_POS = (0.0, 0.05, 0.66)
tur = []
tur.append(c.poly_z("TurretBody", [
    (-0.32, -0.38), (0.32, -0.38), (0.36, 0.1), (0.24, 0.36), (-0.24, 0.36), (-0.36, 0.1),
], 0.0, 0.26, PAINT, top_scale=0.86, bevel=0.012))
tur.append(c.box("Mantlet", (0.3, 0.1, 0.17), (0, 0.39, 0.12), PAINT, bevel=0.015))
tur.append(c.cylinder("Cupola", 0.1, 0.1, (0, -0.26, 0.3), PAINT, segments=16))
for i in range(6):
    a = math.radians(i * 60)
    tur.append(c.box(f"Vision{i}", (0.035, 0.02, 0.03), (math.sin(a) * 0.1, -0.26 + math.cos(a) * 0.1, 0.32), METAL, bevel=0.002, rot=(0, 0, -math.degrees(a))))
tur.append(c.box("RoofHatch", (0.16, 0.12, 0.02), (0.15, 0.08, 0.265), PAINT, bevel=0.004))
# Turret skirts (spaced armour) wrapping the sides and rear.
for side in (-1, 1):
    tur.append(c.box(f"TurretSkirt{side}", (0.02, 0.62, 0.22), (0.47 * side, -0.07, 0.11), PAINT, bevel=0.004))
tur.append(c.box("TurretSkirtRear", (0.94, 0.02, 0.22), (0, -0.48, 0.11), PAINT, bevel=0.004))
tur.append(c.box("Stowage", (0.36, 0.14, 0.14), (0, -0.4, 0.15), PAINT, bevel=0.01))
tur.append(c.box("Antenna", (0.01, 0.01, 0.7), (-0.4, -0.5, 0.45), METAL, bevel=0.0))
tur.append(c.box("TurretBand", (0.022, 0.2, 0.05), (0.483, 0.05, 0.16), TEAM, bevel=0.0))
tur.append(c.box("TurretBand2", (0.022, 0.2, 0.05), (-0.483, 0.05, 0.16), TEAM, bevel=0.0))
turret_ob = c.join(tur, "Turret")
turret_ob.location = TURRET_POS

barrel = [
    c.cylinder("Tube", 0.035, 1.25, (0, 0.62, 0), METAL, axis="Y", segments=16, radius_top=0.032),
    c.cylinder("Sleeve", 0.05, 0.22, (0, 0.1, 0), METAL, axis="Y", segments=16),
    c.box("MuzzleBrake", (0.11, 0.1, 0.075), (0, 1.27, 0), METAL, bevel=0.01),
]
barrel_ob = c.join(barrel, "Barrel")
barrel_ob.parent = turret_ob
barrel_ob.location = (0, 0.43, 0.12)
c.empty("Muzzle", (0, 1.33, 0), parent=barrel_ob)

if PREVIEW:
    c.render_preview(PREVIEW, target=(0, 0.1, 0.5), distance=4.4, azimuth=145)
c.export_glb(OUT)
print("EXPORTED", OUT)
