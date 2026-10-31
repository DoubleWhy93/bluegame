"""Defence turrets: Gun, AA, Cannon, Mortar, Flame Bunker and Missile Rack, modelled and pre-rendered to sheets.

Run:  blender -b --python tools/blender/turrets.py -- <out_dir> [kinds,comma,separated] [samples] [dirs]
      e.g. blender -b --python tools/blender/turrets.py -- assets/sprites gun,aa,cannon,mortar,flame,missile

Each turret is a static base (rendered once, with its ground shadow) and a head that turns in 32
directions about its pivot (frame 0 facing north, counter-clockwise), rendered once per team colour.
Writes turret_<kind>_base.png / _base_n.png, turret_<kind>_head_player.png / _enemy.png / _head_n.png
and turret_<kind>.json (frame sizes, anchors, pivot height, muzzle offset).

- gun:    sandbagged concrete pad, steel pedestal; squat welded box head with twin drum-fed cannons.
- aa:     concrete pad with a jacked steel deck; head with two twin-barrel pods raised 40 degrees and a
          tilted radar panel on a mast.
- cannon: raised concrete emplacement ring; low faceted casemate with one long, heavy braked barrel and a
          stowage bustle.
- mortar: sunken sandbagged pit with shell crates; one fat tube raised 55 degrees on a bipod.
- flame:  low concrete dome with fuel drums at the back; small cupola with twin nozzles and a pilot light.
- missile: pedestal mount with two tilted launcher boxes showing warheads, and a small radar panel.
"""
import math
import os
import random
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import common as c  # noqa: E402
import render_setup  # noqa: E402
import unit_sheets as us  # noqa: E402

args = c.script_args()
OUT = os.path.abspath(args[0] if args else "assets/sprites")
KINDS = args[1].split(",") if len(args) > 1 else ["gun", "aa", "cannon", "mortar", "flame", "missile"]
SAMPLES = int(args[2]) if len(args) > 2 else 64
DIRS = int(args[3]) if len(args) > 3 else 32  # fewer for quick test renders
PAINT = (0.17, 0.16, 0.1)  # dull khaki, close to the Scrapper's drab


def mats():
    return dict(
        paint=c.material("Paint", (0.45, 0.43, 0.3), 0.3, 0.6),
        paint2=c.material("Paint2", (0.35, 0.33, 0.24), 0.3, 0.6),
        patch=c.material("Patch", (0.3, 0.3, 0.28), 0.5, 0.5),
        rust=c.material("Rust", (0.4, 0.17, 0.08), 0.4, 0.8),
        metal=c.material("Metal", (0.2, 0.2, 0.2), 0.9, 0.45),
        rubber=c.material("Rubber", (0.05, 0.05, 0.05), 0.0, 0.9),
        light=c.material("Light", (1.0, 0.9, 0.7), 0.0, 0.3, emission=(1.0, 0.85, 0.6)),
        team=c.material("TeamMark", (0.1, 0.42, 0.95), 0.2, 0.5),
        dark=c.material("InsigniaDark", (0.05, 0.05, 0.05), 0.0, 0.7),
        hazard=c.material("Hazard", (0.8, 0.6, 0.05), 0.0, 0.6),
        sandbag=c.material("Sandbag", (0.4, 0.36, 0.25), 0.0, 0.95),
        concrete=c.material("Concrete", (0.45, 0.44, 0.42), 0.0, 0.95),
        wood=c.material("Wood", (0.35, 0.25, 0.15), 0.0, 0.85),
        glass=c.material("Glass", (0.05, 0.07, 0.1), 0.8, 0.15),
    )


# --- Shared parts ------------------------------------------------------------------------------------


def octagon(r, rot=22.5):
    return [(r * math.cos(math.radians(rot + 45 * i)), r * math.sin(math.radians(rot + 45 * i))) for i in range(8)]


def sandbag_ring(parts, M, radius, z0, layers=2, count=18, gap=None, bag=(0.27, 0.15, 0.1)):
    """Stacked, staggered sandbags round a circle; `gap` = (from_deg, to_deg) is left open."""
    for layer in range(layers):
        for i in range(count):
            a = 360.0 * (i + 0.5 * (layer % 2)) / count
            if gap and gap[0] <= a <= gap[1]:
                continue
            ar = math.radians(a)
            r = radius - layer * 0.03
            parts.append(c.box(f"Bag{layer}_{i}", (bag[0] * random.uniform(0.92, 1.05), bag[1], bag[2]),
                               (r * math.cos(ar), r * math.sin(ar), z0 + bag[2] * (0.45 + 0.9 * layer)),
                               M["sandbag"], bevel=0.035,
                               rot=(random.uniform(-4, 4), random.uniform(-4, 4), a + 90 + random.uniform(-6, 6))))


