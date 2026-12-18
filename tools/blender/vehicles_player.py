"""Player faction tank roster: four tracked types in three tiers, all from the Scrapper's salvage-army family.

Run:  blender -b --python tools/blender/vehicles_player.py -- <out_dir> [names ...] [--meta <sprites_dir>]

Writes <out_dir>/<name>.glb for each vehicle (default: all fifteen), names player_<type>_t<tier> with type in
battle / flame / siege / flak / arc and tier 1..3. Each model has the usual parts for sprites.py: "Hull", "Turret"
(origin = rotation pivot) with child "Barrel" and its child empty "Muzzle" at the weapon tip, and placeholder
materials (Paint, Patch, Rust, Metal, Track, Rubber, Light, TeamMark, Insignia, InsigniaDark, Canvas, Wood,
FuelTank) that sprites.py swaps for weathered ones. It also merges the exhaust stack tops (model metres: x right,
y forward, z up) into <sprites_dir>/<name>.json (default assets/sprites), which sprites.py keeps, and prints
"FRAME <name> <px> <paint>": the smallest square sprite frame (at 64 px/m, multiple of 16) that holds every
direction of the hull with its shadow and of the turret with its gun, and the paint colour to pass to sprites.py.

Look: welded mismatched plates, rust patches, exhaust stacks, amber/black hazard stripes (TeamMark), dozer
blades, slat cages and jerrycans. Each type has its own paint and silhouette so they read apart in a crowd:
  battle  olive-khaki; a normal cannon tank (twin cannon at T3).
  flame   charcoal hull, short and squat; tall bright red-orange fuel tanks standing above the deck; a fat
          stubby nozzle with a pilot light (twin at T3).
  siege   pale sand; long, low chassis; a very long, slightly raised howitzer reaching far past the bow (a big
          rocket box at T3); large recoil spades raised at the back.
  flak    grey-green with white / black chequer bands; near-vertical autocannons (2 / 4 / 6 barrels) and a big
          sensor panel or dish on a mast: the tallest silhouette.
  arc     teal-grey; a copper Tesla coil with a glowing tip standing on the turret (flanked by two small coils at
          T3) and capacitor banks on the back deck.
Tiers scale the Scrapper hull and change the kit:
  T1  ~1.8 m, light and crude: four road wheels, a pipe ram instead of a blade, one stack, thin rusty plates.
  T2  ~2.2 m, the Scrapper's hull (player_battle_t2 is the Scrapper).
  T3  ~2.8 m, wider and taller: six wheels, double armour skirts, appliqué plates, toothed blade, four stacks,
      light bar, stowage, and a doubled weapon.
"""
import json
import math
import os
import random
import sys

import bpy
from mathutils import Euler, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common as c  # noqa: E402
import render_setup  # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
TYPES = ("battle", "flame", "siege", "flak", "arc")
TIER_SCALE = {1: (0.86, 0.82, 0.86), 2: (1.0, 1.0, 1.0), 3: (1.25, 1.3, 1.2)}
# Type proportions on top of the tier: flame short and squat, siege long and low.
TYPE_SCALE = {"battle": (1.0, 1.0, 1.0), "flame": (1.06, 0.88, 0.9), "siege": (0.97, 1.14, 0.85),
              "flak": (1.0, 1.0, 1.0), "arc": (1.0, 1.0, 1.0)}
# Paint colour per type (linear RGB), passed to sprites.py.
PAINT = {"battle": (0.15, 0.14, 0.08), "flame": (0.032, 0.03, 0.028), "siege": (0.42, 0.34, 0.2),
         "flak": (0.12, 0.15, 0.12), "arc": (0.1, 0.17, 0.17)}
PIVOT_Y = {"battle": 0.02, "flame": 0.2, "siege": -0.28, "flak": 0.1, "arc": 0.05}
PPM = 64.0
DIRS = 64


class Mats:
    def __init__(self):
        self.paint = c.material("Paint", (0.45, 0.43, 0.3), 0.3, 0.6)
        self.patch = c.material("Patch", (0.3, 0.3, 0.28), 0.5, 0.5)
        self.rust = c.material("Rust", (0.4, 0.17, 0.08), 0.4, 0.8)
        self.metal = c.material("Metal", (0.2, 0.2, 0.2), 0.9, 0.45)
        self.track = c.material("Track", (0.16, 0.15, 0.14), 0.8, 0.7)
        self.rubber = c.material("Rubber", (0.05, 0.05, 0.05), 0.0, 0.9)
        self.light = c.material("Light", (1.0, 0.95, 0.8), 0.0, 0.3, emission=(1.0, 0.95, 0.8))
        self.team = c.material("TeamMark", (0.85, 0.62, 0.12), 0.2, 0.5)
        self.white = c.material("Insignia", (0.8, 0.8, 0.75), 0.0, 0.6)
        self.dark = c.material("InsigniaDark", (0.05, 0.05, 0.05), 0.0, 0.7)
        self.canvas = c.material("Canvas", (0.36, 0.34, 0.24), 0.0, 0.95)
        self.wood = c.material("Wood", (0.35, 0.25, 0.15), 0.0, 0.85)
        self.fuel = c.material("FuelTank", (0.8, 0.16, 0.03), 0.2, 0.5)
        self.copper = c.material("Copper", (0.7, 0.35, 0.15), 0.9, 0.35)
        self.glow = c.material("ArcGlow", (0.4, 0.85, 1.0), 0.0, 0.3, emission=(0.4, 0.85, 1.0))


