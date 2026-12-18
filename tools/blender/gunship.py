"""Gunship: the heavy attack helicopter called in as air support, pre-rendered in 32 directions for both teams.

Run:  blender -b --python tools/blender/gunship.py -- <out_dir> [samples] [dirs]
      e.g. blender -b --python tools/blender/gunship.py -- assets/sprites

A boxy armoured helicopter (~3.5 m long): stepped tandem canopy, chin rotary cannon, stub wings with rocket
pods and missiles, door guns either side, exhaust glow, skids. The 3 m main rotor and the tail rotor are
translucent blur discs (left out of the normal pass) so it reads at any frame. Nose north (+Y) in frame 0,
frames turn counter-clockwise; centred on the origin with no ground shadow (the game circles it at 4.5 m).
Writes gunship_player.png, gunship_enemy.png, gunship_n.png (8 per row) and gunship.json.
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
PAINT = (0.055, 0.065, 0.045)  # dark olive drab


def build(*, moving_rotors=False):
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
    p = []
    # Body: blunt nose, wide armoured cabin, thin tail boom rising to the fin.
    p.append(us.loft("Body", [
        (1.62, 0.05, 0.06, 0.05), (1.48, 0.2, 0.2, 0.06), (1.15, 0.32, 0.33, 0.1), (0.4, 0.43, 0.42, 0.14),
        (-0.4, 0.4, 0.38, 0.16), (-0.75, 0.16, 0.16, 0.3), (-1.85, 0.07, 0.08, 0.4)], M["paint"], sides=12,
        squareness=(0.55, 0.6)))
    # Stepped tandem canopy.
    p.append(us.loft("CanopyFront", [(1.42, 0.0, 0.0, 0.25), (1.36, 0.17, 0.08, 0.27), (1.05, 0.21, 0.13, 0.33),
                                     (0.92, 0.18, 0.1, 0.36)], M["glass"], sides=12))
    p.append(us.loft("CanopyRear", [(1.0, 0.0, 0.0, 0.4), (0.94, 0.19, 0.09, 0.42), (0.62, 0.22, 0.14, 0.48),
                                    (0.48, 0.18, 0.1, 0.5)], M["glass"], sides=12))
    # Engine housing with intakes and glowing exhausts; rotor mast.
    p.append(c.box("EngineDeck", (0.5, 0.95, 0.2), (0, -0.1, 0.6), M["paint2"], bevel=0.03))
    for side in (-1, 1):
        p.append(c.cylinder(f"EngIntake{side}", 0.08, 0.06, (0.2 * side, 0.36, 0.62), M["dark"], axis="Y",
                            segments=12))
        p.append(c.cylinder(f"Exhaust{side}", 0.07, 0.16, (0.22 * side, -0.6, 0.64), M["metal"], axis="Y",
                            segments=12, rot=(0, 0, 25 * side)))
        p.append(c.cylinder(f"ExhaustGlow{side}", 0.055, 0.02, (0.25 * side, -0.68, 0.64), M["light"], axis="Y",
                            segments=12, rot=(0, 0, 25 * side)))
    p.append(c.cylinder("Mast", 0.06, 0.22, (0, 0.05, 0.8), M["metal"], segments=12))
    p.append(c.cylinder("Hub", 0.13, 0.08, (0, 0.05, 0.92), M["metal"], segments=14))
    for k in range(0 if moving_rotors else 4):
        a = k * 90 + 20
        p.append(c.box(f"BladeRoot{k}", (0.42, 0.07, 0.02), (0.25 * math.cos(math.radians(a)),
                                                            0.05 + 0.25 * math.sin(math.radians(a)), 0.93),
                       M["dark"], bevel=0.0, rot=(0, 0, a)))
    # Tail: fin with team colour, small tailplane, hazard bands on the boom.
    p.append(c.profile_x("Fin", [(-1.95, 0.35), (-1.65, 0.38), (-1.78, 0.85), (-1.98, 0.86)], 0.04, M["paint"],
                         bevel=0.006))
    p.append(c.profile_x("FinTeam", [(-1.96, 0.62), (-1.73, 0.62), (-1.78, 0.85), (-1.98, 0.86)], 0.046, M["team"],
                         bevel=0.0))
    p.append(c.box("Tailplane", (0.6, 0.16, 0.025), (0, -1.55, 0.37), M["paint"], bevel=0.005))
    for i in range(4):
        p.append(c.cylinder(f"BoomHaz{i}", 0.105 - i * 0.008, 0.06, (0, -0.95 - i * 0.12, 0.33 + i * 0.012),
                            M["hazard"] if i % 2 == 0 else M["dark"], axis="Y", segments=12))
    p.append(c.cylinder("TailHub", 0.04, 0.08, (0.07, -1.88, 0.66), M["metal"], axis="X", segments=10))
    # Stub wings: a rocket pod and a missile each side, team tips.
    for side in (-1, 1):
        p.append(c.box(f"Stub{side}", (0.7, 0.32, 0.04), (0.72 * side, 0.15, 0.12), M["paint"], bevel=0.01,
                       rot=(0, -6 * side, 0)))
        p.append(c.box(f"StubTeam{side}", (0.12, 0.33, 0.045), (1.02 * side, 0.15, 0.09), M["team"], bevel=0.0,
                       rot=(0, -6 * side, 0)))
        p.append(c.cylinder(f"Pod{side}", 0.1, 0.55, (0.8 * side, 0.2, 0.0), M["paint2"], axis="Y", segments=14))
        for t in range(7):
            a = t * 2 * math.pi / 6
            ox, oz = (0.0, 0.0) if t == 6 else (0.055 * math.cos(a), 0.055 * math.sin(a))
            p.append(c.cylinder(f"PodTube{side}{t}", 0.018, 0.02, (0.8 * side + ox, 0.48, oz), M["dark"], axis="Y",
                                segments=8))
        p.append(c.cylinder(f"Missile{side}", 0.035, 0.6, (1.05 * side, 0.18, 0.04), M["patch"], axis="Y",
                            segments=10))
        p.append(c.cylinder(f"Seeker{side}", 0.035, 0.08, (1.05 * side, 0.52, 0.04), M["hazard"], axis="Y",
                            segments=10, radius_top=0.01))
        # Door gun on a swing arm out of the open cabin door.
        p.append(c.box(f"Door{side}", (0.012, 0.42, 0.3), (0.43 * side, -0.05, 0.2), M["dark"], bevel=0.0))
        p.append(c.box(f"GunArm{side}", (0.14, 0.04, 0.04), (0.5 * side, 0.0, 0.25), M["metal"], bevel=0.0))
        p.append(c.cylinder(f"DoorGun{side}", 0.02, 0.45, (0.58 * side, 0.12, 0.25), M["metal"], axis="Y",
                            segments=8, rot=(0, 0, -20 * side)))
        p.append(c.box(f"DoorAmmo{side}", (0.06, 0.1, 0.08), (0.56 * side, -0.05, 0.22), M["metal"], bevel=0.005))
        # Skids.
        p.append(c.cylinder(f"Skid{side}", 0.025, 1.5, (0.4 * side, 0.15, -0.36), M["metal"], axis="Y", segments=8))
        for y in (-0.25, 0.55):
            p.append(c.box(f"SkidStrut{side}{y}", (0.03, 0.04, 0.3), (0.36 * side, y, -0.22), M["metal"], bevel=0.0,
                           rot=(0, 15 * side, 0)))
        p.append(c.cylinder(f"Nav{side}", 0.025, 0.03, (1.08 * side, 0.15, 0.13), M["light"], segments=8))
    # Chin rotary cannon in a small turret, a searchlight and a team stripe along the cabin.
    p.append(us.lathe("ChinTurret", [(0.0, 0.0), (0.12, 0.0), (0.13, -0.06), (0.09, -0.12), (0.0, -0.13)],
                      M["metal"], segments=16, loc=(0, 1.3, -0.1)))
    for k in range(3):
        a = k * 2 * math.pi / 3
        p.append(c.cylinder(f"Gatling{k}", 0.014, 0.45, (0.025 * math.cos(a), 1.6, -0.18 + 0.025 * math.sin(a)),
                            M["metal"], axis="Y", segments=6))
    p.append(c.box("Searchlight", (0.08, 0.06, 0.06), (0.18, 1.3, -0.04), M["light"], bevel=0.005))
    for side in (-1, 1):
        p.append(c.box(f"CabinTeam{side}", (0.012, 0.5, 0.07), (0.42 * side, 0.55, 0.32), M["team"], bevel=0.0,
                       rot=(0, 10 * side, 0)))
    p.append(c.box("PatchA", (0.2, 0.22, 0.015), (-0.1, -0.3, 0.71), M["rust"], bevel=0.0))
    body = c.join(p, "Gunship")

    # Translucent rotor blur discs, kept as separate children so the normal pass can skip them.
    if moving_rotors:
        return body, []
    blur = us.translucent("RotorBlur", (0.04, 0.04, 0.04), 0.28)
    rim = us.translucent("RotorRim", (0.03, 0.03, 0.03), 0.5)
    discs = []
    d = c.cylinder("RotorDisc", 1.5, 0.008, (0, 0.05, 0.96), blur, segments=48, bevel=0.0)
    discs.append(d)
    ring = us.lathe("RotorTip", [(1.38, 0.0), (1.5, 0.0), (1.5, 0.006), (1.38, 0.006), (1.38, 0.0)], rim,
                    segments=48, loc=(0, 0.05, 0.965))
    discs.append(ring)
    t = c.cylinder("TailDisc", 0.3, 0.008, (0.12, -1.88, 0.66), blur, axis="X", segments=24, bevel=0.0)
    discs.append(t)
    for ob in discs:
        mw = ob.matrix_world.copy()
        ob.parent = body
        ob.matrix_parent_inverse = body.matrix_world.inverted()
        ob.matrix_world = mw
    return body, discs


if __name__ == "__main__":
    t0 = time.time()
    c.reset_scene()
    us._team_cache.clear()
    us.SAMPLES = SAMPLES
    body, discs = build()
    us.weather([body], PAINT, -1.0)
    objs = [body] + discs
    f = us.frame_size(objs, body, (0, 0, 0), DIRS, margin=6)
    us.render_sheet(objs, body, OUT, "gunship", DIRS, f, shadow=False, teams=True, normal_hide=discs)
    us.write_json(OUT, "gunship", {"frame": [f, f], "frames": DIRS, "per_row": 8,
                                   "anchor": us.anchor((f, f), (0, 0, 0))})
    print("TIME gunship", round(time.time() - t0, 1))