def hazard_band(parts, M, radius, z, height, count=20, thick=0.012):
    """Ring of alternating yellow / black chevron tiles round a cylinder."""
    for i in range(count):
        a = 360.0 * i / count
        ar = math.radians(a)
        w = 2 * math.pi * radius / count * 1.02
        parts.append(c.box(f"Haz{i}", (w, thick, height), (radius * math.cos(ar), radius * math.sin(ar), z),
                           M["hazard"] if i % 2 == 0 else M["dark"], bevel=0.0, rot=(0, 0, a + 90)))


def bolts(parts, M, radius, z, count=12, size=0.03):
    for i in range(count):
        ar = 2 * math.pi * i / count
        parts.append(c.cylinder(f"Bolt{i}_{z}", size / 2, size, (radius * math.cos(ar), radius * math.sin(ar), z),
                                M["metal"], segments=6, bevel=0.0))


def cable(parts, M, pts, r=0.022):
    """Rubber cable laid along a polyline of (x, y, z) points."""
    for i in range(len(pts) - 1):
        a, b = Vector(pts[i]), Vector(pts[i + 1])
        d = b - a
        ob = c.cylinder(f"Cable{i}_{a.x:.2f}", r, d.length + r, (a + b) / 2, M["rubber"], segments=8, bevel=0.0)
        ob.rotation_mode = "QUATERNION"
        ob.rotation_quaternion = d.to_track_quat("Z", "Y")
        parts.append(ob)


def crate(parts, M, loc, size=(0.3, 0.2, 0.18), rot=0.0, mat="paint2"):
    parts.append(c.box(f"Crate{loc}", size, (loc[0], loc[1], loc[2] + size[2] / 2), M[mat], bevel=0.012,
                       rot=(0, 0, rot)))
    parts.append(c.box(f"CrateLid{loc}", (size[0] + 0.01, size[1] + 0.01, 0.025),
                       (loc[0], loc[1], loc[2] + size[2] - 0.01), M["metal"], bevel=0.004, rot=(0, 0, rot)))


def hinge(objs, angle_deg, pivot):
    """Rotate already placed parts about the X axis through `pivot` (positive = raise the +Y end)."""
    R = Matrix.Rotation(math.radians(angle_deg), 4, "X")
    p = Vector(pivot)
    for ob in objs:
        ob.rotation_mode = "XYZ"
        mw = Matrix.Translation(p) @ R @ Matrix.Translation(-p) @ ob.matrix_basis
        ob.matrix_basis = mw


def lamp(parts, M, loc, facing=0.0):
    x, y, z = loc
    parts.append(c.cylinder(f"LampBody{loc}", 0.045, 0.07, loc, M["metal"], axis="Y", segments=12,
                            rot=(0, 0, facing)))
    fx, fy = -math.sin(math.radians(facing)) * 0.04, math.cos(math.radians(facing)) * 0.04
    parts.append(c.cylinder(f"LampLens{loc}", 0.037, 0.015, (x + fx, y + fy, z), M["light"], axis="Y", segments=12,
                            rot=(0, 0, facing)))


# --- Gun Turret --------------------------------------------------------------------------------------


