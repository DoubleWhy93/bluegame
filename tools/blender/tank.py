"""Main battle tank for BlueGame.

Run:  blender -b --python tools/blender/tank.py -- assets/blender/tank.glb [preview.png]

Exports two independently rotating parts: "Hull" and "Turret" (with a "Muzzle" marker at the barrel tip).
Material names are matched in Godot (scripts/tank.gd): Paint, Metal, Track, Rubber, Light, TeamMark, Canvas.
Size: about 1.5 m wide and 1.9 m long in game units, matching one 2 m grid cell.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common as c  # noqa: E402

args = c.script_args()
OUT = args[0] if args else "tank.glb"
PREVIEW = args[1] if len(args) > 1 else None

c.reset_scene()
PAINT = c.material("Paint", (0.36, 0.4, 0.28), 0.3, 0.55)
METAL = c.material("Metal", (0.2, 0.2, 0.2), 0.9, 0.45)
TRACK = c.material("Track", (0.16, 0.15, 0.14), 0.8, 0.7)
RUBBER = c.material("Rubber", (0.05, 0.05, 0.05), 0.0, 0.9)
LIGHT = c.material("Light", (1.0, 0.95, 0.8), 0.0, 0.3, emission=(1.0, 0.95, 0.8))
TEAM = c.material("TeamMark", (0.2, 0.45, 0.9), 0.2, 0.5)
CANVAS = c.material("Canvas", (0.3, 0.3, 0.22), 0.0, 0.95)

hull = []

# Hull: side profile with a sloped glacis and a short rear slope.
hull.append(c.profile_x("HullBody", [
    (-0.86, 0.26), (-0.9, 0.5), (-0.84, 0.6), (0.48, 0.62), (0.9, 0.45), (0.88, 0.32), (0.74, 0.24),
], 0.82, PAINT, bevel=0.02))

for side in (-1, 1):
    x = 0.6 * side
    # Track run, road wheels, drive sprocket (front) and idler (rear).
    hull.append(c.stadium_x(f"Track{side}", 1.86, 0.17, 0.3, (x, 0.0, 0.18), TRACK))
    # Track cleats along the top run.
    for i in range(22):
        hull.append(c.box(f"Cleat{side}{i}", (0.3, 0.025, 0.018), (x, -0.73 + i * 0.07, 0.355), TRACK, bevel=0.0))
    # Road wheels show on the outer face of the track loop.
    for i in range(6):
        y = -0.62 + i * 0.248
        wx = x + 0.13 * side
        hull.append(c.cylinder(f"Wheel{side}{i}", 0.115, 0.06, (wx, y, 0.15), RUBBER, axis="X", segments=20))
        hull.append(c.cylinder(f"Hub{side}{i}", 0.055, 0.075, (wx, y, 0.15), METAL, axis="X", segments=12))
    for y, r in ((0.78, 0.13), (-0.78, 0.12)):
        hull.append(c.cylinder(f"Sprocket{side}{y}", r, 0.07, (x + 0.13 * side, y, 0.18), METAL, axis="X", segments=14))
    # Fender over the track and armoured side skirts in four panels.
    hull.append(c.box(f"Fender{side}", (0.34, 1.86, 0.035), (x, -0.01, 0.6), PAINT, bevel=0.008))
    for i in range(4):
        y = -0.6 + i * 0.4
        hull.append(c.box(f"Skirt{side}{i}", (0.03, 0.38, 0.2), (0.765 * side, y, 0.47), PAINT, bevel=0.006))
    # Stowage boxes on the rear fenders.
    hull.append(c.box(f"Toolbox{side}", (0.22, 0.4, 0.1), (0.62 * side, -0.48, 0.665), PAINT, bevel=0.01))
    # Headlights with guards, tow hooks.
    hull.append(c.cylinder(f"Headlight{side}", 0.035, 0.05, (0.3 * side, 0.83, 0.52), LIGHT, axis="Y", segments=12))
    hull.append(c.box(f"LightGuard{side}", (0.1, 0.02, 0.08), (0.3 * side, 0.87, 0.52), METAL, bevel=0.004))
    hull.append(c.box(f"TowHook{side}", (0.06, 0.08, 0.05), (0.22 * side, 0.9, 0.3), METAL, bevel=0.008))
    # Exhausts at the rear.
    hull.append(c.box(f"Exhaust{side}", (0.16, 0.05, 0.08), (0.2 * side, -0.9, 0.48), METAL, bevel=0.01))

# Engine deck grilles.
for i in range(6):
    hull.append(c.box(f"Grille{i}", (0.58, 0.035, 0.02), (0, -0.52 - i * 0.055, 0.625), METAL, bevel=0.004))
# Spare track links on the glacis.
for i in range(3):
    hull.append(c.box(f"Spare{i}", (0.2, 0.07, 0.03), (-0.22 + i * 0.22, 0.72, 0.53), TRACK, bevel=0.005, rot=(-22, 0, 0)))
# Driver hatch and periscopes.
hull.append(c.cylinder("DriverHatch", 0.08, 0.03, (0.18, 0.45, 0.635), PAINT, segments=16))
hull.append(c.box("DriverScope", (0.12, 0.03, 0.03), (0.18, 0.53, 0.645), METAL, bevel=0.004))

hull_ob = c.join(hull, "Hull")

# Turret: built around its own origin so it can rotate in Godot.
TURRET_POS = (0.0, 0.05, 0.62)
tur = []
tur.append(c.poly_z("TurretBody", [
    (-0.36, -0.42), (0.36, -0.42), (0.43, 0.02), (0.3, 0.42), (-0.3, 0.42), (-0.43, 0.02),
], 0.0, 0.26, PAINT, top_scale=0.88, bevel=0.02))
# Mantlet, barrel with fume extractor and muzzle brake.
tur.append(c.box("Mantlet", (0.32, 0.14, 0.18), (0, 0.44, 0.12), PAINT, bevel=0.02))
tur.append(c.cylinder("Barrel", 0.048, 1.05, (0, 0.98, 0.12), METAL, axis="Y", segments=18, radius_top=0.042))
tur.append(c.cylinder("Evacuator", 0.07, 0.16, (0, 0.92, 0.12), METAL, axis="Y", segments=18))
tur.append(c.box("MuzzleBrake", (0.14, 0.12, 0.09), (0, 1.5, 0.12), METAL, bevel=0.01))
# Commander cupola with periscopes, loader hatch, roof machine gun.
tur.append(c.cylinder("Cupola", 0.11, 0.08, (0.17, -0.1, 0.3), PAINT, segments=20))
tur.append(c.cylinder("CupolaHatch", 0.095, 0.025, (0.17, -0.1, 0.35), PAINT, segments=20))
for i in range(5):
    a = math.radians(-60 + i * 30)
    tur.append(c.box(f"Scope{i}", (0.04, 0.025, 0.03), (0.17 + math.sin(a) * 0.105, -0.1 + math.cos(a) * 0.105, 0.33), METAL, bevel=0.003, rot=(0, 0, -math.degrees(a))))
tur.append(c.cylinder("LoaderHatch", 0.08, 0.025, (-0.17, -0.12, 0.27), PAINT, segments=16))
tur.append(c.box("MGMount", (0.05, 0.08, 0.06), (-0.17, 0.0, 0.31), METAL, bevel=0.005))
tur.append(c.cylinder("MG", 0.012, 0.36, (-0.17, 0.17, 0.33), METAL, axis="Y", segments=8))
# Smoke grenade launchers on both cheeks.
for side in (-1, 1):
    for i in range(3):
        tur.append(c.cylinder(f"Smoke{side}{i}", 0.022, 0.09, (0.36 * side, 0.18 + i * 0.05, 0.2), METAL,
                              axis="Y", segments=10, rot=(25, 0, 0)))
# Bustle rack with stowage at the rear.
tur.append(c.box("RackFloor", (0.66, 0.2, 0.02), (0, -0.52, 0.06), METAL, bevel=0.003))
for x in (-0.33, 0.33):
    tur.append(c.box(f"RackSide{x}", (0.015, 0.2, 0.14), (x, -0.52, 0.13), METAL, bevel=0.003))
tur.append(c.box("RackBack", (0.66, 0.015, 0.14), (0, -0.62, 0.13), METAL, bevel=0.003))
tur.append(c.box("Bedroll", (0.55, 0.14, 0.1), (0.02, -0.52, 0.12), CANVAS, bevel=0.04))
tur.append(c.box("Ammo", (0.16, 0.12, 0.09), (-0.22, -0.51, 0.22), PAINT, bevel=0.01))
# Antenna and the team recognition panel on the roof.
tur.append(c.cylinder("Antenna", 0.006, 0.9, (-0.27, -0.33, 0.7), METAL, segments=6))
tur.append(c.box("TeamPanel", (0.22, 0.22, 0.008), (-0.02, -0.2, 0.262), TEAM, bevel=0.0))

turret_ob = c.join(tur, "Turret")
turret_ob.location = TURRET_POS
c.empty("Muzzle", (0, 1.58, 0.12), parent=turret_ob)

if PREVIEW:
    c.render_preview(PREVIEW, target=(0, 0.1, 0.45), distance=4.2, azimuth=145)
c.export_glb(OUT)
print("EXPORTED", OUT)
