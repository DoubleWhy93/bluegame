"""High-detail Sherman-style tank with baked, weathered PBR textures.

Run:  blender -b --python tools/blender/sherman_hd.py -- assets/blender/sherman_hd <preview.png|-> [texture_size]

Writes <out>/sherman_hd.glb plus the baked texture PNGs it embeds. Same part names as sherman.py
(Hull, Turret, Barrel, Muzzle). Only TeamMark and Light keep their own materials; everything else is "Baked".
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector, noise

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bake  # noqa: E402
import common as c  # noqa: E402

args = c.script_args()
OUT_DIR = os.path.abspath(args[0] if args else "sherman_hd")
PREVIEW = args[1] if len(args) > 1 and args[1] != "-" else None
SIZE = int(args[2]) if len(args) > 2 else 2048

c.reset_scene()
# Linear olive drab (about sRGB 0.33, 0.35, 0.22).
OLIVE = (0.088, 0.1, 0.04)
PAINT = bake.weathered("Paint", "paint", OLIVE, mud_height=0.42)
TPAINT = bake.weathered("TurretPaint", "paint", OLIVE, mud_height=-1.0)
METAL = bake.weathered("Metal", "metal", (0.04, 0.04, 0.038), mud_height=0.4)
TMETAL = bake.weathered("TurretMetal", "metal", (0.04, 0.04, 0.038), mud_height=-1.0)
TRACK = bake.weathered("Track", "track", (0.035, 0.032, 0.03), mud_height=0.45)
RUBBER = bake.weathered("Rubber", "rubber", (0.012, 0.012, 0.012), mud_height=0.35)
WOOD = bake.weathered("Wood", "wood", (0.1, 0.055, 0.025), mud_height=0.3)
CANVAS = bake.weathered("Canvas", "canvas", (0.095, 0.085, 0.04), mud_height=-1.0)
STAR = bake.weathered("Star", "insignia", (0.6, 0.6, 0.53), mud_height=0.3)
TEAM = c.material("TeamMark", (0.2, 0.45, 0.9), 0.2, 0.5)
# Hundreds of small repeated pieces use tiling materials in Godot instead of taking texture space in the bake.
TRACK_T = c.material("TrackTiled", (0.18, 0.17, 0.16), 0.8, 0.7)
METAL_T = c.material("MetalTiled", (0.2, 0.2, 0.19), 0.9, 0.45)
LIGHT = c.material("Light", (1.0, 0.95, 0.8), 0.0, 0.3, emission=(1.0, 0.95, 0.8))


# --- Extra geometry helpers -----------------------------------------------------------

def boxes(name, specs, mat, bevel=0.004):
    """Many boxes in one mesh. specs: list of (size, Matrix world transform)."""
    bm = bmesh.new()
    for size, mtx in specs:
        geom = bmesh.ops.create_cube(bm, size=1.0)
        verts = geom["verts"]
        bmesh.ops.scale(bm, vec=Vector(size), verts=verts)
        bmesh.ops.transform(bm, matrix=mtx, verts=verts)
    return c._link(name, bm, mat, bevel)


def track_links(x, length, radius, cz, width, pitch=0.062):
    """Individual links with cleats running round a stadium path (top, front arc, bottom, rear arc)."""
    half = length / 2 - radius
    perim = 4 * half + 2 * math.pi * radius
    count = int(perim / pitch)
    specs = []
    for i in range(count):
        s = i * perim / count
        if s < 2 * half:
            y, z, ang = -half + s, cz + radius, 0.0
        elif s < 2 * half + math.pi * radius:
            a = (s - 2 * half) / radius
            y, z, ang = half + math.sin(a) * radius, cz + math.cos(a) * radius, -a
        elif s < 4 * half + math.pi * radius:
            y, z, ang = half - (s - 2 * half - math.pi * radius), cz - radius, -math.pi
        else:
            a = (s - 4 * half - math.pi * radius) / radius
            y, z, ang = -half - math.sin(a) * radius, cz - math.cos(a) * radius, -math.pi - a
        m = Matrix.Translation((x, y, z)) @ Matrix.Rotation(ang, 4, "X")
        specs.append(((width, pitch * 0.86, 0.028), m))
        specs.append(((width * 0.92, 0.014, 0.022), m @ Matrix.Translation((0, 0, 0.022))))
        specs.append(((0.025, pitch * 0.5, 0.05), m @ Matrix.Translation((0, 0, -0.03))))
    return boxes(f"Links{x}", specs, TRACK_T, bevel=0.003)


def bolt_row(name, start, end, n, _mat, axis="Z", r=0.011):
    parts = []
    for i in range(n):
        p = Vector(start).lerp(Vector(end), i / max(n - 1, 1))
        parts.append(c.cylinder(f"{name}{i}", r, 0.012, tuple(p), METAL_T, axis=axis, segments=6, bevel=0.0))
    return parts


def weld(name, start, end, mat, r=0.008):
    a, b = Vector(start), Vector(end)
    mid = (a + b) / 2
    d = b - a
    ob = c.cylinder(name, r, d.length, tuple(mid), mat, segments=6, bevel=0.0)
    ob.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
    return ob


def cast_turret(name, mat):
    """Lofted cast turret: elliptical rings tapering upward, with a longer bustle at the rear and a
    slightly lumpy cast surface."""
    bm = bmesh.new()
    seg = 40
    levels = [(0.0, 1.0), (0.07, 1.0), (0.15, 0.97), (0.22, 0.91), (0.27, 0.82), (0.3, 0.72)]
    rings = []
    for z, s in levels:
        ring = []
        for i in range(seg):
            a = i / seg * 2 * math.pi
            front = math.sin(a) > 0
            rx = 0.41 * s
            ry = (0.43 if front else 0.52) * s
            p = Vector((math.cos(a) * rx, math.sin(a) * ry, z))
            p += Vector((math.cos(a), math.sin(a), 0)) * noise.noise(p * 9.0) * 0.008
            ring.append(bm.verts.new(p))
        rings.append(ring)
    for r0, r1 in zip(rings, rings[1:]):
        for i in range(seg):
            bm.faces.new((r0[i], r0[(i + 1) % seg], r1[(i + 1) % seg], r1[i]))
    bm.faces.new(list(reversed(rings[0])))
    top = bmesh.ops.contextual_create(bm, geom=rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = c._link(name, bm, mat, 0.0)
    for p in ob.data.polygons:
        p.use_smooth = True
    return ob


# --- Hull ---------------------------------------------------------------------------------
hull = []
hull.append(c.profile_x("HullBody", [
    (-0.9, 0.3), (-0.95, 0.56), (-0.88, 0.7), (0.38, 0.72), (0.95, 0.42), (0.95, 0.3), (0.82, 0.22), (-0.8, 0.22),
], 1.0, PAINT, bevel=0.02))
hull.append(c.cylinder("Transmission", 0.17, 1.0, (0, 0.86, 0.3), PAINT, axis="X", segments=28, bevel=0.01))
hull += bolt_row("TransBolt", (-0.45, 0.99, 0.33), (0.45, 0.99, 0.33), 12, METAL, axis="Y")
# Driver hoods on the glacis with periscopes.
for hx in (-0.24, 0.24):
    hull.append(c.box(f"Hood{hx}", (0.3, 0.16, 0.12), (hx, 0.52, 0.66), PAINT, bevel=0.02, rot=(-28, 0, 0)))
    hull.append(c.box(f"Scope{hx}", (0.1, 0.03, 0.04), (hx, 0.4, 0.75), METAL, bevel=0.005))
    hull.append(c.cylinder(f"DriverHatch{hx}", 0.1, 0.03, (hx, 0.3, 0.72), PAINT, segments=20))
hull.append(c.cylinder("HullMGBall", 0.055, 0.09, (0.26, 0.64, 0.6), PAINT, axis="Y", segments=16, rot=(-55, 0, 0)))
hull.append(c.cylinder("HullMG", 0.012, 0.24, (0.26, 0.74, 0.67), METAL, axis="Y", segments=8, rot=(-55, 0, 0)))
# Weld beads along the plate joints.
hull.append(weld("WeldGlacis", (-0.5, 0.38, 0.72), (0.5, 0.38, 0.72), PAINT))
for sx in (-0.5, 0.5):
    hull.append(weld(f"WeldSide{sx}", (sx, -0.88, 0.7), (sx, 0.38, 0.72), PAINT))
    hull.append(weld(f"WeldNose{sx}", (sx, 0.38, 0.72), (sx, 0.95, 0.42), PAINT))
# Lifting eyes and grab handles.
for (lx, ly) in ((-0.42, 0.78), (0.42, 0.78), (-0.42, -0.8), (0.42, -0.8)):
    hull.append(c.box(f"Eye{lx}{ly}", (0.03, 0.07, 0.06), (lx, ly, 0.74), METAL, bevel=0.008))
for side in (-1, 1):
    x = 0.6 * side
    hull.append(track_links(x, 1.92, 0.155, 0.165, 0.26))
    for b in range(3):
        y = -0.52 + b * 0.52
        bx = x + 0.13 * side
        hull.append(c.box(f"Bogie{side}{b}", (0.06, 0.34, 0.13), (bx, y, 0.2), METAL, bevel=0.012))
        hull.append(c.box(f"Spring{side}{b}", (0.07, 0.07, 0.15), (bx, y, 0.28), METAL, bevel=0.01))
        for w in (-1, 1):
            hull.append(c.cylinder(f"Wheel{side}{b}{w}", 0.1, 0.07, (bx, y + 0.12 * w, 0.12), RUBBER, axis="X", segments=24))
            hull.append(c.cylinder(f"Hub{side}{b}{w}", 0.048, 0.085, (bx, y + 0.12 * w, 0.12), METAL, axis="X", segments=12))
            hull += bolt_row(f"HubBolt{side}{b}{w}", (bx + 0.045 * side, y + 0.12 * w - 0.025, 0.12), (bx + 0.045 * side, y + 0.12 * w + 0.025, 0.12), 3, METAL, axis="X", r=0.007)
        hull.append(c.cylinder(f"Roller{side}{b}", 0.04, 0.06, (bx, y, 0.33), METAL, axis="X", segments=12))
    for y, r in ((0.82, 0.12), (-0.82, 0.11)):
        hull.append(c.cylinder(f"Sprocket{side}{y}", r, 0.08, (x + 0.12 * side, y, 0.18), METAL, axis="X", segments=18))
    hull.append(c.box(f"Guard{side}", (0.27, 0.22, 0.02), (x, 0.88, 0.37), PAINT, bevel=0.005, rot=(-20, 0, 0)))
    hull.append(c.cylinder(f"Headlight{side}", 0.03, 0.05, (0.36 * side, 0.82, 0.55), LIGHT, axis="Y", segments=12, rot=(-35, 0, 0)))
    hull.append(c.box(f"LightGuard{side}", (0.09, 0.02, 0.07), (0.36 * side, 0.86, 0.55), METAL, bevel=0.004))
    # Sponson stowage: tow cable, shovel and axe.
    hull.append(c.cylinder(f"Cable{side}", 0.014, 1.2, (0.49 * side, -0.15, 0.73), METAL, axis="Y", segments=8))
    hull.append(c.box(f"ShovelHandle{side}", (0.025, 0.55, 0.025), (0.43 * side, -0.25, 0.735), WOOD, bevel=0.006))
    hull.append(c.box(f"ShovelBlade{side}", (0.09, 0.12, 0.012), (0.43 * side, 0.06, 0.735), METAL, bevel=0.004))
    hull.append(c.box(f"Jerry{side}", (0.06, 0.16, 0.2), (0.4 * side, -0.94, 0.55), PAINT, bevel=0.012))
    star = c.poly_z(f"Star{side}", [(math.cos(math.pi / 2 + i * math.pi / 5) * (0.11 if i % 2 == 0 else 0.044),
                                     math.sin(math.pi / 2 + i * math.pi / 5) * (0.11 if i % 2 == 0 else 0.044)) for i in range(10)],
                    0.0, 0.004, STAR, bevel=0.0)
    star.rotation_euler = (0, math.radians(90 * side), 0)
    star.location = (0.502 * side, 0.1, 0.5)
    hull.append(star)
for i in range(6):
    hull.append(c.box(f"Grille{i}", (0.52, 0.028, 0.02), (0, -0.52 - i * 0.05, 0.71), METAL, bevel=0.003))
hull.append(c.box("Tarp", (0.72, 0.15, 0.1), (0, -0.83, 0.75), CANVAS, bevel=0.045))
for sx in (-0.3, 0.0, 0.3):
    hull.append(c.box(f"Strap{sx}", (0.03, 0.17, 0.11), (sx, -0.83, 0.75), METAL, bevel=0.004))
hull.append(c.box("RecognitionPanel", (0.34, 0.2, 0.006), (0, -0.25, 0.722), TEAM, bevel=0.0))
hull_ob = c.join(hull, "Hull")

# --- Turret --------------------------------------------------------------------------------
TURRET_POS = (0.0, 0.08, 0.72)
tur = [cast_turret("TurretBody", TPAINT)]
tur.append(c.box("Mantlet", (0.44, 0.13, 0.21), (0, 0.46, 0.13), TPAINT, bevel=0.035))
tur += bolt_row("MantletBolt", (-0.19, 0.53, 0.21), (0.19, 0.53, 0.21), 6, TMETAL, axis="Y", r=0.009)
tur.append(c.cylinder("Cupola", 0.12, 0.09, (0.17, -0.12, 0.33), TPAINT, segments=24))
tur.append(c.cylinder("CupolaHatch", 0.105, 0.025, (0.17, -0.12, 0.385), TPAINT, segments=24))
for i in range(6):
    a = math.radians(i * 60)
    tur.append(c.box(f"Vision{i}", (0.045, 0.02, 0.035), (0.17 + math.sin(a) * 0.12, -0.12 + math.cos(a) * 0.12, 0.35), TMETAL, bevel=0.003, rot=(0, 0, -math.degrees(a))))
tur.append(c.cylinder("LoaderHatch", 0.085, 0.025, (-0.17, -0.08, 0.3), TPAINT, segments=18))
tur.append(c.box("CalMount", (0.04, 0.06, 0.1), (0.17, -0.0, 0.4), TMETAL, bevel=0.004))
tur.append(c.cylinder("Cal50", 0.014, 0.45, (0.17, 0.18, 0.44), TMETAL, axis="Y", segments=8))
tur.append(c.box("Cal50Box", (0.05, 0.08, 0.06), (0.21, 0.02, 0.43), TPAINT, bevel=0.006))
for side in (-1, 1):
    # Grab handle (three bars) and a lifting eye on each cheek.
    hx = 0.38 * side
    tur.append(c.cylinder(f"GrabA{side}", 0.008, 0.06, (hx, -0.12, 0.17), TMETAL, axis="X", segments=6))
    tur.append(c.cylinder(f"GrabB{side}", 0.008, 0.06, (hx, 0.12, 0.17), TMETAL, axis="X", segments=6))
    tur.append(c.cylinder(f"GrabC{side}", 0.008, 0.24, (hx + 0.03 * side, 0.0, 0.17), TMETAL, axis="Y", segments=6))
    tur.append(c.box(f"TurretEye{side}", (0.025, 0.06, 0.05), (0.3 * side, 0.15, 0.28), TMETAL, bevel=0.006))
    tur.append(c.box(f"TurretBand{side}", (0.012, 0.22, 0.06), (0.405 * side, -0.05, 0.12), TEAM, bevel=0.0))
tur.append(c.box("Antenna", (0.01, 0.01, 0.85), (-0.25, -0.38, 0.72), TMETAL, bevel=0.0))
tur.append(c.cylinder("AntennaBase", 0.03, 0.05, (-0.25, -0.38, 0.3), TMETAL, segments=10))
turret_ob = c.join(tur, "Turret")
turret_ob.location = TURRET_POS

barrel = [
    c.cylinder("Tube", 0.045, 0.98, (0, 0.5, 0), TMETAL, axis="Y", segments=24, radius_top=0.04),
    c.cylinder("Collar", 0.062, 0.1, (0, 0.06, 0), TMETAL, axis="Y", segments=20),
    c.cylinder("MuzzleRing", 0.048, 0.04, (0, 0.97, 0), TMETAL, axis="Y", segments=20),
]
barrel_ob = c.join(barrel, "Barrel")
barrel_ob.parent = turret_ob
barrel_ob.location = (0, 0.5, 0.13)
c.empty("Muzzle", (0, 1.0, 0), parent=barrel_ob)

# --- Texture + export ------------------------------------------------------------------------
parts = [hull_ob, turret_ob, barrel_ob]
bake.unwrap(parts)
bake.bake(parts, OUT_DIR, "sherman", size=SIZE)
if PREVIEW:
    c.render_preview(PREVIEW, target=(0, 0.1, 0.5), distance=4.0, azimuth=145)
c.export_glb(os.path.join(OUT_DIR, "sherman_hd.glb"))
print("EXPORTED", OUT_DIR)