def build_gun(M):
    random.seed(3)
    b = []
    b.append(c.poly_z("Pad", octagon(0.84), 0.0, 0.1, M["concrete"], top_scale=0.97, bevel=0.02))
    sandbag_ring(b, M, 0.7, 0.1, layers=2, count=18, gap=(240, 300))
    b.append(c.cylinder("Flange", 0.42, 0.05, (0, 0, 0.125), M["metal"], segments=24))
    bolts(b, M, 0.39, 0.155, count=10)
    b.append(c.cylinder("Pedestal", 0.33, 0.36, (0, 0, 0.3), M["paint"], segments=24, radius_top=0.3))
    hazard_band(b, M, 0.305, 0.43, 0.08, count=18)
    b.append(c.cylinder("Ring", 0.33, 0.05, (0, 0, 0.5), M["metal"], segments=24))
    b.append(c.box("Hatch", (0.18, 0.02, 0.2), (0.0, -0.325, 0.28), M["patch"], bevel=0.004, rot=(-6, 0, 0)))
    crate(b, M, (-0.12, -0.6, 0.1), rot=8)
    crate(b, M, (0.2, -0.62, 0.1), size=(0.22, 0.18, 0.14), rot=-12, mat="rust")
    cable(b, M, [(0.05, -0.31, 0.16), (0.12, -0.45, 0.11), (0.32, -0.55, 0.11), (0.45, -0.62, 0.11)])
    base = c.join(b, "Base")

    PIV = 0.53
    h = []
    h.append(c.cylinder("Turntable", 0.3, 0.06, (0, 0, 0.03), M["metal"], segments=24))
    h.append(c.profile_x("Body", [(-0.32, 0.05), (-0.34, 0.3), (0.1, 0.36), (0.33, 0.22), (0.35, 0.07)],
                         0.52, M["paint"], bevel=0.018))
    # Front armour plate with welded seam and a hazard-striped lower lip.
    h.append(c.box("FrontPlate", (0.44, 0.04, 0.2), (0, 0.33, 0.16), M["paint2"], bevel=0.01, rot=(-30, 0, 0)))
    for i in range(6):
        h.append(c.box(f"LipHaz{i}", (0.07, 0.012, 0.06), (-0.18 + i * 0.072, 0.365, 0.075),
                       M["hazard"] if i % 2 == 0 else M["dark"], bevel=0.0, rot=(0, 35, 0)))
    for side in (-1, 1):
        # Drum magazines and the cannons either side of the body.
        h.append(c.cylinder(f"Drum{side}", 0.12, 0.1, (0.33 * side, -0.06, 0.2), M["metal"], axis="X", segments=20))
        h.append(c.cylinder(f"DrumCap{side}", 0.06, 0.11, (0.335 * side, -0.06, 0.2), M["patch"], axis="X",
                            segments=12))
        h.append(c.box(f"GunBox{side}", (0.11, 0.3, 0.12), (0.25 * side, 0.22, 0.2), M["metal"], bevel=0.012))
        h.append(c.cylinder(f"Sleeve{side}", 0.045, 0.2, (0.25 * side, 0.44, 0.2), M["metal"], axis="Y", segments=14))
        h.append(c.cylinder(f"Barrel{side}", 0.026, 0.52, (0.25 * side, 0.68, 0.2), M["metal"], axis="Y",
                            segments=12))
        h.append(c.cylinder(f"Hider{side}", 0.04, 0.11, (0.25 * side, 0.93, 0.2), M["metal"], axis="Y", segments=8))
        h.append(c.box(f"TeamSide{side}", (0.012, 0.34, 0.14), (0.262 * side, -0.1, 0.2), M["team"], bevel=0.0))
    # Roof: sight block with glass, hatch, team chevron, spotlight, whip antenna.
    h.append(c.box("Sight", (0.14, 0.12, 0.08), (-0.1, 0.12, 0.38), M["paint2"], bevel=0.01))
    h.append(c.box("SightGlass", (0.1, 0.01, 0.045), (-0.1, 0.182, 0.385), M["glass"], bevel=0.0))
    h.append(c.cylinder("RoofHatch", 0.09, 0.03, (0.1, -0.12, 0.345), M["patch"], segments=14))
    h.append(c.box("TeamRoof", (0.5, 0.14, 0.008), (0.0, -0.2, 0.332), M["team"], bevel=0.0, rot=(-8, 0, 0)))
    lamp(h, M, (0.14, 0.15, 0.4))
    h.append(c.box("Antenna", (0.01, 0.01, 0.45), (-0.24, -0.26, 0.5), M["metal"], bevel=0.0))
    h.append(c.box("AntennaBase", (0.05, 0.05, 0.04), (-0.24, -0.26, 0.29), M["metal"], bevel=0.004))
    head = c.join(h, "Head")
    head.location = (0, 0, PIV)
    muzzle = [0.985, PIV + 0.2]
    return base, head, PIV, muzzle


# --- AA Turret ---------------------------------------------------------------------------------------


