"""Juggernauts: each faction's elite Super Lab unit, a super-heavy land battleship (~3.4 m) that outclasses the
T3 tanks. Twin-cannon main turret plus missile racks on the turret flanks for shooting at aircraft.
Behemoths share the Juggernaut's hull (reuse its _hull sheets) under a huge casemate with one raised howitzer:
render them with SPRITES_ONLY=turret.

Run:  blender -b --python tools/blender/vehicles_elite.py -- <out_dir> [names...] [--meta <sprites_dir>]
      e.g. blender -b --python tools/blender/vehicles_elite.py -- assets/blender/vehicles

Writes <out_dir>/<name>.glb, built like the tank rosters: "Hull" (origin on the ground at the footprint
centre, facing +Y), "Turret" (origin = rotation pivot) with child "Barrel" and its child empty "Muzzle"
between the two muzzles, placeholder material names that sprites.py weathers. Prints
"BUILT <name> frame <px> paint <r,g,b> ..." with the frame and paint to pass to sprites.py, and merges the
exhaust stack tops into <sprites_dir>/<name>.json (kept by sprites.py).

- player_elite_t1: the scrap faction's crawler. Four track runs (two a side), a welded olive-khaki hull with
  rust patches, a toothed dozer blade with amber / black stripes, four smoke stacks, slat cages; a huge box
  turret with twin long cannons, salvaged-tube missile racks either side, spotlights, stowage.
- enemy_elite_t1: the gunmetal army's wheeled battleship. Twelve big tyres under armoured skirts, a long
  faceted hull with red stripes, bull bar, sensor masts, light bars; a wide faceted turret with twin long
  cannons and boxed missile launchers on both flanks.
"""
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # noqa: E402

import common as c  # noqa: E402

# Shared helpers from the enemy roster script (its top level only parses arguments and defines functions).
import vehicles_enemy as ve  # noqa: E402

args = c.script_args()
META = "assets/sprites"
if "--meta" in args:
    i = args.index("--meta")
    META = args[i + 1]
    args = args[:i] + args[i + 2:]
OUT = os.path.abspath(args[0] if args else "assets/blender/vehicles")
NAMES = args[1:] or ["player_elite_t1", "enemy_elite_t1", "player_behemoth_t1", "enemy_behemoth_t1"]
PAINT = {"player": (0.15, 0.14, 0.08), "enemy": (0.05, 0.055, 0.062)}
TEAM = {"player": (0.1, 0.42, 0.95), "enemy": (0.75, 0.12, 0.08)}


def mats(faction):
    M = ve.mats()
    M["track"] = c.material("Track", (0.16, 0.15, 0.14), 0.8, 0.7)
    M["team"].diffuse_color = (*TEAM[faction], 1.0)
    bsdf = next(n for n in M["team"].node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*TEAM[faction], 1.0)
    return M


def missile_box(t, M, name, x, y, z, rows, cols, elev, tube_mat, size=0.075):
    """Launcher box seen from the front: rows x cols tubes with warheads, raised `elev` degrees, on a bracket."""
    w, h = cols * size + 0.06, rows * size + 0.06
    parts = [c.box(f"{name}Box", (w, 0.5, h), (x, y, z), M["paint"], bevel=0.012),
             c.box(f"{name}Stripe", (w + 0.006, 0.08, h + 0.006), (x, y - 0.1, z), M["team"], bevel=0.0)]
    for r in range(rows):
        for k in range(cols):
            px = x - (cols - 1) * size / 2 + k * size
            pz = z - (rows - 1) * size / 2 + r * size
            parts.append(c.cylinder(f"{name}Tube{r}{k}", size * 0.42, 0.02, (px, y + 0.255, pz), M["dark"], axis="Y",
                                    segments=8))
            parts.append(c.cylinder(f"{name}Tip{r}{k}", size * 0.3, 0.05, (px, y + 0.27, pz), tube_mat, axis="Y",
                                    segments=8, radius_top=0.006))
    from mathutils import Matrix, Vector
    hinge = Vector((x, y - 0.25, z - h / 2))
    R = Matrix.Rotation(math.radians(elev), 4, "X")
    for ob in parts:
        ob.rotation_mode = "XYZ"
        ob.matrix_basis = Matrix.Translation(hinge) @ R @ Matrix.Translation(-hinge) @ ob.matrix_basis
    t += parts
    t.append(c.box(f"{name}Bracket", (0.08, 0.3, 0.12), (x - math.copysign(w / 2, x) * 0.6, y - 0.15, z - h / 2 - 0.02),
                   M["metal"], bevel=0.006))