class Kit:
    """The common.py primitives with every size and position scaled by (sx, sy, sz)."""

    def __init__(self, s):
        self.sx, self.sy, self.sz = s

    def v(self, p):
        return (p[0] * self.sx, p[1] * self.sy, p[2] * self.sz)

    def box(self, name, size, loc, mat, bevel=0.012, rot=None):
        return c.box(name, self.v(size), self.v(loc), mat, bevel=bevel, rot=rot)

    def cyl(self, name, r, depth, loc, mat, axis="Z", segments=24, bevel=0.006, radius_top=None, rot=None):
        k = {"X": (self.sy + self.sz) / 2, "Y": (self.sx + self.sz) / 2, "Z": (self.sx + self.sy) / 2}[axis]
        d = {"X": self.sx, "Y": self.sy, "Z": self.sz}[axis]
        return c.cylinder(name, r * k, depth * d, self.v(loc), mat, axis=axis, segments=segments, bevel=bevel,
                          radius_top=None if radius_top is None else radius_top * k, rot=rot)

    def profile_x(self, name, pts, width, mat, x=0.0, bevel=0.015):
        return c.profile_x(name, [(y * self.sy, z * self.sz) for y, z in pts], width * self.sx, mat, x=x * self.sx,
                           bevel=bevel)

    def poly_z(self, name, pts, z0, h, mat, top_scale=1.0, bevel=0.015):
        return c.poly_z(name, [(x * self.sx, y * self.sy) for x, y in pts], z0 * self.sz, h * self.sz, mat,
                        top_scale=top_scale, bevel=bevel)

    def stadium_x(self, name, length, radius, width, center, mat, bevel=0.01):
        return c.stadium_x(name, length * self.sy, radius * self.sz, width * self.sx, self.v(center), mat, bevel=bevel)

    def beam(self, name, p0, p1, w, mat):
        p0, p1 = Vector(self.v(p0)), Vector(self.v(p1))
        d = p1 - p0
        ob = c.box(name, (w, w, d.length), (0, 0, 0), mat, bevel=0.0)
        ob.rotation_mode = "QUATERNION"
        ob.rotation_quaternion = d.to_track_quat("Z", "Y")
        ob.location = (p0 + p1) / 2
        return ob


def hazard_band(K, prefix, n, x0, x1, loc_yz, size_yz, M, rot=(0, 40, 0), mats=None):
    """Row of slanted stripes across x0..x1 (the Scrapper blade pattern), amber / black by default."""
    mats = mats or (M.team, M.dark)
    parts = []
    step = (x1 - x0) / (n - 1)
    for i in range(n):
        parts.append(K.box(f"{prefix}{i}", (step * 0.82, size_yz[0], size_yz[1]), (x0 + i * step, *loc_yz),
                           mats[i % 2], bevel=0.0, rot=rot))
    return parts


def chequer(K, prefix, x, y0, y1, z, h, M, n=8, thick=0.012):
    """Two-row white / black chequer band on a side face at x, from y0 to y1."""
    parts = []
    step = (y1 - y0) / n
    for i in range(n):
        for r in range(2):
            mat = M.white if (i + r) % 2 == 0 else M.dark
            parts.append(K.box(f"{prefix}{i}{r}", (thick, step, h / 2), (x, y0 + (i + 0.5) * step, z + (r - 0.5) * h / 2),
                               mat, bevel=0.0))
    return parts


# --- Hull ----------------------------------------------------------------------------------------------