def build_aa(M):
    random.seed(5)
    b = []
    b.append(c.box("Pad", (1.5, 1.5, 0.1), (0, 0, 0.05), M["concrete"], bevel=0.02))
    # Jacked steel deck on four splayed legs.
    b.append(c.box("Deck", (0.86, 0.86, 0.07), (0, 0, 0.5), M["paint"], bevel=0.012))
    for i in range(4):
        x, y = (0.55 if i in (0, 3) else -0.55), (0.55 if i < 2 else -0.55)
        b.append(c.box(f"Foot{i}", (0.2, 0.2, 0.04), (x, y, 0.12), M["metal"], bevel=0.006))
        leg = c.cylinder(f"Leg{i}", 0.04, 0.6, (x * 0.68, y * 0.68, 0.31), M["metal"], segments=10)
        leg.rotation_euler = (math.radians(-28 * (1 if y > 0 else -1) * 0.7), math.radians(28 * (1 if x > 0 else -1) * 0.7), 0)
        b.append(leg)
        b.append(c.cylinder(f"Jack{i}", 0.06, 0.12, (x * 0.8, y * 0.8, 0.2), M["paint2"], segments=10))
    b.append(c.cylinder("Column", 0.2, 0.42, (0, 0, 0.3), M["paint2"], segments=20))
    # Hazard edge round the deck.
    for side in range(4):
        for i in range(8):
            t = -0.39 + i * 0.111
            mat = M["hazard"] if i % 2 == 0 else M["dark"]
            if side < 2:
                loc = (t, 0.435 * (1 if side == 0 else -1), 0.5)
                size = (0.111, 0.012, 0.07)
            else:
                loc = (0.435 * (1 if side == 2 else -1), t, 0.5)
                size = (0.012, 0.111, 0.07)
            b.append(c.box(f"DeckHaz{side}_{i}", size, loc, mat, bevel=0.0))
    b.append(c.cylinder("Ring", 0.34, 0.05, (0, 0, 0.555), M["metal"], segments=24))
    # Sandbags at the two front corners, ready-ammo crates and a generator box at the back.
    for k, (cx, cy, a) in enumerate(((0.55, 0.55, 45), (-0.55, 0.55, 135), (0.62, -0.1, 90))):
        for j in range(5):
            off = (j - 2) * 0.24
            ar = math.radians(a + 90)
            for layer in range(2 if j % 2 == 0 else 1):
                b.append(c.box(f"CBag{k}{j}{layer}", (0.25, 0.15, 0.1),
                               (cx + off * math.cos(ar) * 0.9, cy + off * math.sin(ar) * 0.9, 0.15 + layer * 0.09),
                               M["sandbag"], bevel=0.035, rot=(0, random.uniform(-4, 4), a + 90 + random.uniform(-8, 8))))
    crate(b, M, (-0.5, -0.5, 0.1), size=(0.34, 0.24, 0.24), rot=4, mat="paint2")
    crate(b, M, (-0.18, -0.6, 0.1), size=(0.2, 0.16, 0.14), rot=-10, mat="rust")
    b.append(c.box("Generator", (0.3, 0.22, 0.26), (0.45, -0.52, 0.23), M["rust"], bevel=0.015))
    b.append(c.cylinder("GenExhaust", 0.025, 0.16, (0.53, -0.58, 0.42), M["metal"], segments=8))
    cable(b, M, [(0.35, -0.45, 0.2), (0.2, -0.32, 0.11), (0.0, -0.22, 0.11), (0.0, -0.18, 0.3)])
    lamp(b, M, (-0.43, 0.43, 0.58), facing=45)
    base = c.join(b, "Base")

    PIV = 0.58
    h = []
    h.append(c.cylinder("Platform", 0.36, 0.07, (0, 0, 0.035), M["paint"], segments=28))
    hazard_band(h, M, 0.362, 0.035, 0.04, count=20, thick=0.008)
    h.append(c.box("Cradle", (0.3, 0.34, 0.24), (0, 0.02, 0.19), M["paint"], bevel=0.02))
    h.append(c.box("Seat", (0.16, 0.14, 0.12), (0, -0.2, 0.15), M["paint2"], bevel=0.015))
    h.append(c.box("TeamCradle", (0.31, 0.3, 0.01), (0, 0.02, 0.315), M["team"], bevel=0.0))
    HZ = 0.22
    pods = []
    for side in (-1, 1):
        x = 0.25 * side
        pods.append(c.cylinder(f"Trunnion{side}", 0.06, 0.12, (0.18 * side, 0.02, HZ), M["metal"], axis="X",
                               segments=14))
        pods.append(c.box(f"Pod{side}", (0.17, 0.42, 0.17), (x, 0.0, HZ), M["paint"], bevel=0.02))
        pods.append(c.box(f"PodTeam{side}", (0.01, 0.34, 0.15), (x + 0.088 * side, 0.0, HZ), M["team"], bevel=0.0))
        pods.append(c.box(f"AmmoBox{side}", (0.13, 0.18, 0.14), (x + 0.12 * side, -0.1, HZ - 0.04), M["metal"],
                          bevel=0.01))
        for k in (-1, 1):
            bx = x + 0.045 * k
            pods.append(c.cylinder(f"Shroud{side}{k}", 0.035, 0.16, (bx, 0.28, HZ), M["metal"], axis="Y", segments=12))
            pods.append(c.cylinder(f"AABarrel{side}{k}", 0.019, 0.42, (bx, 0.55, HZ), M["metal"], axis="Y",
                                   segments=10))
            pods.append(c.cylinder(f"AAHider{side}{k}", 0.028, 0.07, (bx, 0.77, HZ), M["metal"], axis="Y",
                                   segments=8))
    hinge(pods, 40, (0, 0.0, HZ))
    h += pods
    # Radar mast at the back with a tilted search panel and a small sensor dome.
    h.append(c.box("Mast", (0.05, 0.05, 0.42), (0, -0.28, 0.36), M["metal"], bevel=0.004))
    radar = [c.box("RadarPanel", (0.46, 0.035, 0.22), (0, -0.3, 0.62), M["paint2"], bevel=0.008),
             c.box("RadarFace", (0.42, 0.01, 0.18), (0, -0.28, 0.62), M["dark"], bevel=0.0)]
    for i in range(5):
        radar.append(c.box(f"RadarRib{i}", (0.008, 0.012, 0.18), (-0.16 + i * 0.08, -0.272, 0.62), M["metal"],
                           bevel=0.0))
    hinge(radar, -20, (0, -0.3, 0.62))
    h += radar
    h.append(us.lathe("SensorDome", [(0.0, 0.0), (0.06, 0.0), (0.06, 0.03), (0.045, 0.07), (0.0, 0.08)],
                     M["glass"], segments=16, loc=(0.14, -0.2, 0.32)))
    h.append(c.cylinder("BeaconBody", 0.02, 0.04, (0, -0.28, 0.75), M["metal"], segments=8))
    h.append(c.cylinder("Beacon", 0.022, 0.03, (0, -0.28, 0.785), M["light"], segments=8))
    head = c.join(h, "Head")
    head.location = (0, 0, PIV)
    # Muzzle: barrel tips at y=0.805 from the hinge before it is raised 40 degrees.
    L = 0.805
    muzzle = [round(L * math.cos(math.radians(40)), 3), round(PIV + HZ + L * math.sin(math.radians(40)), 3)]
    return base, head, PIV, muzzle