def twin_guns(M, L, r, gap, brake):
    b = []
    for side in (-1, 1):
        x = gap * side
        b.append(c.cylinder(f"Sleeve{side}", r * 1.7, 0.36, (x, 0.18, 0), M["metal"], axis="Y", segments=16))
        b.append(c.cylinder(f"Tube{side}", r, L, (x, L / 2 + 0.2, 0), M["metal"], axis="Y", segments=16,
                            radius_top=r * 0.88))
        b.append(c.cylinder(f"Evacuator{side}", r * 1.45, 0.22, (x, L * 0.55, 0), M["metal"], axis="Y", segments=16))
        b.append(c.box(f"Brake{side}", (r * 3.2, brake, r * 2.3), (x, L + 0.24, 0), M["metal"], bevel=0.012))
    b.append(c.box("Yoke", (gap * 2 + 0.14, 0.1, 0.08), (0, 0.45, 0), M["metal"], bevel=0.008))
    return b, L + 0.24 + brake / 2


# --- Player: four-track scrap crawler ----------------------------------------------------------------


def player_elite(M):
    h, exhaust = [], []
    L = 3.1  # hull length; with blade ~3.45
    # Hull: long welded slab with sloped glacis and raked rear, wide sponsons over the tracks.
    h.append(c.profile_x("HullBody", [(-1.5, 0.36), (-1.55, 0.8), (-1.4, 0.9), (0.75, 0.9), (1.45, 0.56),
                                      (1.5, 0.4), (1.35, 0.28), (-1.4, 0.28)], 1.3, M["paint"], bevel=0.025))
    for side in (-1, 1):
        h.append(c.box(f"Sponson{side}", (0.5, 2.7, 0.14), (0.9 * side, -0.05, 0.78), M["paint"], bevel=0.015))
        # Two track runs a side: inner and outer.
        for k, x in enumerate((0.62, 1.05)):
            x *= side
            h.append(c.stadium_x(f"Track{side}{k}", 3.0, 0.22, 0.34, (x, 0.0, 0.22), M["track"]))
            for i in range(44):
                h.append(c.box(f"Cleat{side}{k}{i}", (0.36, 0.03, 0.025), (x, -1.28 + i * 0.06, 0.445), M["track"],
                               bevel=0.0))
            for i in range(6):
                y = -1.05 + i * 0.42
                h.append(c.cylinder(f"Wheel{side}{k}{i}", 0.17, 0.08, (x + 0.13 * side, y, 0.2), M["rubber"], axis="X",
                                    segments=18))
                h.append(c.cylinder(f"Hub{side}{k}{i}", 0.08, 0.09, (x + 0.13 * side, y, 0.2), M["metal"], axis="X",
                                    segments=10))
        # Mismatched skirt plates, one rusty, one missing; amber stripe along the sponson.
        for i in range(6):
            if (side, i) == (1, 4):
                continue
            mat = M["rust"] if (side, i) in ((-1, 1), (1, 2)) else (M["patch"] if i % 3 == 0 else M["paint"])
            h.append(c.box(f"Skirt{side}{i}", (0.03, 0.44, 0.28), (1.24 * side, -1.1 + i * 0.44, 0.56), mat,
                           bevel=0.004, rot=(((i * 7) % 5) - 2, 0, 0)))
        h.append(c.box(f"SponsonStripe{side}", (0.012, 2.2, 0.06), (1.155 * side, -0.05, 0.79), M["team"], bevel=0.0))
        # Exhaust stacks, two a side at the rear corners.
        for k, y in enumerate((-1.05, -1.3)):
            x = 0.78 * side
            h.append(c.cylinder(f"Stack{side}{k}", 0.065, 0.7, (x, y, 1.2), M["rust"], segments=12))
            h.append(c.cylinder(f"StackCap{side}{k}", 0.08, 0.05, (x, y, 1.56), M["metal"], segments=12))
            h.append(c.box(f"StackBrace{side}{k}", (0.05, 0.14, 0.04), (x, y + 0.07, 1.05), M["metal"], bevel=0.003))
            exhaust.append([round(x, 3), round(y, 3), 1.6])
        h.append(c.cylinder(f"Headlight{side}", 0.045, 0.05, (0.75 * side, 1.12, 0.86), M["light"], axis="Y",
                            segments=12))
        h.append(c.box(f"LightCage{side}", (0.12, 0.02, 0.12), (0.75 * side, 1.16, 0.86), M["metal"], bevel=0.002))
    # Toothed dozer blade with amber / black stripes on push arms.
    h.append(c.box("Blade", (2.3, 0.09, 0.42), (0, 1.66, 0.36), M["metal"], bevel=0.02))
    for i in range(13):
        mat = M["team"] if i % 2 == 0 else M["dark"]
        h.append(c.box(f"Hazard{i}", (0.15, 0.012, 0.46), (-0.98 + i * 0.163, 1.71, 0.37), mat, bevel=0.0,
                       rot=(0, 40, 0)))
    for i in range(9):
        h.append(c.box(f"Tooth{i}", (0.1, 0.12, 0.1), (-1.0 + i * 0.25, 1.72, 0.12), M["metal"], bevel=0.01,
                       rot=(0, 45, 0)))
    for side in (-1, 1):
        h.append(c.box(f"PushArm{side}", (0.09, 0.5, 0.09), (0.7 * side, 1.4, 0.45), M["metal"], bevel=0.01,
                       rot=(-15, 0, 0)))
        h.append(c.box(f"BladeEnd{side}", (0.08, 0.08, 0.46), (1.16 * side, 1.68, 0.36), M["metal"], bevel=0.005))
    # Deck clutter: grille, hatches, welded patches, spare track run, jerrycans, tarp.
    for i in range(6):
        h.append(c.box(f"Grille{i}", (0.7, 0.04, 0.025), (0, -0.85 - i * 0.08, 0.91), M["metal"], bevel=0.003))
    for name, size, loc, mat in (("PatchA", (0.4, 0.02, 0.24), (0.32, 1.05, 0.75), M["patch"]),
                                 ("PatchB", (0.3, 0.02, 0.2), (-0.4, 1.12, 0.7), M["rust"]),
                                 ("PatchC", (0.02, 0.5, 0.2), (0.655, -0.4, 0.6), M["rust"])):
        h.append(c.box(name, size, loc, mat, bevel=0.003, rot=(-55, 0, 0) if size[1] < 0.05 else None))
    for i in range(5):
        h.append(c.box(f"SpareTrack{i}", (0.36, 0.07, 0.025), (0, 0.95 + i * 0.075, 0.86 - i * 0.04), M["track"],
                       bevel=0.003, rot=(-30, 0, 0)))
    for side in (-1, 1):
        h.append(c.box(f"Jerry{side}", (0.13, 0.07, 0.18), (0.3 * side, -1.6, 0.6), M["rust"] if side < 0 else M["paint"],
                       bevel=0.01))
    h.append(c.cylinder("Tarp", 0.09, 0.9, (0, -1.25, 0.98), M["canvas"], axis="X", segments=12))
    hull = ve.join_at(h, "Hull")

    deck = 0.9
    t = []
    # Huge welded box turret with a bustle, slat cage, cupolas, spotlights; amber bands.
    t.append(c.poly_z("TurretBody", [(-0.6, -0.65), (0.6, -0.65), (0.72, 0.0), (0.42, 0.62), (-0.42, 0.62),
                                     (-0.72, 0.0)], 0.0, 0.42, M["paint"], top_scale=0.86, bevel=0.018))
    t.append(c.box("Mantlet", (0.7, 0.16, 0.3), (0, 0.66, 0.2), M["paint"], bevel=0.03))
    t.append(c.box("TurretPatch", (0.34, 0.28, 0.015), (0.2, -0.2, 0.425), M["patch"], bevel=0.002))
    for side in (-1, 1):
        t.append(c.box(f"TurretBand{side}", (0.022, 0.5, 0.09), (0.68 * side, -0.05, 0.2), M["team"], bevel=0.0,
                       rot=(0, 0, -10 * side)))
    t.append(c.cylinder("Cupola", 0.15, 0.13, (-0.25, -0.25, 0.48), M["paint"], segments=16))
    t.append(c.cylinder("CupolaLid", 0.13, 0.03, (-0.25, -0.3, 0.56), M["metal"], segments=16, rot=(-25, 0, 0)))
    t.append(c.box("Rangefinder", (1.0, 0.09, 0.09), (0, 0.2, 0.47), M["metal"], bevel=0.01))
    for side in (-1, 1):
        t.append(c.cylinder(f"Spot{side}", 0.08, 0.14, (0.32 * side, 0.3, 0.56), M["metal"], axis="Y", segments=14))
        t.append(c.cylinder(f"SpotLens{side}", 0.07, 0.02, (0.32 * side, 0.38, 0.56), M["light"], axis="Y",
                            segments=14))
    for i in range(12):
        t.append(c.box(f"Slat{i}", (0.022, 0.022, 0.36), (-0.6 + i * 0.11, -0.85, 0.18), M["metal"], bevel=0.0))
    for z in (0.0, 0.34):
        t.append(c.box(f"SlatRail{z}", (1.24, 0.022, 0.022), (0, -0.85, z), M["metal"], bevel=0.0))
    t.append(c.box("Antenna", (0.014, 0.014, 0.9), (-0.45, -0.6, 0.85), M["metal"], bevel=0.0))
    t.append(c.box("Pennant", (0.005, 0.2, 0.12), (-0.45, -0.7, 1.25), M["team"], bevel=0.0))
    # Salvaged-tube missile racks either side, raised 35 degrees.
    for side in (-1, 1):
        missile_box(t, M, f"Rack{side}", 0.95 * side, -0.05, 0.3, 3, 3, 35, M["team"])
    turret = ve.join_at(t, "Turret")
    turret.location = (0, -0.15, deck)
    b, muzzle_y = twin_guns(M, 1.55, 0.05, 0.18, 0.2)
    return hull, turret, b, (0, 0.72, 0.2), muzzle_y, exhaust