def build_hull(K, tier, kind, M, *, separate=False):
    """Scrapper hull (exact at T2 battle) with tier kit and type deck. Returns (Hull object, exhaust tops)."""
    rnd = random.Random(tier * 10 + TYPES.index(kind))
    H = []
    exhaust = []
    H.append(K.profile_x("HullBody", [
        (-0.95, 0.3), (-0.97, 0.6), (-0.88, 0.68), (0.4, 0.68), (0.86, 0.44), (0.9, 0.32), (0.8, 0.22), (-0.86, 0.22),
    ], 0.94, M.paint, bevel=0.02))
    for side in (-1, 1):
        H.append(K.box(f"Sponson{side}", (0.32, 1.5, 0.12 if tier > 1 else 0.07),
                       (0.62 * side, -0.12, 0.62 if tier > 1 else 0.6), M.paint, bevel=0.012))
        H.append(K.box(f"Fender{side}", (0.34, 0.34, 0.02), (0.62 * side, 0.74, 0.5), M.paint, bevel=0.004,
                       rot=(-28, 0, 0)))

    # Tracks: road wheel count by tier, cleats, sprockets.
    n_wheels = {1: 4, 2: 5, 3: 6}[tier]
    wheel_r = {1: 0.15, 2: 0.13, 3: 0.12}[tier]
    for side in (-1, 1):
        x = 0.6 * side
        H.append(K.stadium_x(f"Track{side}", 1.96, 0.17, 0.3, (x, -0.02, 0.17), M.track))
        for i in range(28):
            H.append(K.box(f"Cleat{side}{i}", (0.32, 0.026, 0.022), (x, -0.84 + i * 0.062, 0.345), M.track, bevel=0.0))
        for i in range(n_wheels):
            y = -0.66 + i * 1.28 / (n_wheels - 1)
            H.append(K.cyl(f"Wheel{side}{i}", wheel_r, 0.08, (x + 0.11 * side, y, 0.15), M.rubber, axis="X", segments=18))
            H.append(K.cyl(f"Hub{side}{i}", wheel_r * 0.46, 0.09, (x + 0.11 * side, y, 0.15), M.metal, axis="X",
                           segments=10))
        H.append(K.cyl(f"Sprocket{side}", 0.13, 0.09, (x + 0.1 * side, -0.88, 0.2), M.metal, axis="X", segments=14))
        if tier == 1:
            for y in (-0.3, 0.3):
                H.append(K.cyl(f"Roller{side}{y}", 0.05, 0.06, (x + 0.1 * side, y, 0.36), M.metal, axis="X",
                               segments=10))

    # Skirts: T1 a few odd plates, T2 the Scrapper's mismatched set, T3 a double layer of heavy plates.
    skirts = {1: ((-1, (1,)), (1, (2,))), 2: ((-1, (0, 1, 2, 3)), (1, (0, 2, 3))),
              3: ((-1, (0, 1, 2, 3)), (1, (0, 1, 2, 3)))}
    rust_set = {1: ((-1, 1), (1, 2)), 2: ((-1, 1), (1, 3)), 3: ((1, 1),)}[tier]
    for side, plates in skirts[tier]:
        for i in plates:
            y = -0.66 + i * 0.4
            mat = M.rust if (side, i) in rust_set else (M.patch if tier == 1 else M.paint)
            thick = {1: 0.018, 2: 0.025, 3: 0.04}[tier]
            H.append(K.box(f"Skirt{side}{i}", (thick, 0.38, 0.2 if tier < 3 else 0.26),
                           (0.79 * side, y, 0.46 if tier < 3 else 0.44), mat, bevel=0.004, rot=(rnd.uniform(-3, 3), 0, 0)))
            if tier == 3:
                H.append(K.box(f"OuterSkirt{side}{i}", (0.03, 0.36, 0.16), (0.84 * side, y + 0.03, 0.56), M.patch,
                               bevel=0.004, rot=(rnd.uniform(-4, 4), 0, 0)))
                for b in range(3):
                    H.append(K.box(f"Bolt{side}{i}{b}", (0.02, 0.025, 0.025), (0.86 * side, y - 0.12 + b * 0.12, 0.6),
                                   M.metal, bevel=0.0))
    if tier == 3:
        for side in (-1, 1):
            H.append(K.box(f"SkirtStripe{side}", (0.012, 1.55, 0.05), (0.825 * side, -0.06, 0.36), M.team, bevel=0.0))
    if kind == "flak":
        for side in (-1, 1):
            H += chequer(K, f"HullChq{side}", 0.79 * side + 0.035 * side * (tier == 3) + 0.012 * side, -0.82, 0.62,
                         0.5 if tier < 3 else 0.62, 0.12, M, n=10)

    # Front: T1 pipe ram, T2/T3 dozer blade with hazard stripes (T3 adds teeth).
    if tier == 1:
        for z in (0.2, 0.34):
            H.append(K.cyl(f"RamPipe{z}", 0.04, 1.3, (0, 0.98, z), M.rust if z > 0.3 else M.metal, axis="X", segments=12))
        for side in (-1, 1):
            H.append(K.box(f"RamArm{side}", (0.05, 0.3, 0.05), (0.45 * side, 0.86, 0.28), M.metal, bevel=0.006,
                           rot=(-18, 0, 0)))
            H.append(K.box(f"RamPost{side}", (0.06, 0.06, 0.24), (0.55 * side, 0.98, 0.27), M.metal, bevel=0.006))
        H += hazard_band(K, "RamHaz", 5, -0.32, 0.32, (0.62, 0.55), (0.012, 0.16), M, rot=(-62, 30, 0))
    else:
        H.append(K.box("Blade", (1.5, 0.07, 0.3), (0, 1.02, 0.26), M.metal, bevel=0.015))
        H.append(K.box("BladeLip", (1.5, 0.1, 0.04), (0, 1.05, 0.12), M.metal, bevel=0.008))
        for side in (-1, 1):
            H.append(K.box(f"PushArm{side}", (0.06, 0.4, 0.06), (0.5 * side, 0.82, 0.3), M.metal, bevel=0.008,
                           rot=(-18, 0, 0)))
        H += hazard_band(K, "Hazard", 9, -0.64, 0.64, (1.06, 0.27), (0.012, 0.36), M)
        H.append(K.box("BladeTop", (1.52, 0.03, 0.04), (0, 1.07, 0.42), M.metal, bevel=0.004))
        H.append(K.box("BladeBottom", (1.52, 0.03, 0.04), (0, 1.07, 0.12), M.metal, bevel=0.004))
        for side in (-1, 1):
            H.append(K.box(f"BladeEnd{side}", (0.07, 0.05, 0.34), (0.76 * side, 1.06, 0.27), M.metal, bevel=0.004))
        if tier == 3:
            for i in range(6):
                H.append(K.box(f"Tooth{i}", (0.07, 0.1, 0.07), (-0.6 + i * 0.24, 1.1, 0.08), M.metal, bevel=0.006,
                               rot=(45, 0, 0)))

    # Welded patches (T1 extra rust), spare track (T2/T3), appliqué armour (T3).
    for name, size, loc, rot in (("PatchA", (0.3, 0.02, 0.18), (0.22, 0.62, 0.55), (-62, 0, 8)),
                                 ("PatchB", (0.22, 0.02, 0.14), (-0.28, 0.7, 0.5), (-62, 0, -5)),
                                 ("PatchC", (0.02, 0.3, 0.14), (0.475, -0.4, 0.42), None),
                                 ("PatchD", (0.02, 0.22, 0.12), (-0.475, 0.2, 0.38), None)):
        H.append(K.box(name, size, loc, M.rust if tier == 1 and name in ("PatchA", "PatchD") else M.patch, bevel=0.003,
                       rot=rot))
    if tier == 1:
        H.append(K.box("PatchE", (0.26, 0.02, 0.2), (-0.1, -0.97, 0.45), M.rust, bevel=0.003, rot=(0, 0, 4)))
        H.append(K.box("PatchF", (0.02, 0.4, 0.1), (-0.475, -0.5, 0.5), M.rust, bevel=0.003))
    if tier >= 2 and kind in ("battle", "flak"):
        for i in range(4):
            H.append(K.box(f"SpareTrack{i}", (0.3, 0.06, 0.02), (0, 0.5 + i * 0.065, 0.66 - i * 0.034), M.track,
                           bevel=0.003, rot=(-28, 0, 0)))
    if tier == 3:
        for side in (-1, 1):
            H.append(K.box(f"Applique{side}", (0.36, 0.05, 0.22), (0.24 * side, 0.68, 0.52), M.patch, bevel=0.008,
                           rot=(-62, 0, 0)))
            H.append(K.box(f"CheekPlate{side}", (0.04, 0.9, 0.14), (0.5 * side, -0.05, 0.6), M.patch, bevel=0.006))

    # Engine deck and exhaust stacks (T3: four).
    if kind in ("battle", "flak", "arc"):
        for i in range(5):
            H.append(K.box(f"Grille{i}", (0.5, 0.035, 0.02), (0, -0.48 - i * 0.07, 0.69), M.metal, bevel=0.003))
        H.append(K.box("DeckHatch", (0.32, 0.26, 0.025), (-0.1, -0.08, 0.69), M.patch, bevel=0.005))
    if kind == "flame":
        spots = {1: ((0.62, -0.8),), 2: ((-0.62, -0.8), (0.62, -0.8)),
                 3: ((-0.62, -0.85), (0.62, -0.85), (-0.62, -0.55), (0.62, -0.55))}[tier]
    else:
        spots = {1: ((0.36, -0.86),), 2: ((-0.36, -0.86), (0.36, -0.86)),
                 3: ((-0.44, -0.86), (-0.26, -0.86), (0.26, -0.86), (0.44, -0.86))}[tier]
    for k, (sx_, sy_) in enumerate(spots):
        h = 0.5 if tier < 3 else 0.56
        H.append(K.cyl(f"Stack{k}", 0.05, h, (sx_, sy_, 0.65 + h / 2), M.rust, segments=12))
        H.append(K.cyl(f"StackCap{k}", 0.065, 0.05, (sx_, sy_, 0.66 + h), M.metal, segments=12))
        H.append(K.box(f"StackBrace{k}", (0.04, 0.12, 0.03), (sx_, sy_ + 0.06, 0.8), M.metal, bevel=0.003))
        exhaust.append([round(sx_ * K.sx, 3), round(sy_ * K.sy, 3), round((0.69 + h) * K.sz, 3)])
    # Headlights: T1 one, T2 two, T3 two plus a light bar and antennas.
    for side in ((-1,) if tier == 1 else (-1, 1)):
        H.append(K.cyl(f"Headlight{side}", 0.035, 0.05, (0.62 * side, 0.6, 0.72), M.light, axis="Y", segments=12))
        H.append(K.box(f"LightCage{side}", (0.1, 0.02, 0.1), (0.62 * side, 0.65, 0.72), M.metal, bevel=0.002))
    if tier == 3:
        H.append(K.box("LightBar", (0.6, 0.05, 0.04), (0, 0.42, 0.74), M.metal, bevel=0.004))
        for i in range(4):
            H.append(K.cyl(f"BarLight{i}", 0.025, 0.03, (-0.22 + i * 0.147, 0.45, 0.74), M.light, axis="Y", segments=10))

    # Rear: spare wheel, jerrycans, tarp, team panel, turret ring.
    if kind != "siege":
        H.append(K.cyl("SpareWheel", 0.13, 0.07, (0.0, -0.98, 0.45), M.rubber, axis="Y", segments=18))
        H.append(K.cyl("SpareHub", 0.06, 0.08, (0.0, -0.99, 0.45), M.metal, axis="Y", segments=10))
    for side in {1: (1,), 2: (-1, 1), 3: (-1, 1)}[tier]:
        H.append(K.box(f"Jerry{side}", (0.12, 0.06, 0.16), (0.3 * side, -0.99, 0.42), M.rust if side < 0 else M.paint,
                       bevel=0.01))
    if tier == 3:
        for i, side in enumerate((-1, 1)):
            H.append(K.box(f"Crate{side}", (0.22, 0.2, 0.14), (0.62 * side, 0.32, 0.77), M.wood, bevel=0.008,
                           rot=(0, 0, 6 * side)))
    if kind in ("battle", "flak"):
        H.append(K.cyl("Tarp", 0.07, 0.6, (0.0, -0.66, 0.76), M.canvas, axis="X", segments=12))
    H.append(K.box("TeamPanel", (0.26, 0.2, 0.006), (0.18, 0.18, 0.684), M.team, bevel=0.0))
    H.append(K.cyl("TurretRing", 0.38, 0.04, (0, PIVOT_Y[kind], 0.69), M.metal, segments=28))

    # Type deck gear.
    if kind == "flame":
        # Tall pressurised fuel tanks standing on the back deck, rising well above the hull and turret.
        n_t, r, h = {1: (2, 0.11, 0.55), 2: (2, 0.14, 0.72), 3: (3, 0.15, 0.85)}[tier]
        xs = (-0.17, 0.17) if n_t == 2 else (-0.3, 0.0, 0.3)
        y = -0.58
        H.append(K.box("TankCradle", (0.75, 0.42, 0.06), (0, y, 0.71), M.metal, bevel=0.006))
        for i, x in enumerate(xs):
            H.append(K.cyl(f"FuelTank{i}", r, h, (x, y, 0.74 + h / 2), M.fuel, segments=20))
            H.append(K.cyl(f"FuelDome{i}", r, 0.08, (x, y, 0.74 + h + 0.04), M.fuel, segments=20, radius_top=r * 0.5))
            for k, z in enumerate((0.3, 0.55, 0.8)):
                H.append(K.cyl(f"FuelBand{i}{k}", r * 1.05, 0.05, (x, y, 0.74 + h * z), M.team if k % 2 == 0 else M.dark,
                               segments=20))
            H.append(K.cyl(f"FuelValve{i}", 0.03, 0.08, (x, y, 0.74 + h + 0.12), M.metal, segments=10))
            H.append(K.beam(f"Hose{i}", (x, y + r, 0.74 + h * 0.4), (x * 0.3, PIVOT_Y[kind] - 0.25, 0.75), 0.035,
                            M.rubber))
        H.append(K.box("TankStrap", (0.8, 0.03, 0.04), (0, y - r - 0.02, 0.74 + h * 0.65), M.metal, bevel=0.0))
        for side in (-1, 1):
            H.append(K.beam(f"TankStay{side}", (0.4 * side, y, 0.71), (0.36 * side, y, 0.74 + h * 0.65), 0.03, M.metal))
    elif kind == "siege":
        # Big recoil spades raised behind the hull on hydraulic rams.
        for side in (-1, 1):
            x = 0.3 * side
            H.append(K.beam(f"SpadeArm{side}", (x, -0.9, 0.45), (x, -1.22, 0.8), 0.07, M.metal))
            H.append(K.box(f"Spade{side}", (0.38, 0.05, 0.42), (x, -1.26, 0.82), M.paint, bevel=0.01, rot=(-30, 0, 0)))
            H.append(K.box(f"SpadeTeeth{side}", (0.38, 0.07, 0.05), (x, -1.37, 1.0), M.metal, bevel=0.004, rot=(-30, 0, 0)))
            H.append(K.beam(f"SpadeRam{side}", (x, -0.9, 0.7), (x, -1.18, 0.95), 0.04, M.metal))
            H += hazard_band(K, f"SpadeHaz{side}", 3, x - 0.12, x + 0.12, (-1.24, 0.8), (0.012, 0.3), M,
                             rot=(-30, 30, 0))
        for side in (-1, 1):
            for k in range(2 if tier < 3 else 3):
                H.append(K.box(f"Ammo{side}{k}", (0.26, 0.2, 0.14), (0.62 * side, 0.4 - k * 0.24, 0.75), M.wood,
                               bevel=0.008, rot=(0, 0, rnd.uniform(-5, 5))))
        # Travel lock: the barrel rests in it near the bow.
        H.append(K.beam("TravelLockL", (-0.08, 0.72, 0.62), (0, 0.72, 0.86), 0.04, M.metal))
        H.append(K.beam("TravelLockR", (0.08, 0.72, 0.62), (0, 0.72, 0.86), 0.04, M.metal))
    elif kind == "flak":
        for side in (-1, 1):
            H.append(K.box(f"AmmoBox{side}", (0.2, 0.3, 0.16), (0.3 * side, -0.62, 0.77), M.paint, bevel=0.01))
            H.append(K.box(f"AmmoStripe{side}", (0.21, 0.04, 0.17), (0.3 * side, -0.55, 0.77), M.team, bevel=0.0))
    elif kind == "arc":
        # Capacitor banks on the back deck, cabled up to the turret.
        for side in (-1, 1):
            for k in range(2 if tier < 3 else 3):
                x = (0.14 + k * 0.17) * side
                H.append(K.cyl(f"Cap{side}{k}", 0.075, 0.26, (x, -0.62, 0.84), M.copper, segments=14))
                H.append(K.cyl(f"CapTop{side}{k}", 0.05, 0.03, (x, -0.62, 0.98), M.glow, segments=12))
            H.append(K.beam(f"Cable{side}", (0.2 * side, -0.55, 0.85), (0.14 * side, PIVOT_Y[kind] - 0.28, 0.74), 0.03,
                            M.rubber))
    if separate:
        return H, exhaust
    return c.join(H, "Hull"), exhaust