# --- Cannon ------------------------------------------------------------------------------------------


def build_cannon(M):
    random.seed(9)
    b = []
    b.append(c.poly_z("Pad", octagon(0.95), 0.0, 0.1, M["concrete"], top_scale=0.97, bevel=0.02))
    # Raised emplacement ring wall with a steel turret ring on top.
    b.append(us.lathe("Wall", [(0.5, 0.1), (0.8, 0.1), (0.74, 0.36), (0.5, 0.36), (0.5, 0.1)], M["concrete"],
                      segments=8, bevel=0.0))
    b[-1].rotation_euler = (0, 0, math.radians(22.5))
    b.append(c.cylinder("Floor", 0.5, 0.04, (0, 0, 0.34), M["metal"], segments=24))
    b.append(c.cylinder("Ring", 0.56, 0.05, (0, 0, 0.375), M["metal"], segments=28))
    bolts(b, M, 0.6, 0.405, count=16, size=0.035)
    for i in range(8):
        a = 22.5 + 45 * i
        ar = math.radians(a + 22.5)
        # Hazard chevrons on alternate faces of the wall.
        if i % 2 == 0:
            for k in range(3):
                off = (k - 1) * 0.16
                tx, ty = -math.sin(ar), math.cos(ar)
                r = 0.77
                b.append(c.box(f"WallHaz{i}{k}", (0.08, 0.012, 0.2),
                               (r * math.cos(ar) + tx * off, r * math.sin(ar) + ty * off, 0.23),
                               M["hazard"], bevel=0.0, rot=(-12, 30, a + 22.5 + 90)))
    # Sandbags against the back of the wall, ammo crates, shell casings and a cable to a junction box.
    sandbag_ring(b, M, 0.88, 0.1, layers=1, count=26, gap=(330, 600))
    for (x, y, r) in ((-0.62, -0.62, 40), (0.68, -0.52, -30)):
        crate(b, M, (x, y, 0.1), size=(0.32, 0.18, 0.16), rot=r, mat="paint2")
    for k in range(4):
        b.append(c.cylinder(f"Casing{k}", 0.03, 0.18, (-0.3 + k * 0.07, -0.86, 0.13), M["patch"], axis="X",
                            segments=10, rot=(0, 0, 60 + k * 17)))
    b.append(c.box("Junction", (0.16, 0.08, 0.2), (0.0, -0.81, 0.2), M["paint2"], bevel=0.008))
    cable(b, M, [(0.0, -0.78, 0.16), (0.2, -0.86, 0.11), (0.45, -0.8, 0.11)])
    lamp(b, M, (0.6, 0.38, 0.4), facing=-45)
    base = c.join(b, "Base")

    PIV = 0.4
    h = []
    # Low faceted casemate, narrower at the front, with a stowage bustle at the back.
    h.append(c.poly_z("Casemate", [(-0.54, -0.42), (0.54, -0.42), (0.6, 0.0), (0.42, 0.42), (-0.42, 0.42),
                                   (-0.6, 0.0)], 0.0, 0.36, M["paint"], top_scale=0.72, bevel=0.02))
    h.append(c.poly_z("Skirt", [(-0.56, -0.45), (0.56, -0.45), (0.63, 0.0), (0.44, 0.45), (-0.44, 0.45),
                                (-0.63, 0.0)], 0.0, 0.07, M["paint2"], bevel=0.008))
    h.append(c.box("Bustle", (0.82, 0.32, 0.26), (0, -0.56, 0.16), M["paint"], bevel=0.02))
    for i in range(7):
        h.append(c.box(f"BustleHaz{i}", (0.1, 0.012, 0.14), (-0.33 + i * 0.11, -0.722, 0.16),
                       M["hazard"] if i % 2 == 0 else M["dark"], bevel=0.0, rot=(0, 35, 0)))
    h.append(c.box("Rack", (0.84, 0.3, 0.02), (0, -0.56, 0.3), M["metal"], bevel=0.003))
    h.append(c.cylinder("Tarp", 0.07, 0.6, (0.05, -0.6, 0.37), M["sandbag"], axis="X", segments=12))
    h.append(c.box("Jerry", (0.14, 0.08, 0.18), (-0.33, -0.56, 0.4), M["rust"], bevel=0.012))
    # Roof: commander cupola with vision blocks, periscope, team plate, searchlight, antenna.
    h.append(c.cylinder("Cupola", 0.14, 0.1, (-0.17, -0.12, 0.41), M["paint2"], segments=16))
    for i in range(5):
        a = math.radians(30 + i * 60)
        h.append(c.box(f"Vision{i}", (0.05, 0.02, 0.03), (-0.17 + 0.14 * math.cos(a), -0.12 + 0.14 * math.sin(a), 0.42),
                       M["glass"], bevel=0.0, rot=(0, 0, math.degrees(a) + 90)))
    h.append(c.cylinder("CupolaLid", 0.12, 0.03, (-0.17, -0.12, 0.475), M["metal"], segments=16))
    h.append(c.box("Periscope", (0.08, 0.1, 0.1), (0.18, 0.12, 0.4), M["metal"], bevel=0.008))
    h.append(c.box("PeriGlass", (0.06, 0.01, 0.04), (0.18, 0.172, 0.41), M["glass"], bevel=0.0))
    for side in (-1, 1):
        h.append(c.box(f"TeamFlank{side}", (0.01, 0.56, 0.16), (0.545 * side, -0.05, 0.17), M["team"], bevel=0.0,
                       rot=(0, -10 * side, 0)))
    h.append(c.box("TeamRoof", (0.24, 0.16, 0.008), (0.17, -0.16, 0.362), M["team"], bevel=0.0))
    lamp(h, M, (0.32, 0.2, 0.3))
    h.append(c.box("Antenna", (0.012, 0.012, 0.6), (0.34, -0.66, 0.6), M["metal"], bevel=0.0))
    # Mantlet and the long gun: thick tube, bore evacuator, recoil cylinders, slotted muzzle brake.
    GZ = 0.2
    h.append(c.cylinder("Mantlet", 0.16, 0.42, (0, 0.42, GZ), M["paint2"], axis="X", segments=20))
    h.append(c.box("MantletPlate", (0.4, 0.1, 0.28), (0, 0.5, GZ), M["paint"], bevel=0.03))
    for side in (-1, 1):
        h.append(c.cylinder(f"Recoil{side}", 0.035, 0.36, (0.09 * side, 0.7, GZ + 0.08), M["metal"], axis="Y",
                            segments=10))
    h.append(c.cylinder("Sleeve", 0.075, 0.34, (0, 0.7, GZ), M["metal"], axis="Y", segments=18))
    h.append(c.cylinder("Tube", 0.05, 1.3, (0, 1.4, GZ), M["metal"], axis="Y", segments=18, radius_top=0.044))
    h.append(c.cylinder("Evacuator", 0.075, 0.24, (0, 1.32, GZ), M["metal"], axis="Y", segments=18))
    h.append(c.box("Brake", (0.17, 0.2, 0.12), (0, 2.08, GZ), M["metal"], bevel=0.015))
    for side in (-1, 1):
        for k in range(2):
            h.append(c.box(f"BrakeSlot{side}{k}", (0.01, 0.04, 0.08), (0.086 * side, 2.03 + k * 0.08, GZ),
                           M["dark"], bevel=0.0))
    head = c.join(h, "Head")
    head.location = (0, 0, PIV)
    muzzle = [2.18, PIV + GZ]
    return base, head, PIV, muzzle


