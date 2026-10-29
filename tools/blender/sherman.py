"""Allied medium tank in the style of an M4 Sherman.

Run:  blender -b --python tools/blender/sherman.py -- assets/blender/sherman.glb [preview.png]

Parts: "Hull", "Turret" (rotates; has a "Barrel" child that recoils, with a "Muzzle" marker at its tip).
Materials matched by name in scripts/tank.gd: Paint, Metal, Track, Rubber, Light, Insignia, TeamMark, Canvas, Wood.
Roughly 1.45 m wide and 2.0 m long in game units.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common as c  # noqa: E402

args = c.script_args()
OUT = args[0] if args else "sherman.glb"
PREVIEW = args[1] if len(args) > 1 else None

c.reset_scene()
PAINT = c.material("Paint", (0.3, 0.33, 0.2), 0.3, 0.6)
METAL = c.material("Metal", (0.2, 0.2, 0.2), 0.9, 0.45)
TRACK = c.material("Track", (0.16, 0.15, 0.14), 0.8, 0.7)
RUBBER = c.material("Rubber", (0.05, 0.05, 0.05), 0.0, 0.9)
LIGHT = c.material("Light", (1.0, 0.95, 0.8), 0.0, 0.3, emission=(1.0, 0.95, 0.8))
INSIGNIA = c.material("Insignia", (0.9, 0.9, 0.86), 0.0, 0.7)
TEAM = c.material("TeamMark", (0.2, 0.45, 0.9), 0.2, 0.5)
CANVAS = c.material("Canvas", (0.36, 0.34, 0.24), 0.0, 0.95)
WOOD = c.material("Wood", (0.35, 0.25, 0.15), 0.0, 0.85)


def star(name, center, radius, z, mat, normal="Z"):
    """Flat five-pointed star."""
    pts = []
    for i in range(10):
        r = radius if i % 2 == 0 else radius * 0.4
        a = math.pi / 2 + i * math.pi / 5
        pts.append((math.cos(a) * r, math.sin(a) * r))
    ob = c.poly_z(name, pts, 0.0, 0.006, mat, bevel=0.0)
    if normal == "X":
        ob.rotation_euler = (0, math.radians(90), 0)
    ob.location = center if normal == "X" else (center[0], center[1], z)
    return ob


hull = []
# Hull: tall sloped glacis, short rear slope, sponsons over the tracks.
hull.append(c.profile_x("HullBody", [
    (-0.9, 0.3), (-0.95, 0.56), (-0.88, 0.7), (0.38, 0.72), (0.95, 0.42), (0.95, 0.3), (0.82, 0.22), (-0.8, 0.22),
], 1.0, PAINT, bevel=0.025))
# Rounded transmission housing at the nose.
hull.append(c.cylinder("Transmission", 0.17, 1.0, (0, 0.86, 0.3), PAINT, axis="X", segments=20, bevel=0.01))
for side in (-1, 1):
    x = 0.6 * side
    hull.append(c.stadium_x(f"Track{side}", 1.9, 0.15, 0.24, (x, 0.0, 0.16), TRACK))
    for i in range(24):
        hull.append(c.box(f"Cleat{side}{i}", (0.26, 0.03, 0.02), (x, -0.8 + i * 0.07, 0.31), TRACK, bevel=0.0))
    # Three VVSS bogies with two wheels each, plus a return roller on top.
    for b in range(3):
        y = -0.52 + b * 0.52
        bx = x + 0.12 * side
        hull.append(c.box(f"Bogie{side}{b}", (0.06, 0.34, 0.13), (bx, y, 0.2), METAL, bevel=0.01))
        hull.append(c.box(f"Spring{side}{b}", (0.07, 0.08, 0.16), (bx, y, 0.27), METAL, bevel=0.01))
        for w in (-1, 1):
            hull.append(c.cylinder(f"Wheel{side}{b}{w}", 0.1, 0.07, (bx, y + 0.12 * w, 0.12), RUBBER, axis="X", segments=18))
            hull.append(c.cylinder(f"Hub{side}{b}{w}", 0.045, 0.085, (bx, y + 0.12 * w, 0.12), METAL, axis="X", segments=10))
        hull.append(c.cylinder(f"Roller{side}{b}", 0.04, 0.06, (bx, y, 0.32), METAL, axis="X", segments=10))
    for y, r in ((0.82, 0.12), (-0.82, 0.11)):
        hull.append(c.cylinder(f"Sprocket{side}{y}", r, 0.07, (x + 0.12 * side, y, 0.2), METAL, axis="X", segments=14))
    # Mudguard over the front of the track, lights with guards.
    hull.append(c.box(f"Guard{side}", (0.26, 0.2, 0.02), (x, 0.88, 0.37), PAINT, bevel=0.005, rot=(-20, 0, 0)))
    hull.append(c.cylinder(f"Headlight{side}", 0.03, 0.05, (0.36 * side, 0.82, 0.55), LIGHT, axis="Y", segments=12, rot=(-35, 0, 0)))
    hull.append(c.box(f"LightGuard{side}", (0.09, 0.02, 0.07), (0.36 * side, 0.86, 0.55), METAL, bevel=0.004))
    # Side stowage: a spare track run and a jerrycan rack on the sponson.
    hull.append(c.box(f"Tools{side}", (0.05, 0.6, 0.04), (0.5 * side, -0.35, 0.72), WOOD, bevel=0.005))
# Driver and co-driver hatches, hull machine gun ball.
for hx in (-0.22, 0.22):
    hull.append(c.cylinder(f"DriverHatch{hx}", 0.09, 0.03, (hx, 0.36, 0.72), PAINT, segments=16))
hull.append(c.cylinder("HullMGBall", 0.05, 0.08, (0.25, 0.6, 0.62), PAINT, axis="Y", segments=14, rot=(-55, 0, 0)))
hull.append(c.cylinder("HullMG", 0.012, 0.2, (0.25, 0.7, 0.68), METAL, axis="Y", segments=8, rot=(-55, 0, 0)))
# Engine deck: grille, exhausts and a rolled tarp.
for i in range(5):
    hull.append(c.box(f"Grille{i}", (0.5, 0.03, 0.02), (0, -0.55 - i * 0.05, 0.71), METAL, bevel=0.003))
hull.append(c.box("Tarp", (0.7, 0.14, 0.09), (0, -0.82, 0.74), CANVAS, bevel=0.04))
hull.append(c.box("RecognitionPanel", (0.34, 0.2, 0.006), (0, -0.25, 0.722), TEAM, bevel=0.0))
for side in (-1, 1):
    hull.append(star(f"HullStar{side}", (0.501 * side, 0.1, 0.5), 0.1, 0, INSIGNIA, normal="X"))

hull_ob = c.join(hull, "Hull")

TURRET_POS = (0.0, 0.08, 0.72)
tur = []
# Rounded cast turret: many-sided polygon, tapered.
pts = []
for i in range(20):
    a = i / 20 * 2 * math.pi
    rx = 0.4
    ry = 0.42 if math.sin(a) > 0 else 0.48
    pts.append((math.cos(a) * rx, math.sin(a) * ry))
tur.append(c.poly_z("TurretBody", pts, 0.0, 0.27, PAINT, top_scale=0.82, bevel=0.04))
tur.append(c.box("Mantlet", (0.42, 0.12, 0.2), (0, 0.45, 0.13), PAINT, bevel=0.03))
tur.append(c.cylinder("Cupola", 0.11, 0.08, (0.17, -0.12, 0.3), PAINT, segments=18))
tur.append(c.cylinder("CupolaHatch", 0.1, 0.02, (0.17, -0.12, 0.35), PAINT, segments=18))
tur.append(c.cylinder("LoaderHatch", 0.08, 0.02, (-0.17, -0.08, 0.28), PAINT, segments=14))
tur.append(c.box("CalMount", (0.04, 0.06, 0.08), (0.17, -0.02, 0.36), METAL, bevel=0.004))
tur.append(c.cylinder("Cal50", 0.014, 0.42, (0.17, 0.16, 0.39), METAL, axis="Y", segments=8))
tur.append(c.box("Bustle", (0.56, 0.16, 0.18), (0, -0.5, 0.12), PAINT, bevel=0.04))
tur.append(c.box("Antenna", (0.012, 0.012, 0.8), (-0.24, -0.35, 0.65), METAL, bevel=0.0))
tur.append(c.box("TurretBand", (0.02, 0.18, 0.06), (0.405, -0.05, 0.12), TEAM, bevel=0.0))
tur.append(c.box("TurretBand2", (0.02, 0.18, 0.06), (-0.405, -0.05, 0.12), TEAM, bevel=0.0))
turret_ob = c.join(tur, "Turret")
turret_ob.location = TURRET_POS

barrel = [
    c.cylinder("Tube", 0.045, 0.95, (0, 0.48, 0), METAL, axis="Y", segments=18, radius_top=0.04),
    c.cylinder("Collar", 0.06, 0.08, (0, 0.06, 0), METAL, axis="Y", segments=16),
]
barrel_ob = c.join(barrel, "Barrel")
barrel_ob.parent = turret_ob
barrel_ob.location = (0, 0.5, 0.13)
c.empty("Muzzle", (0, 0.97, 0), parent=barrel_ob)

if PREVIEW:
    c.render_preview(PREVIEW, target=(0, 0.1, 0.5), distance=4.4, azimuth=145)
c.export_glb(OUT)
print("EXPORTED", OUT)