# --- Turrets ---------------------------------------------------------------------------------------------
# Each returns (turret parts, barrel parts, barrel location in turret space, barrel elevation deg, muzzle y).
# Turret parts scale with the vehicle; barrel parts are absolute and modelled along +Y from the barrel origin.


def turret_battle(K, tier, M):
    T = []
    T.append(K.poly_z("TurretBody", [
        (-0.36, -0.4), (0.36, -0.4), (0.44, 0.02), (0.22, 0.4), (-0.22, 0.4), (-0.44, 0.02),
    ], 0.0, 0.24, M.paint, top_scale=0.84, bevel=0.014))
    T.append(K.box("Mantlet", (0.32 if tier < 2 else 0.42, 0.12, 0.17), (0, 0.43, 0.12), M.paint, bevel=0.02))
    T.append(K.box("TurretPatch", (0.2, 0.16, 0.012), (0.12, -0.1, 0.245), M.rust if tier == 1 else M.patch, bevel=0.002))
    T.append(K.cyl("Cupola", 0.11, 0.1, (-0.16, -0.16, 0.28), M.paint, segments=16))
    T.append(K.cyl("CupolaLid", 0.1, 0.025, (-0.16, -0.2, 0.345), M.metal, segments=16, rot=(-25, 0, 0)))
    if tier >= 2:
        T.append(K.box("Rangefinder", (0.72, 0.07, 0.07), (0, 0.12, 0.27), M.metal, bevel=0.01))
        for side in (-1, 1):
            T.append(K.cyl(f"RFEnd{side}", 0.045, 0.06, (0.37 * side, 0.12, 0.27), M.metal, axis="X", segments=12))
        T.append(K.cyl("SpotBody", 0.07, 0.12, (0.2, -0.05, 0.33), M.metal, axis="Y", segments=14))
        T.append(K.cyl("SpotLens", 0.06, 0.02, (0.2, 0.02, 0.33), M.light, axis="Y", segments=14))
        for i in range(9):
            T.append(K.box(f"Slat{i}", (0.02, 0.02, 0.26), (-0.4 + i * 0.1, -0.56, 0.12), M.metal, bevel=0.0))
        for z in (0.0, 0.24):
            T.append(K.box(f"SlatRail{z}", (0.84, 0.02, 0.02), (0, -0.56, z), M.metal, bevel=0.0))
            for side in (-1, 1):
                T.append(K.box(f"SlatSide{side}{z}", (0.02, 0.2, 0.02), (0.42 * side, -0.47, z), M.metal, bevel=0.0))
    else:
        T.append(K.box("BustleBox", (0.5, 0.18, 0.16), (0, -0.48, 0.1), M.patch, bevel=0.008))
        T.append(K.box("BustleRail", (0.6, 0.02, 0.02), (0, -0.58, 0.2), M.metal, bevel=0.0))
    T.append(K.box("Antenna", (0.012, 0.012, 0.8), (-0.32, -0.42, 0.5), M.metal, bevel=0.0))
    T.append(K.box("Pennant", (0.004, 0.14, 0.08), (-0.32, -0.49, 0.86), M.team, bevel=0.0))
    for side in (-1, 1):
        T.append(K.box(f"TurretBand{side}", (0.022, 0.24, 0.06), (0.405 * side, 0.02, 0.12), M.team, bevel=0.0))
    if tier == 3:
        for side in (-1, 1):
            T.append(K.box(f"CheekArmour{side}", (0.05, 0.42, 0.2), (0.43 * side, 0.12, 0.11), M.patch, bevel=0.008,
                           rot=(0, 0, -22 * side)))
            for k in range(3):
                T.append(K.cyl(f"Smoke{side}{k}", 0.028, 0.1, (0.38 * side, -0.2 + k * 0.07, 0.3), M.metal,
                               axis="X", segments=10))
        T.append(K.cyl("SpotBody2", 0.07, 0.12, (-0.2, -0.05, 0.33), M.metal, axis="Y", segments=14))
        T.append(K.cyl("SpotLens2", 0.06, 0.02, (-0.2, 0.02, 0.33), M.light, axis="Y", segments=14))
    if tier == 1:
        L, r = 0.95, 0.03
        B = [c.cylinder("Tube", r, L, (0, L / 2, 0), M.metal, axis="Y", segments=14, radius_top=r * 0.9),
             c.cylinder("Sleeve", 0.045, 0.16, (0, 0.08, 0), M.rust, axis="Y", segments=14),
             c.cylinder("MuzzleRing", r * 1.4, 0.06, (0, L - 0.03, 0), M.metal, axis="Y", segments=14)]
    elif tier == 2:
        # Twin medium cannon.
        B = [c.box("TwinCradle", (0.34, 0.26, 0.12), (0, 0.1, 0), M.metal, bevel=0.015)]
        for s in (-1, 1):
            x = 0.1 * s
            B += [c.cylinder(f"Tube{s}", 0.038, 1.3, (x, 0.65, 0), M.metal, axis="Y", segments=16, radius_top=0.034),
                  c.cylinder(f"Evacuator{s}", 0.052, 0.18, (x, 0.6, 0), M.metal, axis="Y", segments=16),
                  c.box(f"MuzzleBrake{s}", (0.11, 0.13, 0.07), (x, 1.32, 0), M.metal, bevel=0.012)]
        L = 1.39
    else:
        # Twin heavy cannon on a shared cradle.
        B = [c.box("TwinCradle", (0.36, 0.3, 0.14), (0, 0.12, 0), M.metal, bevel=0.015)]
        for s in (-1, 1):
            x = 0.1 * s
            B += [c.cylinder(f"Tube{s}", 0.042, 1.45, (x, 0.72, 0), M.metal, axis="Y", segments=16, radius_top=0.037),
                  c.cylinder(f"Evacuator{s}", 0.06, 0.2, (x, 0.66, 0), M.metal, axis="Y", segments=16),
                  c.cylinder(f"EvacBand{s}", 0.063, 0.03, (x, 0.58, 0), M.team, axis="Y", segments=16),
                  c.box(f"MuzzleBrake{s}", (0.13, 0.15, 0.08), (x, 1.46, 0), M.metal, bevel=0.012)]
        L = 1.54
    return T, B, K.v((0, 0.46, 0.12)), 0.0, L