def build_mortar(M):
    b = []
    # A sunken pit: concrete rim, sandbags round it, a dark floor, shell crates by the wall.
    b.append(c.poly_z("Pad", octagon(0.98), 0.0, 0.1, M["concrete"], bevel=0.02))
    b.append(c.poly_z("Rim", octagon(0.86), 0.1, 0.1, M["concrete"], bevel=0.015))
    b.append(c.poly_z("Floor", octagon(0.66), 0.2, 0.012, M["dark"], bevel=0.0))
    sandbag_ring(b, M, 0.8, 0.2, layers=2, count=20, gap=(250, 290))
    for (x, y, r) in ((-0.42, -0.34, 25), (0.42, -0.36, -20)):
        crate(b, M, (x, y, 0.27), size=(0.26, 0.16, 0.13), rot=r, mat="paint2")
    for k in range(3):
        b.append(c.cylinder(f"Round{k}", 0.04, 0.26, (-0.1 + k * 0.1, -0.5, 0.34), M["hazard"], segments=10))
    base = c.join(b, "Base")

    PIV = 0.26
    h = []
    h.append(c.cylinder("Baseplate", 0.3, 0.05, (0, 0, 0.03), M["metal"], segments=20))
    h.append(c.cylinder("Ring", 0.2, 0.08, (0, 0, 0.09), M["paint2"], segments=20))
    h.append(c.box("TeamPlate", (0.34, 0.14, 0.012), (0, -0.2, 0.13), M["team"], bevel=0.0))
    # One fat tube raised 55 degrees on a bipod.
    tilt = 55.0
    L = 1.15
    a = math.radians(tilt)
    ty, tz = math.cos(a) * L, math.sin(a) * L
    h.append(c.cylinder("Tube", 0.095, L, (0, ty / 2, 0.08 + tz / 2), M["paint"], axis="Y", segments=20,
                        rot=(tilt, 0, 0)))
    h.append(c.cylinder("Band", 0.115, 0.09, (0, ty * 0.45, 0.08 + tz * 0.45), M["team"], axis="Y", segments=20,
                        rot=(tilt, 0, 0)))
    h.append(c.cylinder("Lip", 0.115, 0.07, (0, ty, 0.08 + tz), M["metal"], axis="Y", segments=20, rot=(tilt, 0, 0)))
    for side in (-1, 1):
        h.append(c.cylinder(f"Bipod{side}", 0.022, 0.72, (0.17 * side, 0.3, 0.3), M["metal"], axis="Z", segments=8,
                            rot=(-20, 14 * side, 0)))
    head = c.join(h, "Head")
    head.location = (0, 0, PIV)
    muzzle = [ty, PIV + 0.08 + tz]
    return base, head, PIV, muzzle