# --- Enemy: twelve-wheel gunmetal battleship ---------------------------------------------------------


def enemy_elite(M):
    h = []
    sx, sy, sz = 1.55, 1.62, 1.3
    h.append(c.profile_x("LowerBody", [(y * sy, z * sz) for y, z in (
        (-0.98, 0.3), (-0.98, 0.52), (0.92, 0.52), (0.98, 0.4), (0.86, 0.28), (-0.9, 0.26))], 0.78 * sx, M["paint"],
        bevel=0.02))
    h.append(c.poly_z("UpperHull", [(x * sx, y * sy) for x, y in (
        (-0.5, -0.98), (0.5, -0.98), (0.56, -0.7), (0.56, 0.42), (0.3, 0.98), (-0.3, 0.98), (-0.56, 0.42),
        (-0.56, -0.7))], 0.5 * sz, 0.26 * sz, M["paint"], top_scale=0.84, bevel=0.015))
    deck = (0.5 + 0.26) * sz
    r, wx = 0.27, 0.56 * sx + 0.04
    for side in (-1, 1):
        for i in range(6):
            y = (-1.3 + i * 0.52) * 1.0
            h.append(c.cylinder(f"Tyre{side}{i}", r, 0.22, (wx * side, y, r), M["rubber"], axis="X", segments=24))
            h.append(c.cylinder(f"Rim{side}{i}", r * 0.5, 0.23, (wx * side, y, r), M["metal"], axis="X", segments=8))
            for j in range(8):
                a = j * math.pi / 4
                h.append(c.box(f"Lug{side}{i}{j}", (0.225, 0.05, 0.035),
                               (wx * side, y + math.cos(a) * r * 0.97, r + math.sin(a) * r * 0.97), M["rubber"],
                               bevel=0.0, rot=(-math.degrees(a), 0, 0)))
        # Armoured skirts with bolt strips and a red stripe; appliqué on the sloped side.
        h.append(c.box(f"Skirt{side}", (0.04, 3.1, 0.3), ((wx + 0.15) * side, 0.0, 0.56), M["paint"], bevel=0.01))
        for k in range(6):
            h.append(c.box(f"SkirtBolt{side}{k}", (0.045, 0.4, 0.035), ((wx + 0.17) * side, -1.3 + k * 0.52, 0.66),
                           M["metal"], bevel=0.0))
        h.append(c.box(f"SkirtStripe{side}", (0.012, 2.6, 0.08), ((wx + 0.172) * side, 0.0, 0.52), M["team"], bevel=0.0))
        h.append(c.box(f"Applique{side}", (0.06, 1.6, 0.2), (0.57 * sx * side, -0.1, 0.66 * sz), M["patch"],
                       bevel=0.006, rot=(0, 18 * side, 0)))
        h.append(c.box(f"SideStripe{side}", (0.012, 1.4, 0.07), (0.5 * sx * side, 0.25, 0.6 * sz), M["team"],
                       bevel=0.0, rot=(0, 18 * side, 0)))
        h.append(c.box(f"Vision{side}", (0.012, 0.14, 0.035), (0.49 * sx * side, 0.62 * sy, 0.68 * sz), M["dark"],
                       bevel=0.0, rot=(0, 18 * side, 0)))
    # Bow: heavy bull bar with red / black chevrons, glacis armour, light cluster, twin winches.
    fy = 0.98 * sy
    for side in (-1, 1):
        h.append(c.box(f"BullPost{side}", (0.07, 0.07, 0.45), (0.5 * side, fy + 0.08, 0.48), M["metal"], bevel=0.008))
        h.append(c.cylinder(f"Winch{side}", 0.07, 0.3, (0.3 * side, fy + 0.02, 0.5), M["rust"], axis="X", segments=14))
    h.append(c.box("BullBar", (1.3, 0.07, 0.08), (0, fy + 0.12, 0.66), M["metal"], bevel=0.01))
    ve.stripes(h, M, "BarHaz", 11, (0.08, 0.012, 0.09), (-0.58, fy + 0.158, 0.66), (0.116, 0, 0),
               pair=("hazred", "dark"))
    h.append(c.box("BullBarLow", (1.3, 0.07, 0.07), (0, fy + 0.12, 0.38), M["metal"], bevel=0.01))
    h.append(c.box("Glacis", (1.0, 0.06, 0.3), (0, fy - 0.18, 0.88), M["patch"], bevel=0.008, rot=(-52, 0, 0)))
    h.append(c.box("GlacisStripe", (1.0, 0.014, 0.08), (0, fy - 0.15, 0.92), M["team"], bevel=0.0, rot=(-52, 0, 0)))
    for k in range(6):
        h.append(c.cylinder(f"BowLight{k}", 0.04, 0.05, ((-0.5 + k * 0.2), fy + 0.02, 0.8), M["light"], axis="Y",
                            segments=12))
    # Deck: louvres, hatches, two sensor masts with lamps, a radar dish, cargo rack and spare tyres at the stern.
    for i in range(5):
        h.append(c.box(f"Louvre{i}", (0.8, 0.05, 0.025), (0, -0.95 - i * 0.09, deck + 0.005), M["metal"], bevel=0.003,
                       rot=(20, 0, 0)))
    h.append(c.box("DriverHatch", (0.36, 0.26, 0.03), (-0.2, 1.15, deck + 0.005), M["patch"], bevel=0.005))
    for side in (-1, 1):
        ve.sensor_mast(h, M, 0.62 * side, -1.15, 0.5, deck)
    ry = -0.98 * sy
    h.append(c.box("RackFloor", (1.3, 0.34, 0.03), (0, ry - 0.14, 0.6), M["metal"], bevel=0.003))
    h.append(c.box("RackRail", (1.3, 0.03, 0.03), (0, ry - 0.3, 0.82), M["metal"], bevel=0.0))
    for side in (-1, 1):
        h.append(c.box(f"RackPost{side}", (0.03, 0.03, 0.24), (0.64 * side, ry - 0.3, 0.71), M["metal"], bevel=0.0))
        h.append(c.cylinder(f"SpareTyre{side}", r * 0.9, 0.18, (0.36 * side, ry - 0.1, 0.78), M["rubber"], axis="Y",
                            segments=22))
    h.append(c.box("Crate", (0.3, 0.24, 0.2), (0, ry - 0.14, 0.72), M["wood"], bevel=0.01))
    hull = ve.join_at(h, "Hull")

    t = []
    t.append(ve.turret_body(M, "TurretBody", 0.7, 0.66, 0.66, 0.42, top=0.78))
    t.append(c.box("Bustle", (0.96, 0.4, 0.3), (0, -0.82, 0.18), M["paint"], bevel=0.018))
    t.append(c.box("BustleRack", (1.02, 0.44, 0.025), (0, -0.84, 0.34), M["metal"], bevel=0.0))
    t.append(c.box("Mantlet", (0.74, 0.14, 0.28), (0, 0.66, 0.2), M["paint"], bevel=0.025))
    for side in (-1, 1):
        t.append(c.box(f"CheekArmour{side}", (0.07, 0.6, 0.28), (0.64 * side, 0.15, 0.17), M["patch"], bevel=0.01,
                       rot=(0, 0, -22 * side)))
        t.append(c.box(f"TurretSide{side}", (0.012, 0.6, 0.08), (0.62 * side, -0.3, 0.2), M["team"], bevel=0.0,
                       rot=(0, 14 * side, 0)))
        for k in range(4):
            t.append(c.cylinder(f"Smoke{side}{k}", 0.03, 0.12, (0.5 * side, 0.4 - k * 0.07, 0.4), M["metal"],
                                axis="Y", segments=8, rot=(30, 0, 0)))
    t.append(c.box("TurretStripe", (1.2, 0.014, 0.09), (0, -1.025, 0.18), M["team"], bevel=0.0))
    t.append(c.cylinder("Cupola", 0.15, 0.11, (-0.26, -0.28, 0.48), M["paint"], segments=16))
    t.append(c.box("Periscope", (0.1, 0.07, 0.07), (0.22, 0.34, 0.46), M["dark"], bevel=0.004))
    t.append(c.box("LightBar", (0.6, 0.05, 0.04), (0, 0.44, 0.45), M["metal"], bevel=0.0))
    for k in range(5):
        t.append(c.cylinder(f"BarLight{k}", 0.025, 0.035, (-0.24 + k * 0.12, 0.47, 0.45), M["light"], axis="Y",
                            segments=10))
    # Radar mast with a rotating-type dish.
    t.append(c.box("RadarMast", (0.05, 0.05, 0.5), (0.3, -0.5, 0.67), M["metal"], bevel=0.0))
    dish = c.cylinder("Dish", 0.2, 0.05, (0.3, -0.52, 0.98), M["metal"], axis="Y", segments=20, radius_top=0.1)
    dish.rotation_euler = (math.radians(-25), 0, 0)
    t.append(dish)
    t.append(c.box("Antenna", (0.014, 0.014, 0.8), (-0.5, -0.8, 0.75), M["metal"], bevel=0.0))
    for side in (-1, 1):
        missile_box(t, M, f"Launcher{side}", 0.95 * side, -0.1, 0.3, 2, 4, 35, M["hazred"])
    turret = ve.join_at(t, "Turret")
    turret.location = (0, -0.15, deck)
    b, muzzle_y = twin_guns(M, 1.6, 0.052, 0.19, 0.22)
    return hull, turret, b, (0, 0.72, 0.2), muzzle_y, []