def turret_flame(K, tier, M):
    T = []
    T.append(K.poly_z("TurretBody", [(-0.3, -0.3), (0.3, -0.3), (0.36, 0.0), (0.24, 0.28), (-0.24, 0.28), (-0.36, 0.0)],
                      0.0, 0.2, M.paint, top_scale=0.8, bevel=0.014))
    T.append(K.cyl("BallMount", 0.17, 0.3, (0, 0.28, 0.1), M.paint, axis="X", segments=18))
    T.append(K.cyl("Hatch", 0.1, 0.04, (-0.1, -0.12, 0.22), M.metal, segments=14))
    T.append(K.box("Scorch", (0.44, 0.012, 0.18), (0, 0.3, 0.12), M.dark, bevel=0.0, rot=(-35, 0, 0)))
    for side in (-1, 1):
        T.append(K.box(f"Band{side}", (0.02, 0.2, 0.07), (0.335 * side, 0.0, 0.1), M.team, bevel=0.0,
                       rot=(0, 0, -20 * side)))
    T.append(K.box("Antenna", (0.012, 0.012, 0.5), (0.24, -0.24, 0.35), M.metal, bevel=0.0))
    T.append(K.box("Pennant", (0.004, 0.12, 0.07), (0.24, -0.3, 0.56), M.team, bevel=0.0))
    if tier == 3:
        T.append(K.box("Visor", (0.5, 0.04, 0.12), (0, 0.25, 0.27), M.patch, bevel=0.006, rot=(-30, 0, 0)))
        for side in (-1, 1):
            T.append(K.cyl(f"Spot{side}", 0.05, 0.08, (0.26 * side, 0.1, 0.26), M.metal, axis="Y", segments=12))
            T.append(K.cyl(f"SpotLens{side}", 0.042, 0.02, (0.26 * side, 0.15, 0.26), M.light, axis="Y", segments=12))
    # Fat stubby nozzle(s): thick tube with heat-shield rings, a big flared scorched tip and a pilot light.
    L, r = {1: (0.34, 0.075), 2: (0.42, 0.1), 3: (0.48, 0.1)}[tier]
    xs = (0.0,) if tier < 3 else (-0.12, 0.12)
    B = []
    for i, x in enumerate(xs):
        B.append(c.cylinder(f"Nozzle{i}", r, L, (x, L / 2, 0), M.metal, axis="Y", segments=18))
        for k in range(3):
            B.append(c.cylinder(f"Shield{i}{k}", r * 1.22, 0.035, (x, 0.08 + k * L * 0.25, 0), M.patch, axis="Y",
                                segments=18))
        B.append(c.cylinder(f"Flare{i}", r * 1.05, 0.1, (x, L + 0.05, 0), M.dark, axis="Y", segments=18,
                            radius_top=r * 1.6))
        B.append(c.cylinder(f"Pilot{i}", 0.02, 0.07, (x, L + 0.03, -r - 0.03), M.light, axis="Y", segments=8))
        B.append(c.cylinder(f"PilotGlow{i}", 0.03, 0.025, (x, L + 0.08, -r - 0.03), M.light, axis="Y", segments=8))
    if tier == 3:
        B.append(c.box("NozzleBrace", (0.36, 0.07, 0.06), (0, 0.25, 0), M.metal, bevel=0.006))
    return T, B, K.v((0, 0.36, 0.1)), 0.0, L + 0.1