def build_flame(M):
    b = []
    # A low, thick concrete dome half sunk in the ground: nearly all of it is the base.
    b.append(c.poly_z("Pad", octagon(1.0), 0.0, 0.12, M["concrete"], bevel=0.02))
    b.append(c.poly_z("Dome", octagon(0.82), 0.12, 0.42, M["concrete"], top_scale=0.72, bevel=0.03))
    b.append(c.poly_z("DomeTop", octagon(0.6), 0.54, 0.1, M["concrete"], top_scale=0.8, bevel=0.02))
    # Fuel drums and a pipe into the back of the bunker.
    for k, (x, y) in enumerate(((-0.72, -0.62), (-0.46, -0.76), (-0.2, -0.84))):
        b.append(c.cylinder(f"Drum{k}", 0.13, 0.36, (x, y, 0.3), M["rust"], segments=16))
        b.append(c.box(f"DrumBand{k}", (0.2, 0.012, 0.04), (x + 0.02, y - 0.125, 0.33), M["hazard"], bevel=0.0,
                       rot=(0, 0, 20)))
    cable(b, M, [(-0.46, -0.72, 0.46), (-0.3, -0.66, 0.5), (-0.1, -0.56, 0.45)])
    sandbag_ring(b, M, 0.94, 0.12, layers=1, count=24, gap=(190, 290))
    base = c.join(b, "Base")

    PIV = 0.64
    h = []
    h.append(c.cylinder("Collar", 0.36, 0.1, (0, 0, 0.05), M["metal"], segments=24))
    h.append(c.poly_z("Cupola", octagon(0.33), 0.08, 0.2, M["paint"], top_scale=0.75, bevel=0.02))
    h.append(c.box("TeamRoof", (0.3, 0.3, 0.008), (0, -0.03, 0.283), M["team"], bevel=0.0))
    for side in (-1, 1):
        h.append(c.box(f"TeamSide{side}", (0.012, 0.3, 0.1), (0.33 * side, -0.02, 0.17), M["team"], bevel=0.0,
                       rot=(0, -12 * side, 0)))
    # Two stubby flame nozzles with a pilot light.
    for side in (-1, 1):
        x = 0.1 * side
        h.append(c.cylinder(f"Pipe{side}", 0.05, 0.5, (x, 0.5, 0.16), M["metal"], axis="Y", segments=14))
        h.append(c.cylinder(f"Nozzle{side}", 0.07, 0.14, (x, 0.78, 0.16), M["rust"], axis="Y", segments=14,
                            radius_top=0.09))
    h.append(c.cylinder("Pilot", 0.025, 0.05, (0, 0.74, 0.25), M["light"], axis="Y", segments=10))
    head = c.join(h, "Head")
    head.location = (0, 0, PIV)
    muzzle = [0.88, PIV + 0.16]
    return base, head, PIV, muzzle


