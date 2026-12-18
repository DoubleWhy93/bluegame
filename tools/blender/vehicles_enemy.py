"""Enemy roster: 4 wheeled vehicle types x 3 tiers in the Warden's family (faceted hulls on big tyres, red
team stripes, bull bars, sensor masts), pushed apart so each type and tier reads at a glance.

Run:  blender -b --python tools/blender/vehicles_enemy.py -- <out_dir> [names...]
      e.g. blender -b --python tools/blender/vehicles_enemy.py -- assets/blender/vehicles enemy_siege_t3

Writes <out_dir>/enemy_<type>_t<tier>.glb for type in battle / flame / siege / flak / arc and tier 1..3, built
like tank_warden.py: "Hull" (origin on the ground at the footprint centre, facing +Y), "Turret" (origin =
rotation pivot) with child "Barrel" and its child empty "Muzzle" at the weapon tip, placeholder material
names that sprites.py weathers. Hull paint differs per type and is passed to sprites.py (see PAINT); prints
the paint and a suggested sprite frame for each vehicle.

Tiers: T1 light (~1.8 m, small wheels, little gear), T2 standard (~2.2 m, Warden-level), T3 heavy (~2.8 m,
8 wheels, wider and taller, skirts, appliqué armour, light bars, and a doubled weapon).
- battle (gunmetal): ordinary wheeled cannon tank. T1 light gun, T2 the Warden turret, T3 twin long cannons.
- flame (charcoal): squat; bright red-orange pressure bottles standing above the hull top with yellow/black
  hazard bands; low turret with a fat stubby nozzle and a pilot light (T3 twin nozzles).
- siege (steel blue): long, low 8-wheel chassis, outriggers deployed to ground pads, spade down; a very long
  howitzer on a rear mount reaching far past the bow.
- flak (light grey, black/white chequer bands): near-vertical 2 / 4 / 6 autocannons and a big phased-array
  panel on a mast; the tallest silhouette.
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
TYPES = ("battle", "flame", "siege", "flak", "arc")
ALL = [f"enemy_{t}_t{n}" for t in TYPES for n in (1, 2, 3)]
NAMES = args[1:] or ALL

# Linear hull paint per type, for sprites.py's 4th argument.
PAINT = {"battle": (0.05, 0.055, 0.062), "flame": (0.016, 0.016, 0.018), "siege": (0.05, 0.085, 0.14),
         "flak": (0.27, 0.28, 0.28), "arc": (0.3, 0.22, 0.05)}
# Per-tier hull scale relative to the Warden (x width, y length, z height), wheels a side, tyre radius.
TIER = {
    1: dict(sx=0.86, sy=0.8, sz=0.88, wheels=3, tyre=0.18),
    2: dict(sx=1.0, sy=1.0, sz=1.0, wheels=3, tyre=0.21),
    3: dict(sx=1.22, sy=1.3, sz=1.16, wheels=4, tyre=0.24),
}


def dims(kind, tier):
    d = dict(TIER[tier])
    if kind == "siege":  # long and low, always eight wheels
        d.update(sy=d["sy"] * 1.15, sz=d["sz"] * 0.85, wheels=4, tyre=d["tyre"] * 0.92)
    elif kind == "flame":  # squat and broad
        d.update(sx=d["sx"] * 1.06, sz=d["sz"] * 0.9)
    return d


def mats():
    return dict(
        paint=c.material("Paint", (0.25, 0.27, 0.3), 0.3, 0.6),
        patch=c.material("Patch", (0.3, 0.3, 0.28), 0.5, 0.5),
        rust=c.material("Rust", (0.4, 0.17, 0.08), 0.4, 0.8),
        metal=c.material("Metal", (0.2, 0.2, 0.2), 0.9, 0.45),
        rubber=c.material("Rubber", (0.05, 0.05, 0.05), 0.0, 0.9),
        light=c.material("Light", (1.0, 0.95, 0.8), 0.0, 0.3, emission=(1.0, 0.95, 0.8)),
        team=c.material("TeamMark", (0.75, 0.12, 0.08), 0.2, 0.5),
        dark=c.material("InsigniaDark", (0.05, 0.05, 0.05), 0.0, 0.7),
        white=c.material("Insignia", (0.6, 0.6, 0.53), 0.0, 0.6),
        hazard=c.material("Hazard", (0.8, 0.6, 0.05), 0.0, 0.6),
        hazred=c.material("HazardRed", (0.7, 0.1, 0.05), 0.0, 0.6),
        fuel=c.material("FuelTank", (0.9, 0.35, 0.08), 0.0, 0.5),
        copper=c.material("Copper", (0.7, 0.35, 0.15), 0.9, 0.35),
        glow=c.material("ArcGlow", (0.4, 0.85, 1.0), 0.0, 0.3, emission=(0.4, 0.85, 1.0)),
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


def stripes(parts, M, name, n, size, start, step, rot=(0, 35, 0), pair=("hazard", "dark")):
    """Diagonal hazard stripes (yellow or red / black) along a line."""
    for i in range(n):
        loc = tuple(s + d * i for s, d in zip(start, step))
        parts.append(c.box(f"{name}{i}", size, loc, M[pair[i % 2]], bevel=0.0, rot=rot))


def strut(name, a, b, r, mat, segments=8):
    """Round bar from point a to point b."""
    a, b = Vector(a), Vector(b)
    d = b - a
    ob = c.cylinder(name, r, d.length, (a + b) / 2, mat, segments=segments, bevel=0.0)
    ob.rotation_mode = "QUATERNION"
    ob.rotation_quaternion = d.to_track_quat("Z", "Y")
    return ob


def band_z(parts, M, name, x, y, z, radius, height, n=10, pair=("hazard", "dark")):
    """Ring of alternating tiles round a vertical cylinder."""
    for i in range(n):
        a = 360.0 * i / n
        ar = math.radians(a)
        parts.append(c.box(f"{name}{i}", (2 * math.pi * radius / n * 1.06, 0.012, height),
                           (x + radius * math.cos(ar), y + radius * math.sin(ar), z), M[pair[i % 2]], bevel=0.0,
                           rot=(0, 0, a + 90)))


# --- Hull ------------------------------------------------------------------------------------------


def hull(M, tier, kind, *, separate=False):
    D = dims(kind, tier)
    sx, sy, sz, r = D["sx"], D["sy"], D["sz"], D["tyre"]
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
    n = D["wheels"]
    ys = (-0.66, -0.06, 0.6) if n == 3 else tuple(-0.78 + i * 1.52 / 3 for i in range(4))
    for side in (-1, 1):
        for i, y in enumerate(ys):
            y *= sy
            h.append(c.cylinder(f"Tyre{side}{i}", r, 0.17 * sx, (wx * side, y, r), M["rubber"], axis="X", segments=22))
            h.append(c.cylinder(f"Rim{side}{i}", r * 0.52, 0.18 * sx, (wx * side, y, r), M["metal"], axis="X",
                                segments=8))
            for j in range(6):
                a = j * math.pi / 3
                h.append(c.box(f"Lug{side}{i}{j}", (0.172 * sx, 0.04, 0.03),
                               (wx * side, y + math.cos(a) * r * 0.975, r + math.sin(a) * r * 0.975), M["rubber"],
                               bevel=0.0, rot=(-math.degrees(a), 0, 0)))
            if tier < 3:
                h.append(c.box(f"Fender{side}{i}", (0.22 * sx, 2.3 * r, 0.025),
                               (wx * side + 0.02 * side, y, r * 2 + 0.05), M["paint"], bevel=0.005))
        # Red side stripe on the sloped hull side and a vision slit.
        h.append(c.box(f"SideStripe{side}", (0.012, 0.9 * sy, 0.06 * sz), (0.5 * sx * side, 0.0, 0.6 * sz),
                       M["team"], bevel=0.0, rot=(0, 18 * side, 0)))
        h.append(c.box(f"Vision{side}", (0.012, 0.12, 0.03), (0.49 * sx * side, 0.55 * sy, 0.66 * sz), M["dark"],
                       bevel=0.0, rot=(0, 18 * side, 0)))
        if tier == 3:
            # Heavy: armoured skirts over the wheels and appliqué plates on the hull sides.
            skirt_len = 2.0 * 0.82 * sy
            h.append(c.box(f"Skirt{side}", (0.035, skirt_len, 0.24), ((wx + 0.12) * side, -0.02, 0.48), M["paint"],
                           bevel=0.008))
            for k in range(4):
                h.append(c.box(f"SkirtBolt{side}{k}", (0.04, 0.3, 0.03),
                               ((wx + 0.14) * side, (-0.6 + k * 0.4) * sy, 0.56), M["metal"], bevel=0.0))
            h.append(c.box(f"SkirtStripe{side}", (0.012, skirt_len * 0.8, 0.07), ((wx + 0.14) * side, -0.02, 0.44),
                           M["team"], bevel=0.0))
            h.append(c.box(f"Applique{side}", (0.05, 0.9 * sy, 0.17), (0.57 * sx * side, -0.1, 0.66 * sz),
                           M["patch"], bevel=0.006, rot=(0, 18 * side, 0)))
    # Front: bull bar with hazard chevrons, headlights in cages, winch (T2+).
    fy = 0.98 * sy
    for side in (-1, 1):
        h.append(c.box(f"BullPost{side}", (0.05, 0.05, 0.32 * sz), (0.32 * sx * side, fy + 0.06, 0.38 * sz),
                       M["metal"], bevel=0.006))
        h.append(c.cylinder(f"Headlight{side}", 0.04, 0.05, (0.4 * sx * side, fy, 0.6 * sz), M["light"], axis="Y",
                            segments=12))
        h.append(c.box(f"LightCage{side}", (0.11, 0.02, 0.11), (0.4 * sx * side, fy + 0.04, 0.6 * sz), M["metal"],
                       bevel=0.002))
    h.append(c.box("BullBar", (0.8 * sx, 0.05, 0.06), (0, fy + 0.08, 0.52 * sz), M["metal"], bevel=0.008))
    stripes(h, M, "BarHaz", 8, (0.06, 0.012, 0.07), (-0.35 * sx, fy + 0.108, 0.52 * sz), (0.1 * sx, 0, 0),
            pair=("hazred", "dark"))
    h.append(c.box("BullBarLow", (0.8 * sx, 0.05, 0.05), (0, fy + 0.08, 0.32 * sz), M["metal"], bevel=0.008))
    if tier >= 2:
        h.append(c.cylinder("Winch", 0.06, 0.4, (0, fy, 0.42 * sz), M["rust"], axis="X", segments=14))
    if tier == 3:
        h.append(c.box("GlacisPlate", (0.7 * sx, 0.05, 0.22), (0, fy - 0.14, 0.66 * sz), M["patch"], bevel=0.006,
                       rot=(-50, 0, 0)))
        h.append(c.box("GlacisStripe", (0.7 * sx, 0.012, 0.06), (0, fy - 0.11, 0.69 * sz), M["team"], bevel=0.0,
                       rot=(-50, 0, 0)))
        for k in range(4):
            h.append(c.cylinder(f"DriveLight{k}", 0.035, 0.04, ((-0.27 + k * 0.18) * sx, fy + 0.115, 0.62 * sz),
                                M["light"], axis="Y", segments=12))
    h.append(c.box("DriverHatch", (0.3, 0.22, 0.025), (0, 0.62 * sy, deck + 0.005), M["patch"], bevel=0.005))
    if tier >= 2:
        h.append(c.box("PatchPlate", (0.012, 0.3, 0.16), (-0.53 * sx, -0.4 * sy, 0.62 * sz), M["rust"], bevel=0.002,
                       rot=(0, -18, 0)))
    {"battle": battle_hull, "flame": flame_hull, "siege": siege_hull, "flak": flak_hull, "arc": arc_hull}[kind](
        h, M, tier, sx, sy, sz, deck, r, wx)
    if separate:
        return h, deck
    return join_at(h, "Hull"), deck


def louvres(h, M, tier, sx, sy, deck, y0=-0.52):
    for i in range(4 if tier > 1 else 3):
        h.append(c.box(f"Louvre{i}", (0.5 * sx, 0.04, 0.02), (0, (y0 - i * 0.08) * sy, deck + 0.005), M["metal"],
                       bevel=0.003, rot=(20, 0, 0)))


def cargo_rack(h, M, tier, sx, sy, sz, r):
    ry = -0.98 * sy
    if tier == 1:
        h.append(c.box("Jerry", (0.12, 0.07, 0.17), (0.25, ry - 0.04, 0.45 * sz), M["rust"], bevel=0.01))
        return
    h.append(c.box("RackFloor", (0.9 * sx, 0.3, 0.025), (0, ry - 0.12, 0.5 * sz), M["metal"], bevel=0.003))
    for side in (-1, 1):
        h.append(c.box(f"RackPost{side}", (0.025, 0.025, 0.2), (0.44 * sx * side, ry - 0.26, 0.6 * sz), M["metal"],
                       bevel=0.0))
    h.append(c.box("RackRail", (0.9 * sx, 0.025, 0.025), (0, ry - 0.26, 0.7 * sz), M["metal"], bevel=0.0))
    h.append(c.box("Crate", (0.3, 0.22, 0.18), (-0.22 * sx, ry - 0.12, 0.6 * sz), M["wood"], bevel=0.01))
    h.append(c.box("Tarp", (0.34, 0.24, 0.14), (0.2 * sx, ry - 0.12, 0.58 * sz), M["canvas"], bevel=0.04))
    if tier == 3:
        h.append(c.cylinder("SpareTyre", r, 0.16, (0, ry - 0.08, 0.66), M["rubber"], axis="Y", segments=22))
        h.append(c.cylinder("SpareRim", r * 0.5, 0.17, (0, ry - 0.08, 0.66), M["metal"], axis="Y", segments=8))


def battle_hull(h, M, tier, sx, sy, sz, deck, r, wx):
    louvres(h, M, tier, sx, sy, deck)
    cargo_rack(h, M, tier, sx, sy, sz, r)
    if tier == 3:
        # Roof light bar over the cab and a tall whip antenna.
        h.append(c.box("CabBar", (0.6 * sx, 0.04, 0.035), (0, 0.78 * sy, deck + 0.06), M["metal"], bevel=0.0))
        for k in range(4):
            h.append(c.cylinder(f"CabLight{k}", 0.025, 0.035, ((-0.22 + k * 0.147) * sx, 0.8 * sy, deck + 0.06),
                                M["light"], axis="Y", segments=10))


def flame_hull(h, M, tier, sx, sy, sz, deck, r, wx):
    """Bright pressure bottles standing up behind the turret, in a cage, with hazard bands and gauges."""
    rad, height = {1: (0.15, 0.5), 2: (0.16, 0.62), 3: (0.18, 0.78)}[tier]
    if tier == 1:
        spots = [(-0.17, -0.55), (0.17, -0.55)]
    elif tier == 2:
        spots = [(-0.34, -0.5), (0.0, -0.55), (0.34, -0.5)]
    else:
        spots = [(-0.4, -0.35), (0.0, -0.4), (0.4, -0.35), (-0.22, -0.8), (0.22, -0.8)]
    for k, (x, y) in enumerate(spots):
        x *= sx
        y *= sy
        z0 = deck
        h.append(c.cylinder(f"Bottle{k}", rad, height, (x, y, z0 + height / 2), M["fuel"], segments=20))
        h.append(c.cylinder(f"BottleTop{k}", rad, 0.1, (x, y, z0 + height + 0.05), M["fuel"], segments=20,
                            radius_top=rad * 0.45))
        h.append(c.cylinder(f"Valve{k}", 0.03, 0.08, (x, y, z0 + height + 0.13), M["metal"], segments=8))
        band_z(h, M, f"BotHaz{k}", x, y, z0 + height * 0.62, rad + 0.006, 0.09)
        band_z(h, M, f"BotTeam{k}", x, y, z0 + height * 0.3, rad + 0.006, 0.05, n=8, pair=("team", "team"))
        h.append(c.box(f"Gauge{k}", (0.06, 0.012, 0.06), (x, y + rad + 0.008, z0 + height * 0.85), M["white"],
                       bevel=0.0))
    # Cage frame round the bottles and feed pipes forward to the turret.
    top = deck + height + 0.02
    ys = [y * sy for _, y in spots]
    y_lo, y_hi = min(ys) - rad - 0.05, max(ys) + rad + 0.05
    xw = max(abs(x) for x, _ in spots) * sx + rad + 0.05
    for xs in (-xw, xw):
        for yy in (y_lo, y_hi):
            h.append(c.box(f"CagePost{xs:.2f}{yy:.2f}", (0.03, 0.03, height), (xs, yy, deck + height / 2), M["metal"],
                           bevel=0.0))
        h.append(c.box(f"CageRail{xs:.2f}", (0.03, y_hi - y_lo, 0.03), (xs, (y_lo + y_hi) / 2, top - 0.15),
                       M["metal"], bevel=0.0))
    h.append(c.box("CageFront", (2 * xw, 0.03, 0.03), (0, y_hi, top - 0.15), M["metal"], bevel=0.0))
    for k in (-1, 1):
        h.append(strut(f"FeedPipe{k}", (0.12 * k * sx, y_hi, deck + 0.12), (0.1 * k * sx, 0.2 * sy, deck + 0.06),
                       0.03, M["rubber"]))
    if tier == 3:
        cargo_rack(h, M, 1, sx, sy, sz, r)


def siege_hull(h, M, tier, sx, sy, sz, deck, r, wx):
    """Outriggers deployed to ground pads, recoil spade down, shell racks along the deck."""
    ry = -0.98 * sy
    reach = {1: 0.42, 2: 0.5, 3: 0.6}[tier]
    corners = [(0.5, 1), (-0.72, 1)] if tier < 3 else [(0.62, 1), (-0.05, 1), (-0.74, 1)]
    for yf, _ in corners:
        for side in (-1, 1):
            y = yf * sy
            top = (0.5 * sx * side, y, 0.58 * sz)
            foot = ((wx + reach) * side, y + 0.06 * (1 if yf > 0 else -1), 0.07)
            h.append(c.box(f"OutBox{side}{yf}", (0.14, 0.18, 0.14), (top[0] + 0.03 * side, y, top[2]), M["metal"],
                           bevel=0.008))
            h.append(strut(f"OutLeg{side}{yf}", top, foot, 0.045, M["paint"]))
            mid = tuple(a + (b - a) * 0.45 for a, b in zip(top, foot))
            h.append(strut(f"OutLegHaz{side}{yf}", mid, tuple(a + (b - a) * 0.7 for a, b in zip(top, foot)), 0.05,
                           M["hazred"]))
            h.append(strut(f"OutRam{side}{yf}", (0.45 * sx * side, y, 0.75 * sz), mid, 0.022, M["metal"]))
            h.append(c.cylinder(f"OutPad{side}{yf}", 0.11, 0.05, (foot[0], foot[1], 0.03), M["metal"], segments=14))
    # Recoil spade lowered to the ground behind the hull, red / black striped.
    h.append(c.box("Spade", (0.85 * sx, 0.05, 0.36 * sz), (0, ry - 0.2, 0.18 * sz), M["paint"], bevel=0.008,
                   rot=(35, 0, 0)))
    stripes(h, M, "SpadeHaz", 7, (0.07, 0.012, 0.32 * sz), (-0.3 * sx, ry - 0.225, 0.19 * sz), (0.1 * sx, 0, 0),
            rot=(35, 35, 0), pair=("hazred", "dark"))
    for side in (-1, 1):
        h.append(strut(f"SpadeArm{side}", (0.36 * sx * side, ry + 0.02, 0.45 * sz),
                       (0.36 * sx * side, ry - 0.28, 0.05), 0.03, M["metal"]))
    # Shell racks along the deck sides, in front of the mount.
    nshell = {1: 4, 2: 6, 3: 8}[tier]
    for side in (-1, 1):
        x = 0.4 * sx * side
        y0 = 0.15 * sy
        h.append(c.box(f"ShellRack{side}", (0.12, 0.08 * nshell + 0.04, 0.03), (x, y0, deck + 0.015), M["metal"],
                       bevel=0.0))
        for i in range(nshell):
            y = y0 - 0.04 * nshell + 0.06 + i * 0.08
            h.append(c.cylinder(f"Shell{side}{i}", 0.03, 0.16, (x, y, deck + 0.11), M["patch"], segments=10))
            h.append(c.cylinder(f"ShellTip{side}{i}", 0.03, 0.05, (x, y, deck + 0.215), M["hazred"], segments=10,
                                radius_top=0.01))
    # Barrel travel rest on the bow.
    h.append(c.box("TravelRest", (0.2, 0.06, 0.24 * sz), (0, 0.8 * sy, deck + 0.12 * sz), M["metal"], bevel=0.008))


def flak_hull(h, M, tier, sx, sy, sz, deck, r, wx):
    louvres(h, M, tier, sx, sy, deck, y0=-0.62)
    # Black / white AA chequer bands on the hull sides.
    cols = {1: 8, 2: 10, 3: 12}[tier]
    for side in (-1, 1):
        for row in range(2):
            for i in range(cols):
                y = (-0.75 + 1.5 * (i + 0.5) / cols) * sy
                mat = M["white"] if (i + row) % 2 == 0 else M["dark"]
                h.append(c.box(f"Cheq{side}{row}{i}", (0.012, 1.5 * sy / cols, 0.07 * sz),
                               ((0.535 - row * 0.025) * sx * side, y, (0.555 + row * 0.07) * sz), mat, bevel=0.0,
                               rot=(0, 18 * side, 0)))
    h.append(c.box("Generator", (0.3 * sx, 0.26, 0.2), (-0.24 * sx, -0.55 * sy, deck + 0.1), M["paint"],
                   bevel=0.012))
    h.append(c.box("AmmoBin", (0.22, 0.2, 0.16), (0.24 * sx, -0.58 * sy, deck + 0.08), M["metal"], bevel=0.01))
    cargo_rack(h, M, tier, sx, sy, sz, r)


def arc_hull(h, M, tier, sx, sy, sz, deck, r, wx):
    louvres(h, M, tier, sx, sy, deck, y0=-0.62)
    # Capacitor banks along the back deck.
    for side in (-1, 1):
        for k in range(2 if tier < 3 else 3):
            x = (0.13 + k * 0.16) * sx * side
            h.append(c.cylinder(f"Cap{side}{k}", 0.075, 0.24, (x, -0.55 * sy, deck + 0.12), M["copper"], segments=14))
            h.append(c.cylinder(f"CapTop{side}{k}", 0.05, 0.03, (x, -0.55 * sy, deck + 0.25), M["glow"], segments=12))
    cargo_rack(h, M, tier, sx, sy, sz, r)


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
        t.append(turret_body(M, "TurretBody", 0.26, 0.28, 0.3, 0.21))
        t.append(c.box("Mantlet", (0.2, 0.08, 0.11), (0, 0.31, 0.1), M["paint"], bevel=0.012))
        t.append(c.box("Hatch", (0.16, 0.14, 0.02), (-0.04, -0.1, 0.215), M["patch"], bevel=0.004))
        t.append(c.box("TurretStripe", (0.44, 0.012, 0.05), (0, -0.285, 0.1), M["team"], bevel=0.0))
        t.append(c.box("Antenna", (0.01, 0.01, 0.4), (-0.16, -0.18, 0.41), M["metal"], bevel=0.0))
        b.append(c.cylinder("Sleeve", 0.04, 0.16, (0, 0.08, 0), M["metal"], axis="Y", segments=12))
        b.append(c.cylinder("Tube", 0.026, 0.72, (0, 0.42, 0), M["metal"], axis="Y", segments=12))
        b.append(c.cylinder("Flash", 0.036, 0.08, (0, 0.78, 0), M["metal"], axis="Y", segments=10))
        return t, b, (0, 0.34, 0.1), 0, 0.82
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
            b.append(c.cylinder(f"Tube{side}", 0.032, 1.1, (0.1 * side, 0.55, 0), M["metal"], axis="Y", segments=12))
            b.append(c.cylinder(f"Flash{side}", 0.046, 0.12, (0.1 * side, 1.08, 0), M["metal"], axis="Y",
                                segments=12))
            b.append(c.cylinder(f"Recoil{side}", 0.046, 0.25, (0.1 * side, 0.12, 0), M["metal"], axis="Y",
                                segments=12))
        b.append(c.box("Yoke", (0.3, 0.06, 0.05), (0, 0.4, 0), M["metal"], bevel=0.006))
        return t, b, (0, 0.45, 0.13), 0, 1.15
    # Heavy: big faceted turret with a bustle, cheek armour, smoke launchers, light bar and TWIN long cannons.
    t.append(turret_body(M, "TurretBody", 0.52, 0.48, 0.52, 0.34, top=0.76))
    t.append(c.box("Bustle", (0.7, 0.32, 0.24), (0, -0.62, 0.15), M["paint"], bevel=0.015))
    t.append(c.box("BustleRack", (0.76, 0.36, 0.02), (0, -0.64, 0.28), M["metal"], bevel=0.0))
    t.append(c.box("Stowage", (0.3, 0.22, 0.13), (0.16, -0.66, 0.35), M["canvas"], bevel=0.03))
    t.append(c.box("Mantlet", (0.56, 0.12, 0.22), (0, 0.52, 0.16), M["paint"], bevel=0.02))
    for side in (-1, 1):
        t.append(c.box(f"CheekArmour{side}", (0.06, 0.46, 0.22), (0.48 * side, 0.14, 0.14), M["patch"], bevel=0.008,
                       rot=(0, 0, -22 * side)))
        for k in range(3):
            t.append(c.cylinder(f"Smoke{side}{k}", 0.028, 0.11, (0.4 * side, 0.32 - k * 0.065, 0.32), M["metal"],
                                axis="Y", segments=8, rot=(30, 0, 0)))
        t.append(c.box(f"SideStripe{side}", (0.012, 0.42, 0.07), (0.46 * side, -0.22, 0.16), M["team"], bevel=0.0,
                       rot=(0, 14 * side, 0)))
    t.append(c.box("TurretStripe", (0.9, 0.012, 0.07), (0, -0.784, 0.15), M["team"], bevel=0.0))
    t.append(c.cylinder("Cupola", 0.12, 0.09, (-0.2, -0.2, 0.38), M["paint"], segments=14))
    t.append(c.box("Periscope", (0.08, 0.06, 0.06), (0.16, 0.26, 0.37), M["dark"], bevel=0.004))
    sensor_mast(t, M, 0.28, -0.32, 0.42, 0.34)
    t.append(c.box("LightBar", (0.44, 0.04, 0.03), (0, 0.34, 0.365), M["metal"], bevel=0.0))
    for k in range(4):
        t.append(c.cylinder(f"BarLight{k}", 0.022, 0.03, (-0.165 + k * 0.11, 0.365, 0.365), M["light"], axis="Y",
                            segments=10))
    t.append(c.box("Antenna", (0.012, 0.012, 0.6), (-0.34, -0.56, 0.58), M["metal"], bevel=0.0))
    for side in (-1, 1):
        x = 0.14 * side
        b.append(c.cylinder(f"Sleeve{side}", 0.065, 0.3, (x, 0.15, 0), M["metal"], axis="Y", segments=16))
        b.append(c.cylinder(f"Tube{side}", 0.038, 1.05, (x, 0.8, 0), M["metal"], axis="Y", segments=16,
                            radius_top=0.034))
        b.append(c.cylinder(f"Evacuator{side}", 0.056, 0.18, (x, 0.74, 0), M["metal"], axis="Y", segments=16))
        b.append(c.box(f"Brake{side}", (0.12, 0.15, 0.085), (x, 1.34, 0), M["metal"], bevel=0.012))
    b.append(c.box("Yoke", (0.34, 0.08, 0.06), (0, 0.42, 0), M["metal"], bevel=0.008))
    return t, b, (0, 0.55, 0.16), 0, 1.42


def flame_turret(M, tier):
    """Low wide turret, fat stubby flared nozzle (twin on T3), pilot light under the lip, hoses."""
    t, b = [], []
    s = {1: 0.88, 2: 1.0, 3: 1.2}[tier]
    t.append(c.poly_z("TurretBody", [(x * s, y * s) for x, y in (
        (-0.28, -0.26), (0.28, -0.26), (0.34, 0.0), (0.24, 0.28), (-0.24, 0.28), (-0.34, 0.0))], 0.0, 0.2 * s,
        M["paint"], top_scale=0.72, bevel=0.012))
    t.append(c.box("TurretStripe", (0.5 * s, 0.012, 0.06), (0, -0.265 * s, 0.1 * s), M["team"], bevel=0.0))
    for side in (-1, 1):
        t.append(c.box(f"SideStripe{side}", (0.012, 0.22 * s, 0.06), (0.3 * s * side, -0.05, 0.09 * s), M["team"],
                       bevel=0.0, rot=(0, 0, 0)))
    t.append(c.box("Hatch", (0.16, 0.14, 0.02), (-0.06, -0.08, 0.2 * s), M["patch"], bevel=0.004))
    t.append(c.box("Vision", (0.14, 0.012, 0.03), (0.08, 0.22 * s, 0.17 * s), M["dark"], bevel=0.0, rot=(-30, 0, 0)))
    for side in (-1, 1):
        t.append(c.cylinder(f"Hose{side}", 0.035, 0.45 * s, (0.26 * s * side, -0.05, 0.06 * s), M["rubber"],
                            axis="Y", segments=10, rot=(0, 0, -8 * side)))
    if tier >= 2:
        sensor_mast(t, M, 0.2 * s, -0.18 * s, 0.22, 0.2 * s)
    nozzles = [0.0] if tier < 3 else [-0.13, 0.13]
    L = {1: 0.3, 2: 0.34, 3: 0.4}[tier]
    rr = {1: 0.085, 2: 0.1, 3: 0.1}[tier]
    for k, x in enumerate(nozzles):
        b.append(c.cylinder(f"Body{k}", rr * 1.3, 0.16, (x, 0.04, 0), M["paint"], axis="Y", segments=18))
        b.append(c.cylinder(f"Pipe{k}", rr, L, (x, L / 2 + 0.08, 0), M["metal"], axis="Y", segments=18))
        b.append(c.cylinder(f"Nozzle{k}", rr * 1.05, 0.16, (x, L + 0.15, 0), M["metal"], axis="Y", segments=18,
                            radius_top=rr * 1.75))
        b.append(c.cylinder(f"Bore{k}", rr * 1.5, 0.012, (x, L + 0.232, 0), M["dark"], axis="Y", segments=18))
        b.append(c.box(f"NozzleHaz{k}", (rr * 2.7, 0.04, rr * 2.7), (x, L * 0.55 + 0.08, 0), M["hazard"],
                       bevel=0.0))
        b.append(c.cylinder(f"PilotTube{k}", 0.016, 0.2, (x, L + 0.1, -rr - 0.03), M["metal"], axis="Y", segments=8))
        b.append(c.cylinder(f"Pilot{k}", 0.03, 0.04, (x, L + 0.21, -rr - 0.03), M["light"], axis="Y", segments=10))
    if tier == 3:
        b.append(c.box("NozzleBridge", (0.36, 0.08, 0.06), (0, L * 0.5, 0), M["metal"], bevel=0.004))
    return t, b, (0, 0.24 * s, 0.1 * s), 0, L + 0.24


def siege_turret(M, tier):
    """Rear rotating mount: turntable, cradle cheeks, shield, and a very long howitzer raised 14 degrees."""
    t, b = [], []
    s = {1: 0.88, 2: 1.0, 3: 1.2}[tier]
    L = {1: 1.75, 2: 2.15, 3: 2.55}[tier]
    t.append(c.cylinder("Turntable", 0.42 * s, 0.07, (0, 0, 0.035), M["metal"], segments=24))
    t.append(c.box("Cradle", (0.44 * s, 0.56 * s, 0.24 * s), (0, -0.06, 0.16 * s), M["paint"], bevel=0.015))
    for side in (-1, 1):
        t.append(c.box(f"Cheek{side}", (0.07, 0.4 * s, 0.36 * s), (0.22 * s * side, 0.08, 0.25 * s), M["paint"],
                       bevel=0.01))
        t.append(c.box(f"CheekStripe{side}", (0.012, 0.34 * s, 0.07), (0.257 * s * side, 0.08, 0.3 * s), M["team"],
                       bevel=0.0))
        for k in range(2 + tier):
            t.append(c.cylinder(f"Ready{side}{k}", 0.028, 0.14, (0.33 * s * side, -0.3 * s + k * 0.065, 0.13),
                                M["patch"], segments=10))
    if tier >= 2:
        t.append(c.poly_z("Shield", [(-0.4 * s, 0.34 * s), (0.4 * s, 0.34 * s), (0.33 * s, 0.4 * s),
                                     (-0.33 * s, 0.4 * s)], 0.06, 0.34 * s, M["paint"], top_scale=0.9, bevel=0.006))
        t.append(c.box("ShieldStripe", (0.7 * s, 0.012, 0.07), (0, 0.405 * s, 0.32 * s), M["team"], bevel=0.0))
    t.append(c.box("Seat", (0.12, 0.12, 0.1), (-0.28 * s, -0.32 * s, 0.14), M["canvas"], bevel=0.02))
    t.append(c.box("Sight", (0.06, 0.12, 0.08), (-0.15 * s, 0.24 * s, 0.4 * s), M["metal"], bevel=0.006))
    if tier == 3:
        sensor_mast(t, M, 0.32 * s, -0.38 * s, 0.35, 0.2)
        for side in (-1, 1):
            t.append(c.box(f"AmmoLocker{side}", (0.16, 0.3, 0.2), (0.4 * s * side, -0.36 * s, 0.14), M["metal"],
                           bevel=0.01))
    # Barrel: breech, cradle sleeve, recoil cylinders, long tapered tube, big muzzle brake.
    rb = {1: 0.045, 2: 0.052, 3: 0.062}[tier]
    b.append(c.box("Breech", (0.2 * s, 0.36, 0.2 * s), (0, -0.12, 0), M["metal"], bevel=0.015))
    b.append(c.cylinder("Cradle", rb * 1.7, 0.7, (0, 0.3, 0), M["paint"], axis="Y", segments=16))
    for side in (-1, 1):
        b.append(c.cylinder(f"Recoil{side}", 0.03 * s, 0.6, (0.08 * s * side, 0.3, 0.07 * s), M["metal"], axis="Y",
                            segments=10))
    b.append(c.cylinder("Tube", rb, L, (0, L / 2, 0), M["metal"], axis="Y", segments=16, radius_top=rb * 0.85))
    b.append(c.cylinder("Evacuator", rb * 1.45, 0.24, (0, L * 0.62, 0), M["metal"], axis="Y", segments=16))
    b.append(c.box("Brake", (rb * 3.4, 0.22, rb * 2.4), (0, L + 0.06, 0), M["metal"], bevel=0.012))
    b.append(c.box("BrakeStripe", (rb * 3.5, 0.05, rb * 2.5), (0, L - 0.03, 0), M["hazred"], bevel=0.0))
    b.append(c.box("BarrelStripe", (rb * 2.3, 0.08, rb * 2.3), (0, L * 0.4, 0), M["team"], bevel=0.0))
    return t, b, (0, 0.15, 0.3 * s), 14, L + 0.17


def flak_turret(M, tier):
    """Near-vertical autocannons (2 / 4 / 6) in a cradle and a big phased-array panel on a tall mast."""
    t, b = [], []
    s = {1: 0.88, 2: 1.0, 3: 1.18}[tier]
    t.append(c.poly_z("TurretBody", [(x * s, y * s) for x, y in (
        (-0.32, -0.34), (0.32, -0.34), (0.36, 0.1), (0.22, 0.34), (-0.22, 0.34), (-0.36, 0.1))], 0.0, 0.2 * s,
        M["paint"], top_scale=0.85, bevel=0.012))
    t.append(c.box("TurretStripe", (0.6 * s, 0.012, 0.06), (0, -0.345 * s, 0.1 * s), M["team"], bevel=0.0))
    for side in (-1, 1):
        t.append(c.box(f"Trunnion{side}", (0.07, 0.18, 0.2 * s), (0.2 * s * side, 0.12, 0.27 * s), M["metal"],
                       bevel=0.008))
    # Phased-array panel: big, tilted back, on a tall mast at the back of the mount.
    pw, ph = {1: (0.5, 0.44), 2: (0.62, 0.56), 3: (0.8, 0.7)}[tier]
    mast_h = {1: 0.5, 2: 0.62, 3: 0.72}[tier]
    py = -0.3 * s
    t.append(c.box("ArrayMast", (0.07, 0.07, mast_h), (0, py, 0.2 * s + mast_h / 2), M["metal"], bevel=0.004))
    for side in (-1, 1):
        t.append(strut(f"ArrayBrace{side}", (0.22 * s * side, py + 0.05, 0.2 * s), (0.03 * side, py, 0.2 * s + mast_h * 0.8),
                       0.018, M["metal"]))
    pz = 0.2 * s + mast_h + ph / 2 - 0.08
    panel = [c.box("ArrayPanel", (pw, 0.06, ph), (0, py, pz), M["paint"], bevel=0.012),
             c.box("ArrayFace", (pw - 0.05, 0.012, ph - 0.05), (0, py + 0.033, pz), M["dark"], bevel=0.0),
             c.box("ArrayStripe", (pw + 0.004, 0.064, 0.06), (0, py, pz + ph / 2 - 0.05), M["team"], bevel=0.0)]
    cols, rows = int(pw / 0.09), int(ph / 0.09)
    for i in range(cols):
        for j in range(rows):
            if (i + j) % 2 == 0:
                panel.append(c.box(f"Elem{i}_{j}", (0.05, 0.008, 0.05),
                                   (-pw / 2 + 0.06 + i * (pw - 0.12) / max(1, cols - 1), py + 0.041,
                                    pz - ph / 2 + 0.06 + j * (ph - 0.12) / max(1, rows - 1)), M["metal"], bevel=0.0))
    for k in (-1, 1):
        panel.append(c.cylinder(f"Beacon{k}", 0.025, 0.04, (k * (pw / 2 - 0.04), py, pz + ph / 2 + 0.02), M["light"],
                                segments=8))
    for ob in panel:  # tilt back 15 degrees about the panel's bottom edge
        p = Vector((0, py, pz - ph / 2))
        R = Matrix.Rotation(math.radians(-15), 4, "X")
        ob.rotation_mode = "XYZ"
        ob.matrix_basis = Matrix.Translation(p) @ R @ Matrix.Translation(-p) @ ob.matrix_basis
    t += panel
    if tier == 3:
        t.append(c.cylinder("SmallDish", 0.12, 0.035, (0.36 * s, -0.16 * s, 0.3 * s), M["metal"], segments=16,
                            radius_top=0.06))
    # Guns: barrels side by side in two groups either side of the cradle, ammo boxes chequered black / white.
    per = {1: 1, 2: 2, 3: 3}[tier]
    gl = {1: 0.7, 2: 0.82, 3: 0.95}[tier]
    b.append(c.box("GunCradle", (0.26 * s, 0.3, 0.16 * s), (0, 0.04, 0), M["paint"], bevel=0.012))
    for side in (-1, 1):
        gx0 = (0.16 + 0.035 * per) * s * side
        b.append(c.box(f"Receiver{side}", (0.075 * per + 0.04, 0.34, 0.13 * s), (gx0, 0.06, 0.0), M["metal"],
                       bevel=0.01))
        ax = gx0 + (0.0375 * per + 0.1) * side
        b.append(c.box(f"AmmoBox{side}", (0.12, 0.24, 0.18 * s), (ax, -0.04, -0.02), M["white"], bevel=0.01))
        for q in range(2):
            b.append(c.box(f"AmmoCheq{side}{q}", (0.124, 0.12, 0.09 * s),
                           (ax, -0.1 + q * 0.12, -0.02 + (0.045 if q == 0 else -0.045) * s), M["dark"], bevel=0.0))
        for k in range(per):
            gx = gx0 + (k - (per - 1) / 2) * 0.075
            b.append(c.cylinder(f"Shroud{side}{k}", 0.034, 0.2, (gx, 0.32, 0.0), M["metal"], axis="Y", segments=12))
            b.append(c.cylinder(f"Barrel{side}{k}", 0.019, gl, (gx, 0.24 + gl / 2, 0.0), M["metal"], axis="Y",
                                segments=10))
            b.append(c.cylinder(f"Hider{side}{k}", 0.027, 0.07, (gx, 0.25 + gl, 0.0), M["metal"], axis="Y",
                                segments=8))
            b.append(c.box(f"BarrelBand{side}{k}", (0.05, 0.05, 0.05), (gx, 0.24 + gl * 0.6, 0.0),
                           M["white"] if k % 2 == 0 else M["dark"], bevel=0.0))
    return t, b, (0, 0.12, 0.3 * s), 72, 0.29 + gl


def arc_turret(M, tier):
    """A copper Tesla coil with a glowing tip on a low armoured mount; twin side coils at tier 3."""
    t, b = [], []
    s = {1: 0.88, 2: 1.0, 3: 1.18}[tier]
    t.append(turret_body(M, "TurretBody", 0.38 * s, 0.34 * s, 0.34 * s, 0.2 * s))
    t.append(c.box("TurretStripe", (0.6 * s, 0.012, 0.06), (0, -0.345 * s, 0.1 * s), M["team"], bevel=0.0))
    t.append(c.cylinder("CoilBase", 0.26 * s, 0.07, (0, 0, 0.23 * s), M["metal"], segments=24))
    if tier == 3:
        for side in (-1, 1):
            x = 0.38 * side
            t.append(c.cylinder(f"SideCoil{side}", 0.05, 0.5, (x, -0.1, 0.4), M["copper"], segments=12, radius_top=0.03))
            t.append(c.cylinder(f"SideTip{side}", 0.06, 0.1, (x, -0.1, 0.7), M["glow"], segments=12, radius_top=0.02))
    n, L = {1: (4, 0.72), 2: (5, 0.9), 3: (6, 1.1)}[tier]
    b.append(c.cylinder("CoilCore", 0.075, L, (0, L / 2, 0), M["dark"], axis="Y", segments=16, radius_top=0.055))
    for i in range(n):
        b.append(c.cylinder(f"CoilDisc{i}", 0.21 - 0.018 * i, 0.06, (0, 0.1 + i * (L - 0.14) / (n - 1), 0), M["copper"], axis="Y",
                            segments=20))
    b.append(c.cylinder("CoilCrown", 0.25, 0.07, (0, L, 0), M["metal"], axis="Y", segments=20, radius_top=0.14))
    b.append(c.cylinder("CoilTip", 0.13, 0.26, (0, L + 0.16, 0), M["glow"], axis="Y", segments=16, radius_top=0.04))
    return t, b, (0, 0.0, 0.24 * s), 90, L + 0.3


TURRETS = {"battle": battle_turret, "flame": flame_turret, "siege": siege_turret, "flak": flak_turret, "arc": arc_turret}
# Turret pivot position along the hull (fraction of the Warden half-length; z is the deck height).
PIVOT_Y = {"battle": -0.08, "flame": 0.24, "siege": -0.45, "flak": 0.12, "arc": 0.05}


def screen_extent(objs, dirs=64):
    """Max |x|, |y| in pixels (64 px/m) of the objects' vertices over `dirs` rotations about the world Z axis,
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
    for i in range(dirs):
        R = Matrix.Rotation(i * 2 * math.pi / dirs, 3, "Z")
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
    piv = (0.0, round(PIVOT_Y[kind] * dims(kind, tier)["sy"], 4), round(deck, 4))
    turret_ob = join_at(t_parts, "Turret")
    turret_ob.location = piv
    barrel_ob = join_at(b_parts, "Barrel")
    barrel_ob.parent = turret_ob
    barrel_ob.location = b_loc
    barrel_ob.rotation_euler = (math.radians(elev), 0, 0)
    c.empty("Muzzle", (0, muzzle_y, 0), parent=barrel_ob)
    bpy.context.view_layer.update()
    hx, hy = screen_extent([hull_ob])
    # The turret is rendered with its pivot over the ground origin.
    turret_ob.location = (0, 0, deck)
    bpy.context.view_layer.update()
    tx, ty = screen_extent([turret_ob, barrel_ob])
    turret_ob.location = piv
    # The hull frame also holds its shadow, which falls to the lower right: a starting point, check the edges.
    need = max(max(hx, hy) + 40, max(tx, ty) + 4)
    frame = int(math.ceil(2 * need / 32.0)) * 32
    os.makedirs(OUT, exist_ok=True)
    c.export_glb(os.path.join(OUT, f"{name}.glb"))
    paint = ",".join(f"{v:g}" for v in PAINT[kind])
    print(f"BUILT {name} frame {frame} paint {paint} hull_ext {hx:.0f},{hy:.0f} turret_ext {tx:.0f},{ty:.0f} "
          f"pivot {piv}")


if __name__ == "__main__":
    for n in NAMES:
        build(n)
