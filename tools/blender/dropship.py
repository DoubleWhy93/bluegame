"""Dropship and attack drone: the airfield's transport and its one-way drones, pre-rendered in 32 directions.

Run:  blender -b --python tools/blender/dropship.py -- <out_dir> [samples] [dirs] [names]
      e.g. blender -b --python tools/blender/dropship.py -- assets/sprites 64 32 dropship,drone

- dropship: a fat twin-rotor transport (~5 m) with a boxy cargo hull, nose glazing and a tail ramp, its two
  rotors translucent blur discs (left out of the normal pass).
- drone: a small flying wing (~1.2 m) with a warhead nose and a pusher propeller, drawn oversized to read.
Nose north (+Y) in frame 0, frames turn counter-clockwise; centred on the origin with no ground shadow.
Writes <name>_player.png, <name>_enemy.png, <name>_n.png (8 per row) and <name>.json.
"""
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # noqa: E402

import common as c  # noqa: E402
import unit_sheets as us  # noqa: E402

args = c.script_args()
OUT = os.path.abspath(args[0] if args else "assets/sprites")
SAMPLES = int(args[1]) if len(args) > 1 else 64
DIRS = int(args[2]) if len(args) > 2 else 32
NAMES = args[3].split(",") if len(args) > 3 else ["dropship", "drone"]
PAINT = (0.055, 0.065, 0.045)  # dark olive drab, like the gunship


