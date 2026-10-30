"""Enemy roster: 4 wheeled vehicle types x 3 tiers, all in the Warden's family (faceted gunmetal hulls on
big tyres, red team stripes, bull bars, sensor masts, cargo racks).

Run:  blender -b --python tools/blender/vehicles_enemy.py -- <out_dir> [names...]
      e.g. blender -b --python tools/blender/vehicles_enemy.py -- assets/blender/vehicles enemy_siege_t3

Writes <out_dir>/enemy_<type>_t<tier>.glb for type in battle / flame / siege / flak and tier 1..3, built
like tank_warden.py: "Hull" (origin on the ground at the footprint centre, facing +Y), "Turret" (origin =
rotation pivot) with child "Barrel" and its child empty "Muzzle" at the weapon tip, placeholder material
names that sprites.py weathers. Also prints the smallest sprite frame that holds each vehicle.

Tiers: T1 light (~1.9 m, 6 small wheels, few details), T2 standard (~2.2 m, Warden-level), T3 heavy (~2.6 m,
8 wheels, wider and taller, appliqué armour, skirts, light bar, more gear).
- battle: T1 light cannon, T2 the Warden (twin autocannon + missile pod), T3 big turret with a long gun.
- flame:  stubby turret with a flared nozzle and a pilot light; pressurised fuel tanks on the back.
- siege:  howitzer raised 20 degrees on a rear rotating mount; stowed outrigger legs, recoil spade, shell racks.
- flak:   twin (T3 quad) autocannons raised 40 degrees and a radar dish (T3 adds a phased-array panel).
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

import common as c  # noqa: E402

args = c.script_args()
OUT = os.path.abspath(args[0] if args else "assets/blender/vehicles")
TYPES = ("battle", "flame", "siege", "flak")
ALL = [f"enemy_{t}_t{n}" for t in TYPES for n in (1, 2, 3)]
NAMES = args[1:] or ALL

# Per-tier hull scale relative to the Warden (x width, y length, z height), wheel count a side, tyre radius.
TIER = {
    1: dict(sx=0.9, sy=0.84, sz=0.9, wheels=3, tyre=0.19),
    2: dict(sx=1.0, sy=1.0, sz=1.0, wheels=3, tyre=0.21),
    3: dict(sx=1.14, sy=1.16, sz=1.1, wheels=4, tyre=0.225),
}


def mats():
    return dict(
        paint=c.material("Paint", (0.25, 0.27, 0.3), 0.3, 0.6),
        patch=c.material("Patch", (0.3, 0.3, 0.28), 0.5, 0.5),
        rust=c.material("Rust", (0.4, 0.17, 0.08), 0.4, 0.8),
        metal=c.material("Metal", (0.2, 0.2, 0.2), 0.9, 0.45),
        rubber=c.material("Rubber", (0.05, 0.05, 0.05), 0.0, 0.9),
        light=c.material("Light", (1.0, 0.95, 0.8), 0.0, 0.3, emission=(1.0, 0.95, 0.8)),
        flame=c.material("Light", (1.0, 0.95, 0.8), 0.0, 0.3, emission=(1.0, 0.95, 0.8)),
        team=c.material("TeamMark", (0.75, 0.12, 0.08), 0.2, 0.5),
        dark=c.material("InsigniaDark", (0.05, 0.05, 0.05), 0.0, 0.7),
        bone=c.material("Insignia", (0.6, 0.6, 0.53), 0.0, 0.6),
        canvas=c.material("Canvas", (0.36, 0.34, 0.24), 0.0, 0.95),
        wood=c.material("Wood", (0.35, 0.25, 0.15), 0.0, 0.85),
    )


def join_at(parts, name, origin=(0, 0, 0)):
    """Join parts into one object whose origin is `origin` (geometry stays where it was built)."""
    ob = c.join(parts, name)
    off = ob.matrix_world.translation - Vector(origin)
    ob.data.transform(Matrix.Translation(off))
    ob.matrix_world = Matrix.Translation(Vector(origin))
    return ob


def stripes(parts, M, name, n, size, start, step, rot=(0, 35, 0), mats_=("bone", "dark")):
    """Diagonal hazard stripes (bone white / black) along a line."""
    for i in range(n):
        loc = tuple(s + d * i for s, d in zip(start, step))
        parts.append(c.box(f"{name}{i}", size, loc, M[mats_[i % 2]], bevel=0.0, rot=rot))


# --- Hull ------------------------------------------------------------------------------------------


def hull(M, tier, kind):
    T = TIER[tier]
    sx, sy, sz = T["sx"], T["sy"], T["sz"]
    r = T["tyre"]
    h = []
    # Lower body between the wheels, faceted upper hull with sloped sides (the Warden's shape).
    h.append(c.profile_x("LowerBody", [(y * sy, z * sz) for y, z in (
        (-0.98, 0.3), (-0.98, 0.52), (0.92, 0.52), (0.98, 0.4), (0.86, 0.28), (-0.9, 0.26))], 0.78 * sx, M["paint"],
        bevel=0.015))
    h.append(c.poly_z("UpperHull", [(x * sx, y * sy) for x, y in (
        (-0.5, -0.98), (0.5, -0.98), (0.56, -0.7), (0.56, 0.42), (0.3, 0.98), (-0.3, 0.98), (-0.56, 0.42),
        (-0.56, -0.7))], 0.5 * sz, 0.24 * sz, M["paint"], top_scale=0.82, bevel=0.012))
    deck = 0.74 * sz
    wx = 0.56 * sx + (0.03 if tier == 3 else 0.0)
    ys = (-0.66, -0.06, 0.6) if T["wheels"] == 3 else (-0.78, -0.27, 0.24, 0.75)
    for side in (-1, 1):
        for i, y in enumerate(ys):
            y *= sy if T["wheels"] == 3 else 1.0
            h.append(c.cylinder(f"Tyre{side}{i}", r, 0.17 * sx, (wx * side, y, r), M["rubber"], axis="X", segments=22))
            h.append(c.cylinder(f"Rim{side}{i}", r * 0.52, 0.18 * sx, (wx * side, y, r), M["metal"], axis="X",
                                segments=8))
            for j in range(6):
                a = j * math.pi / 3
                h.append(c.box(f"Lug{side}{i}{j}", (0.172 * sx, 0.04, 0.03),
                               (wx * side, y + math.cos(a) * r * 0.975, r + math.sin(a) * r * 0.975), M["rubber"],
                               bevel=0.0, rot=(-math.degrees(a), 0, 0)))
            if tier < 3:
                h.append(c.box(f"Fender{side}{i}", (0.22 * sx, 0.5 * sy, 0.025), (wx * side + 0.02 * side, y,
                                                                                 r * 2 + 0.05), M["paint"],
                               bevel=0.005))
        # Red side stripe on the sloped hull side and a vision slit.
        h.append(c.box(f"SideStripe{side}", (0.012, 0.9 * sy, 0.05 * sz), (0.5 * sx * side, 0.0, 0.6 * sz),
                       M["team"], bevel=0.0, rot=(0, 18 * side, 0)))
        h.append(c.box(f"Vision{side}", (0.012, 0.12, 0.03), (0.49 * sx * side, 0.55 * sy, 0.66 * sz), M["dark"],
                       bevel=0.0, rot=(0, 18 * side, 0)))
        if tier == 3:
            # Heavy: armoured skirts over the wheels and appliqué plates on the hull sides.
            h.append(c.box(f"Skirt{side}", (0.03, 1.95, 0.22), ((wx + 0.12) * side, 0.0, 0.43), M["paint"],
                           bevel=0.008))
            for k, y in enumerate((-0.6, 0.0, 0.6)):
                h.append(c.box(f"SkirtBolt{side}{k}", (0.035, 0.36, 0.03), ((wx + 0.13) * side, y, 0.5), M["metal"],
                               bevel=0.0))
            h.append(c.box(f"Applique{side}", (0.04, 0.7, 0.16), (0.58 * sx * side, -0.35, 0.66), M["patch"],
                           bevel=0.006, rot=(0, 18 * side, 0)))
            h.append(c.box(f"SkirtStripe{side}", (0.012, 0.6, 0.06), ((wx + 0.137) * side, 0.55, 0.43), M["team"],
                           bevel=0.0))
    # Front: bull bar, headlights in cages, winch (T2+).
    fy = 0.98 * sy
    for side in (-1, 1):
        h.append(c.box(f"BullPost{side}", (0.05, 0.05, 0.32 * sz), (0.32 * sx * side, fy + 0.06, 0.38 * sz),
                       M["metal"], bevel=0.006))
        h.append(c.cylinder(f"Headlight{side}", 0.04, 0.05, (0.4 * sx * side, fy, 0.6 * sz), M["light"], axis="Y",
                            segments=12))
        h.append(c.box(f"LightCage{side}", (0.11, 0.02, 0.11), (0.4 * sx * side, fy + 0.04, 0.6 * sz), M["metal"],
                       bevel=0.002))
    h.append(c.box("BullBar", (0.8 * sx, 0.05, 0.05), (0, fy + 0.08, 0.52 * sz), M["metal"], bevel=0.008))
    h.append(c.box("BullBarLow", (0.8 * sx, 0.05, 0.05), (0, fy + 0.08, 0.32 * sz), M["metal"], bevel=0.008))
    if tier >= 2:
        h.append(c.cylinder("Winch", 0.06, 0.4, (0, fy, 0.42 * sz), M["rust"], axis="X", segments=14))
    if tier == 3:
        # Front glacis armour and a red chevron, extra driving lights on the bull bar.
        h.append(c.box("GlacisPlate", (0.62, 0.04, 0.2), (0, 0.98 * sy - 0.12, 0.66 * sz), M["patch"], bevel=0.006,
                       rot=(-50, 0, 0)))
        h.append(c.box("GlacisStripe", (0.62, 0.012, 0.05), (0, 0.98 * sy - 0.095, 0.69 * sz), M["team"], bevel=0.0,
                       rot=(-50, 0, 0)))
        for side in (-1, 1):
            h.append(c.cylinder(f"DriveLight{side}", 0.035, 0.04, (0.18 * side, fy + 0.11, 0.58 * sz), M["light"],
                                axis="Y", segments=12))
    # Driver hatch on the deck, engine louvres at the back (unless something sits there).
    h.append(c.box("DriverHatch", (0.3, 0.22, 0.025), (0, 0.6 * sy, deck + 0.005), M["patch"], bevel=0.005))
    if kind in ("battle", "flak"):
        for i in range(4 if tier > 1 else 3):
            h.append(c.box(f"Louvre{i}", (0.5 * sx, 0.04, 0.02), (0, (-0.52 - i * 0.08) * sy, deck + 0.005),
                           M["metal"], bevel=0.003, rot=(20, 0, 0)))
    if tier >= 2:
        h.append(c.box("PatchPlate", (0.012, 0.3, 0.16), (-0.53 * sx, -0.4 * sy, 0.62 * sz), M["rust"], bevel=0.002,
                       rot=(0, -18, 0)))
    # Rear gear by type.
    ry = -0.98 * sy
    if kind in ("battle", "flak"):
        if tier == 1:
            h.append(c.box("Jerry", (0.12, 0.07, 0.17), (0.25, ry - 0.04, 0.45 * sz), M["rust"], bevel=0.01))
        else:
            h.append(c.box("RackFloor", (0.9 * sx, 0.3, 0.025), (0, ry - 0.12, 0.5 * sz), M["metal"], bevel=0.003))
            for side in (-1, 1):
                h.append(c.box(f"RackPost{side}", (0.025, 0.025, 0.2), (0.44 * sx * side, ry - 0.26, 0.6 * sz),
                               M["metal"], bevel=0.0))
            h.append(c.box("RackRail", (0.9 * sx, 0.025, 0.025), (0, ry - 0.26, 0.7 * sz), M["metal"], bevel=0.0))
            h.append(c.box("Crate", (0.3, 0.22, 0.18), (-0.22 * sx, ry - 0.12, 0.6 * sz), M["wood"], bevel=0.01))
            h.append(c.box("Tarp", (0.34, 0.24, 0.14), (0.2 * sx, ry - 0.12, 0.58 * sz), M["canvas"], bevel=0.04))
            if tier == 3:
                h.append(c.cylinder("SpareTyre", r, 0.16, (0, ry - 0.08, 0.62), M["rubber"], axis="Y",
                                    segments=22))
                h.append(c.cylinder("SpareRim", r * 0.5, 0.17, (0, ry - 0.08, 0.62), M["metal"], axis="Y",
                                    segments=8))
    if kind == "flak":
        # Ammo bins and a generator on the deck behind the mount.
        h.append(c.box("Generator", (0.3 * sx, 0.26, 0.2), (-0.22 * sx, -0.55 * sy, deck + 0.1), M["paint"],
                       bevel=0.012))
        h.append(c.box("AmmoBin", (0.22, 0.2, 0.16), (0.24 * sx, -0.58 * sy, deck + 0.08), M["metal"], bevel=0.01))
    if kind == "flame":
        flame_tanks(h, M, tier, sx, sy, deck)
    if kind == "siege":
        siege_gear(h, M, tier, sx, sy, sz, deck, r, wx)
    return join_at(h, "Hull"), deck


def flame_tanks(h, M, tier, sx, sy, deck):
    """Pressurised fuel tanks lying along the back deck, with hazard bands, a frame and feed pipes."""
    n = {1: 1, 2: 2, 3: 3}[tier]
    rad = {1: 0.2, 2: 0.17, 3: 0.17}[tier]
    length = 0.95 * sy
    yc = -0.45 * sy
    xs = [0.0] if n == 1 else ([-0.2 * sx, 0.2 * sx] if n == 2 else [-0.36 * sx, 0.0, 0.36 * sx])
    for k, x in enumerate(xs):
        z = deck + rad + 0.04 + (0.06 if n == 3 and k == 1 else 0.0)
        h.append(c.cylinder(f"Tank{k}", rad, length, (x, yc, z), M["rust"] if k == 2 else M["metal"], axis="Y",
                            segments=20))
        for e in (-1, 1):
            h.append(c.cylinder(f"TankEnd{k}{e}", rad, 0.08, (x, yc + e * (length / 2 + 0.04), z), M["metal"],
                                axis="Y", segments=20, radius_top=rad * 0.55 if e > 0 else rad,
                                rot=(0, 0, 0) if e > 0 else (0, 0, 180)))
        # Bone / black hazard bands round the tank ends and a red ring in the middle.
        for bnd, yy in enumerate((yc + 0.3 * sy, yc - 0.3 * sy)):
            for i in range(10):
                a = 360.0 * i / 10
                ar = math.radians(a)
                h.append(c.box(f"TankHaz{k}{bnd}{i}", (2 * math.pi * rad / 10 * 1.08, 0.08, 0.012),
                               (x + (rad + 0.004) * math.cos(ar), yy, z + (rad + 0.004) * math.sin(ar)),
                               M["bone"] if i % 2 == 0 else M["dark"], bevel=0.0, rot=(0, 90 - a, 0)))
        h.append(c.cylinder(f"TankRing{k}", rad + 0.012, 0.05, (x, yc, z), M["team"], axis="Y", segments=20))
        h.append(c.cylinder(f"Valve{k}", 0.03, 0.08, (x, yc + length / 2 - 0.1, z + rad + 0.03), M["metal"],
                            segments=8))
        h.append(c.box(f"Gauge{k}", (0.05, 0.02, 0.05), (x + 0.06, yc + length / 2 - 0.1, z + rad + 0.04), M["bone"],
                       bevel=0.0))
    # Cradle straps.
    for yy in (yc - 0.32 * sy, yc + 0.32 * sy):
        h.append(c.box(f"Strap{yy:.2f}", (0.95 * sx if n > 1 else 0.5, 0.05, 0.03), (0, yy, deck + 0.02), M["metal"],
                       bevel=0.0))
    # Feed hose to the turret.
    h.append(c.cylinder("FeedHose", 0.035, 0.4, (0.0, yc + length / 2 + 0.15, deck + 0.08), M["rubber"], axis="Y",
                        segments=10))


def siege_gear(h, M, tier, sx, sy, sz, deck, r, wx):
    """Stowed outrigger legs on the hull corners, a raised recoil spade at the back and shell racks."""
    ry = -0.98 * sy
    corners = [(-1, 1), (1, 1), (-1, -1), (1, -1)] if tier > 1 else [(-1, -1), (1, -1)]
    for sxn, syn in corners:
        y = (0.5 if syn > 0 else -0.78) * sy
        x = (wx + 0.13) * sxn
        h.append(c.box(f"OutBase{sxn}{syn}", (0.1, 0.16, 0.12), ((0.5 * sx + 0.04) * sxn, y, 0.62 * sz), M["metal"],
                       bevel=0.008))
        h.append(c.box(f"OutArm{sxn}{syn}", (0.07, 0.07, 0.42 * sz), (x, y, 0.42 * sz), M["paint"], bevel=0.006,
                       rot=(0, -12 * sxn, 0)))
        h.append(c.cylinder(f"OutRam{sxn}{syn}", 0.022, 0.3, (x + 0.02 * sxn, y + 0.06, 0.45 * sz), M["metal"],
                            segments=8, rot=(0, -12 * sxn, 0)))
        h.append(c.cylinder(f"OutPad{sxn}{syn}", 0.09, 0.04, (x + 0.04 * sxn, y, 0.2 * sz), M["metal"], segments=14))
        h.append(c.box(f"OutStripe{sxn}{syn}", (0.075, 0.075, 0.06), (x - 0.005 * sxn, y, 0.58 * sz), M["team"],
                       bevel=0.0, rot=(0, -12 * sxn, 0)))
    # Recoil spade folded up against the rear plate, with bone / black hazard stripes.
    h.append(c.box("Spade", (0.8 * sx, 0.05, 0.32 * sz), (0, ry - 0.06, 0.48 * sz), M["paint"], bevel=0.008,
                   rot=(-10, 0, 0)))
    stripes(h, M, "SpadeHaz", 7, (0.07, 0.012, 0.3 * sz), (-0.3 * sx, ry - 0.09, 0.48 * sz), (0.1 * sx, 0, 0),
            rot=(-10, 35, 0))
    for side in (-1, 1):
        h.append(c.cylinder(f"SpadeRam{side}", 0.025, 0.36 * sz, (0.3 * sx * side, ry - 0.02, 0.5 * sz), M["metal"],
                            segments=8))
    # Shell racks along the hull sides (rows of standing rounds).
    nshell = {1: 4, 2: 6, 3: 8}[tier]
    for side in (-1, 1):
        h.append(c.box(f"ShellRack{side}", (0.12, 0.08 * nshell + 0.04, 0.03), (0.42 * sx * side, 0.05 * sy,
                                                                               deck + 0.015), M["metal"], bevel=0.0))
        for i in range(nshell):
            y = 0.05 * sy - 0.04 * nshell + 0.02 + i * 0.08
            h.append(c.cylinder(f"Shell{side}{i}", 0.03, 0.16, (0.42 * sx * side, y, deck + 0.11), M["patch"],
                                segments=10))
            h.append(c.cylinder(f"ShellTip{side}{i}", 0.03, 0.05, (0.42 * sx * side, y, deck + 0.215), M["dark"],
                                segments=10, radius_top=0.01))


# --- Turrets -----------------------------------------------------------------------------------------
# Each returns (turret_parts, barrel_parts, barrel_loc, barrel_elev_deg, muzzle_y). Turret parts are built
# around the pivot (0, 0, 0); barrel parts along +Y from the barrel origin.


def turret_body(M, name, half_w, back, front, height, top=0.78):
    return c.poly_z(name, [(-half_w * 0.82, -back), (half_w * 0.82, -back), (half_w, 0.1), (half_w * 0.4, front),
                           (-half_w * 0.4, front), (-half_w, 0.1)], 0.0, height, M["paint"], top_scale=top,
                    bevel=0.012)


def sensor_mast(t, M, x, y, height, top):
    t.append(c.box("Mast", (0.03, 0.03, height), (x, y, top + height / 2), M["metal"], bevel=0.0))
    t.append(c.box("Sensor", (0.14, 0.08, 0.07), (x, y + 0.02, top + height), M["metal"], bevel=0.01))
    t.append(c.cylinder("SensorLens", 0.025, 0.02, (x, y + 0.07, top + height), M["light"], axis="Y", segments=10))


def battle_turret(M, tier):
    t, b = [], []
    if tier == 1:
        t.append(turret_body(M, "TurretBody", 0.27, 0.3, 0.32, 0.22))
        t.append(c.box("Mantlet", (0.2, 0.08, 0.11), (0, 0.33, 0.11), M["paint"], bevel=0.012))
        t.append(c.box("Hatch", (0.16, 0.14, 0.02), (-0.04, -0.1, 0.225), M["patch"], bevel=0.004))
        t.append(c.box("TurretStripe", (0.46, 0.012, 0.045), (0, -0.305, 0.11), M["team"], bevel=0.0))
        t.append(c.box("Antenna", (0.01, 0.01, 0.4), (-0.17, -0.2, 0.42), M["metal"], bevel=0.0))
        b.append(c.cylinder("Sleeve", 0.04, 0.16, (0, 0.08, 0), M["metal"], axis="Y", segments=12))
        b.append(c.cylinder("Tube", 0.026, 0.82, (0, 0.47, 0), M["metal"], axis="Y", segments=12))
        b.append(c.cylinder("Flash", 0.036, 0.08, (0, 0.88, 0), M["metal"], axis="Y", segments=10))
        return t, b, (0, 0.36, 0.11), 0, 0.92
    if tier == 2:
        # The Warden's turret.
        t.append(c.poly_z("TurretBody", [(-0.3, -0.36), (0.3, -0.36), (0.36, 0.12), (0.14, 0.4), (-0.14, 0.4),
                                         (-0.36, 0.12)], 0.0, 0.28, M["paint"], top_scale=0.78, bevel=0.012))
        t.append(c.box("Mantlet", (0.3, 0.1, 0.13), (0, 0.42, 0.13), M["paint"], bevel=0.015))
        t.append(c.box("Pod", (0.2, 0.42, 0.2), (-0.48, 0.0, 0.18), M["paint"], bevel=0.012))
        for i in range(2):
            for j in range(2):
                t.append(c.cylinder(f"PodTube{i}{j}", 0.035, 0.03, (-0.53 + i * 0.1, 0.215, 0.13 + j * 0.1),
                                    M["dark"], axis="Y", segments=10))
        t.append(c.box("PodArm", (0.14, 0.12, 0.05), (-0.36, 0.0, 0.15), M["metal"], bevel=0.006))
        t.append(c.box("PodStripe", (0.205, 0.08, 0.205), (-0.48, -0.12, 0.18), M["team"], bevel=0.0))
        sensor_mast(t, M, 0.22, -0.24, 0.42, 0.27)
        t.append(c.box("Hatch", (0.2, 0.18, 0.025), (-0.06, -0.12, 0.29), M["patch"], bevel=0.004))
        t.append(c.box("Periscope", (0.08, 0.06, 0.06), (0.1, 0.18, 0.3), M["dark"], bevel=0.004))
        t.append(c.box("TurretStripe", (0.62, 0.012, 0.05), (0, -0.365, 0.14), M["team"], bevel=0.0))
        for side in (-1, 1):
            b.append(c.cylinder(f"Tube{side}", 0.022, 1.1, (0.06 * side, 0.55, 0), M["metal"], axis="Y", segments=12))
            b.append(c.cylinder(f"Flash{side}", 0.032, 0.12, (0.06 * side, 1.08, 0), M["metal"], axis="Y",
                                segments=12))
            b.append(c.cylinder(f"Recoil{side}", 0.035, 0.25, (0.06 * side, 0.12, 0), M["metal"], axis="Y",
                                segments=12))
        b.append(c.box("Yoke", (0.2, 0.06, 0.05), (0, 0.4, 0), M["metal"], bevel=0.006))
        return t, b, (0, 0.45, 0.13), 0, 1.15
    # Heavy: wide faceted turret with a bustle, smoke launchers, light bar, one long braked gun.
    t.append(turret_body(M, "TurretBody", 0.46, 0.44, 0.5, 0.32, top=0.76))
    t.append(c.box("Bustle", (0.6, 0.3, 0.22), (0, -0.56, 0.14), M["paint"], bevel=0.015))
    t.append(c.box("BustleRack", (0.66, 0.34, 0.02), (0, -0.58, 0.26), M["metal"], bevel=0.0))
    t.append(c.box("Stowage", (0.26, 0.2, 0.12), (0.14, -0.6, 0.33), M["canvas"], bevel=0.03))
    t.append(c.box("Mantlet", (0.42, 0.12, 0.2), (0, 0.5, 0.15), M["paint"], bevel=0.02))
    for side in (-1, 1):
        t.append(c.box(f"CheekArmour{side}", (0.05, 0.4, 0.2), (0.43 * side, 0.12, 0.13), M["patch"], bevel=0.008,
                       rot=(0, 0, -22 * side)))
        for k in range(3):
            t.append(c.cylinder(f"Smoke{side}{k}", 0.025, 0.1, (0.36 * side, 0.3 - k * 0.06, 0.3), M["metal"],
                                axis="Y", segments=8, rot=(30, 0, 0)))
    t.append(c.box("TurretStripe", (0.78, 0.012, 0.06), (0, -0.714, 0.14), M["team"], bevel=0.0))
    for side in (-1, 1):
        t.append(c.box(f"SideStripe{side}", (0.012, 0.36, 0.06), (0.408 * side, -0.22, 0.15), M["team"], bevel=0.0,
                       rot=(0, 14 * side, 0)))
    t.append(c.cylinder("Cupola", 0.11, 0.08, (-0.18, -0.18, 0.36), M["paint"], segments=14))
    t.append(c.box("Periscope", (0.08, 0.06, 0.06), (0.14, 0.24, 0.35), M["dark"], bevel=0.004))
    sensor_mast(t, M, 0.26, -0.3, 0.4, 0.32)
    t.append(c.box("LightBar", (0.36, 0.04, 0.03), (0, 0.32, 0.345), M["metal"], bevel=0.0))
    for k in range(3):
        t.append(c.cylinder(f"BarLight{k}", 0.022, 0.03, (-0.12 + k * 0.12, 0.345, 0.345), M["light"], axis="Y",
                            segments=10))
    t.append(c.box("Antenna", (0.012, 0.012, 0.6), (-0.3, -0.5, 0.55), M["metal"], bevel=0.0))
    b.append(c.cylinder("Sleeve", 0.07, 0.3, (0, 0.15, 0), M["metal"], axis="Y", segments=16))
    b.append(c.cylinder("Tube", 0.042, 1.0, (0, 0.75, 0), M["metal"], axis="Y", segments=16, radius_top=0.038))
    b.append(c.cylinder("Evacuator", 0.062, 0.2, (0, 0.72, 0), M["metal"], axis="Y", segments=16))
    b.append(c.box("Brake", (0.13, 0.16, 0.09), (0, 1.27, 0), M["metal"], bevel=0.012))
    b.append(c.box("Coax", (0.05, 0.2, 0.05), (0.13, 0.08, 0.04), M["metal"], bevel=0.004))
    return t, b, (0, 0.52, 0.15), 0, 1.35


def flame_turret(M, tier):
    t, b = [], []
    s = {1: 0.85, 2: 1.0, 3: 1.18}[tier]
    t.append(c.poly_z("TurretBody", [(x * s, y * s) for x, y in (
        (-0.26, -0.3), (0.26, -0.3), (0.32, 0.0), (0.2, 0.3), (-0.2, 0.3), (-0.32, 0.0))], 0.0, 0.26 * s, M["paint"],
        top_scale=0.7, bevel=0.012))
    t.append(c.cylinder("Collar", 0.2 * s, 0.07, (0, 0.18 * s, 0.13 * s), M["metal"], axis="Y", segments=16))
    t.append(c.box("TurretStripe", (0.5 * s, 0.012, 0.05), (0, -0.305 * s, 0.12 * s), M["team"], bevel=0.0))
    t.append(c.box("Hatch", (0.16, 0.14, 0.02), (-0.05, -0.1, 0.26 * s), M["patch"], bevel=0.004))
    t.append(c.box("Vision", (0.12, 0.012, 0.03), (0.08, 0.24 * s, 0.22 * s), M["dark"], bevel=0.0, rot=(-30, 0, 0)))
    # Hoses curling from the back into the nozzle mount.
    for side in (-1, 1):
        t.append(c.cylinder(f"Hose{side}", 0.03, 0.5 * s, (0.22 * s * side, -0.05, 0.08 * s), M["rubber"], axis="Y",
                            segments=10, rot=(0, 0, -8 * side)))
    if tier >= 2:
        sensor_mast(t, M, 0.18 * s, -0.22 * s, 0.3, 0.26 * s)
    nozzles = [0.0] if tier < 3 else [-0.09, 0.09]
    L = {1: 0.4, 2: 0.48, 3: 0.55}[tier]
    for k, x in enumerate(nozzles):
        rr = 0.06 * s if tier < 3 else 0.055 * s
        b.append(c.cylinder(f"Pipe{k}", rr, L, (x, L / 2, 0), M["metal"], axis="Y", segments=16))
        b.append(c.cylinder(f"Shroud{k}", rr * 1.4, 0.12, (x, L * 0.35, 0), M["paint"], axis="Y", segments=16))
        b.append(c.cylinder(f"Nozzle{k}", rr * 1.1, 0.14, (x, L + 0.06, 0), M["metal"], axis="Y", segments=16,
                            radius_top=rr * 1.9))
        b.append(c.cylinder(f"Bore{k}", rr * 1.5, 0.01, (x, L + 0.13, 0), M["dark"], axis="Y", segments=16))
        # Pilot light under the nozzle lip.
        b.append(c.cylinder(f"PilotTube{k}", 0.014, 0.16, (x, L + 0.02, -rr - 0.025), M["metal"], axis="Y",
                            segments=8))
        b.append(c.cylinder(f"Pilot{k}", 0.026, 0.035, (x, L + 0.11, -rr - 0.025), M["flame"], axis="Y", segments=10))
    if tier == 3:
        b.append(c.box("NozzleBridge", (0.3, 0.08, 0.05), (0, L * 0.5, 0), M["metal"], bevel=0.004))
    b.append(c.box("ShroudStripe", (0.2 * s, 0.05, 0.03), (0, L * 0.35, 0.09 * s), M["team"], bevel=0.0))
    return t, b, (0, 0.24 * s, 0.13 * s), 0, L + 0.14


def siege_turret(M, tier):
    """Open rotating mount: turntable, armoured cradle shield and a long howitzer raised 20 degrees."""
    t, b = [], []
    s = {1: 0.85, 2: 1.0, 3: 1.18}[tier]
    L = {1: 1.3, 2: 1.6, 3: 1.85}[tier]
    t.append(c.cylinder("Turntable", 0.4 * s, 0.06, (0, 0, 0.03), M["metal"], segments=24))
    t.append(c.box("Cradle", (0.42 * s, 0.5 * s, 0.24 * s), (0, -0.05, 0.16 * s), M["paint"], bevel=0.015))
    for side in (-1, 1):
        t.append(c.box(f"Cheek{side}", (0.06, 0.36 * s, 0.34 * s), (0.2 * s * side, 0.1, 0.24 * s), M["paint"],
                       bevel=0.01))
        t.append(c.box(f"CheekStripe{side}", (0.012, 0.3 * s, 0.06), (0.232 * s * side, 0.1, 0.3 * s), M["team"],
                       bevel=0.0))
        # Ready-round racks on the mount.
        for k in range(2 + tier):
            t.append(c.cylinder(f"Ready{side}{k}", 0.028, 0.14, (0.3 * s * side, -0.28 * s + k * 0.065, 0.13),
                                M["patch"], segments=10))
    if tier >= 2:
        # Gun shield.
        t.append(c.poly_z("Shield", [(-0.36 * s, 0.32 * s), (0.36 * s, 0.32 * s), (0.3 * s, 0.38 * s),
                                     (-0.3 * s, 0.38 * s)], 0.06, 0.32 * s, M["paint"], top_scale=0.9, bevel=0.006))
    t.append(c.box("Seat", (0.12, 0.12, 0.1), (-0.26 * s, -0.3 * s, 0.14), M["canvas"], bevel=0.02))
    t.append(c.box("Sight", (0.06, 0.12, 0.08), (-0.14 * s, 0.22 * s, 0.38 * s), M["metal"], bevel=0.006))
    if tier == 3:
        sensor_mast(t, M, 0.3 * s, -0.36 * s, 0.35, 0.2)
    # Barrel: thick breech, recoil cylinders, long tube, muzzle brake.
    b.append(c.box("Breech", (0.18 * s, 0.34, 0.18 * s), (0, -0.12, 0), M["metal"], bevel=0.015))
    b.append(c.cylinder("Cradle", 0.075 * s, 0.6, (0, 0.25, 0), M["paint"], axis="Y", segments=16))
    for side in (-1, 1):
        b.append(c.cylinder(f"Recoil{side}", 0.028 * s, 0.5, (0.07 * s * side, 0.24, 0.06 * s), M["metal"], axis="Y",
                            segments=10))
    b.append(c.cylinder("Tube", 0.045 * s, L, (0, L / 2, 0), M["metal"], axis="Y", segments=16, radius_top=0.04 * s))
    b.append(c.box("Brake", (0.14 * s, 0.18, 0.1 * s), (0, L + 0.04, 0), M["metal"], bevel=0.012))
    b.append(c.box("BarrelStripe", (0.11 * s, 0.06, 0.11 * s), (0, L * 0.7, 0), M["team"], bevel=0.0))
    return t, b, (0, 0.15, 0.3 * s), 20, L + 0.12


def flak_turret(M, tier):
    """Mount with twin (T3 quad) autocannons raised 40 degrees between ammo boxes, plus a radar."""
    t, b = [], []
    s = {1: 0.85, 2: 1.0, 3: 1.15}[tier]
    t.append(c.poly_z("TurretBody", [(x * s, y * s) for x, y in (
        (-0.3, -0.32), (0.3, -0.32), (0.34, 0.1), (0.2, 0.32), (-0.2, 0.32), (-0.34, 0.1))], 0.0, 0.2 * s,
        M["paint"], top_scale=0.85, bevel=0.012))
    t.append(c.box("TurretStripe", (0.56 * s, 0.012, 0.045), (0, -0.325 * s, 0.1 * s), M["team"], bevel=0.0))
    for side in (-1, 1):
        t.append(c.box(f"Trunnion{side}", (0.06, 0.16, 0.18 * s), (0.17 * s * side, 0.1, 0.26 * s), M["metal"],
                       bevel=0.008))
    # Radar: dish on a post for T1/T2; T3 swaps to a phased-array panel plus a small dish.
    if tier < 3:
        rr = 0.17 if tier == 2 else 0.13
        t.append(c.box("RadarPost", (0.04, 0.04, 0.3), (0, -0.24 * s, 0.33 * s), M["metal"], bevel=0.0))
        dish = c.cylinder("Dish", rr, 0.04, (0, -0.26 * s, 0.5 * s + rr * 0.4), M["metal"], axis="Y", segments=20,
                          radius_top=rr * 0.5)
        dish.rotation_euler = (math.radians(-25), 0, 0)
        t.append(dish)
        t.append(c.cylinder("Feed", 0.012, 0.16, (0, -0.18 * s, 0.5 * s + rr * 0.4), M["metal"], axis="Y",
                            segments=6, rot=(-25, 0, 0)))
        t.append(c.cylinder("RadarLamp", 0.02, 0.03, (0, -0.24 * s, 0.33 * s - 0.17), M["light"], segments=8))
    else:
        t.append(c.box("ArrayPost", (0.06, 0.06, 0.32), (0, -0.3 * s, 0.38 * s), M["metal"], bevel=0.004))
        panel = [c.box("ArrayPanel", (0.5, 0.05, 0.32), (0, -0.33 * s, 0.68 * s), M["paint"], bevel=0.01),
                 c.box("ArrayFace", (0.46, 0.012, 0.28), (0, -0.30 * s, 0.68 * s), M["dark"], bevel=0.0),
                 c.box("ArrayStripe", (0.5, 0.054, 0.04), (0, -0.33 * s, 0.82 * s), M["team"], bevel=0.0)]
        for i in range(5):
            panel.append(c.box(f"ArrayRib{i}", (0.006, 0.015, 0.28), (-0.18 + i * 0.09, -0.294 * s, 0.68 * s),
                               M["metal"], bevel=0.0))
        for ob in panel:
            ob.rotation_euler = (math.radians(-20), 0, 0)
        t += panel
        t.append(c.cylinder("SmallDish", 0.1, 0.03, (0.3 * s, -0.2 * s, 0.34 * s), M["metal"], axis="Z",
                            segments=16, radius_top=0.05))
        for k in (-1, 1):
            t.append(c.cylinder(f"Beacon{k}", 0.02, 0.03, (0.24 * k, -0.3 * s, 0.86 * s), M["light"], segments=8))
    # Guns: two per side group, cradle box with ammo feed.
    pairs = [(-1,), (1,)]
    per = 1 if tier < 3 else 2
    gl = {1: 0.62, 2: 0.75, 3: 0.82}[tier]
    b.append(c.box("GunCradle", (0.24 * s, 0.32, 0.14 * s), (0, 0.05, 0), M["paint"], bevel=0.012))
    for (side,) in pairs:
        box_x = 0.15 * s * side if tier < 3 else 0.17 * s * side
        b.append(c.box(f"Receiver{side}", (0.1 * s * per, 0.36, 0.12 * s), (box_x + 0.04 * side, 0.08, 0.0),
                       M["metal"], bevel=0.01))
        b.append(c.box(f"AmmoBox{side}", (0.12, 0.22, 0.16 * s), (box_x + (0.12 + 0.05 * per) * side, -0.02, -0.02),
                       M["paint"], bevel=0.01))
        b.append(c.box(f"AmmoStripe{side}", (0.124, 0.06, 0.164 * s), (box_x + (0.12 + 0.05 * per) * side, 0.03,
                                                                         -0.02), M["team"], bevel=0.0))
        for k in range(per):
            gx = box_x + 0.04 * side + (k - (per - 1) / 2) * 0.07
            b.append(c.cylinder(f"Shroud{side}{k}", 0.032, 0.18, (gx, 0.32, 0.0), M["metal"], axis="Y", segments=12))
            b.append(c.cylinder(f"Barrel{side}{k}", 0.018, gl, (gx, 0.25 + gl / 2, 0.0), M["metal"], axis="Y",
                                segments=10))
            b.append(c.cylinder(f"Hider{side}{k}", 0.026, 0.07, (gx, 0.26 + gl, 0.0), M["metal"], axis="Y",
                                segments=8))
    return t, b, (0, 0.1, 0.28 * s), 40, 0.3 + gl


TURRETS = {"battle": battle_turret, "flame": flame_turret, "siege": siege_turret, "flak": flak_turret}
# Turret pivot position on the hull (y forward offset; z is the deck height).
PIVOT_Y = {"battle": -0.08, "flame": 0.18, "siege": -0.28, "flak": 0.05}


def screen_extent(objs):
    """Max |x|, |y| in pixels (64 px/m) of the objects' vertices over 32 rotations about the world Z axis,
    as seen by the isometric camera centred on the ground origin."""
    el, yaw = math.radians(30), math.radians(45)
    right = Vector((math.cos(yaw), math.sin(yaw), 0.0))
    up = Vector((-math.sin(yaw) * math.sin(el), math.cos(yaw) * math.sin(el), math.cos(el)))
    pts = []
    dg = bpy.context.evaluated_depsgraph_get()
    for ob in objs:
        if ob.type != "MESH":
            continue
        me = ob.evaluated_get(dg).to_mesh()
        pts += [ob.matrix_world @ v.co for v in me.vertices]
    mx = my = 0.0
    for i in range(32):
        R = Matrix.Rotation(i * 2 * math.pi / 32, 3, "Z")
        for p in pts:
            q = R @ p
            mx = max(mx, abs(q.dot(right)) * 64)
            my = max(my, abs(q.dot(up)) * 64)
    return mx, my


def build(name):
    _, kind, tier = name.split("_")
    tier = int(tier[1])
    c.reset_scene()
    M = mats()
    hull_ob, deck = hull(M, tier, kind)
    t_parts, b_parts, b_loc, elev, muzzle_y = TURRETS[kind](M, tier)
    piv = (0.0, PIVOT_Y[kind] * TIER[tier]["sy"], deck)
    turret_ob = join_at(t_parts, "Turret")
    turret_ob.location = piv
    barrel_ob = join_at(b_parts, "Barrel")
    barrel_ob.parent = turret_ob
    barrel_ob.location = b_loc
    barrel_ob.rotation_euler = (math.radians(elev), 0, 0)
    c.empty("Muzzle", (0, muzzle_y, 0), parent=barrel_ob)
    bpy.context.view_layer.update()
    hx, hy = screen_extent([hull_ob])
    # Turret is rendered with its pivot over the ground origin.
    turret_ob.location = (0, 0, deck)
    bpy.context.view_layer.update()
    tx, ty = screen_extent([turret_ob, barrel_ob])
    turret_ob.location = piv
    need = max(max(hx, hy) + 36, max(tx, ty) + 4)  # hull frame also holds its shadow (a starting point: check the edges)
    frame = next(f for f in (192, 224, 256, 288, 320, 352, 384, 416) if f / 2 >= need)
    os.makedirs(OUT, exist_ok=True)
    c.export_glb(os.path.join(OUT, f"{name}.glb"))
    print(f"BUILT {name} frame {frame} hull_ext {hx:.0f},{hy:.0f} turret_ext {tx:.0f},{ty:.0f} pivot {piv}")


if __name__ == "__main__":
    for n in NAMES:
        build(n)