def howitzer(M, deck):
    """The Behemoth's turret: a tall slab-sided casemate with a recoil cradle, and one enormous barrel."""
    t = []
    t.append(c.poly_z("Casemate", [(-0.72, -1.05), (0.72, -1.05), (0.82, 0.3), (0.5, 0.8), (-0.5, 0.8), (-0.82, 0.3)],
                      0.0, 0.72, M["paint"], top_scale=0.86, bevel=0.03))
    t.append(c.box("Bustle", (1.2, 0.5, 0.42), (0, -1.2, 0.26), M["paint"], bevel=0.02))
    for i in range(4):
        t.append(c.cylinder(f"RoundRack{i}", 0.08, 0.5, (-0.42 + i * 0.28, -1.28, 0.56), M["metal"], segments=12))
        t.append(c.cylinder(f"RoundTip{i}", 0.08, 0.1, (-0.42 + i * 0.28, -1.28, 0.86), M["team"], segments=12,
                            radius_top=0.02))
    for side in (-1, 1):
        t.append(c.box(f"TeamFlank{side}", (0.012, 1.1, 0.24), (0.77 * side, -0.3, 0.36), M["team"], bevel=0.0,
                       rot=(0, -7 * side, 0)))
    t.append(c.box("TeamRoof", (0.5, 0.42, 0.01), (0.2, -0.6, 0.725), M["team"], bevel=0.0))
    t.append(c.cylinder("Cupola", 0.15, 0.14, (-0.34, -0.5, 0.78), M["metal"], segments=16))
    t.append(c.box("Antenna", (0.014, 0.014, 0.4), (0.5, -0.9, 0.9), M["metal"], bevel=0.0))
    for side in (-1, 1):
        t.append(c.box(f"Trunnion{side}", (0.14, 0.5, 0.42), (0.34 * side, 0.68, 0.4), M["metal"], bevel=0.015))
    turret = ve.join_at(t, "Turret")
    turret.location = (0, -0.15, deck)
    b = [c.cylinder("Sleeve", 0.26, 0.8, (0, 0.2, 0), M["metal"], axis="Y", segments=20),
         c.cylinder("Tube", 0.14, 1.5, (0, 1.2, 0), M["metal"], axis="Y", segments=20, radius_top=0.12),
         c.cylinder("Evacuator", 0.19, 0.34, (0, 1.2, 0), M["metal"], axis="Y", segments=20),
         c.box("Brake", (0.44, 0.34, 0.3), (0, 2.0, 0), M["metal"], bevel=0.02)]
    for side in (-1, 1):
        b.append(c.cylinder(f"Recoil{side}", 0.05, 1.0, (0.17 * side, 0.4, 0.09), M["paint"], axis="Y", segments=12))
    return turret, b, (0, 0.55, 0.42), 2.15