def mats():
    M = dict(
        paint=c.material("Paint", (0.3, 0.32, 0.3), 0.4, 0.5),
        paint2=c.material("Paint2", (0.2, 0.22, 0.2), 0.4, 0.5),
        patch=c.material("Patch", (0.3, 0.3, 0.28), 0.5, 0.5),
        rust=c.material("Rust", (0.4, 0.17, 0.08), 0.4, 0.8),
        metal=c.material("Metal", (0.2, 0.2, 0.2), 0.9, 0.45),
        team=c.material("TeamMark", (0.1, 0.42, 0.95), 0.2, 0.5),
        dark=c.material("InsigniaDark", (0.05, 0.05, 0.05), 0.0, 0.7),
        hazard=c.material("Hazard", (0.8, 0.6, 0.05), 0.0, 0.6),
        glass=c.material("Glass", (0.05, 0.07, 0.1), 0.8, 0.15),
        light=c.material("Light", (1.0, 0.6, 0.25), 0.0, 0.3, emission=(1.0, 0.5, 0.15)),
    )
    bsdf = next(n for n in M["light"].node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Emission Strength"].default_value = 7.0
    return M


def rotor(body, name, y, z, radius):
    """A translucent blur disc with a darker tip ring, parented to the body."""
    blur = us.translucent(f"{name}Blur", (0.04, 0.04, 0.04), 0.28)
    rim = us.translucent(f"{name}Rim", (0.03, 0.03, 0.03), 0.5)
    d = c.cylinder(f"{name}Disc", radius, 0.008, (0, y, z), blur, segments=48, bevel=0.0)
    ring = us.lathe(f"{name}Tip", [(radius - 0.14, 0.0), (radius, 0.0), (radius, 0.006), (radius - 0.14, 0.006),
                                   (radius - 0.14, 0.0)], rim, segments=48, loc=(0, y, z + 0.005))
    bpy.context.view_layer.update()
    for ob in (d, ring):
        mw = ob.matrix_world.copy()
        ob.parent = body
        ob.matrix_parent_inverse = body.matrix_world.inverted()
        ob.matrix_world = mw
    return [d, ring]


def build_dropship(*, moving_rotors=False):
    M = mats()
    p = []
    # Long box of a cargo hull, blunt nose, tail tapering up to the ramp.
    p.append(us.loft("Hull", [(2.45, 0.1, 0.1, 0.1), (2.3, 0.34, 0.3, 0.12), (1.85, 0.56, 0.5, 0.2),
                              (0.6, 0.62, 0.6, 0.2), (-1.5, 0.62, 0.6, 0.2), (-2.3, 0.46, 0.34, 0.42),
                              (-2.55, 0.2, 0.1, 0.62)], M["paint"], sides=14, squareness=(0.45, 0.5)))
    p.append(us.loft("Glazing", [(2.34, 0.0, 0.0, 0.3), (2.26, 0.26, 0.1, 0.34), (1.84, 0.38, 0.2, 0.5),
                                 (1.7, 0.32, 0.12, 0.58)], M["glass"], sides=12))
    # Rotor pylons: a low one forward, a tall one aft.
    p.append(c.box("PylonFore", (0.36, 0.8, 0.26), (0, 1.5, 0.84), M["paint2"], bevel=0.03))
    p.append(c.cylinder("MastFore", 0.07, 0.4, (0, 1.6, 1.05), M["metal"], segments=14))
    p.append(c.poly_z("PylonAft", [(-0.26, -0.5), (0.26, -0.5), (0.2, 0.5), (-0.2, 0.5)], 0.7, 0.75, M["paint2"],
                      top_scale=0.75, bevel=0.02))
    aft = p[-1]
    aft.location = (0, -1.75, 0)
    p.append(c.cylinder("MastAft", 0.07, 0.3, (0, -1.75, 1.52), M["metal"], segments=14))
    # Spine fairing, team stripes, engine pods with glowing exhausts, wheels.
    p.append(c.box("Spine", (0.3, 1.8, 0.14), (0, -0.2, 0.84), M["paint2"], bevel=0.02))
    p.append(c.box("TeamSpine", (0.32, 1.4, 0.012), (0, -0.2, 0.915), M["team"], bevel=0.0))
    for side in (-1, 1):
        p.append(c.box(f"TeamBand{side}", (0.012, 1.7, 0.3), (0.625 * side, -0.2, 0.15), M["team"], bevel=0.0))
        p.append(c.cylinder(f"Engine{side}", 0.17, 0.9, (0.42 * side, -1.2, 1.02), M["paint2"], axis="Y", segments=16))
        p.append(c.cylinder(f"EngGlow{side}", 0.12, 0.03, (0.42 * side, -1.66, 1.02), M["light"], axis="Y",
                            segments=14))
        p.append(c.box(f"Sponson{side}", (0.26, 1.2, 0.26), (0.72 * side, 0.1, -0.24), M["paint2"], bevel=0.03))
        for y in (0.5, -0.3):
            p.append(c.cylinder(f"Wheel{side}{y}", 0.15, 0.1, (0.76 * side, y, -0.42), M["dark"], axis="X", segments=14))
        for i in range(4):
            p.append(c.box(f"Port{side}{i}", (0.012, 0.18, 0.16), (0.615 * side, 1.0 - i * 0.5, 0.48), M["glass"],
                           bevel=0.0))
    for i in range(7):
        p.append(c.box(f"RampHaz{i}", (0.1, 0.012, 0.12), (-0.3 + i * 0.1, -2.44, 0.5),
                       M["hazard"] if i % 2 == 0 else M["dark"], bevel=0.0, rot=(30, 35, 0)))
    p.append(c.box("PatchA", (0.3, 0.4, 0.015), (-0.2, 0.6, 0.79), M["rust"], bevel=0.0))
    body = c.join(p, "Dropship")
    if moving_rotors:
        return body, [], 1.0
    discs = rotor(body, "Fore", 1.6, 1.26, 1.75) + rotor(body, "Aft", -1.75, 1.68, 1.75)
    return body, discs, 1.0


def build_drone():
    M = mats()
    p = []
    p.append(us.loft("Body", [(0.72, 0.03, 0.03, 0.0), (0.6, 0.1, 0.09, 0.0), (0.2, 0.14, 0.11, 0.02),
                              (-0.5, 0.08, 0.06, 0.03)], M["paint"], sides=10))
    p.append(c.cylinder("Warhead", 0.1, 0.2, (0, 0.6, 0.0), M["hazard"], axis="Y", segments=12, radius_top=0.03))
    p.append(c.poly_z("Wing", [(-0.85, -0.42), (0.0, 0.34), (0.85, -0.42), (0.75, -0.5), (0.0, -0.1), (-0.75, -0.5)],
                      0.0, 0.03, M["team"], bevel=0.004))
    for side in (-1, 1):
        p.append(c.box(f"Fin{side}", (0.012, 0.14, 0.16), (0.8 * side, -0.44, 0.08), M["paint2"], bevel=0.0))
    p.append(c.cylinder("Engine", 0.07, 0.24, (0, -0.48, 0.05), M["metal"], axis="Y", segments=12))
    p.append(c.cylinder("Glow", 0.05, 0.02, (0, -0.61, 0.05), M["light"], axis="Y", segments=12))
    body = c.join(p, "Drone")
    disc = c.cylinder("PropDisc", 0.2, 0.006, (0, -0.64, 0.05), us.translucent("PropBlur", (0.05, 0.05, 0.05), 0.3),
                      axis="Y", segments=24, bevel=0.0)
    bpy.context.view_layer.update()
    mw = disc.matrix_world.copy()
    disc.parent = body
    disc.matrix_parent_inverse = body.matrix_world.inverted()
    disc.matrix_world = mw
    return body, [disc], 1.0


if __name__ == "__main__":
    us.SAMPLES = SAMPLES
    for name in NAMES:
        t0 = time.time()
        c.reset_scene()
        us._team_cache.clear()
        body, discs, _ = {"dropship": build_dropship, "drone": build_drone}[name]()
        us.weather([body], PAINT, -1.0)
        objs = [body] + discs
        f = us.frame_size(objs, body, (0, 0, 0), DIRS, margin=6)
        us.render_sheet(objs, body, OUT, name, DIRS, f, shadow=False, teams=True, normal_hide=discs)
        us.write_json(OUT, name, {"frame": [f, f], "frames": DIRS, "per_row": 8,
                                  "anchor": us.anchor((f, f), (0, 0, 0))})
        print("TIME", name, round(time.time() - t0, 1))
