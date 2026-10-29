"""UFO: the faction's hovering drone-saucer gunship, modelled and pre-rendered as a slow 16-frame spin.

Run:  blender -b --python tools/blender/ufo.py -- <out_dir> [samples] [frames]
      e.g. blender -b --python tools/blender/ufo.py -- assets/sprites

A riveted armour disc (~2.8 m across) with a glass sensor dome, a rim of glowing lights between team
plates and hazard bands, two chin gun pods, exhaust grilles, a dorsal mast and a ventral glow ring.
Centred on the origin and rendered there with no ground shadow (the game lifts it to its ~5 m altitude and
draws the shadow itself). Writes ufo_player.png, ufo_enemy.png, ufo_n.png (8 per row) and ufo.json.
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
FRAMES = int(args[2]) if len(args) > 2 else 16
PAINT = (0.075, 0.085, 0.08)  # dark gunmetal green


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
        light=c.material("Light", (0.7, 0.95, 1.0), 0.0, 0.3, emission=(0.55, 0.9, 1.0)),
    )
    bsdf = next(n for n in M["light"].node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Emission Strength"].default_value = 9.0
    p = []
    R = 1.38
    # Hull: shallow upper shell, thick armoured rim band, deeper belly.
    p.append(us.lathe("Upper", [(0.0, 0.3), (0.42, 0.29), (0.75, 0.22), (1.15, 0.11), (R - 0.04, 0.05)],
                      M["paint"], segments=48))
    p.append(us.lathe("Rim", [(R - 0.04, 0.05), (R + 0.02, 0.03), (R + 0.04, -0.04), (R - 0.02, -0.08)],
                      M["metal"], segments=48))
    p.append(us.lathe("Belly", [(R - 0.02, -0.08), (1.1, -0.17), (0.6, -0.27), (0.3, -0.3), (0.0, -0.31)],
                      M["paint2"], segments=48))
    p.append(us.lathe("GlowRing", [(0.38, -0.302), (0.5, -0.29), (0.5, -0.31), (0.38, -0.32)], M["light"],
                      segments=32))
    # Raised collar and glass sensor dome on top.
    p.append(c.cylinder("Collar", 0.46, 0.08, (0, 0, 0.32), M["metal"], segments=32, radius_top=0.42))
    p.append(us.lathe("Dome", [(0.0, 0.0), (0.36, 0.0), (0.34, 0.1), (0.25, 0.2), (0.12, 0.25), (0.0, 0.26)],
                      M["glass"], segments=32, loc=(0, 0, 0.36)))
    # Glowing sensor band round the dome base and a gun-camera eye looking forward.
    p.append(c.cylinder("SensorBand", 0.37, 0.025, (0, 0, 0.375), M["light"], segments=32))
    p.append(c.box("Eye", (0.16, 0.06, 0.05), (0, 0.33, 0.43), M["metal"], bevel=0.01, rot=(-30, 0, 0)))
    p.append(c.box("EyeLens", (0.12, 0.01, 0.03), (0, 0.36, 0.44), M["light"], bevel=0.0, rot=(-30, 0, 0)))
    # Armour segments on the upper shell: eight welded plates, two of them rusted or patched.
    for i in range(8):
        a = i * 45 + 22.5
        ar = math.radians(a)
        mat = M["rust"] if i == 3 else (M["patch"] if i == 6 else M["paint2"])
        p.append(c.box(f"Plate{i}", (0.42, 0.3, 0.02), (0.92 * math.cos(ar), 0.92 * math.sin(ar), 0.18), mat,
                       bevel=0.006, rot=(0, 14, a)))
        # Seams between the plates.
        sr = math.radians(a + 22.5)
        p.append(c.box(f"Seam{i}", (0.6, 0.025, 0.025), (0.95 * math.cos(sr), 0.95 * math.sin(sr), 0.165),
                       M["metal"], bevel=0.0, rot=(0, 14, a + 22.5)))
    # Rim: 12 lights alternating with team plates and hazard bands.
    for i in range(24):
        a = i * 15
        ar = math.radians(a)
        if i % 2 == 0:
            p.append(c.cylinder(f"RimLight{i}", 0.045, 0.04, ((R + 0.035) * math.cos(ar), (R + 0.035) * math.sin(ar),
                                                             -0.01), M["light"], axis="X", segments=10,
                                rot=(0, 0, a)))
        elif i % 4 == 1:
            p.append(c.box(f"RimTeam{i}", (0.03, 0.26, 0.07), ((R + 0.03) * math.cos(ar), (R + 0.03) * math.sin(ar),
                                                               -0.01), M["team"], bevel=0.0, rot=(0, 0, a)))
        else:
            for k in range(3):
                ak = math.radians(a + (k - 1) * 3.2)
                p.append(c.box(f"RimHaz{i}{k}", (0.03, 0.07, 0.08),
                               ((R + 0.03) * math.cos(ak), (R + 0.03) * math.sin(ak), -0.01),
                               M["hazard"] if k % 2 == 0 else M["dark"], bevel=0.0, rot=(0, 0, a + (k - 1) * 3.2)))
    # Big team chevrons on the upper shell, front-left and back-right, so the spin reads.
    for a in (110, 160, 290, 340):
        ar = math.radians(a)
        p.append(c.box(f"TeamPanel{a}", (0.3, 0.26, 0.02), (0.6 * math.cos(ar), 0.6 * math.sin(ar), 0.255),
                       M["team"], bevel=0.0, rot=(0, 12, a)))
    # Twin chin gun pods with long barrels pointing forward.
    for side in (-1, 1):
        x = 0.55 * side
        p.append(c.box(f"PodArm{side}", (0.12, 0.36, 0.1), (x, 0.82, -0.12), M["metal"], bevel=0.015))
        p.append(c.cylinder(f"Pod{side}", 0.11, 0.42, (x, 1.0, -0.13), M["paint2"], axis="Y", segments=16))
        p.append(c.cylinder(f"PodNose{side}", 0.11, 0.08, (x, 1.25, -0.13), M["metal"], axis="Y", segments=16,
                            radius_top=0.07))
        for k in (-1, 1):
            p.append(c.cylinder(f"PodGun{side}{k}", 0.022, 0.42, (x + 0.05 * k, 1.42, -0.15), M["metal"], axis="Y",
                                segments=8))
            p.append(c.cylinder(f"PodHider{side}{k}", 0.03, 0.06, (x + 0.05 * k, 1.6, -0.15), M["metal"], axis="Y",
                                segments=8))
    # Exhaust grilles at the back, a dorsal sensor mast with a beacon, an off-centre hatch and antenna.
    for side in (-1, 1):
        p.append(c.box(f"Exhaust{side}", (0.34, 0.2, 0.07), (0.42 * side, -0.88, 0.17), M["metal"], bevel=0.015,
                       rot=(12, 0, 0)))
        for k in range(4):
            p.append(c.box(f"Grille{side}{k}", (0.3, 0.02, 0.02), (0.42 * side, -0.82 - k * 0.045, 0.21 - k * 0.01),
                           M["dark"], bevel=0.0, rot=(12, 0, 0)))
    p.append(c.box("Mast", (0.05, 0.05, 0.36), (0.0, -0.5, 0.42), M["metal"], bevel=0.004))
    p.append(c.box("MastFin", (0.02, 0.22, 0.18), (0.0, -0.56, 0.35), M["paint2"], bevel=0.004))
    p.append(c.cylinder("Beacon", 0.04, 0.05, (0.0, -0.5, 0.62), M["light"], segments=10))
    p.append(c.cylinder("Hatch", 0.13, 0.03, (0.62, -0.3, 0.2), M["patch"], segments=16, rot=(0, -12, 0)))
    p.append(c.box("Antenna", (0.01, 0.01, 0.5), (-0.7, -0.5, 0.4), M["metal"], bevel=0.0))
    ufo = c.join(p, "UFO")
    return ufo


if __name__ == "__main__":
    t0 = time.time()
    c.reset_scene()
    us._team_cache.clear()
    us.SAMPLES = SAMPLES
    ufo = build()
    us.weather([ufo], PAINT, -1.0)
    f = us.frame_size([ufo], ufo, (0, 0, 0), FRAMES, margin=6)
    us.render_sheet([ufo], ufo, OUT, "ufo", FRAMES, f, shadow=False, teams=True)
    us.write_json(OUT, "ufo", {"frame": [f, f], "frames": FRAMES, "per_row": 8, "anchor": us.anchor((f, f), (0, 0, 0))})
    print("TIME ufo", round(time.time() - t0, 1))
