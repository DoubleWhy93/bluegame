"""Bomber: the heavy four-engine air-support bomber, pre-rendered in 32 directions for both teams.

Run:  blender -b --python tools/blender/bomber.py -- <out_dir> [samples] [dirs]
      e.g. blender -b --python tools/blender/bomber.py -- assets/sprites

A patched-up wasteland heavy (~5 m span, ~3.8 m long): fat lofted fuselage with a glazed nose and a dorsal
gun bubble, straight wings with four jet nacelles glowing at the vents and nozzles, twin fins on the
tailplane, bomb-bay doors hanging open with a row of bombs, welded patches and rusty panels. Nose north (+Y)
in frame 0, frames turn counter-clockwise; centred on the origin and rendered there with no ground shadow.
Writes bomber_player.png, bomber_enemy.png, bomber_n.png (8 per row) and bomber.json.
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
PAINT = (0.1, 0.095, 0.065)  # faded khaki-grey


def build():
    M = dict(
        paint=c.material("Paint", (0.3, 0.32, 0.3), 0.4, 0.5),
        paint2=c.material("Paint2", (0.2, 0.22, 0.2), 0.4, 0.5),
        patch=c.material("Patch", (0.3, 0.3, 0.28), 0.5, 0.5),
        rust=c.material("Rust", (0.4, 0.17, 0.08), 0.4, 0.8),
        metal=c.material("Metal", (0.2, 0.2, 0.2), 0.9, 0.45),
        team=c.material("TeamMark", (0.85, 0.62, 0.12), 0.2, 0.5),
        dark=c.material("InsigniaDark", (0.05, 0.05, 0.05), 0.0, 0.7),
        hazard=c.material("Hazard", (0.8, 0.6, 0.05), 0.0, 0.6),
        glass=c.material("Glass", (0.05, 0.07, 0.1), 0.8, 0.15),
        light=c.material("Light", (1.0, 0.6, 0.25), 0.0, 0.3, emission=(1.0, 0.5, 0.15)),
    )
    bsdf = next(n for n in M["light"].node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Emission Strength"].default_value = 8.0
    p = []
    # Fuselage, glazed nose cone, cockpit glazing and a dorsal gun bubble with twin guns.
    p.append(us.loft("Fuselage", [
        (1.72, 0.12, 0.12, 0.02), (1.5, 0.26, 0.25, 0.0), (1.1, 0.33, 0.31, 0.0), (0.3, 0.36, 0.33, 0.0),
        (-0.6, 0.33, 0.3, 0.03), (-1.3, 0.2, 0.2, 0.1), (-1.85, 0.08, 0.1, 0.16)], M["paint"], sides=14))
    p.append(us.loft("NoseGlass", [(1.98, 0.0, 0.0, 0.02), (1.92, 0.07, 0.07, 0.02), (1.78, 0.14, 0.14, 0.02),
                                   (1.66, 0.15, 0.15, 0.02)], M["glass"], sides=14))
    p.append(us.loft("Cockpit", [(1.42, 0.0, 0.0, 0.24), (1.36, 0.16, 0.07, 0.25), (1.12, 0.2, 0.1, 0.27),
                                 (0.95, 0.12, 0.05, 0.3)], M["glass"], sides=12))
    p.append(us.lathe("GunBubble", [(0.0, 0.0), (0.17, 0.0), (0.15, 0.08), (0.08, 0.14), (0.0, 0.15)], M["glass"],
                      segments=20, loc=(0, 0.45, 0.3)))
    for side in (-1, 1):
        p.append(c.cylinder(f"DorsalGun{side}", 0.014, 0.4, (0.05 * side, 0.68, 0.41), M["metal"], axis="Y",
                            segments=6))
    p.append(c.cylinder("TailGun", 0.016, 0.3, (0, -1.98, 0.17), M["metal"], axis="Y", segments=6))
    # Fuselage team band, hazard nose stripes, welded patch plates and a rusty access panel.
    p.append(c.cylinder("TeamBand", 0.345, 0.16, (0, -0.85, 0.03), M["team"], axis="Y", segments=16))
    for name, size, loc, mat in (("PatchA", (0.3, 0.26, 0.02), (0.12, 0.05, 0.33), M["patch"]),
                                 ("PatchB", (0.22, 0.3, 0.02), (-0.15, -0.45, 0.31), M["rust"]),
                                 ("PatchC", (0.02, 0.3, 0.16), (0.345, -0.25, 0.05), M["patch"])):
        p.append(c.box(name, size, loc, mat, bevel=0.003))
    # Straight wings with a rusty replacement panel and walkway, team bands at the tips.
    p.append(c.poly_z("Wing", [(-0.3, 0.6), (0.3, 0.6), (2.5, 0.28), (2.5, -0.12), (0.3, -0.35), (-0.3, -0.35),
                               (-2.5, -0.12), (-2.5, 0.28)], 0.0, 0.07, M["paint"], bevel=0.015))
    p.append(c.box("WingRust", (0.45, 0.35, 0.008), (-1.15, 0.12, 0.074), M["rust"], bevel=0.0, rot=(0, 0, 8)))
    p.append(c.box("WingPatch", (0.35, 0.28, 0.008), (1.95, 0.08, 0.074), M["patch"], bevel=0.0, rot=(0, 0, -6)))
    for side in (-1, 1):
        p.append(c.box(f"TipTeam{side}", (0.3, 0.42, 0.01), (2.32 * side, 0.08, 0.075), M["team"], bevel=0.0))
        p.append(c.cylinder(f"NavLight{side}", 0.035, 0.05, (2.5 * side, 0.08, 0.035), M["light"], axis="X",
                            segments=10))
        # Two jet nacelles a side, glowing vents on top and hot nozzles behind.
        for k, x in enumerate((0.9, 1.65)):
            x *= side
            mat = M["rust"] if (side, k) == (-1, 1) else M["paint2"]
            p.append(us.loft(f"Nacelle{side}{k}", [
                (0.95, 0.1, 0.1, 0.0), (0.85, 0.15, 0.15, 0.0), (0.2, 0.16, 0.16, 0.0), (-0.45, 0.12, 0.12, 0.0),
                (-0.55, 0.1, 0.1, 0.0)], mat, sides=12))
            p[-1].location = (x, 0, -0.02)
            p.append(c.cylinder(f"Intake{side}{k}", 0.115, 0.02, (x, 0.955, -0.02), M["dark"], axis="Y",
                                segments=14))
            p.append(c.cylinder(f"IntakeRing{side}{k}", 0.15, 0.04, (x, 0.93, -0.02), M["metal"], axis="Y",
                                segments=14))
            p.append(c.cylinder(f"Nozzle{side}{k}", 0.09, 0.12, (x, -0.6, -0.02), M["metal"], axis="Y", segments=14))
            p.append(c.cylinder(f"Burner{side}{k}", 0.075, 0.02, (x, -0.665, -0.02), M["light"], axis="Y",
                                segments=14))
            for v in range(3):
                p.append(c.box(f"Vent{side}{k}{v}", (0.12, 0.03, 0.02), (x, -0.1 - v * 0.08, 0.145), M["light"],
                               bevel=0.0))
            p.append(c.box(f"CowlHaz{side}{k}", (0.33, 0.06, 0.33), (x, 0.82, -0.02), M["hazard"], bevel=0.0))
    # Tail: tailplane with twin fins, team-coloured fin tops.
    p.append(c.poly_z("Tailplane", [(-0.95, -1.5), (0.95, -1.5), (0.95, -1.82), (-0.95, -1.82)], 0.12, 0.05,
                      M["paint"], bevel=0.01))
    for side in (-1, 1):
        fin = c.profile_x(f"Fin{side}", [(-1.86, 0.12), (-1.45, 0.12), (-1.62, 0.62), (-1.86, 0.64)], 0.04,
                          M["paint"], x=0.95 * side, bevel=0.006)
        p.append(fin)
        p.append(c.profile_x(f"FinTeam{side}", [(-1.85, 0.42), (-1.55, 0.42), (-1.62, 0.63), (-1.86, 0.65)], 0.046,
                             M["team"], x=0.95 * side, bevel=0.0))
    # Bomb bay: doors hanging open either side of the belly, hazard-striped edges, a row of bombs inside.
    for side in (-1, 1):
        door = c.box(f"BayDoor{side}", (0.025, 1.0, 0.5), (0.36 * side, 0.08, -0.44), M["paint2"], bevel=0.004,
                     rot=(0, 38 * side, 0))
        p.append(door)
        for i in range(6):
            p.append(c.box(f"DoorHaz{side}{i}", (0.03, 0.16, 0.07), (0.5 * side, -0.32 + i * 0.165, -0.63),
                           M["hazard"] if i % 2 == 0 else M["dark"], bevel=0.0, rot=(0, 38 * side, 0)))
    p.append(c.box("BayFrame", (0.42, 1.0, 0.04), (0, 0.08, -0.26), M["metal"], bevel=0.004))
    for i in range(4):
        y = -0.28 + i * 0.24
        for side in (-1, 1):
            p.append(c.cylinder(f"Bomb{i}{side}", 0.085, 0.2, (0.11 * side, y, -0.4), M["dark"], axis="Y",
                                segments=12))
            p.append(c.cylinder(f"BombNose{i}{side}", 0.085, 0.06, (0.11 * side, y + 0.13, -0.4), M["dark"], axis="Y",
                                segments=12, radius_top=0.025))
            p.append(c.cylinder(f"BombBand{i}{side}", 0.088, 0.025, (0.11 * side, y + 0.05, -0.4), M["hazard"],
                                axis="Y", segments=12))
    p.append(c.cylinder("Beacon", 0.03, 0.04, (0, -0.2, 0.34), M["light"], segments=8))
    p.append(c.box("Antenna", (0.01, 0.6, 0.01), (0, -1.0, 0.36), M["metal"], bevel=0.0, rot=(4, 0, 0)))
    return c.join(p, "Bomber")


if __name__ == "__main__":
    t0 = time.time()
    c.reset_scene()
    us._team_cache.clear()
    us.SAMPLES = SAMPLES
    jet = build()
    us.weather([jet], PAINT, -1.0)
    f = us.frame_size([jet], jet, (0, 0, 0), DIRS, margin=6)
    us.render_sheet([jet], jet, OUT, "bomber", DIRS, f, shadow=False, teams=True)
    us.write_json(OUT, "bomber", {"frame": [f, f], "frames": DIRS, "per_row": 8,
                                  "anchor": us.anchor((f, f), (0, 0, 0))})
    print("TIME bomber", round(time.time() - t0, 1))
