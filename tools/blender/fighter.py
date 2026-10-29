"""Fighter: the strike jet that sweeps over for a radar air strike, pre-rendered in 32 directions.

Run:  blender -b --python tools/blender/fighter.py -- <out_dir> [samples] [dirs]
      e.g. blender -b --python tools/blender/fighter.py -- assets/sprites

A stubby ~3 m single-seat ground-attack jet: lofted fuselage with a bubble canopy, cranked delta wings with
two bombs and a wingtip rail each, side intakes, outward-canted twin fins, twin engines with glowing nozzles.
Nose points north (+Y) in frame 0, frames turn counter-clockwise. Centred on the origin and rendered there
with no ground shadow. Writes fighter_player.png, fighter_enemy.png, fighter_n.png (8 per row) and
fighter.json.
"""
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bmesh  # noqa: E402
import bpy  # noqa: E402

import common as c  # noqa: E402
import unit_sheets as us  # noqa: E402

args = c.script_args()
OUT = os.path.abspath(args[0] if args else "assets/sprites")
SAMPLES = int(args[1]) if len(args) > 1 else 64
DIRS = int(args[2]) if len(args) > 2 else 32
PAINT = (0.1, 0.105, 0.1)  # weathered dark grey


def loft(name, sections, mat, sides=10, bevel=0.0):
    """Fuselage-like solid through elliptical cross-sections (y, half_width, half_height, z_centre)."""
    bm = bmesh.new()
    rings = []
    for y, hw, hh, zc in sections:
        ring = []
        for i in range(sides):
            a = 2 * math.pi * i / sides
            # Slightly squared-off ellipse: flatter sides, like a welded box section.
            ca, sa = math.cos(a), math.sin(a)
            x = hw * math.copysign(abs(ca) ** 0.7, ca)
            z = zc + hh * math.copysign(abs(sa) ** 0.8, sa)
            ring.append(bm.verts.new((x, y, z)))
        rings.append(ring)
    for r0, r1 in zip(rings, rings[1:]):
        for i in range(sides):
            j = (i + 1) % sides
            bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = c._link(name, bm, mat, bevel)
    c._smooth(ob)
    return ob