def turret_siege(K, tier, M):
    T = []
    T.append(K.cyl("MountBase", 0.42, 0.12, (0, 0, 0.06), M.paint, segments=28))
    T.append(K.box("MountDeck", (0.7, 0.62, 0.05), (0, -0.05, 0.14), M.patch, bevel=0.006))
    for side in (-1, 1):
        T.append(K.profile_x(f"Cheek{side}", [(-0.25, 0.12), (0.22, 0.12), (0.22, 0.36), (0.02, 0.44), (-0.25, 0.3)],
                             0.06, M.paint, x=0.2 * side, bevel=0.008))
        T.append(K.box(f"CheekBand{side}", (0.012, 0.3, 0.05), ((0.2 + 0.032) * side, -0.02, 0.25), M.team, bevel=0.0))
    shield_w = {1: 0.5, 2: 0.72, 3: 0.8}[tier]
    T.append(K.box("Shield", (shield_w, 0.04, 0.26), (0, 0.3, 0.3), M.patch if tier == 1 else M.paint, bevel=0.006,
                   rot=(-15, 0, 0)))
    T += hazard_band(K, "ShieldHaz", 7, -shield_w / 2 + 0.05, shield_w / 2 - 0.05, (0.325, 0.38), (0.01, 0.07), M)
    T.append(K.box("Seat", (0.14, 0.14, 0.04), (-0.25, -0.25, 0.3), M.canvas, bevel=0.01))
    T.append(K.box("ShellRack", (0.3, 0.12, 0.18), (0.24, -0.33, 0.24), M.wood, bevel=0.008))
    T.append(K.box("Antenna", (0.012, 0.012, 0.5), (-0.3, -0.35, 0.4), M.metal, bevel=0.0))
    T.append(K.box("Pennant", (0.004, 0.12, 0.07), (-0.3, -0.41, 0.62), M.team, bevel=0.0))
    if tier == 3:
        for side in (-1, 1):
            T.append(K.box(f"RocketCrate{side}", (0.16, 0.36, 0.14), (0.36 * side, -0.25, 0.22), M.wood, bevel=0.008))
    B = []
    if tier < 3:
        # Very long howitzer, only slightly raised so it reaches far past the bow.
        L, r = (2.05, 0.042) if tier == 1 else (2.55, 0.052)
        B.append(c.box("Cradle", (0.18, 0.55, 0.14), (0, 0.1, 0), M.paint, bevel=0.012))
        for side in (-1, 1):
            B.append(c.cylinder(f"Recoil{side}", 0.035, 0.5, (0.07 * side, 0.2, 0.08), M.metal, axis="Y", segments=12))
        B.append(c.box("Breech", (0.16, 0.2, 0.16), (0, -0.22, 0), M.metal, bevel=0.012))
        B.append(c.cylinder("Tube", r, L, (0, 0.3 + L / 2, 0), M.metal, axis="Y", segments=16, radius_top=r * 0.85))
        B.append(c.cylinder("Jacket", r * 1.35, 0.6, (0, 0.62, 0), M.metal, axis="Y", segments=16))
        for k, y in enumerate((0.45, 0.3 + L * 0.6)):
            B.append(c.cylinder(f"TubeBand{k}", r * 1.4, 0.06, (0, y, 0), M.team, axis="Y", segments=16))
        B.append(c.box("MuzzleBrake", (r * 3.6, 0.18, r * 2.3), (0, 0.3 + L + 0.06, 0), M.metal, bevel=0.012))
        tip = 0.3 + L + 0.15
        elev = 8.0
    else:
        # Heavy rocket box: 3 x 4 tubes in a long armoured launcher over guide rails.
        L = 2.4
        B.append(c.box("Pod", (0.72, L, 0.42), (0, 0.15 + L / 2, 0.08), M.paint, bevel=0.02))
        B.append(c.box("PodBand", (0.74, 0.08, 0.44), (0, 0.55, 0.08), M.team, bevel=0.0))
        B.append(c.box("PodBand2", (0.74, 0.08, 0.44), (0, 2.1, 0.08), M.team, bevel=0.0))
        B += [c.box(f"PodHaz{i}", (0.74, 0.07, 0.05), (0, 1.2 + i * 0.12, 0.31), M.team if i % 2 == 0 else M.dark,
                    bevel=0.0) for i in range(5)]
        for side in (-1, 1):
            B.append(c.box(f"Rail{side}", (0.05, L + 0.35, 0.05), (0.28 * side, 0.25 + L / 2, -0.17), M.metal, bevel=0.004))
        for row in range(3):
            for col in range(4):
                p = (-0.24 + col * 0.16, 0.15 + L + 0.005, 0.22 - row * 0.13)
                B.append(c.cylinder(f"RocketMouth{row}{col}", 0.055, 0.02, p, M.dark, axis="Y", segments=12))
                B.append(c.cylinder(f"RocketTip{row}{col}", 0.04, 0.06, (p[0], p[1] - 0.015, p[2]), M.rust, axis="Y",
                                    segments=12, radius_top=0.01))
        B.append(c.box("PodBack", (0.68, 0.06, 0.38), (0, 0.13, 0.08), M.metal, bevel=0.008))
        tip = 0.15 + L + 0.02
        elev = 14.0
    return T, B, K.v((0, 0.1, 0.32)), elev, tip