def build_missile(M):
    b = []
    b.append(c.poly_z("Pad", octagon(0.98), 0.0, 0.1, M["concrete"], bevel=0.02))
    b.append(c.cylinder("Pedestal", 0.34, 0.34, (0, 0, 0.26), M["paint2"], segments=24))
    b.append(c.cylinder("Bearing", 0.42, 0.06, (0, 0, 0.42), M["metal"], segments=24))
    hazard_band(b, M, 0.92, 0.11, 0.05)
    for (x, y, r) in ((0.62, -0.5, 30), (-0.66, -0.42, -25)):
        crate(b, M, (x, y, 0.1), size=(0.42, 0.16, 0.16), rot=r, mat="paint2")
    base = c.join(b, "Base")

    PIV = 0.45
    h = []
    h.append(c.box("Cradle", (0.5, 0.5, 0.2), (0, -0.05, 0.12), M["paint"], bevel=0.02))
    h.append(c.box("TeamBack", (0.5, 0.012, 0.14), (0, -0.31, 0.13), M["team"], bevel=0.0))
    # A tilted launcher box each side, four tubes showing red warheads.
    tilt = 28.0
    a = math.radians(tilt)
    for side in (-1, 1):
        x = 0.4 * side
        h.append(c.box(f"Pod{side}", (0.3, 0.86, 0.3), (x, 0.1, 0.34), M["paint"], bevel=0.015, rot=(tilt, 0, 0)))
        h.append(c.box(f"PodStripe{side}", (0.31, 0.1, 0.31), (x, -0.1, 0.235), M["team"], bevel=0.0, rot=(tilt, 0, 0)))
        h.append(c.box(f"PodArm{side}", (0.12, 0.2, 0.12), (0.26 * side, -0.05, 0.16), M["metal"], bevel=0.01))
        for i in range(2):
            for k in range(2):
                dx, dz = (i - 0.5) * 0.14, (k - 0.5) * 0.14
                fy, fz = 0.1 + math.cos(a) * 0.43 - math.sin(a) * dz, 0.34 + math.sin(a) * 0.43 + math.cos(a) * dz
                h.append(c.cylinder(f"Tip{side}{i}{k}", 0.05, 0.09, (x + dx, fy + 0.03, fz + 0.015), M["hazard"],
                                    axis="Y", segments=10, radius_top=0.012, rot=(tilt, 0, 0)))
    h.append(c.box("RadarMast", (0.05, 0.05, 0.4), (0, -0.14, 0.4), M["metal"], bevel=0.0))
    h.append(c.box("Radar", (0.34, 0.03, 0.16), (0, -0.12, 0.64), M["metal"], bevel=0.006, rot=(-12, 0, 0)))
    head = c.join(h, "Head")
    head.location = (0, 0, PIV)
    muzzle = [0.5, PIV + 0.55]
    return base, head, PIV, muzzle


BUILD = {"gun": build_gun, "aa": build_aa, "cannon": build_cannon, "mortar": build_mortar, "flame": build_flame,
         "missile": build_missile}


def run(kind):
    c.reset_scene()
    us._team_cache.clear()
    M = mats()
    base, head, piv, muzzle = BUILD[kind](M)
    us.weather([base], PAINT, 0.35)
    us.weather([head], PAINT, -1.0)
    name = f"turret_{kind}"
    pivot = (0.0, 0.0, piv)
    # Base: one frame, ground shadow, head hidden.
    head.hide_render = True
    bf = us.frame_size([base], base, (0, 0, 0), 1, margin=24)
    us.render_sheet([base], base, OUT, f"{name}_base", 1, bf, shadow=True, teams=False)
    head.hide_render = False
    base.hide_render = True
    # Head: camera centred on the pivot so the frame only needs to hold the head.
    hf = us.frame_size([head], head, pivot, DIRS, margin=6)
    us.render_sheet([head], head, OUT, f"{name}_head", DIRS, hf, target=pivot, shadow=False, teams=True)
    us.write_json(OUT, name, {
        "frame": [hf, hf], "frames": DIRS, "per_row": 8, "anchor": us.anchor((hf, hf), pivot),
        "pivot_height": piv, "muzzle": [round(muzzle[0], 3), round(muzzle[1], 3)],
        "base_frame": [bf, bf], "base_anchor": us.anchor((bf, bf), (0, 0, 0)),
    })


if __name__ == "__main__":
    t0 = time.time()
    us.SAMPLES = SAMPLES
    bpy.context.scene.render.engine = "CYCLES"
    for kind in KINDS:
        run(kind)
        print("TIME", kind, round(time.time() - t0, 1))