def build():
    M = dict(
        paint=c.material("Paint", (0.3, 0.32, 0.3), 0.4, 0.5),
        paint2=c.material("Paint2", (0.2, 0.22, 0.2), 0.4, 0.5),
        patch=c.material("Patch", (0.3, 0.3, 0.28), 0.5, 0.5),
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
    # Fuselage: pointed nose, fat middle over the engines, flat rear.
    p.append(loft("Fuselage", [
        (1.5, 0.0, 0.0, 0.0), (1.42, 0.05, 0.04, 0.0), (1.2, 0.12, 0.1, 0.01), (0.85, 0.18, 0.15, 0.02),
        (0.4, 0.22, 0.16, 0.03), (-0.2, 0.3, 0.15, 0.02), (-0.9, 0.3, 0.13, 0.02), (-1.3, 0.26, 0.11, 0.02),
    ], M["paint"], sides=14))
    p.append(c.cylinder("NoseTip", 0.025, 0.12, (0, 1.53, 0.0), M["metal"], axis="Y", segments=8, radius_top=0.004))
    # Bubble canopy with a frame bar.
    canopy = us.lathe("Canopy", [(0.0, 0.0), (0.1, 0.0), (0.095, 0.05), (0.07, 0.09), (0.0, 0.11)], M["glass"],
                      segments=20, loc=(0, 0.72, 0.12))
    canopy.scale = (1.0, 2.6, 1.0)
    p.append(canopy)
    p.append(c.box("CanopyBar", (0.2, 0.02, 0.02), (0, 0.66, 0.2), M["metal"], bevel=0.0, rot=(0, 0, 0)))
    p.append(c.box("Spine", (0.1, 0.9, 0.06), (0, -0.2, 0.17), M["paint2"], bevel=0.015))
    # Cranked delta wings (one thin slab, both sides).
    p.append(c.poly_z("Wing", [
        (-0.2, 0.45), (0.2, 0.45), (0.55, -0.1), (1.18, -0.62), (1.18, -0.86), (0.3, -0.86), (-0.3, -0.86),
        (-1.18, -0.86), (-1.18, -0.62), (-0.55, -0.1),
    ], -0.03, 0.045, M["paint"], top_scale=1.0, bevel=0.01))
    # Disruptive camouflage blotches and walkway panel on the wings.
    for x, y, sx, sy, r in ((0.5, -0.45, 0.32, 0.18, 25), (-0.75, -0.62, 0.36, 0.16, -15),
                            (0.9, -0.74, 0.22, 0.12, 10), (-0.35, -0.3, 0.2, 0.14, 40)):
        p.append(c.box(f"Camo{x}", (sx, sy, 0.006), (x, y, 0.017), M["paint2"], bevel=0.0, rot=(0, 0, r)))
    # Team bands near the wingtips and the hazard intake lips.
    for side in (-1, 1):
        p.append(c.box(f"WingTeam{side}", (0.2, 0.25, 0.006), (0.95 * side, -0.73, 0.018), M["team"], bevel=0.0))
        p.append(c.box(f"Rail{side}", (0.04, 0.5, 0.04), (1.2 * side, -0.68, -0.01), M["metal"], bevel=0.005))
        p.append(c.cylinder(f"TipMissile{side}", 0.03, 0.6, (1.2 * side, -0.62, -0.05), M["paint2"], axis="Y",
                            segments=10))
        p.append(c.cylinder(f"TipSeeker{side}", 0.03, 0.06, (1.2 * side, -0.29, -0.05), M["metal"], axis="Y",
                            segments=10, radius_top=0.008))
        # Bombs under the wings on pylons.
        p.append(c.box(f"Pylon{side}", (0.03, 0.3, 0.06), (0.6 * side, -0.45, -0.06), M["metal"], bevel=0.004))
        p.append(c.cylinder(f"Bomb{side}", 0.065, 0.5, (0.6 * side, -0.42, -0.14), M["dark"], axis="Y", segments=14))
        p.append(c.cylinder(f"BombNose{side}", 0.065, 0.12, (0.6 * side, -0.11, -0.14), M["dark"], axis="Y",
                            segments=14, radius_top=0.02))
        p.append(c.box(f"BombBand{side}", (0.135, 0.03, 0.135), (0.6 * side, -0.24, -0.14), M["hazard"], bevel=0.0))
        p.append(c.box(f"BombFin{side}", (0.17, 0.08, 0.01), (0.6 * side, -0.7, -0.14), M["metal"], bevel=0.0))
        p.append(c.box(f"BombFinV{side}", (0.01, 0.08, 0.17), (0.6 * side, -0.7, -0.14), M["metal"], bevel=0.0))
        # Side intakes with hazard lips.
        p.append(c.box(f"Intake{side}", (0.14, 0.6, 0.18), (0.27 * side, 0.15, 0.0), M["paint2"], bevel=0.02))
        p.append(c.box(f"IntakeMouth{side}", (0.1, 0.02, 0.13), (0.27 * side, 0.455, 0.0), M["dark"], bevel=0.0))
        for k in range(3):
            p.append(c.box(f"IntakeHaz{side}{k}", (0.04, 0.012, 0.16), (0.27 * side - 0.04 + k * 0.04, 0.462, 0.0),
                           M["hazard"] if k % 2 == 0 else M["dark"], bevel=0.0, rot=(0, 35, 0)))
        # Outward-canted twin fins, team-coloured top halves.
        fin = c.profile_x(f"Fin{side}", [(-1.32, 0.0), (-0.92, 0.0), (-1.16, 0.42), (-1.36, 0.44)], 0.03, M["paint"],
                          bevel=0.006)
        fin_team = c.profile_x(f"FinTeam{side}", [(-1.25, 0.24), (-1.06, 0.24), (-1.16, 0.43), (-1.36, 0.45),
                                                  (-1.33, 0.24)], 0.036, M["team"], bevel=0.0)
        for ob in (fin, fin_team):
            ob.location = (0.2 * side, 0, 0.12)
            ob.rotation_euler = (0, math.radians(18 * side), 0)
            p.append(ob)
        # Tailplanes.
        p.append(c.poly_z(f"Tailplane{side}", [(0.25 * side, -1.0), (0.62 * side, -1.22), (0.62 * side, -1.36),
                                               (0.25 * side, -1.32)], -0.015, 0.03, M["paint"], bevel=0.006))
        # Twin nozzles with a glowing core.
        p.append(c.cylinder(f"Nozzle{side}", 0.11, 0.18, (0.13 * side, -1.37, 0.02), M["metal"], axis="Y", segments=16,
                            radius_top=0.12))
        p.append(c.cylinder(f"Burner{side}", 0.085, 0.02, (0.13 * side, -1.46, 0.02), M["light"], axis="Y",
                            segments=16))
    # Nose: gun port, team stripe behind the radome, a pitot.
    p.append(c.box("NoseStripe", (0.3, 0.07, 0.25), (0, 1.0, 0.03), M["team"], bevel=0.0))
    p.append(c.cylinder("GunPort", 0.02, 0.2, (0.13, 0.95, -0.04), M["metal"], axis="Y", segments=8))
    p.append(c.box("Beacon", (0.03, 0.06, 0.02), (0, -0.55, 0.205), M["light"], bevel=0.0))
    jet = c.join(p, "Fighter")
    return jet


if __name__ == "__main__":
    t0 = time.time()
    c.reset_scene()
    us._team_cache.clear()
    us.SAMPLES = SAMPLES
    jet = build()
    us.weather([jet], PAINT, -1.0)
    f = us.frame_size([jet], jet, (0, 0, 0), DIRS, margin=6)
    us.render_sheet([jet], jet, OUT, "fighter", DIRS, f, shadow=False, teams=True)
    us.write_json(OUT, "fighter", {"frame": [f, f], "frames": DIRS, "per_row": 8,
                                   "anchor": us.anchor((f, f), (0, 0, 0))})
    print("TIME fighter", round(time.time() - t0, 1))