def turret_flak(K, tier, M):
    T = []
    T.append(K.poly_z("Tub", [(-0.34, -0.34), (0.34, -0.34), (0.42, -0.1), (0.42, 0.18), (0.28, 0.36), (-0.28, 0.36),
                              (-0.42, 0.18), (-0.42, -0.1)], 0.0, 0.24, M.paint, top_scale=0.92, bevel=0.012))
    # White / black AA chequer round the tub sides.
    for side in (-1, 1):
        T += chequer(K, f"TubChq{side}", 0.405 * side, -0.1, 0.18, 0.12, 0.12, M, n=4)
        T.append(K.box(f"Cheek{side}", (0.06, 0.3, 0.3), (0.2 * side, 0.02, 0.32), M.paint, bevel=0.008))
    T += hazard_band(K, "TubHaz", 7, -0.24, 0.24, (0.37, 0.16), (0.01, 0.08), M, rot=(0, 40, 0))
    # Big sensor on a mast at the back: T1 panel, T2 dish, T3 large panel plus dish.
    if tier in (1, 3):
        w, hh, z = (0.42, 0.3, 0.95) if tier == 1 else (0.75, 0.45, 1.2)
        T.append(K.beam("PanelMast", (-0.2, -0.3, 0.2), (-0.2, -0.3, z - hh / 2), 0.04, M.metal))
        T.append(K.box("SensorPanel", (w, 0.04, hh), (-0.2, -0.3, z), M.patch, bevel=0.008, rot=(-15, 0, 0)))
        T.append(K.box("SensorFrame", (w + 0.04, 0.02, 0.04), (-0.2, -0.29, z + hh / 2), M.team, bevel=0.0, rot=(-15, 0, 0)))
        for k in range(3):
            T.append(K.box(f"SensorRib{k}", (w - 0.06, 0.05, 0.02), (-0.2, -0.27, z - hh / 3 + k * hh / 3), M.white,
                           bevel=0.0, rot=(-15, 0, 0)))
    if tier >= 2:
        dx = 0.25 if tier == 3 else -0.15
        z = 1.05 if tier == 2 else 0.9
        rr = 0.3 if tier == 2 else 0.24
        T.append(K.beam("DishMast", (dx, -0.28, 0.2), (dx, -0.28, z), 0.045, M.metal))
        T.append(K.cyl("Dish", rr, 0.07, (dx, -0.22, z + 0.05), M.white, segments=24, radius_top=rr * 0.3,
                       rot=(-65, 0, 0)))
        T.append(K.cyl("DishFeed", 0.02, 0.2, (dx, -0.08, z + 0.1), M.team, axis="Y", segments=8))
    if tier == 3:
        T.append(K.cyl("Beacon", 0.03, 0.05, (-0.2, -0.3, 1.47), M.light, segments=10))
    # Near-vertical autocannons: 2 / 4 / 6 barrels in pods on the cradle, drum magazines either side.
    n_pods, per_pod, L, r = {1: (1, 2, 0.85, 0.024), 2: (2, 2, 1.0, 0.026), 3: (2, 3, 1.1, 0.028)}[tier]
    pod_x = (0.0,) if n_pods == 1 else ((-0.17, 0.17) if tier == 2 else (-0.22, 0.22))
    B = [c.box("Cradle", (0.22 if n_pods == 1 else 0.6, 0.34, 0.14), (0, 0.0, 0), M.metal, bevel=0.012)]
    for p, px in enumerate(pod_x):
        B.append(c.box(f"Receiver{p}", (0.07 * per_pod + 0.04, 0.32, 0.1), (px, 0.08, 0.02), M.paint, bevel=0.008))
        for i in range(per_pod):
            x = px + (i - (per_pod - 1) / 2) * 0.07
            B.append(c.cylinder(f"Barrel{p}{i}", r, L, (x, 0.2 + L / 2, 0.02), M.metal, axis="Y", segments=12))
            B.append(c.cylinder(f"Jacket{p}{i}", r * 1.6, 0.24, (x, 0.34, 0.02), M.patch, axis="Y", segments=12))
            B.append(c.cylinder(f"Flash{p}{i}", r * 1.5, 0.08, (x, 0.2 + L, 0.02), M.metal, axis="Y", segments=12))
        B.append(c.cylinder(f"PodBand{p}", 0.07 * per_pod * 0.6, 0.04, (px, 0.55, 0.02), M.team, axis="Y", segments=12))
    for side in (-1, 1):
        mx = (0.17 if n_pods == 1 else 0.36) * side
        B.append(c.cylinder(f"Drum{side}", 0.09, 0.08, (mx, 0.02, 0.0), M.paint, axis="X", segments=16))
        B.append(c.cylinder(f"DrumBand{side}", 0.092, 0.025, (mx, 0.02, 0.0), M.white, axis="X", segments=16))
    return T, B, K.v((0, 0.05, 0.32)), 68.0, 0.2 + L + 0.04