def build(name):
    faction = name.split("_")[0]
    c.reset_scene()
    M = mats(faction)
    hull, turret, b_parts, b_loc, muzzle_y, exhaust = (player_elite if faction == "player" else enemy_elite)(M)
    pitch = 0.0
    if "behemoth" in name:
        deck = turret.location.z
        for ob in [turret] + b_parts:
            bpy.data.objects.remove(ob, do_unlink=True)
        turret, b_parts, b_loc, muzzle_y = howitzer(M, deck)
        pitch = math.radians(16.0)
    piv = tuple(round(v, 4) for v in turret.location)
    barrel = ve.join_at(b_parts, "Barrel")
    barrel.parent = turret
    barrel.location = b_loc
    barrel.rotation_euler = (pitch, 0, 0)
    c.empty("Muzzle", (0, muzzle_y, 0), parent=barrel)
    bpy.context.view_layer.update()
    hx, hy = ve.screen_extent([hull])
    turret.location = (0, 0, piv[2])
    bpy.context.view_layer.update()
    tx, ty = ve.screen_extent([turret, barrel])
    turret.location = piv
    need = max(max(hx, hy) + 44, max(tx, ty) + 4)
    frame = int(math.ceil(2 * need / 32.0)) * 32
    os.makedirs(OUT, exist_ok=True)
    c.export_glb(os.path.join(OUT, f"{name}.glb"))
    if exhaust:
        jp = os.path.join(META, f"{name}.json")
        meta = json.load(open(jp)) if os.path.exists(jp) else {}
        meta["exhaust"] = exhaust
        with open(jp, "w") as f:
            json.dump(meta, f)
    paint = ",".join(f"{v:g}" for v in PAINT[faction])
    print(f"BUILT {name} frame {frame} paint {paint} hull_ext {hx:.0f},{hy:.0f} turret_ext {tx:.0f},{ty:.0f} "
          f"pivot {piv}")


if __name__ == "__main__":
    for n in NAMES:
        build(n)