def turret_arc(K, tier, M):
    T = []
    T.append(K.poly_z("Tub", [(-0.34, -0.3), (0.34, -0.3), (0.42, 0.0), (0.3, 0.32), (-0.3, 0.32), (-0.42, 0.0)], 0.0, 0.24,
                      M.paint, top_scale=0.86, bevel=0.012))
    T.append(K.box("TubBand", (0.7, 0.02, 0.08), (0, 0.325, 0.12), M.team, bevel=0.0))
    T.append(K.cyl("CoilBase", 0.27, 0.08, (0, 0, 0.27), M.metal, segments=24))
    if tier == 3:
        for side in (-1, 1):
            x = 0.36 * side
            T.append(K.cyl(f"SideCoil{side}", 0.05, 0.5, (x, -0.12, 0.47), M.copper, segments=12, radius_top=0.03))
            for k in range(3):
                T.append(K.cyl(f"SideDisc{side}{k}", 0.1 - k * 0.015, 0.03, (x, -0.12, 0.34 + k * 0.13), M.copper, segments=14))
            T.append(K.cyl(f"SideTip{side}", 0.06, 0.1, (x, -0.12, 0.76), M.glow, segments=12, radius_top=0.02))
    # The coil: modelled along +Y, stood straight up by the 90 degree elevation.
    n, L = {1: (4, 0.72), 2: (5, 0.9), 3: (6, 1.1)}[tier]
    B = [c.cylinder("CoilCore", 0.075, L, (0, L / 2, 0), M.dark, axis="Y", segments=16, radius_top=0.055)]
    for i in range(n):
        r = 0.21 - 0.018 * i
        B.append(c.cylinder(f"CoilDisc{i}", r, 0.06, (0, 0.1 + i * (L - 0.14) / (n - 1), 0), M.copper, axis="Y", segments=20))
    B.append(c.cylinder("CoilCrown", 0.25, 0.07, (0, L, 0), M.metal, axis="Y", segments=20, radius_top=0.14))
    B.append(c.cylinder("CoilTip", 0.13, 0.26, (0, L + 0.16, 0), M.glow, axis="Y", segments=16, radius_top=0.04))
    return T, B, K.v((0, 0.0, 0.28)), 90.0, L + 0.3


TURRETS = {"battle": turret_battle, "flame": turret_flame, "siege": turret_siege, "flak": turret_flak, "arc": turret_arc}


def build(kind, tier):
    c.reset_scene()
    M = Mats()
    K = Kit(tuple(a * b for a, b in zip(TIER_SCALE[tier], TYPE_SCALE[kind])))
    hull, exhaust = build_hull(K, tier, kind, M)
    T, B, barrel_loc, elev, tip = TURRETS[kind](K, tier, M)
    turret = c.join(T, "Turret")
    turret.location = K.v((0, PIVOT_Y[kind], 0.68))
    barrel = c.join(B, "Barrel")
    barrel.parent = turret
    barrel.location = barrel_loc
    barrel.rotation_euler = (math.radians(elev), 0, 0)
    c.empty("Muzzle", (0, tip, 0), parent=barrel)
    bpy.context.view_layer.update()
    return hull, turret, barrel, exhaust


def needed_frame(hull, turret, barrel):
    """Smallest square frame (px, multiple of 16) that fits every direction of the hull plus its shadow and of
    the turret around its pivot, in the render_setup projection."""
    rot = Euler((math.radians(90 - render_setup.ELEVATION), 0, math.radians(render_setup.YAW))).to_matrix()
    R, U = rot.col[0], rot.col[1]
    L = Euler((math.radians(45), 0, math.radians(-40 + render_setup.YAW))).to_matrix() @ Vector((0, 0, -1))
    pts_h = [hull.matrix_world @ v.co for v in hull.data.vertices]
    piv = turret.matrix_world.translation
    pts_t = [ob.matrix_world @ v.co - Vector((piv.x, piv.y, 0)) for ob in (turret, barrel) for v in ob.data.vertices]
    half = 0.0
    for pts, shadow in ((pts_h, True), (pts_t, False)):
        for i in range(DIRS):
            rz = Euler((0, 0, i * 2 * math.pi / DIRS)).to_matrix()
            for p in pts:
                q = rz @ p
                qs = [q]
                if shadow and q.z > 0.01:
                    # The sun stays fixed while the vehicle turns, so cast the shadow after rotating.
                    qs.append(q - L * (q.z / L.z))
                for s in qs:
                    half = max(half, abs(s.dot(R)), abs(s.dot(U)))
    return int(math.ceil((2 * half * PPM + 12) / 16) * 16)


def main():
    args = c.script_args()
    meta_dir = os.path.join(ROOT, "assets", "sprites")
    if "--meta" in args:
        i = args.index("--meta")
        meta_dir = args[i + 1]
        args = args[:i] + args[i + 2:]
    out = os.path.abspath(args[0] if args else os.path.join(ROOT, "assets", "blender", "vehicles"))
    names = args[1:] or [f"player_{k}_t{t}" for k in TYPES for t in (1, 2, 3)]
    os.makedirs(out, exist_ok=True)
    for name in names:
        _, kind, tier = name.split("_")
        hull, turret, barrel, exhaust = build(kind, int(tier[1:]))
        frame = needed_frame(hull, turret, barrel)
        c.export_glb(os.path.join(out, f"{name}.glb"))
        meta_path = os.path.join(meta_dir, f"{name}.json")
        meta = json.load(open(meta_path)) if os.path.exists(meta_path) else {}
        meta["exhaust"] = exhaust
        with open(meta_path, "w") as f:
            json.dump(meta, f)
        paint = ",".join(str(v) for v in PAINT[kind])
        print("FRAME", name, frame, paint, "exhaust", exhaust)


if __name__ == "__main__":
    main()
