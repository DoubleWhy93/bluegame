"""Capturable buildings, modelled and pre-rendered as isometric sprite sheets (Cycles, render_setup.py camera).

Run:  blender -b --python tools/blender/buildings.py -- <out_dir> [names ...]   (default: all, see BUILDERS)

For every building <name> writes into <out_dir>:
  <name>_neutral.png / _player.png / _enemy.png  colour sheets (TeamMark material recoloured), frames packed
                                                8 per row, ground shadow baked in via a shadow catcher;
  <name>_n.png                                  screen-space normal sheet (same layout, flat-ground fill);
  <name>.json                                   frame size, frame count, fps, anchor (pixel of the ground
                                                origin inside a frame), footprint, height, smoke / lamp points.
Per-frame renders go to <out_dir>/_frames/<name>/.

Scale: game tiles are 2 m, vehicles ~2.2 m long and ~1.2 m tall, so details are sized to match (a tank door is
~1.6 x 1.4 m, a person door ~0.4 x 0.8 m). Blender axes: x east, y north, z up; each model is centred on the
origin with its footprint on the x / y axes. The frame size is fitted to the projected model plus its shadow.

Buildings: hq (command bunker with a UFO launch pad and comms mast), factory (saw-tooth assembly hall, tank door
facing east, two smokestacks), mine (headframe with a turning sheave wheel, ore conveyor and gold-flecked ore
pile; 8 looping frames), radar (control hut and a dish mast; dish turns a full circle in 16 frames) and tech
(research lab with glowing instrument racks, coolant tanks and a sensor spire whose crown spins while a panel
of status lamps blinks; 8 looping frames).
Per-type tank factories (factory_battle / _flame / _siege / _flak) share only the east tank door. Each has its own
layout, silhouette and colour: sand saw-tooth hall with a crane jib and a hanging turret, orange fuel refinery with a
burning flare stack (flickers, 8 frames), olive gun shop under a goliath crane with a slung howitzer barrel, and a
plum air-defence plant with a roof gun battery, white radome and a turning search radar (8 frames). factory_arc is a
copper shed in a yard of giant Tesla coils with lightning jumping between them (8 frames).
Support buildings: lab (Super Lab: armoured research bunker with a pulsing reactor dome, a turning energy coil and
1.8 m blast doors on the east where the Juggernauts roll out; 8 frames), power (two hyperbolic cooling towers,
generator hall with a turning radiator fan, transformer yard and pylon; 8 frames), airfield_bomber (big
curved-roof hangar, painted strip, bomb dump, fuel bowser, windsock) and airfield_gunship (open heliport: three
helipads, control tower, rotor-blade rack). Airfields keep their south edge flat for the game's runway lights.
"""
import json
import math
import os
import random
import sys
import time

import bmesh
import bpy
from mathutils import Euler, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bake  # noqa: E402
import common as c  # noqa: E402
import render_setup  # noqa: E402

PPM = 64.0
MARGIN_PX = int(os.environ.get("BUILDINGS_MARGIN", "12"))
PER_ROW = 8
# Set BUILDINGS_QUICK=1 for a fast look-dev pass: neutral and player teams, first frame only, few samples.
QUICK = os.environ.get("BUILDINGS_QUICK") == "1"
TEAMS = {
    "neutral": (0.45, 0.45, 0.43),
    "player": (0.1, 0.42, 0.95),
    "enemy": (0.75, 0.12, 0.08),
}

# --- Materials -------------------------------------------------------------------------------------


def _new_material(name):
    m = bpy.data.materials.new(name)
    try:
        m.use_nodes = True
    except Exception:
        pass
    return m


def plain(name, color, metallic=0.0, rough=0.5, emit=None, strength=4.0):
    m = _new_material(name)
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = rough
    if emit is not None:
        bsdf.inputs["Emission Color"].default_value = (*emit, 1.0)
        bsdf.inputs["Emission Strength"].default_value = strength
    return m


def concrete(name, color, mud_height=0.35, rough=0.9):
    """Poured concrete: blotchy tone, rain streaks running down, grime in the corners, mud near the ground."""
    m = _new_material(name)
    g = bake.Graph(m)
    for n in list(g.nt.nodes):
        g.nt.nodes.remove(n)
    out = g.node("ShaderNodeOutputMaterial")
    bsdf = g.node("ShaderNodeBsdfPrincipled")
    g.link(bsdf.outputs[0], out.inputs["Surface"])
    obj = g.node("ShaderNodeTexCoord").outputs["Object"]
    sep = g.node("ShaderNodeSeparateXYZ")
    g.link(obj, sep.inputs[0])
    z = sep.outputs["Z"]
    n_big = g.noise(obj, 0.7, 5.0, 0.6)
    n_mid = g.noise(obj, 4.0, 6.0, 0.6)
    n_fine = g.noise(obj, 45.0, 8.0, 0.7)
    streak = g.noise(obj, 3.0, 5.0, 0.6, stretch=(1.0, 1.0, 0.07))
    ao = g.node("ShaderNodeAmbientOcclusion", samples=16)
    ao.inputs["Distance"].default_value = 0.35
    cavity = g.map_range(ao.outputs["AO"], 0.95, 0.35)
    bev = g.node("ShaderNodeBevel")
    bev.inputs["Radius"].default_value = 0.02
    geo = g.node("ShaderNodeNewGeometry")
    dot = g.node("ShaderNodeVectorMath", operation="DOT_PRODUCT")
    g.link(bev.outputs["Normal"], dot.inputs[0])
    g.link(geo.outputs["Normal"], dot.inputs[1])
    edge = g.map_range(g.math("SUBTRACT", 1.0, dot.outputs["Value"]), 0.002, 0.05)

    col = g.mix(g.map_range(n_big, 0.3, 0.7), tuple(v * 0.8 for v in color), tuple(v * 1.12 for v in color))
    col = g.mix(g.math("MULTIPLY", g.map_range(n_mid, 0.55, 0.75), 0.45), col, tuple(v * 0.62 for v in color))
    col = g.mix(g.math("MULTIPLY", g.map_range(n_fine, 0.4, 0.75), 0.25), col, tuple(v * 1.25 for v in color))
    stain = (color[0] * 0.5, color[1] * 0.42, color[2] * 0.32)
    col = g.mix(g.math("MULTIPLY", g.map_range(streak, 0.55, 0.78), 0.6), col, stain)
    # Soot / water-damage blotches and horizontal formwork seams on the walls.
    col = g.mix(g.math("MULTIPLY", g.map_range(n_big, 0.52, 0.72), 0.5), col, (0.04, 0.035, 0.028))
    nz = g.node("ShaderNodeSeparateXYZ")
    g.link(geo.outputs["Normal"], nz.inputs[0])
    wall = g.math("SUBTRACT", 1.0, g.math("ABSOLUTE", nz.outputs["Z"]))
    seam = g.math("SUBTRACT", 1.0, g.map_range(g.math("ABSOLUTE", g.math("SINE", g.math("MULTIPLY", z, math.pi / 0.4))),
                                               0.0, 0.1))
    col = g.mix(g.math("MULTIPLY", g.math("MULTIPLY", seam, wall), 0.5), col, bake.MUD)
    col = g.mix(g.math("MULTIPLY", cavity, 0.7), col, bake.MUD)
    col = g.mix(g.math("MULTIPLY", edge, 0.35), col, tuple(min(1.0, v * 1.4) for v in color))
    if mud_height > 0:
        low = g.map_range(z, mud_height, 0.05)
        mud = g.map_range(g.math("ADD", low, g.math("MULTIPLY", g.math("SUBTRACT", n_mid, 0.5), 0.9)), 0.45, 0.8)
        col = g.mix(g.math("MULTIPLY", mud, 0.8), col, bake.MUD)
    g.link(col, bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = rough
    bump = g.node("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.3
    bump.inputs["Distance"].default_value = 0.01
    g.link(g.math("ADD", n_fine, g.math("MULTIPLY", n_mid, 0.4)), bump.inputs["Height"])
    g.link(bump.outputs["Normal"], bsdf.inputs["Normal"])
    return m


def corrugated(name, family, color, mud_height=0.3, pitch=0.09):
    """A weathered material with sheet-metal corrugation bumped in. The ridges run vertically on walls and
    down the slope on roofs (coordinate along the surface's horizontal direction)."""
    m = bake.weathered(name, family, color, mud_height=mud_height)
    g = bake.Graph(m)
    old = next(n for n in g.nt.nodes if n.type == "BUMP")
    obj = g.node("ShaderNodeTexCoord").outputs["Object"]
    sep = g.node("ShaderNodeSeparateXYZ")
    g.link(obj, sep.inputs[0])
    nrm = g.node("ShaderNodeSeparateXYZ")
    g.link(g.node("ShaderNodeNewGeometry").outputs["Normal"], nrm.inputs[0])
    ax = g.math("ABSOLUTE", nrm.outputs["X"])
    ayz = g.math("ADD", g.math("ABSOLUTE", nrm.outputs["Y"]), g.math("ABSOLUTE", nrm.outputs["Z"]))
    coord = g.math("ADD", g.math("MULTIPLY", sep.outputs["X"], ayz), g.math("MULTIPLY", sep.outputs["Y"], ax))
    wave = g.math("SINE", g.math("MULTIPLY", coord, 2 * math.pi / pitch))
    bump = g.node("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.8
    bump.inputs["Distance"].default_value = 0.012
    g.link(wave, bump.inputs["Height"])
    g.link(bump.outputs["Normal"], old.inputs["Normal"])
    return m


def materials():
    """Material set for one building (call after the scene reset). TeamMark is swapped per team at render."""
    w = bake.weathered
    M = {
        "concrete": concrete("Concrete", (0.15, 0.142, 0.122)),
        "concrete_dark": concrete("ConcreteDark", (0.095, 0.09, 0.078), mud_height=0.12),
        "sheet": corrugated("Sheet", "paint", (0.15, 0.16, 0.13)),
        "sheet_rust": corrugated("SheetRust", "paint", (0.12, 0.045, 0.02)),
        "roof": corrugated("Roof", "paint", (0.1, 0.095, 0.085), mud_height=-1.0),
        "steel": w("Steel", "paint", (0.075, 0.07, 0.062), mud_height=0.3),
        "steel_high": w("SteelHigh", "paint", (0.075, 0.07, 0.062), mud_height=-1.0),
        "metal": w("Metal", "metal", (0.045, 0.045, 0.042), mud_height=0.3),
        "metal_high": w("MetalHigh", "metal", (0.045, 0.045, 0.042), mud_height=-1.0),
        "rust": w("Rust", "paint", (0.11, 0.035, 0.012), mud_height=0.3),
        "olive": w("Olive", "paint", (0.16, 0.15, 0.09), mud_height=0.35),
        "tankpaint": w("TankPaint", "paint", (0.27, 0.265, 0.235), mud_height=0.35),
        "dark": w("InsigniaDark", "insignia", (0.006, 0.006, 0.006), mud_height=0.2),
        "rubber": w("Rubber", "rubber", (0.012, 0.012, 0.012), mud_height=0.3),
        "wood": w("Wood", "wood", (0.1, 0.055, 0.025), mud_height=0.2),
        "sandbag": w("Sandbag", "canvas", (0.2, 0.165, 0.095), mud_height=0.15),
        "rock": concrete("Rock", (0.075, 0.062, 0.05), mud_height=-1.0, rough=0.8),
        "gold": plain("Gold", (1.0, 0.5, 0.04), metallic=1.0, rough=0.3, emit=(1.0, 0.42, 0.02), strength=0.55),
        "glass": plain("Window", (0.02, 0.025, 0.025), rough=0.15, emit=(1.0, 0.7, 0.32), strength=0.9),
        "screen": plain("Screen", (0.02, 0.03, 0.02), rough=0.2, emit=(0.35, 1.0, 0.45), strength=1.2),
        "void": plain("Void", (0.004, 0.004, 0.004), rough=0.95),
        "lampoff": plain("LampOff", (0.03, 0.03, 0.028), rough=0.3),
        "soot": plain("Soot", (0.014, 0.012, 0.011), rough=0.95),
        "flame": plain("Flame", (1.0, 0.5, 0.1), rough=0.5, emit=(1.0, 0.42, 0.08), strength=14.0),
        "light": plain("Light", (1.0, 0.9, 0.7), rough=0.3, emit=(1.0, 0.86, 0.6), strength=6.0),
        "redlight": plain("RedLight", (1.0, 0.1, 0.05), rough=0.3, emit=(1.0, 0.12, 0.04), strength=8.0),
    }
    M["teams"] = {t: w("TeamMark" if t == "neutral" else f"TeamMark_{t}", "insignia", col, mud_height=0.2)
                  for t, col in TEAMS.items()}
    M["team"] = M["teams"]["neutral"]
    return M


def repaint(M, walls=None, roof=None, stone=None, frame=None, tanks=None):
    """Copy of M with one building's colour scheme, so buildings read apart by colour as well as by shape: walls
    (sheet walls), roof, stone (concrete), frame (bright steelwork), tanks (painted vessels). Keep these clear of
    the team colours, which must stay the only blues and reds on a building."""
    w = bake.weathered
    M = dict(M)
    if walls:
        M["sheet"] = M["sheet_rust"] = corrugated("SheetPaint", "paint", walls)
    if roof:
        M["roof"] = corrugated("RoofPaint", "paint", roof, mud_height=-1.0)
    if stone:
        M["concrete"] = concrete("ConcretePaint", stone)
    if frame:
        M["steel_high"] = w("SteelPaint", "paint", frame, mud_height=-1.0)
    if tanks:
        M["tankpaint"] = w("TankPaintBright", "paint", tanks, mud_height=0.35)
    return M


# --- Modelling helpers ---------------------------------------------------------------------------


def beam(name, p0, p1, w, mat, round_=False):
    """Square (or round) bar from p0 to p1."""
    p0, p1 = Vector(p0), Vector(p1)
    d = p1 - p0
    if round_:
        ob = c.cylinder(name, w / 2, d.length, (0, 0, 0), mat, segments=10, bevel=0.0)
    else:
        ob = c.box(name, (w, w, d.length), (0, 0, 0), mat, bevel=0.0)
    ob.rotation_mode = "QUATERNION"
    ob.rotation_quaternion = d.to_track_quat("Z", "Y")
    ob.location = (p0 + p1) / 2
    return ob


def lattice(prefix, base, top, z0, z1, levels, w, mat, center=(0.0, 0.0)):
    """Four-legged tapering lattice tower: corner legs, ring braces and X bracing on each face.
    `base` / `top` are (half_x, half_y) at z0 / z1."""
    cx, cy = center
    parts = []

    def corner(i, t):
        hx = base[0] + (top[0] - base[0]) * t
        hy = base[1] + (top[1] - base[1]) * t
        sx, sy = ((-1, -1), (1, -1), (1, 1), (-1, 1))[i]
        return Vector((cx + sx * hx, cy + sy * hy, z0 + (z1 - z0) * t))

    for i in range(4):
        parts.append(beam(f"{prefix}Leg{i}", corner(i, 0), corner(i, 1), w, mat))
    for k in range(levels + 1):
        t = k / levels
        for i in range(4):
            parts.append(beam(f"{prefix}Ring{k}{i}", corner(i, t), corner((i + 1) % 4, t), w * 0.7, mat))
        if k < levels:
            t1 = (k + 1) / levels
            for i in range(4):
                parts.append(beam(f"{prefix}X{k}{i}a", corner(i, t), corner((i + 1) % 4, t1), w * 0.5, mat))
                parts.append(beam(f"{prefix}X{k}{i}b", corner((i + 1) % 4, t), corner(i, t1), w * 0.5, mat))
    return parts


def dish(name, radius, depth, mat, rings=8, segs=36, thickness=0.03):
    """Parabolic dish, axis +Z, vertex at the origin."""
    bm = bmesh.new()
    centre = bm.verts.new((0, 0, 0))
    prev = None
    for i in range(1, rings + 1):
        r = radius * i / rings
        ring = [bm.verts.new((r * math.cos(2 * math.pi * j / segs), r * math.sin(2 * math.pi * j / segs),
                              depth * (r / radius) ** 2)) for j in range(segs)]
        for j in range(segs):
            k = (j + 1) % segs
            if prev is None:
                bm.faces.new((centre, ring[j], ring[k]))
            else:
                bm.faces.new((prev[j], ring[j], ring[k], prev[k]))
        prev = ring
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = c._link(name, bm, mat, 0.0)
    mod = ob.modifiers.new("Solid", "SOLIDIFY")
    mod.thickness = thickness
    for p in ob.data.polygons:
        p.use_smooth = True
    return ob


def ring(name, r_out, r_in, width, mat, axis="X", segs=32):
    """Flat ring (annulus) of the given width, centred on the origin, axis along X / Y / Z."""
    bm = bmesh.new()
    loops = []
    for r, x in ((r_out, -width / 2), (r_out, width / 2), (r_in, width / 2), (r_in, -width / 2)):
        loop = []
        for j in range(segs):
            a = 2 * math.pi * j / segs
            p = (x, r * math.cos(a), r * math.sin(a))
            loop.append(bm.verts.new({"X": p, "Y": (p[1], p[0], p[2]), "Z": (p[1], p[2], p[0])}[axis]))
        loops.append(loop)
    for k in range(4):
        la, lb = loops[k], loops[(k + 1) % 4]
        for j in range(segs):
            bm.faces.new((la[j], la[(j + 1) % segs], lb[(j + 1) % segs], lb[j]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return c._link(name, bm, mat, 0.0)


def rock(name, size, loc, mat, seed, subdiv=1):
    """Lumpy rock: a jittered icosphere."""
    rnd = random.Random(seed)
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=1.0)
    for v in bm.verts:
        v.co *= rnd.uniform(0.75, 1.15)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    ob = c._link(name, bm, mat, 0.0)
    ob.location = Vector(loc)
    ob.rotation_euler = (rnd.uniform(0, 6.3), rnd.uniform(0, 6.3), rnd.uniform(0, 6.3))
    return ob


def sandbags(prefix, p0, p1, rows, mat, seed=1):
    """Staggered sandbag wall from p0 to p1 (ground points)."""
    rnd = random.Random(seed)
    p0, p1 = Vector((*p0, 0)), Vector((*p1, 0))
    d = p1 - p0
    yaw = math.degrees(math.atan2(d.y, d.x))
    n = max(1, int(d.length / 0.3))
    parts = []
    for r in range(rows):
        cnt = n - (r % 2)
        for i in range(cnt):
            t = (i + 0.5 + 0.5 * (r % 2)) / n
            p = p0 + d * t
            parts.append(c.box(f"{prefix}{r}_{i}", (0.3, 0.17, 0.1), (p.x, p.y, 0.05 + r * 0.09), mat, bevel=0.035,
                               rot=(rnd.uniform(-4, 4), rnd.uniform(-4, 4), yaw + rnd.uniform(-8, 8))))
    return parts


def jersey(name, loc, yaw, mat, length=0.9):
    """Concrete jersey barrier, game scale (~0.4 m tall)."""
    ob = c.profile_x(name, [(-0.13, 0), (0.13, 0), (0.13, 0.05), (0.05, 0.14), (0.045, 0.38), (-0.045, 0.38),
                            (-0.05, 0.14), (-0.13, 0.05)], length, mat, bevel=0.012)
    ob.location = loc
    ob.rotation_euler = (0, 0, math.radians(yaw))
    return ob


def barrel(name, loc, mat, ring_mat, r=0.13, h=0.38, tilt=None):
    parts = [c.cylinder(name, r, h, (loc[0], loc[1], loc[2] + h / 2), mat, segments=16, rot=tilt)]
    for k, z in enumerate((0.3, 0.7)):
        parts.append(c.cylinder(f"{name}R{k}", r * 1.03, 0.02, (loc[0], loc[1], loc[2] + h * z), ring_mat,
                                segments=16, rot=tilt))
    return parts


def hazard(prefix, center, length, height, axis, M, n=None, thick=0.012):
    """Diagonal hazard stripes on a vertical panel facing +/-X (axis='X') or +/-Y (axis='Y')."""
    parts = []
    n = n or max(3, int(length / 0.18))
    step = length / n
    cx, cy, cz = center
    for i in range(n):
        o = -length / 2 + (i + 0.5) * step
        mat = M["team"] if i % 2 == 0 else M["dark"]
        if axis == "Y":
            parts.append(c.box(f"{prefix}{i}", (step, thick, height), (cx + o, cy, cz), mat, bevel=0.0))
        else:
            parts.append(c.box(f"{prefix}{i}", (thick, step, height), (cx, cy + o, cz), mat, bevel=0.0))
    return parts


def lamp(prefix, loc, M, facing=(0, -1, 0), lights=None):
    """Small caged wall / post lamp; records its position in `lights`."""
    x, y, z = loc
    parts = [c.box(f"{prefix}Housing", (0.12, 0.12, 0.08), (x, y, z + 0.06), M["team"], bevel=0.01),
             c.cylinder(f"{prefix}Bulb", 0.045, 0.06, (x + facing[0] * 0.02, y + facing[1] * 0.02, z), M["light"],
                        segments=12)]
    if lights is not None:
        lights.append([round(x, 3), round(y, 3), round(z, 3)])
    return parts


def build_object(parts, name, location=(0.0, 0.0, 0.0)):
    """Join parts into one mesh with its origin at world `location` (parts are modelled in world space
    around that point)."""
    ob = c.join(parts, name)
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    if location != (0.0, 0.0, 0.0):
        off = Vector(location)
        for v in ob.data.vertices:
            v.co -= off
        ob.location = off
    return ob


def pad(size, M, curb=True):
    """Concrete pad covering the footprint, with a kerb and expansion joints."""
    hx, hy = size
    parts = [c.box("Pad", (2 * hx, 2 * hy, 0.1), (0, 0, 0.05), M["concrete_dark"], bevel=0.02)]
    if curb:
        for s in (-1, 1):
            parts.append(c.box(f"CurbX{s}", (2 * hx, 0.12, 0.06), (0, s * (hy - 0.06), 0.13), M["concrete"], bevel=0.01))
            parts.append(c.box(f"CurbY{s}", (0.12, 2 * hy - 0.24, 0.06), (s * (hx - 0.06), 0, 0.13), M["concrete"],
                               bevel=0.01))
    for i in range(1, int(2 * hx)):
        parts.append(c.box(f"JointX{i}", (0.015, 2 * hy - 0.3, 0.004), (-hx + i, 0, 0.1), M["dark"], bevel=0.0))
    for i in range(1, int(2 * hy)):
        parts.append(c.box(f"JointY{i}", (2 * hx - 0.3, 0.015, 0.004), (0, -hy + i, 0.1), M["dark"], bevel=0.0))
    return parts


# --- Buildings ---------------------------------------------------------------------------------------


def industrial_glass(tint):
    return plain("Smoked glazing", tint, metallic=0.24, rough=0.22)


def operations_gallery(P, M):
    """Wrap the two visible tower faces in a glazed gallery and a maintenance deck."""
    panes = [industrial_glass(col) for col in ((0.042, 0.09, 0.104), (0.082, 0.135, 0.15))]
    for z, width, depth, mat in [(2.52, 2.26, 2.22, "steel_high"), (2.64, 1.97, 1.90, "team"),
                                 (3.22, 2.08, 2.04, "metal_high"), (3.32, 2.17, 2.12, "concrete")]:
        P.append(c.box("Gallery lip", (width, depth, 0.095), (-1.04, 1.11, z), M[mat], bevel=0.013))
    for east in (False, True):
        def piece(label, loc, dims, mat, tower=True, east=east):
            a, b, z = loc
            x, y = (b, a) if east else (a, -b)
            if tower:
                x, y = x - 1.04, y + 1.11
            P.append(c.box(label, (dims[1], dims[0], dims[2]) if east else dims, (x, y, z), mat, bevel=0.004))

        piece("Window recess", (0, 0.914, 2.93), (1.93, 0.085, 0.5), M["metal_high"])
        for i in range(7):
            x = (i - 3) * 0.31
            piece("Mullion", (x, 0.985, 2.93), (0.04, 0.075, 0.49), M["steel_high"])
            piece("Rail post", (x, 1.10, 2.68), (0.023, 0.023, 0.30), M["metal_high"])
            if i < 6:
                piece("Pane", (x + 0.155, 0.964, 2.93), (0.28, 0.036, 0.42), panes[(i // 2) % 2])
        piece("Handrail", (0, 1.1, 2.84), (2.21, 0.027, 0.031), M["steel_high"])
        for index in range(6):
            x = -1.76 + index * 0.70
            if not east and -1.4 < x < -0.2:
                continue
            piece("Expansion joint", (x, 2.424, 0.44), (0.023, 0.056, 0.56), M["concrete_dark"], False)
            piece("Drain cover", (x, 2.437, 0.49), (0.43, 0.038, 0.21), M["metal"], False)
            for j in range(3):
                piece("Grate", (x, 2.466, 0.42 + j * 0.067), (0.41, 0.035, 0.024), M["steel"], False)


def build_hq(M):
    """Command bunker: sloped concrete block, command tower at the back with a comms mast, and a raised UFO
    launch pad with a four-arm cradle on the front half of the roof."""
    lights = []
    P = pad((2.9, 2.9), M)
    # Bunker body: chamfered, battered concrete walls.
    body = [(-2.45, -2.1), (-2.1, -2.45), (2.1, -2.45), (2.45, -2.1), (2.45, 2.1), (2.1, 2.45), (-2.1, 2.45),
            (-2.45, 2.1)]
    P.append(c.poly_z("Bunker", body, 0.1, 1.55, M["concrete"], top_scale=0.9, bevel=0.03))
    P.append(c.poly_z("RoofSlab", [(x * 0.9, y * 0.9) for x, y in body], 1.65, 0.08, M["concrete_dark"], bevel=0.01))
    # Parapet around the roof edge.
    for s in (-1, 1):
        P.append(c.box(f"ParapetX{s}", (3.6, 0.1, 0.16), (0, s * 2.15, 1.8), M["concrete"], bevel=0.01))
        P.append(c.box(f"ParapetY{s}", (0.1, 3.6, 0.16), (s * 2.15, 0, 1.8), M["concrete"], bevel=0.01))
    # Front (south) entrance: recessed blast door, team hazard frame, sandbag horseshoe, lamp.
    P.append(c.box("DoorFrame", (0.7, 0.2, 0.95), (-0.9, -2.43, 0.57), M["concrete"], bevel=0.02))
    P.append(c.box("BlastDoor", (0.46, 0.06, 0.8), (-0.9, -2.53, 0.5), M["steel"], bevel=0.01))
    for i in range(3):
        P.append(c.box(f"DoorRib{i}", (0.42, 0.02, 0.03), (-0.9, -2.565, 0.25 + i * 0.25), M["metal"], bevel=0.0))
    P += hazard("DoorHaz", (-0.9, -2.535, 0.98), 0.7, 0.08, "Y", M, n=6)
    P += lamp("DoorLamp", (-0.9, -2.6, 1.1), M, lights=lights)
    P += sandbags("SbL", (-1.5, -2.55), (-1.5, -2.85), 3, M["sandbag"], seed=3)
    P += sandbags("SbR", (-0.3, -2.55), (-0.3, -2.85), 3, M["sandbag"], seed=4)
    # Firing slits / vision ports along the south and east faces.
    for i, x in enumerate((0.4, 1.3)):
        P.append(c.box(f"SlitS{i}", (0.5, 0.06, 0.1), (x, -2.36, 1.2), M["glass"], bevel=0.0))
    for i, y in enumerate((-1.2, -0.3, 0.6, 1.5)):
        P.append(c.box(f"SlitE{i}", (0.06, 0.5, 0.1), (2.36, y, 1.2), M["glass"], bevel=0.0))
    # Team band painted round the bunker.
    P.append(c.box("BandS", (3.2, 0.02, 0.14), (0.7, -2.34, 0.8), M["team"], bevel=0.0, rot=(-5, 0, 0)))
    P.append(c.box("BandE", (0.02, 3.6, 0.14), (2.34, 0.0, 0.8), M["team"], bevel=0.0, rot=(0, 5, 0)))
    # Ladder up the east wall, vents and pipes.
    for s in (-1, 1):
        P.append(beam(f"LadRail{s}", (2.5, -1.95 + s * 0.12, 0.1), (2.27, -1.95 + s * 0.12, 1.95), 0.03, M["metal"]))
    for i in range(7):
        t = (i + 0.5) / 7
        P.append(c.box(f"Rung{i}", (0.02, 0.24, 0.02), (2.5 - 0.23 * t, -1.95, 0.1 + 1.85 * t), M["metal"], bevel=0.0))
    P.append(c.cylinder("PipeS", 0.05, 4.2, (0.0, -2.48, 0.3), M["rust"], axis="X", segments=12))
    for i, x in enumerate((-1.6, 1.6)):
        P.append(c.box(f"PipeClamp{i}", (0.05, 0.12, 0.12), (x, -2.45, 0.3), M["metal"], bevel=0.0))
    # Command tower at the back (north-west) of the roof.
    tower = [(-2.0, 0.25), (-0.15, 0.25), (-0.15, 2.0), (-2.0, 2.0)]
    P.append(c.poly_z("Tower", tower, 1.7, 1.7, M["concrete"], top_scale=0.9, bevel=0.03))
    P.append(c.poly_z("TowerCap", [(-1.95, 0.35), (-0.25, 0.35), (-0.25, 1.9), (-1.95, 1.9)], 3.4, 0.12,
                      M["concrete_dark"], bevel=0.02))
    P.append(c.box("TowerWinS", (1.3, 0.06, 0.16), (-1.07, 0.34, 2.9), M["screen"], bevel=0.0))
    P.append(c.box("TowerWinE", (0.06, 1.2, 0.16), (-0.24, 1.12, 2.9), M["screen"], bevel=0.0))
    P.append(c.box("TowerVisorS", (1.45, 0.16, 0.03), (-1.07, 0.27, 3.02), M["steel"], bevel=0.0))
    P.append(c.box("TowerVisorE", (0.16, 1.35, 0.03), (-0.17, 1.12, 3.02), M["steel"], bevel=0.0))
    P.append(c.box("TowerTeam", (1.2, 0.02, 0.32), (-1.07, 0.37, 2.3), M["team"], bevel=0.0, rot=(-5, 0, 0)))
    P.append(c.box("TowerDoor", (0.4, 0.05, 0.75), (-0.5, 0.3, 2.05), M["steel"], bevel=0.008))
    # Comms: lattice mast with cross arms and a pennant, two whips and a small dish on the tower roof.
    P += lattice("Mast", (0.18, 0.18), (0.06, 0.06), 3.52, 5.7, 5, 0.035, M["steel_high"], center=(-1.45, 1.45))
    for k, z in enumerate((4.6, 5.3)):
        P.append(c.box(f"MastArm{k}", (0.9 - 0.25 * k, 0.03, 0.03), (-1.45, 1.45, z), M["metal_high"], bevel=0.0))
        for s in (-1, 1):
            P.append(c.box(f"MastArmEl{k}{s}", (0.02, 0.02, 0.25), (-1.45 + s * (0.45 - 0.125 * k), 1.45, z + 0.12),
                           M["metal_high"], bevel=0.0))
    P.append(c.box("MastTip", (0.02, 0.02, 0.5), (-1.45, 1.45, 5.95), M["metal_high"], bevel=0.0))
    P.append(c.cylinder("MastBeacon", 0.04, 0.06, (-1.45, 1.45, 5.72), M["redlight"], segments=10))
    lights.append([-1.45, 1.45, 5.72])
    P.append(c.box("Pennant", (0.004, 0.3, 0.16), (-1.45, 1.6, 5.55), M["team"], bevel=0.0))
    for i, (x, y, h) in enumerate(((-0.45, 1.8, 1.1), (-0.35, 0.6, 0.8))):
        P.append(beam(f"Whip{i}", (x, y, 3.52), (x, y, 3.52 + h), 0.018, M["metal_high"], round_=True))
        P.append(c.cylinder(f"WhipBase{i}", 0.05, 0.08, (x, y, 3.56), M["metal_high"], segments=10))
    sd = dish("SmallDish", 0.32, 0.1, M["steel_high"])
    sd.location = (-0.75, 1.35, 3.85)
    sd.rotation_euler = (math.radians(-55), 0, math.radians(-135))
    P.append(sd)
    P.append(beam("SmallDishPost", (-0.7, 1.3, 3.5), (-0.75, 1.35, 3.85), 0.05, M["metal_high"]))
    # Roof clutter: hatch, vent stacks, ammo crates, sandbagged corner, AC unit.
    P.append(c.box("RoofHatch", (0.4, 0.4, 0.08), (1.6, 1.4, 1.73), M["steel"], bevel=0.01))
    P.append(c.box("RoofHatchTeam", (0.3, 0.06, 0.005), (1.6, 1.4, 1.775), M["team"], bevel=0.0))
    for i, (x, y) in enumerate(((0.4, 1.7), (0.7, 1.75))):
        P.append(c.cylinder(f"RoofVent{i}", 0.07, 0.45, (x, y, 1.92), M["rust"], segments=12))
        P.append(c.cylinder(f"RoofVentCap{i}", 0.1, 0.04, (x, y, 2.16), M["metal"], segments=12))
    P.append(c.box("AmmoCrate1", (0.36, 0.24, 0.2), (1.75, 0.6, 1.79), M["olive"], bevel=0.012, rot=(0, 0, 8)))
    P.append(c.box("AmmoCrate2", (0.36, 0.24, 0.2), (1.7, 0.6, 1.99), M["olive"], bevel=0.012, rot=(0, 0, -4)))
    roof_bags = sandbags("RoofSb", (1.95, -0.1), (1.95, 0.8), 2, M["sandbag"], seed=12)
    for o in roof_bags:
        o.location.z += 1.69
    P += roof_bags
    P.append(c.box("ACUnit", (0.5, 0.35, 0.3), (-1.7, 0.0, 1.85), M["sheet"], bevel=0.02))
    P.append(c.cylinder("ACFan", 0.12, 0.02, (-1.7, 0.0, 2.0), M["dark"], segments=14))
    # UFO launch pad on the front half of the roof: raised octagon deck on posts, team ring, hazard
    # chevrons, cradle arms, edge lights.
    pc = (1.0, -0.95)
    oct_pts = [(pc[0] + 1.25 * math.cos(math.pi / 8 + i * math.pi / 4),
                pc[1] + 1.25 * math.sin(math.pi / 8 + i * math.pi / 4)) for i in range(8)]
    P.append(c.poly_z("PadDeck", oct_pts, 1.95, 0.12, M["steel"], bevel=0.015))
    for i, (x, y) in enumerate(oct_pts):
        P.append(c.box(f"PadPost{i}", (0.1, 0.1, 0.32), (pc[0] + (x - pc[0]) * 0.85, pc[1] + (y - pc[1]) * 0.85, 1.8),
                       M["metal"], bevel=0.0))
    P.append(c.cylinder("PadRing", 1.0, 0.012, (pc[0], pc[1], 2.075), M["team"], segments=48))
    P.append(c.cylinder("PadRingIn", 0.9, 0.014, (pc[0], pc[1], 2.077), M["steel"], segments=48))
    P.append(c.cylinder("PadCore", 0.42, 0.016, (pc[0], pc[1], 2.08), M["dark"], segments=32))
    P.append(c.cylinder("PadCoreRing", 0.28, 0.018, (pc[0], pc[1], 2.082), M["team"], segments=32))
    P.append(c.cylinder("PadCoreHub", 0.22, 0.02, (pc[0], pc[1], 2.084), M["metal"], segments=32))
    for i in range(4):
        a = math.pi / 4 + i * math.pi / 2
        ux, uy = math.cos(a), math.sin(a)
        # Launch cradle arm: a strut rising from the deck rim and a clamp jaw leaning inwards.
        b = (pc[0] + ux * 1.08, pc[1] + uy * 1.08, 2.07)
        t = (pc[0] + ux * 0.9, pc[1] + uy * 0.9, 2.5)
        P.append(beam(f"CradleArm{i}", b, t, 0.08, M["steel"]))
        P.append(beam(f"CradleJaw{i}", t, (pc[0] + ux * 0.7, pc[1] + uy * 0.7, 2.42), 0.07, M["metal"]))
        P.append(c.box(f"CradleBase{i}", (0.2, 0.2, 0.1), (b[0], b[1], 2.1), M["team"], bevel=0.01,
                       rot=(0, 0, math.degrees(a))))
        P.append(c.box(f"Piston{i}", (0.04, 0.04, 0.3), (pc[0] + ux * 1.0, pc[1] + uy * 1.0, 2.2), M["metal"],
                       bevel=0.0))
    for i in range(8):
        a = i * math.pi / 4
        x, y = pc[0] + 1.12 * math.cos(a), pc[1] + 1.12 * math.sin(a)
        P.append(c.cylinder(f"PadLight{i}", 0.04, 0.04, (x, y, 2.09), M["light"], segments=10))
        if i % 2 == 0:
            lights.append([round(x, 3), round(y, 3), 2.09])
    # Chevrons on the deck between the arms.
    for i in range(4):
        a = i * math.pi / 2
        for k in range(2):
            r = 0.55 + k * 0.14
            P.append(c.box(f"Chev{i}{k}", (0.07, 0.24, 0.006), (pc[0] + r * math.cos(a), pc[1] + r * math.sin(a), 2.075),
                           M["team"] if k == 0 else M["dark"], bevel=0.0, rot=(0, 0, math.degrees(a))))
    # Steps up from the roof to the pad.
    for i in range(3):
        P.append(c.box(f"PadStep{i}", (0.18, 0.4, 0.04), (-0.35 + i * 0.13, -0.95, 1.79 + i * 0.09), M["metal"],
                       bevel=0.0))
    # Floodlight pole at the south-east corner and barriers.
    P.append(beam("FloodPole", (2.6, -2.6, 0.1), (2.6, -2.6, 2.4), 0.06, M["steel"]))
    P.append(c.box("FloodHead", (0.22, 0.1, 0.14), (2.55, -2.55, 2.4), M["team"], bevel=0.01, rot=(0, 0, 45)))
    P.append(c.box("FloodLens", (0.18, 0.02, 0.1), (2.5, -2.5, 2.38), M["light"], bevel=0.0, rot=(-20, 0, 45)))
    lights.append([2.5, -2.5, 2.38])
    P.append(jersey("JerseyA", (2.6, 1.6, 0.1), 90, M["concrete"]))
    P.append(jersey("JerseyB", (2.6, 0.6, 0.1), 90, M["concrete"]))
    P.append(jersey("JerseyC", (1.8, -2.65, 0.1), 0, M["concrete"]))
    P += barrel("BarrelA", (-2.6, -2.5, 0.1), M["rust"], M["metal"])
    P += barrel("BarrelB", (-2.6, -2.15, 0.1), M["olive"], M["metal"])
    operations_gallery(P, M)
    return dict(objects=[build_object(P, "HQ")], frames=1, fps=0, anim=None, footprint=[3, 3], height_m=3.6,
                smoke=[], lights=lights)


def build_factory(M):
    """Tank factory: saw-tooth-roofed assembly hall, roll-up tank door with a ramp on the east side, boiler house
    with two smokestacks on the west side, parts yard along the south."""
    lights = []
    smoke = []
    P = pad((2.9, 2.9), M)
    x0, x1, y0, y1 = -2.0, 1.95, -1.85, 1.85
    hx, hy = (x1 - x0) / 2, (y1 - y0) / 2
    cx = (x0 + x1) / 2
    # Concrete plinth and corrugated walls.
    P.append(c.box("Plinth", (x1 - x0 + 0.1, y1 - y0 + 0.1, 0.35), (cx, 0, 0.27), M["concrete"], bevel=0.02))
    wall_h = 1.95
    P.append(c.box("WallS", (x1 - x0, 0.08, wall_h - 0.45), (cx, y0, 0.45 + (wall_h - 0.45) / 2), M["sheet"], bevel=0.0))
    P.append(c.box("WallN", (x1 - x0, 0.08, wall_h - 0.45), (cx, y1, 0.45 + (wall_h - 0.45) / 2), M["sheet"], bevel=0.0))
    # Saw-tooth roof: three teeth rising to the north, glazed north faces; gable walls follow the profile.
    teeth, top = 3, 2.8
    tw = (y1 - y0) / teeth
    outline = [(y0, 0.45), (y1, 0.45), (y1, top)]
    for k in range(teeth - 1, 0, -1):
        outline += [(y0 + k * tw, wall_h), (y0 + k * tw, top)]
    outline.append((y0, wall_h))
    for s, x in (("W", x0), ("E", x1)):
        P.append(c.profile_x(f"Gable{s}", outline, 0.08, M["sheet_rust"] if s == "W" else M["sheet"], x=x, bevel=0.0))
    slope = math.atan2(top - wall_h, tw)
    L = math.hypot(tw, top - wall_h)
    for k in range(teeth):
        ya = y0 + k * tw
        P.append(c.box(f"RoofSlope{k}", (x1 - x0 + 0.2, L + 0.06, 0.05), (cx, ya + tw / 2, (wall_h + top) / 2 + 0.03),
                       M["roof"], bevel=0.0, rot=(math.degrees(slope), 0, 0)))
        P.append(c.box(f"Glazing{k}", (x1 - x0 - 0.1, 0.03, top - wall_h - 0.1), (cx, ya + tw - 0.03, (wall_h + top) / 2),
                       M["glass"], bevel=0.0))
        P.append(c.box(f"RidgeCap{k}", (x1 - x0 + 0.24, 0.1, 0.06), (cx, ya + tw - 0.02, top + 0.03), M["steel_high"],
                       bevel=0.005))
        # Roof team stripe on the middle slope.
        if k == 1:
            P.append(c.box("RoofTeam", (0.5, L * 0.8, 0.012), (x1 - 0.55, ya + tw / 2, (wall_h + top) / 2 + 0.06),
                           M["team"], bevel=0.0, rot=(math.degrees(slope), 0, 0)))
    # Structural columns at the wall corners and along the south wall.
    for x in (x0, x0 + 1.3, x0 + 2.6, x1):
        P.append(c.box(f"ColS{x:.1f}", (0.1, 0.1, wall_h), (x, y0 - 0.04, wall_h / 2 + 0.1), M["steel"], bevel=0.005))
    for y in (y1,):
        for x in (x0, x1):
            P.append(c.box(f"ColN{x:.1f}", (0.1, 0.1, top), (x, y + 0.04, top / 2 + 0.05), M["steel"], bevel=0.005))
    # South wall: lit window strip, team band, person door with lamp, downpipes.
    for i in range(5):
        P.append(c.box(f"WinS{i}", (0.42, 0.04, 0.22), (x0 + 0.5 + i * 0.72, y0 - 0.04, 1.6), M["glass"], bevel=0.0))
    P.append(c.box("TeamBandS", (x1 - x0, 0.02, 0.14), (cx, y0 - 0.05, 1.3), M["team"], bevel=0.0))
    P.append(c.box("TeamBandE", (0.02, y1 - y0, 0.14), (x1 + 0.05, 0, 1.75), M["team"], bevel=0.0))
    P.append(c.box("SideDoor", (0.42, 0.05, 0.8), (x0 + 0.65, y0 - 0.06, 0.85), M["steel"], bevel=0.008))
    P += lamp("SideLamp", (x0 + 0.65, y0 - 0.12, 1.4), M, lights=lights)
    for x in (x0 + 2.0, x1 - 0.15):
        P.append(c.cylinder(f"Downpipe{x:.1f}", 0.035, 1.9, (x, y0 - 0.1, 1.0), M["rust"], segments=10))
    # East side: big roll-up tank door, partly raised over a dark bay, hazard-striped frame, ramp and lamps.
    dw, dh = 1.7, 1.45
    P.append(c.box("DoorBay", (0.1, dw, dh), (x1 + 0.02, 0, 0.1 + dh / 2), M["void"], bevel=0.0))
    P.append(c.box("RollDoor", (0.05, dw, dh * 0.62), (x1 + 0.08, 0, 0.1 + dh - dh * 0.31), M["sheet_rust"], bevel=0.0))
    P.append(c.box("RollDoorBar", (0.07, dw, 0.06), (x1 + 0.09, 0, 0.1 + dh - dh * 0.62), M["metal"], bevel=0.0))
    P.append(c.box("DoorDrum", (0.2, dw + 0.2, 0.2), (x1 + 0.12, 0, 0.1 + dh + 0.12), M["steel"], bevel=0.02))
    for s in (-1, 1):
        # Hazard-striped door jambs.
        P += [c.box(f"DoorJamb{s}{i}", (0.14, 0.16, dh / 7), (x1 + 0.12, s * (dw / 2 + 0.09), 0.1 + (i + 0.5) * dh / 7),
                    M["team"] if i % 2 == 0 else M["dark"], bevel=0.0) for i in range(7)]
    P.append(c.box("DoorHeader", (0.16, dw + 0.34, 0.12), (x1 + 0.12, 0, 0.1 + dh + 0.28), M["steel"], bevel=0.01))
    P += lamp("DoorLampL", (x1 + 0.2, -0.6, 0.1 + dh + 0.42), M, facing=(1, 0, 0), lights=lights)
    P += lamp("DoorLampR", (x1 + 0.2, 0.6, 0.1 + dh + 0.42), M, facing=(1, 0, 0), lights=lights)
    P.append(c.profile_x("Ramp", [(-0.95, 0.1), (0.95, 0.1), (0.95, 0.16), (-0.95, 0.16)], 0.8, M["concrete"],
                         x=x1 + 0.5, bevel=0.01))
    for i in range(6):
        P.append(c.box(f"RampGroove{i}", (0.02, 1.7, 0.01), (x1 + 0.2 + i * 0.12, 0, 0.165), M["dark"], bevel=0.0))
    for s in (-1, 1):
        P.append(c.box(f"Bollard{s}", (0.1, 0.1, 0.4), (x1 + 0.85, s * 1.05, 0.3), M["team"], bevel=0.02))
    # Boiler house on the west, two smokestacks and pipework into the hall.
    P.append(c.box("Boiler", (0.75, 2.1, 1.35), (-2.45, 0.6, 0.78), M["concrete"], bevel=0.03))
    P.append(c.box("BoilerRoof", (0.85, 2.2, 0.06), (-2.45, 0.6, 1.48), M["roof"], bevel=0.0))
    P.append(c.box("BoilerDoor", (0.05, 0.42, 0.8), (-2.08, -0.15, 0.5), M["rust"], bevel=0.008))
    for i, (y, h) in enumerate(((1.25, 4.6), (0.25, 4.15))):
        x = -2.55
        P.append(c.cylinder(f"Stack{i}", 0.2, h - 1.4, (x, y, 1.4 + (h - 1.4) / 2), M["sheet_rust"], segments=20,
                            radius_top=0.16))
        P.append(c.cylinder(f"StackBase{i}", 0.3, 0.3, (x, y, 1.55), M["concrete"], segments=20))
        for k, z in enumerate((2.4, 3.3)):
            if z < h - 0.3:
                P.append(c.cylinder(f"StackBand{i}{k}", 0.205 - 0.04 * (z - 1.4) / (h - 1.4) + 0.01, 0.07, (x, y, z),
                                    M["team"] if k == 0 else M["metal_high"], segments=20))
        P.append(c.cylinder(f"StackLip{i}", 0.2, 0.08, (x, y, h - 0.02), M["metal_high"], segments=20))
        P.append(c.cylinder(f"StackHole{i}", 0.14, 0.02, (x, y, h + 0.025), M["void"], segments=20))
        # Ladder and a guy-wire bracket on each stack.
        P.append(c.box(f"StackLadder{i}", (0.03, 0.12, h - 1.6), (x + 0.2, y, 1.5 + (h - 1.6) / 2), M["metal_high"],
                       bevel=0.0))
        smoke.append([x, y, round(h + 0.04, 3)])
    P.append(c.cylinder("PipeA", 0.07, 1.0, (-1.55, 1.3, 1.7), M["rust"], axis="X", segments=12))
    P.append(c.cylinder("PipeB", 0.05, 1.0, (-1.55, 0.2, 1.2), M["metal"], axis="X", segments=12))
    P.append(c.box("PipeFlange", (0.04, 0.18, 0.18), (-2.05, 1.3, 1.7), M["metal"], bevel=0.0))
    # Overhead gantry crane rail along the north side (back), parts yard in front (south).
    for x in (-1.2, 0.4):
        P.append(c.box(f"GantryLeg{x}", (0.08, 0.08, 1.2), (x, y1 + 0.45, 0.7), M["steel"], bevel=0.0))
    P.append(c.box("GantryBeam", (2.0, 0.1, 0.12), (-0.4, y1 + 0.45, 1.35), M["team"], bevel=0.005))
    for i in range(3):
        P.append(c.cylinder(f"RoadWheel{i}", 0.17, 0.08, (0.7, -2.45, 0.15 + i * 0.085), M["rubber"], segments=18))
    P.append(c.cylinder("RoadWheelHub", 0.07, 0.3, (0.7, -2.45, 0.25), M["metal"], segments=10))
    for i, (x, y) in enumerate(((-0.6, -2.4), (-0.3, -2.55))):
        P += barrel(f"Drum{i}", (x, y, 0.1), M["rust"] if i else M["olive"], M["metal"])
    P.append(c.box("Crate1", (0.4, 0.4, 0.32), (1.5, -2.4, 0.26), M["wood"], bevel=0.015))
    P.append(c.box("Crate2", (0.32, 0.32, 0.26), (1.45, -2.38, 0.55), M["wood"], bevel=0.015, rot=(0, 0, 12)))
    P.append(c.box("ArmourPlates", (0.7, 0.4, 0.12), (-1.6, -2.45, 0.16), M["steel"], bevel=0.01, rot=(0, 0, 6)))
    P.append(c.box("ArmourPlates2", (0.6, 0.36, 0.08), (-1.6, -2.45, 0.26), M["olive"], bevel=0.01, rot=(0, 0, -8)))
    P.append(jersey("JerseyN", (2.3, 2.5, 0.1), 0, M["concrete"]))
    P.append(jersey("JerseyS", (2.3, -2.5, 0.1), 0, M["concrete"]))
    P += lamp("YardLamp", (2.6, -1.4, 1.5), M, facing=(1, 0, 0), lights=lights)
    P.append(beam("YardPole", (2.6, -1.4, 0.1), (2.6, -1.4, 1.45), 0.05, M["steel"]))
    return dict(objects=[build_object(P, "Factory")], frames=1, fps=0, anim=None, footprint=[3, 3], height_m=2.8,
                smoke=smoke, lights=lights)


def build_mine(M):
    """Gold mine: lattice headframe over a timbered shaft collar, winch house behind it, an inclined conveyor
    running across the view to a heap of gold ore. Ochre steelwork. Animated: sheave wheel and ore riding the belt."""
    lights = []
    M = repaint(M, frame=(0.5, 0.27, 0.03))
    P = pad((1.9, 1.9), M)
    sx, sy = -0.6, -0.35  # shaft centre
    # Shaft collar: concrete block, timber cribbing, dark shaft opening.
    P.append(c.box("Collar", (1.2, 1.2, 0.28), (sx, sy, 0.24), M["concrete"], bevel=0.03))
    P.append(c.box("ShaftHole", (0.7, 0.7, 0.02), (sx, sy, 0.385), M["void"], bevel=0.0))
    for i, (dx, dy) in enumerate(((0, -0.42), (0.42, 0), (0, 0.42), (-0.42, 0))):
        P.append(c.box(f"Crib{i}", (0.84, 0.1, 0.08), (sx + dx, sy + dy, 0.42), M["wood"], bevel=0.008,
                       rot=(0, 0, i * 90)))
    # Mine cage (lift) hanging in the headframe.
    P.append(c.box("Cage", (0.45, 0.45, 0.6), (sx, sy, 0.95), M["steel_high"], bevel=0.01))
    P.append(c.box("CageMesh", (0.46, 0.46, 0.4), (sx, sy, 0.95), M["void"], bevel=0.0))
    P.append(c.box("CageTop", (0.5, 0.5, 0.05), (sx, sy, 1.27), M["team"], bevel=0.005))
    # Headframe: tapering lattice tower, sheave deck on top, back-leg struts toward the winch house (north).
    P += lattice("Head", (0.5, 0.5), (0.3, 0.3), 0.38, 2.95, 4, 0.07, M["steel_high"], center=(sx, sy))
    P.append(c.box("SheaveDeck", (0.8, 0.8, 0.06), (sx, sy, 2.98), M["steel_high"], bevel=0.005))
    for s in (-1, 1):
        P.append(beam(f"BackLeg{s}", (sx + s * 0.3, sy + 0.3, 2.95), (sx + s * 0.45, sy + 1.2, 0.12), 0.08,
                      M["steel_high"]))
        P.append(c.box(f"SheaveBearing{s}", (0.08, 0.16, 0.16), (sx + s * 0.13, sy, 3.06), M["metal_high"],
                       bevel=0.005))
        P.append(c.box(f"DeckRail{s}", (0.8, 0.03, 0.03), (sx, sy + s * 0.4, 3.22), M["team"], bevel=0.0))
        P.append(c.box(f"DeckRailX{s}", (0.03, 0.8, 0.03), (sx + s * 0.4, sy, 3.22), M["team"], bevel=0.0))
        for t in (-1, 1):
            P.append(c.box(f"DeckPost{s}{t}", (0.03, 0.03, 0.24), (sx + s * 0.4, sy + t * 0.4, 3.1), M["metal_high"],
                           bevel=0.0))
    P.append(beam("BackBrace", (sx - 0.45, sy + 1.2, 0.12), (sx + 0.45, sy + 1.2, 0.12), 0.08, M["steel_high"]))
    P.append(beam("FlagPole", (sx + 0.4, sy - 0.4, 3.0), (sx + 0.4, sy - 0.4, 3.8), 0.025, M["metal_high"]))
    P.append(c.box("Flag", (0.006, 0.36, 0.22), (sx + 0.53, sy - 0.53, 3.66), M["team"], bevel=0.0, rot=(0, 0, 45)))
    P += lamp("HeadLamp", (sx + 0.3, sy - 0.32, 2.82), M, lights=lights)
    # Winch house behind (north of) the headframe; the hoist rope runs from its roof up to the sheave.
    wx, wy = -0.9, 1.35
    P.append(c.box("WinchHouse", (1.4, 0.8, 1.0), (wx, wy, 0.6), M["sheet_rust"], bevel=0.0))
    roof = c.profile_x("WinchRoof", [(-0.48, 1.08), (0.48, 1.08), (0.48, 1.14), (0.0, 1.34), (-0.48, 1.14)], 1.55,
                       M["roof"], x=wx, bevel=0.0)
    roof.location.y = wy
    P.append(roof)
    P.append(c.box("WinchTeam", (1.4, 0.02, 0.12), (wx, wy - 0.41, 0.85), M["team"], bevel=0.0))
    P.append(c.box("WinchDoor", (0.36, 0.03, 0.7), (wx + 0.4, wy - 0.41, 0.45), M["steel"], bevel=0.005))
    P.append(c.box("WinchWindow", (0.3, 0.03, 0.18), (wx - 0.3, wy - 0.41, 0.7), M["glass"], bevel=0.0))
    P.append(c.cylinder("WinchVent", 0.06, 0.3, (wx - 0.4, wy + 0.1, 1.35), M["rust"], segments=10))
    P.append(beam("HoistRope", (sx, sy + 0.38, 3.1), (sx - 0.1, wy - 0.3, 1.1), 0.022, M["metal_high"]))
    P.append(beam("CageRope", (sx, sy - 0.38, 3.0), (sx, sy, 1.3), 0.022, M["metal_high"]))
    # Conveyor from the collar up to the ore pile at the east corner (runs across the view).
    a = Vector((sx + 0.6, sy + 0.4, 0.45))
    b = Vector((0.95, 0.95, 1.3))
    d = b - a
    side = Vector((-d.y, d.x, 0)).normalized()
    for s in (-1, 1):
        P.append(beam(f"ConvRail{s}", a + side * 0.17 * s, b + side * 0.17 * s, 0.07,
                      M["team"] if s < 0 else M["steel_high"]))
    P.append(beam("Belt", a, b, 0.3, M["rubber"]))
    for k, t in enumerate((0.15, 0.45, 0.75)):
        p = a + d * t
        for s in (-1, 1):
            q = p + side * 0.17 * s
            P.append(beam(f"ConvLeg{k}{s}", (q.x, q.y, 0.1), (q.x, q.y, q.z - 0.05), 0.05, M["steel"]))
        P.append(beam(f"ConvTie{k}", p + side * 0.17 - Vector((0, 0, 0.1)), p - side * 0.17 - Vector((0, 0, 0.1)), 0.04,
                      M["steel"]))
    P.append(c.box("ConvHead", (0.4, 0.4, 0.3), (b.x, b.y, b.z - 0.02), M["steel_high"], bevel=0.01, rot=(0, 0, 45)))
    P.append(c.box("Chute", (0.3, 0.3, 0.3), (b.x + 0.12, b.y + 0.12, b.z - 0.3), M["rust"], bevel=0.01,
                   rot=(25, -25, 45)))
    P.append(c.box("ConvMotor", (0.22, 0.18, 0.18), (b.x + 0.22, b.y - 0.22, b.z - 0.05), M["olive"], bevel=0.01,
                   rot=(0, 0, 45)))
    # Ore pile under the conveyor head, rocks and gold nuggets.
    px_, py_ = 1.2, 1.15
    P.append(c.cylinder("PileCore", 0.68, 0.7, (px_, py_, 0.42), M["rock"], segments=20, radius_top=0.1, bevel=0.0))
    rnd = random.Random(5)
    for i in range(46):
        ang = rnd.uniform(0, 2 * math.pi)
        r = rnd.uniform(0.05, 0.72)
        h = 0.1 + 0.68 * max(0.0, 1 - r / 0.74)
        s = rnd.uniform(0.07, 0.14)
        P.append(rock(f"Ore{i}", (s, s * 0.9, s * 0.7), (px_ + r * math.cos(ang), py_ + r * math.sin(ang), h), M["rock"],
                      seed=i))
    for i in range(44):
        ang = rnd.uniform(-2.4, 0.9)  # on the side facing the camera
        r = rnd.uniform(0.05, 0.68)
        h = 0.13 + 0.68 * max(0.0, 1 - r / 0.74)
        s = rnd.uniform(0.08, 0.14)
        P.append(rock(f"Nugget{i}", (s, s, s * 0.8), (px_ + r * math.cos(ang), py_ + r * math.sin(ang), h), M["gold"],
                      seed=100 + i))
    # Ore cart on a rail spur along the front, timber stack, barrels, lamp post.
    ry = -1.5
    for s in (-1, 1):
        P.append(c.box(f"Rail{s}", (1.5, 0.03, 0.03), (-0.85, ry + s * 0.16, 0.12), M["metal"], bevel=0.0))
    for i in range(7):
        P.append(c.box(f"Sleeper{i}", (0.07, 0.48, 0.03), (-1.55 + i * 0.23, ry, 0.105), M["wood"], bevel=0.0))
    cart = c.poly_z("Cart", [(-0.26, -0.18), (0.26, -0.18), (0.26, 0.18), (-0.26, 0.18)], 0.2, 0.3, M["rust"],
                    top_scale=1.2, bevel=0.01)
    cart.location = (-0.7, ry, 0)
    P.append(cart)
    for i in range(6):
        P.append(rock(f"CartOre{i}", (0.09, 0.08, 0.06), (-0.7 + (i % 3 - 1) * 0.15, ry + (i // 3 - 0.5) * 0.15, 0.52),
                      M["rock"], seed=200 + i))
    P.append(rock("CartGold", (0.055, 0.055, 0.045), (-0.65, ry - 0.05, 0.58), M["gold"], seed=300))
    for s in (-1, 1):
        for t in (-1, 1):
            P.append(c.cylinder(f"CartWheel{s}{t}", 0.07, 0.04, (-0.7 + 0.17 * s, ry + 0.19 * t, 0.17), M["metal"],
                                axis="Y", segments=12))
    for i in range(3):
        P.append(c.box(f"Timber{i}", (0.8, 0.1, 0.1), (0.75, -1.45 + (i % 2) * 0.12, 0.15 + i * 0.1), M["wood"],
                       bevel=0.008, rot=(0, 0, 5 * i)))
    P += barrel("MineBarrel", (1.5, -1.0, 0.1), M["rust"], M["metal"])
    P += barrel("MineBarrel2", (1.5, -0.65, 0.1), M["olive"], M["metal"])
    P += sandbags("MineSb", (-1.75, -1.1), (-1.75, -0.2), 2, M["sandbag"], seed=8)
    P.append(beam("LampPost", (0.55, -0.4, 0.1), (0.55, -0.4, 1.6), 0.045, M["steel"]))
    P += lamp("PostLamp", (0.55, -0.4, 1.62), M, lights=lights)
    body = build_object(P, "Mine")

    # Animated: sheave wheel (8 spokes, turns one spoke spacing per loop) and ore lumps riding the belt.
    W = [ring("SheaveRim", 0.42, 0.35, 0.07, M["metal_high"], axis="X")]
    W.append(ring("SheaveGroove", 0.44, 0.4, 0.03, M["team"], axis="X"))
    W.append(c.cylinder("SheaveHub", 0.08, 0.12, (0, 0, 0), M["metal_high"], axis="X", segments=12))
    for k in range(8):
        ang = k * math.pi / 4
        W.append(c.box(f"Spoke{k}", (0.035, 0.035, 0.36), (0, math.sin(ang) * 0.2, math.cos(ang) * 0.2),
                       M["metal_high"], bevel=0.0, rot=(-math.degrees(ang), 0, 0)))
    wheel = build_object(W, "Sheave")
    wheel.location = (sx, sy, 3.12)
    wheel.rotation_mode = "XYZ"

    n_lumps = 6
    lumps = [build_object([rock(f"BeltOre{i}", (0.08, 0.07, 0.055), (0, 0, 0), M["rock"], seed=400 + i)], f"BeltOre{i}")
             for i in range(n_lumps)]
    lumps.append(build_object([rock("BeltGold", (0.055, 0.055, 0.045), (0, 0, 0), M["gold"], seed=500)], "BeltGold"))
    frames = 8

    def anim(f):
        wheel.rotation_euler = (f * (math.pi / 4) / frames, 0, 0)
        for i, lump in enumerate(lumps):
            slot = i + 0.5 if i == n_lumps else i  # the gold lump rides between two rocks
            t = ((slot + f / frames) / n_lumps) % 1.0
            lump.location = a + d * (0.04 + 0.9 * t) + Vector((0, 0, 0.2))

    return dict(objects=[body, wheel] + lumps, frames=frames, fps=8, anim=anim, footprint=[2, 2], height_m=2.8,
                smoke=[], lights=lights)


def build_radar(M):
    """Radar station: control hut at the front with screens and an aerial, a white lattice mast at the back carrying
    a turntable and a huge white parabolic dish on a yoke. Animated: the dish head turns a full circle."""
    lights = []
    white = paint_white(M)
    M = repaint(M, frame=(0.5, 0.5, 0.46))
    M["metal_high"] = white
    P = pad((1.9, 1.9), M)
    # Control hut (south-east, low, in front).
    hx_, hy_ = 0.55, -0.75
    P.append(c.box("HutBase", (1.9, 1.35, 0.15), (hx_, hy_, 0.17), M["concrete"], bevel=0.02))
    P.append(c.box("Hut", (1.75, 1.2, 1.0), (hx_, hy_, 0.75), M["sheet"], bevel=0.0))
    roof = c.profile_x("HutRoof", [(-0.7, 1.24), (0.7, 1.24), (0.7, 1.3), (-0.7, 1.4)], 1.9, M["roof"], x=hx_, bevel=0.0)
    roof.location.y = hy_
    P.append(roof)
    P.append(c.box("HutTeam", (1.75, 0.02, 0.12), (hx_, hy_ - 0.61, 1.12), M["team"], bevel=0.0))
    P.append(c.box("HutTeamE", (0.02, 1.2, 0.12), (hx_ + 0.885, hy_, 1.12), M["team"], bevel=0.0))
    P.append(c.box("HutWindowS", (0.7, 0.03, 0.26), (hx_ - 0.3, hy_ - 0.61, 0.8), M["screen"], bevel=0.0))
    P.append(c.box("HutWindowE", (0.03, 0.5, 0.26), (hx_ + 0.885, hy_ + 0.2, 0.8), M["glass"], bevel=0.0))
    P.append(c.box("HutDoor", (0.4, 0.04, 0.78), (hx_ + 0.45, hy_ - 0.62, 0.64), M["steel"], bevel=0.006))
    P += lamp("HutLamp", (hx_ + 0.45, hy_ - 0.68, 1.12), M, lights=lights)
    P.append(c.box("Step", (0.5, 0.2, 0.1), (hx_ + 0.45, hy_ - 0.75, 0.15), M["concrete"], bevel=0.01))
    P.append(c.box("ACBox", (0.3, 0.3, 0.3), (hx_ + 1.05, hy_ - 0.2, 0.55), M["steel"], bevel=0.015))
    P.append(c.cylinder("ACFan", 0.1, 0.02, (hx_ + 1.205, hy_ - 0.2, 0.55), M["dark"], axis="X", segments=14))
    P.append(beam("Whip", (hx_ - 0.6, hy_ + 0.3, 1.38), (hx_ - 0.6, hy_ + 0.3, 2.4), 0.018, M["metal_high"], round_=True))
    # Generator and fuel drums on the east side, sandbags to the west.
    P.append(c.box("Generator", (0.55, 0.4, 0.4), (1.45, 0.75, 0.3), M["olive"], bevel=0.02))
    P.append(c.cylinder("GenExhaust", 0.03, 0.3, (1.6, 0.85, 0.65), M["rust"], segments=10))
    P += barrel("Fuel1", (1.55, 1.4, 0.1), M["rust"], M["metal"])
    P += barrel("Fuel2", (1.25, 1.5, 0.1), M["olive"], M["metal"])
    P += sandbags("RadarSbW", (-1.75, -0.2), (-1.75, -1.6), 2, M["sandbag"], seed=9)
    P += sandbags("RadarSbS", (-1.6, -1.75), (-0.5, -1.75), 2, M["sandbag"], seed=10)
    # Mast at the back (north-west) on a concrete footing, cable tray from the hut.
    mx, my = -0.7, 0.7
    P.append(c.box("MastFooting", (1.0, 1.0, 0.25), (mx, my, 0.2), M["concrete"], bevel=0.03))
    P += lattice("Mast", (0.38, 0.38), (0.2, 0.2), 0.32, 2.3, 4, 0.06, M["steel_high"], center=(mx, my))
    P.append(c.box("MastTop", (0.5, 0.5, 0.08), (mx, my, 2.34), M["steel_high"], bevel=0.008))
    P.append(c.box("MastTeam", (0.03, 0.42, 0.1), (mx + 0.31, my, 1.4), M["team"], bevel=0.0))
    P.append(c.box("CableTray", (0.12, 1.1, 0.06), (0.0, -0.05, 0.6), M["steel"], bevel=0.0, rot=(0, 0, 45)))
    P.append(beam("CableTrayLeg", (0.0, -0.05, 0.1), (0.0, -0.05, 0.57), 0.05, M["steel"]))
    P.append(beam("MastLadder", (mx + 0.36, my - 0.36, 0.3), (mx + 0.2, my - 0.2, 2.3), 0.04, M["metal_high"]))
    body = build_object(P, "Radar")

    # Rotating head (local coords around the mast top): turntable, yoke, tilted dish, feed and counterweight.
    H = []
    H.append(c.cylinder("Turntable", 0.3, 0.14, (0, 0, 0.07), M["steel_high"], segments=28))
    H.append(c.cylinder("TurntableRing", 0.31, 0.03, (0, 0, 0.13), M["team"], segments=28))
    H.append(c.box("Yoke", (0.9, 0.18, 0.12), (0, 0, 0.2), M["steel_high"], bevel=0.01))
    for s in (-1, 1):
        H.append(c.box(f"YokeArm{s}", (0.08, 0.14, 0.62), (0.42 * s, 0, 0.5), M["steel_high"], bevel=0.01))
    H.append(c.cylinder("Elevation", 0.06, 0.95, (0, 0, 0.78), M["metal_high"], axis="X", segments=12))
    tilt = 25.0
    dsh = dish("Dish", 0.95, 0.32, M["metal_high"], thickness=0.035)
    dsh.rotation_euler = (math.radians(-(90 - tilt)), 0, 0)
    dsh.location = (0, -0.05, 0.78)
    H.append(dsh)
    axis_v = Vector((0, math.cos(math.radians(tilt)), math.sin(math.radians(tilt))))
    centre = Vector((0, -0.05, 0.78))
    feed = centre + axis_v * 0.75
    for k in range(3):
        ang = k * 2 * math.pi / 3 + math.pi / 2
        rim_local = Vector((0.9 * math.cos(ang), 0.9 * math.sin(ang), 0.29))
        rim = Euler((math.radians(-(90 - tilt)), 0, 0)).to_matrix() @ rim_local + centre
        H.append(beam(f"FeedStrut{k}", rim, feed, 0.025, M["metal_high"]))
    H.append(c.cylinder("FeedHorn", 0.07, 0.16, tuple(feed), M["team"], axis="Y", segments=12,
                        rot=(-(90 - tilt) + 90, 0, 0)))
    H.append(c.box("Counterweight", (0.5, 0.25, 0.3), (0, -0.45, 0.5), M["steel_high"], bevel=0.02))
    H.append(c.box("CwStripe", (0.51, 0.02, 0.1), (0, -0.585, 0.5), M["team"], bevel=0.0))
    H.append(c.box("DishRib", (0.05, 0.05, 1.7), (0, -0.12, 0.8), M["steel_high"], bevel=0.0, rot=(-(90 - tilt) + 90, 0, 0)))
    H.append(c.cylinder("Beacon", 0.04, 0.06, (0.0, -0.45, 0.68), M["redlight"], segments=10))
    head = build_object(H, "RadarHead")
    top = (mx, my, 2.38)
    head.location = top
    head.scale = (1.4, 1.4, 1.4)
    head.rotation_mode = "XYZ"
    # Red beacon on the counterweight: it circles round the mast axis as the head turns.
    lights.append([mx, my, 3.33])
    frames = 16

    def anim(f):
        head.rotation_euler = (0, 0, -f * 2 * math.pi / frames)

    return dict(objects=[body, head], frames=frames, fps=8, anim=anim, footprint=[2, 2], height_m=3.4,
                smoke=[], lights=lights)


def build_tech(M):
    """Tech center: a round rotunda with a glowing window band and a verdigris dome, twin white coolant tanks piped
    into its side, and a sensor spire on the dome with a spinning three-arm crown. The only round building.
    Animated: the crown turns and a panel of status lamps blinks (8 looping frames)."""
    lights = []
    smoke = []
    M = repaint(M, stone=(0.2, 0.22, 0.21), tanks=(0.5, 0.5, 0.46))
    patina = bake.weathered("Verdigris", "paint", (0.05, 0.3, 0.26), mud_height=-1.0)
    band = plain("GlassBand", (0.02, 0.08, 0.08), rough=0.15, emit=(0.15, 0.9, 0.85), strength=1.6)
    P = pad((1.9, 1.9), M)
    cx, cy, R, top = -0.55, 0.55, 1.15, 1.5
    x1 = cx + R - 0.08  # where the coolant pipes meet the wall
    # Rotunda: drum, window band with mullions, team bands, verdigris dome.
    P.append(c.cylinder("Drum", R, top - 0.1, (cx, cy, (top + 0.1) / 2), M["concrete"], segments=56))
    P.append(c.cylinder("Band", R + 0.012, 0.36, (cx, cy, 1.02), band, segments=56))
    for i in range(20):
        a = i * math.pi / 10
        P.append(c.box(f"Mullion{i}", (0.05, 0.06, 0.42), (cx + (R + 0.02) * math.cos(a), cy + (R + 0.02) * math.sin(a), 1.02),
                       M["steel"], bevel=0.0, rot=(0, 0, math.degrees(a) + 90)))
    P.append(ring("TeamBand", R + 0.03, R - 0.02, 0.14, M["team"], axis="Z"))
    P[-1].location = (cx, cy, 0.5)
    P.append(ring("RoofRim", R + 0.08, R - 0.1, 0.1, M["team"], axis="Z"))
    P[-1].location = (cx, cy, top)
    P.append(lathe("Dome", [(R + 0.02, top), (R * 0.88, top + 0.26), (R * 0.62, top + 0.52), (R * 0.3, top + 0.68), (0.0, top + 0.72)],
                   patina, segs=56, loc=(cx, cy, 0)))
    for i in range(8):
        a = i * math.pi / 4
        pts = [(cx + r * math.cos(a), cy + r * math.sin(a), top + z + 0.02)
               for r, z in ((R + 0.02, 0.0), (R * 0.88, 0.26), (R * 0.62, 0.52), (R * 0.3, 0.68))]
        for j in range(3):
            P.append(beam(f"DomeRib{i}{j}", pts[j], pts[j + 1], 0.04, M["metal"]))
    # Door with hazard frame on the south side.
    y0 = cy - R
    P.append(c.box("LabDoor", (0.5, 0.2, 0.78), (cx + 0.2, y0 + 0.03, 0.5), M["steel"], bevel=0.006))
    P += hazard("LabDoorHaz", (cx + 0.2, y0 - 0.08, 0.95), 0.6, 0.07, "Y", M, n=5)
    P += lamp("LabDoorLamp", (cx + 0.2, y0 - 0.12, 1.05), M, lights=lights)
    # Status-lamp panel housing on the east side (the lamps blink).
    panel_c = (cx + R + 0.02, cy, 0.42)
    P.append(c.box("LampPanel", (0.05, 0.5, 0.34), panel_c, M["steel"], bevel=0.008))
    # Sensor spire on the crown of the dome (the crown is animated below).
    sp = (cx, cy)
    rt = top + 0.66
    P.append(c.box("SpireBase", (0.4, 0.4, 0.12), (sp[0], sp[1], rt + 0.06), M["steel_high"], bevel=0.01))
    P.append(c.cylinder("SpirePost", 0.06, 1.25, (sp[0], sp[1], rt + 0.7), M["steel_high"], segments=12,
                        radius_top=0.035))
    for k in range(3):
        a = k * 2 * math.pi / 3 + 0.3
        P.append(beam(f"SpireStay{k}", (sp[0] + 0.32 * math.cos(a), sp[1] + 0.32 * math.sin(a), rt + 0.02),
                      (sp[0], sp[1], rt + 0.85), 0.025, M["metal_high"]))
    for k, z in enumerate((rt + 0.45, rt + 0.9)):
        P.append(c.cylinder(f"SpireBand{k}", 0.065, 0.06, (sp[0], sp[1], z), M["team"], segments=12))
    P.append(c.cylinder("SpireTip", 0.03, 0.06, (sp[0], sp[1], rt + 1.5), M["redlight"], segments=10))
    lights.append([sp[0], sp[1], round(rt + 1.5, 3)])
    # Coolant tanks on the east, on a steel cradle, banded in team colour and piped into the lab wall.
    for i, ty in enumerate((1.0, 0.15)):
        tx, r, h = 1.25, 0.3, 1.2
        P.append(c.box(f"TankCradle{i}", (0.7, 0.7, 0.12), (tx, ty, 0.16), M["steel"], bevel=0.01))
        P.append(c.cylinder(f"Coolant{i}", r, h, (tx, ty, 0.22 + h / 2), M["tankpaint"], segments=28))
        dome = c.cylinder(f"CoolantDome{i}", r, 0.18, (tx, ty, 0.22 + h + 0.09), M["tankpaint"], segments=28,
                          radius_top=r * 0.45)
        P.append(dome)
        P.append(c.cylinder(f"CoolantValve{i}", 0.05, 0.1, (tx, ty, 0.22 + h + 0.22), M["metal_high"], segments=10))
        for k, z in enumerate((0.45, 1.05)):
            P.append(c.cylinder(f"CoolantBand{i}{k}", r + 0.008, 0.07, (tx, ty, z),
                                M["team"] if k == 0 else M["metal"], segments=28))
        P.append(c.box(f"CoolantLabel{i}", (0.01, 0.22, 0.16), (tx + r - 0.0, ty, 0.78), M["dark"], bevel=0.0,
                       rot=(0, 0, 0)))
        P.append(c.box(f"CoolantSign{i}", (0.012, 0.16, 0.1), (tx + r + 0.004, ty, 0.78), M["team"], bevel=0.0,
                       rot=(45, 0, 0)))
        # Pipe from the tank into the lab: out, across, into the wall.
        P.append(c.cylinder(f"CoolPipe{i}", 0.045, tx - x1 - r + 0.05, ((tx - r + x1) / 2, ty, 0.95 - 0.2 * i),
                            M["rust"] if i else M["metal"], axis="X", segments=12))
        P.append(c.box(f"CoolFlange{i}", (0.04, 0.13, 0.13), (x1 + 0.05, ty, 0.95 - 0.2 * i), M["metal"], bevel=0.0))
    P.append(beam("TankLadder", (1.25 + 0.31, 1.0 - 0.1, 0.2), (1.25 + 0.31, 1.0 - 0.1, 1.5), 0.03, M["metal_high"]))
    P.append(c.cylinder("Frost", 0.05, 0.2, (1.25, 0.15 + 0.3, 0.3), M["metal"], axis="Y", segments=10))
    # Yard: cable drum, crates, barrels, sandbags, lamp post.
    P.append(c.cylinder("CableDrum", 0.24, 0.22, (-1.2, -1.2, 0.34), M["wood"], axis="Y", segments=18))
    P.append(c.cylinder("CableCoil", 0.19, 0.2, (-1.2, -1.2, 0.34), M["dark"], axis="Y", segments=18))
    P.append(c.box("Crate1", (0.36, 0.3, 0.26), (0.2, -1.35, 0.23), M["olive"], bevel=0.012, rot=(0, 0, 10)))
    P.append(c.box("Crate2", (0.3, 0.26, 0.22), (0.25, -1.3, 0.47), M["olive"], bevel=0.012, rot=(0, 0, -6)))
    P += barrel("TechBarrel", (1.5, -0.6, 0.1), M["rust"], M["metal"])
    P += barrel("TechBarrel2", (1.5, -0.95, 0.1), M["tankpaint"], M["team"])
    P += sandbags("TechSb", (-1.75, -0.6), (-1.75, -1.6), 2, M["sandbag"], seed=14)
    P.append(beam("TechPole", (0.95, -1.55, 0.1), (0.95, -1.55, 1.5), 0.045, M["steel"]))
    P += lamp("TechPoleLamp", (0.95, -1.55, 1.52), M, lights=lights)
    body = build_object(P, "Tech")

    # Animated: three-arm sensor crown (turns one arm spacing per loop) and blinking status lamps.
    C = [c.cylinder("CrownHub", 0.08, 0.14, (0, 0, 0), M["steel_high"], segments=14)]
    C.append(ring("CrownRing", 0.36, 0.32, 0.03, M["team"], axis="Z"))
    for k in range(3):
        a = k * 2 * math.pi / 3
        ux, uy = math.cos(a), math.sin(a)
        C.append(beam(f"CrownArm{k}", (0, 0, 0), (ux * 0.36, uy * 0.36, 0), 0.03, M["metal_high"]))
        C.append(c.box(f"CrownPod{k}", (0.14, 0.08, 0.1), (ux * 0.4, uy * 0.4, 0), M["steel_high"], bevel=0.01,
                       rot=(0, 0, math.degrees(a))))
        C.append(c.box(f"CrownLens{k}", (0.02, 0.07, 0.05), (ux * 0.475, uy * 0.475, 0), M["screen"], bevel=0.0,
                       rot=(0, 0, math.degrees(a))))
    crown = build_object(C, "Crown")
    crown.location = (sp[0], sp[1], rt + 1.32)
    crown.rotation_mode = "XYZ"
    lamps = []
    for r_ in range(2):
        for k in range(3):
            y = panel_c[1] - 0.15 + k * 0.15
            z = panel_c[2] - 0.07 + r_ * 0.14
            lamp_ob = c.cylinder(f"Blink{r_}{k}", 0.035, 0.03, (0, 0, 0), M["light"], axis="X", segments=12)
            lamp_ob = build_object([lamp_ob], f"Blink{r_}{k}")
            lamp_ob.location = (panel_c[0] + 0.035, y, z)
            lamps.append(lamp_ob)
    lights.append([round(panel_c[0] + 0.05, 3), panel_c[1], panel_c[2]])
    on = [M["screen"], M["light"], M["redlight"]]
    frames = 8

    def anim(f):
        crown.rotation_euler = (0, 0, f * (2 * math.pi / 3) / frames)
        for i, ob in enumerate(lamps):
            lit = (f + i * 3) % 8 < (3 if i % 2 else 5)
            ob.material_slots[0].material = on[i % 3] if lit else M["lampoff"]

    return dict(objects=[body, crown] + lamps, frames=frames, fps=8, anim=anim, footprint=[2, 2], height_m=3.6,
                smoke=smoke, lights=lights)


# --- Per-type tank factories ---------------------------------------------------------------------------
# All four share the tank door (hazard-jambed roll-up on the east side at y = 0 with a ramp) but differ in layout,
# silhouette and colour: sand saw-tooth works, orange refinery, olive gun shop, plum flak battery, copper coil yard.
# The ground just
# outside the south-east corner of the door (x > 2, y < -0.9) is kept clear for the game's sign panel.


def sphere(name, r, loc, mat, segs=24):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=segs // 2, radius=r)
    ob = c._link(name, bm, mat, 0.0)
    for p in ob.data.polygons:
        p.use_smooth = True
    ob.location = Vector(loc)
    return ob


def hall(P, M, lights, x0, x1, y0, y1, wall_h=1.95, top=2.8, roof="saw", windows=True):
    """Corrugated hall on a concrete plinth. roof: "saw" (teeth rising north, like the factory), "gable"
    (ridge along x) or "flat" (concrete slab with a parapet)."""
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    P.append(c.box("Plinth", (x1 - x0 + 0.1, y1 - y0 + 0.1, 0.35), (cx, cy, 0.27), M["concrete"], bevel=0.02))
    zw = 0.45 + (wall_h - 0.45) / 2
    for s, y in (("S", y0), ("N", y1)):
        P.append(c.box(f"Wall{s}", (x1 - x0, 0.08, wall_h - 0.45), (cx, y, zw), M["sheet"], bevel=0.0))
    if roof == "flat":
        for s, x in (("W", x0), ("E", x1)):
            P.append(c.box(f"Wall{s}", (0.08, y1 - y0, wall_h - 0.45), (x, cy, zw), M["sheet_rust" if s == "W" else "sheet"],
                           bevel=0.0))
        P.append(c.box("RoofSlab", (x1 - x0 + 0.16, y1 - y0 + 0.16, 0.12), (cx, cy, wall_h + 0.06), M["concrete"],
                       bevel=0.015))
        for s in (-1, 1):
            P.append(c.box(f"ParX{s}", (x1 - x0 + 0.16, 0.08, 0.14), (cx, cy + s * ((y1 - y0) / 2 + 0.04), wall_h + 0.19),
                           M["concrete"], bevel=0.008))
            P.append(c.box(f"ParY{s}", (0.08, y1 - y0 + 0.16, 0.14), (cx + s * ((x1 - x0) / 2 + 0.04), cy, wall_h + 0.19),
                           M["concrete"], bevel=0.008))
    else:
        if roof == "saw":
            teeth = 3
            tw = (y1 - y0) / teeth
            outline = [(y0, 0.45), (y1, 0.45), (y1, top)]
            for k in range(teeth - 1, 0, -1):
                outline += [(y0 + k * tw, wall_h), (y0 + k * tw, top)]
            outline.append((y0, wall_h))
            slope = math.atan2(top - wall_h, tw)
            L = math.hypot(tw, top - wall_h)
            for k in range(teeth):
                ya = y0 + k * tw
                P.append(c.box(f"RoofSlope{k}", (x1 - x0 + 0.2, L + 0.06, 0.05),
                               (cx, ya + tw / 2, (wall_h + top) / 2 + 0.03), M["roof"], bevel=0.0,
                               rot=(math.degrees(slope), 0, 0)))
                P.append(c.box(f"Glazing{k}", (x1 - x0 - 0.1, 0.03, top - wall_h - 0.1),
                               (cx, ya + tw - 0.03, (wall_h + top) / 2), M["glass"], bevel=0.0))
                P.append(c.box(f"RidgeCap{k}", (x1 - x0 + 0.24, 0.1, 0.06), (cx, ya + tw - 0.02, top + 0.03),
                               M["steel_high"], bevel=0.005))
            P.append(c.box("RoofTeam", (0.5, L * 0.8, 0.012), (x1 - 0.55, y0 + 1.5 * tw, (wall_h + top) / 2 + 0.06),
                           M["team"], bevel=0.0, rot=(math.degrees(slope), 0, 0)))
        else:
            hy = (y1 - y0) / 2
            outline = [(y0, 0.45), (y1, 0.45), (y1, wall_h), (cy, top), (y0, wall_h)]
            slope = math.atan2(top - wall_h, hy)
            L = math.hypot(hy, top - wall_h)
            for s in (-1, 1):
                P.append(c.box(f"RoofSlope{s}", (x1 - x0 + 0.24, L + 0.1, 0.05),
                               (cx, cy + s * hy / 2, (wall_h + top) / 2 + 0.03), M["roof"], bevel=0.0,
                               rot=(-s * math.degrees(slope), 0, 0)))
            P.append(c.box("RidgeCap", (x1 - x0 + 0.28, 0.14, 0.06), (cx, cy, top + 0.05), M["steel_high"], bevel=0.005))
            P.append(c.box("RoofTeam", (0.6, L * 0.6, 0.012), (x1 - 0.6, cy - hy / 2, (wall_h + top) / 2 + 0.065),
                           M["team"], bevel=0.0, rot=(math.degrees(slope), 0, 0)))
        for s, x in (("W", x0), ("E", x1)):
            P.append(c.profile_x(f"Gable{s}", outline, 0.08, M["sheet_rust"] if s == "W" else M["sheet"], x=x, bevel=0.0))
    # Columns along the south wall, lit windows, team bands, a person door with a lamp.
    n_col = max(2, int((x1 - x0) / 1.3) + 1)
    for i in range(n_col):
        x = x0 + i * (x1 - x0) / (n_col - 1)
        P.append(c.box(f"ColS{i}", (0.1, 0.1, wall_h), (x, y0 - 0.04, wall_h / 2 + 0.1), M["steel"], bevel=0.005))
    if windows:
        n_win = int((x1 - x0 - 0.4) / 0.72)
        for i in range(n_win):
            P.append(c.box(f"WinS{i}", (0.42, 0.04, 0.22), (x0 + 0.5 + i * 0.72, y0 - 0.04, wall_h - 0.35), M["glass"],
                           bevel=0.0))
    P.append(c.box("TeamBandS", (x1 - x0, 0.02, 0.14), (cx, y0 - 0.05, wall_h - 0.65), M["team"], bevel=0.0))
    P.append(c.box("TeamBandE", (0.02, y1 - y0, 0.14), (x1 + 0.05, cy, wall_h - 0.2), M["team"], bevel=0.0))
    P.append(c.box("SideDoor", (0.42, 0.05, 0.8), (x0 + 0.5, y0 - 0.06, 0.85), M["steel"], bevel=0.008))
    P += lamp("SideLamp", (x0 + 0.5, y0 - 0.12, 1.4), M, lights=lights)


def tank_door(P, M, lights, x1):
    """Roll-up tank door on the east wall at y = 0: dark bay, half-raised door, hazard jambs, lamps, ramp.
    Only a north bollard, so the south-east corner stays clear for the sign panel."""
    dw, dh = 1.7, 1.45
    P.append(c.box("DoorBay", (0.1, dw, dh), (x1 + 0.02, 0, 0.1 + dh / 2), M["void"], bevel=0.0))
    P.append(c.box("RollDoor", (0.05, dw, dh * 0.62), (x1 + 0.08, 0, 0.1 + dh - dh * 0.31), M["sheet_rust"], bevel=0.0))
    P.append(c.box("RollDoorBar", (0.07, dw, 0.06), (x1 + 0.09, 0, 0.1 + dh - dh * 0.62), M["metal"], bevel=0.0))
    P.append(c.box("DoorDrum", (0.2, dw + 0.2, 0.2), (x1 + 0.12, 0, 0.1 + dh + 0.12), M["steel"], bevel=0.02))
    for s in (-1, 1):
        P += [c.box(f"DoorJamb{s}{i}", (0.14, 0.16, dh / 7), (x1 + 0.12, s * (dw / 2 + 0.09), 0.1 + (i + 0.5) * dh / 7),
                    M["team"] if i % 2 == 0 else M["dark"], bevel=0.0) for i in range(7)]
    P.append(c.box("DoorHeader", (0.16, dw + 0.34, 0.12), (x1 + 0.12, 0, 0.1 + dh + 0.28), M["steel"], bevel=0.01))
    P += lamp("DoorLampL", (x1 + 0.2, -0.6, 0.1 + dh + 0.42), M, facing=(1, 0, 0), lights=lights)
    P += lamp("DoorLampR", (x1 + 0.2, 0.6, 0.1 + dh + 0.42), M, facing=(1, 0, 0), lights=lights)
    P.append(c.profile_x("Ramp", [(-0.95, 0.1), (0.95, 0.1), (0.95, 0.16), (-0.95, 0.16)], 0.8, M["concrete"],
                         x=x1 + 0.5, bevel=0.01))
    for i in range(6):
        P.append(c.box(f"RampGroove{i}", (0.02, 1.7, 0.01), (x1 + 0.2 + i * 0.12, 0, 0.165), M["dark"], bevel=0.0))
    P.append(c.box("Bollard", (0.1, 0.1, 0.4), (x1 + 0.85, 1.05, 0.3), M["team"], bevel=0.02))
    P.append(jersey("JerseyNE", (2.35, 2.5, 0.1), 0, M["concrete"]))


def smokestack(P, M, smoke, name, x, y, z0, h, r=0.2):
    P.append(c.cylinder(name, r, h - z0, (x, y, (z0 + h) / 2), M["sheet_rust"], segments=20, radius_top=r * 0.8))
    P.append(c.cylinder(f"{name}Base", r * 1.5, 0.3, (x, y, z0 + 0.15), M["concrete"], segments=20))
    P.append(c.cylinder(f"{name}Band", r * 0.97 + 0.01, 0.07, (x, y, z0 + (h - z0) * 0.45), M["team"], segments=20))
    P.append(c.cylinder(f"{name}Lip", r * 0.98, 0.08, (x, y, h - 0.02), M["metal_high"], segments=20))
    P.append(c.cylinder(f"{name}Hole", r * 0.7, 0.02, (x, y, h + 0.025), M["void"], segments=20))
    P.append(c.box(f"{name}Ladder", (0.03, 0.12, h - z0 - 0.2), (x + r, y, z0 + 0.1 + (h - z0 - 0.2) / 2),
                   M["metal_high"], bevel=0.0))
    smoke.append([x, y, round(h + 0.04, 3)])


def scorch(P, M, name, x, y, z, r, seed):
    rnd = random.Random(seed)
    for k in range(3):
        P.append(c.cylinder(f"{name}{k}", r * rnd.uniform(0.5, 1.0), 0.004,
                            (x + rnd.uniform(-r, r) * 0.5, y + rnd.uniform(-r, r) * 0.5, z + 0.002 * k), M["soot"],
                            segments=14, bevel=0.0))


def mill_facade(P, M, x0, x1, y0, y1):
    """Old brick mill, with patent glazing set into each sawtooth roof."""
    brick = concrete("Kiln brick", (0.245, 0.082, 0.045), mud_height=0.55)
    panes = [industrial_glass(col) for col in ((0.045, 0.089, 0.11), (0.09, 0.144, 0.16), (0.145, 0.194, 0.20))]
    span = (x1 - x0) / 3
    for k in range(4):
        x = x0 + k * span
        P.append(c.box("Brick pier", (0.20, 0.21, 1.76), (x, y0 - 0.083, 1.04), brick, bevel=0.008))
        for z in (0.40, 1.83):
            P.append(c.box("Stone stringer", (0.25, 0.25, 0.091), (x, y0 - 0.084, z), M["concrete"], bevel=0.006))
        if k == 3:
            break
        cx = x + span / 2
        P.append(c.box("Steel sash", (1.12, 0.067, 0.48), (cx, y0 - 0.077, 1.60), M["metal_high"], bevel=0.006))
        for col in range(5):
            for row in range(2):
                glass = M["glass"] if (col + 3 * row + k) % 11 == 1 else panes[(col + row + k) % 3]
                P.append(c.box("Clerestory", (0.189, 0.029, 0.181),
                               (cx + (col - 2) * 0.216, y0 - 0.119, 1.49 + row * 0.223), glass, bevel=0.002))
        if k:
            P.append(c.box("Brick infill", (1.14, 0.063, 0.79), (cx, y0 - 0.064, 0.84), brick, bevel=0.005))
            for j in range(7):
                P.append(c.box("Mortar", (1.12, 0.012, 0.011), (cx, y0 - 0.096, 0.51 + j * 0.103),
                               M["concrete_dark"], bevel=0))
    step = (y1 - y0) / 3
    pitch = math.degrees(math.atan2(0.85, step))
    for row in range(3):
        y = y0 + (row + 0.5) * step
        for x in (-1.05, 0.54):
            P.append(c.box("Skylight kerb", (1.18, 0.69, 0.067), (x, y, 2.475),
                           M["metal_high"], bevel=0.009, rot=(pitch, 0, 0)))
            for j in range(4):
                P.append(c.box("Roof glazing", (0.251, 0.61, 0.04),
                               (x + (j - 1.5) * 0.28, y - 0.029, 2.514),
                               panes[(j + row) % 3], bevel=0.004, rot=(pitch, 0, 0)))
    for x in (-1.91, 1.81):
        P.append(c.cylinder("Downpipe", 0.044, 1.81, (x, y0 - 0.20, 1.02), M["rust"], segments=12))
    for x, y, top in ((-2.55, 1.25, 4.60), (-2.55, 0.25, 4.15)):
        for i in range(4):
            P.append(c.cylinder("Stack collar", 0.216, 0.058, (x, y, top - 0.17 - i * 0.45),
                                M["steel_high"], segments=20))
        P.append(c.cylinder("Ceramic cap", 0.224, 0.102, (x, y, top - 0.08), brick, segments=20))


def build_factory_battle(M):
    """Battle tank works: the classic saw-tooth assembly hall with the boiler house and two smokestacks, plus a
    travelling crane jib run out over the tank door with a turret hanging from its hook."""
    lights, smoke = [], []
    M = repaint(M, walls=(0.21, 0.155, 0.093), roof=(0.071, 0.085, 0.084))
    P = pad((2.9, 2.9), M)
    x0, x1, y0, y1 = -2.0, 1.95, -1.85, 1.85
    hall(P, M, lights, x0, x1, y0, y1, roof="saw", windows=False)
    mill_facade(P, M, x0, x1, y0, y1)
    tank_door(P, M, lights, x1)
    # Boiler house and stacks on the west.
    P.append(c.box("Boiler", (0.75, 2.1, 1.35), (-2.45, 0.6, 0.78), M["concrete"], bevel=0.03))
    P.append(c.box("BoilerRoof", (0.85, 2.2, 0.06), (-2.45, 0.6, 1.48), M["roof"], bevel=0.0))
    P.append(c.box("BoilerDoor", (0.05, 0.42, 0.8), (-2.08, -0.15, 0.5), M["rust"], bevel=0.008))
    smokestack(P, M, smoke, "StackA", -2.55, 1.25, 1.4, 4.6)
    smokestack(P, M, smoke, "StackB", -2.55, 0.25, 1.4, 4.15)
    P.append(c.cylinder("PipeA", 0.07, 1.0, (-1.55, 1.3, 1.7), M["rust"], axis="X", segments=12))
    # Crane jib: girder from the roof ridge out over the ramp, held by a north leg and a brace.
    zg = 2.95
    P.append(c.box("Jib", (2.0, 0.16, 0.18), (1.85, 0.25, zg), M["team"], bevel=0.01))
    P += hazard("JibHaz", (1.85, 0.16, zg), 1.9, 0.16, "Y", M, n=10)
    P.append(c.box("JibCross", (0.14, 1.3, 0.16), (2.75, 0.85, zg), M["steel_high"], bevel=0.01))
    P.append(beam("JibLeg", (2.75, 1.45, 0.1), (2.75, 1.45, zg + 0.05), 0.12, M["steel_high"]))
    P.append(beam("JibBrace", (2.75, 1.45, 1.6), (2.75, 0.5, zg - 0.05), 0.07, M["steel_high"]))
    P.append(c.box("JibRoofShoe", (0.3, 0.3, 0.16), (0.95, 0.25, zg - 0.1), M["steel_high"], bevel=0.01))
    P.append(c.box("Trolley", (0.3, 0.3, 0.16), (2.3, 0.25, zg - 0.16), M["steel_high"], bevel=0.01))
    for s in (-1, 1):
        P.append(beam(f"HookCable{s}", (2.3 + 0.08 * s, 0.25, zg - 0.22), (2.3 + 0.18 * s, 0.25, 2.05), 0.02, M["metal_high"]))
    # The turret on the hook: a wedge with a stub gun.
    tur = c.poly_z("HangingTurret", [(-0.3, -0.25), (0.3, -0.25), (0.36, 0.0), (0.2, 0.27), (-0.2, 0.27), (-0.36, 0.0)],
                   1.85, 0.2, M["olive"], top_scale=0.85, bevel=0.012)
    tur.location = (2.3, 0.25, 0)
    tur.rotation_euler = (0, 0, math.radians(90))
    P.append(tur)
    P.append(c.cylinder("HangingGun", 0.035, 0.7, (1.85, 0.25, 1.95), M["metal"], axis="X", segments=12))
    # Parts yard along the south (low props only toward the east).
    for i in range(3):
        P.append(c.cylinder(f"RoadWheel{i}", 0.17, 0.08, (0.7, -2.45, 0.15 + i * 0.085), M["rubber"], segments=18))
    for i, (x, y) in enumerate(((-0.6, -2.4), (-0.3, -2.55))):
        P += barrel(f"Drum{i}", (x, y, 0.1), M["rust"] if i else M["olive"], M["metal"])
    P.append(c.box("ArmourPlates", (0.7, 0.4, 0.12), (-1.6, -2.45, 0.16), M["steel"], bevel=0.01, rot=(0, 0, 6)))
    P.append(c.box("ArmourPlates2", (0.6, 0.36, 0.08), (-1.6, -2.45, 0.26), M["olive"], bevel=0.01, rot=(0, 0, -8)))
    P.append(c.box("Crate1", (0.4, 0.4, 0.32), (1.2, -2.45, 0.26), M["wood"], bevel=0.015))
    return dict(objects=[build_object(P, "FactoryBattle")], frames=1, fps=0, anim=None, footprint=[3, 3],
                height_m=2.8, smoke=smoke, lights=lights)


def build_factory_flame(M):
    """Flame tank works: a fuel refinery. Gable-roofed hall on the east, a big spherical fuel tank on legs and two
    bullet tanks with hazard bands, a pipe rack, scorch marks, and a tall flare stack with a burning tip.
    Animated: the flare flickers (8 frames)."""
    lights, smoke = [], []
    M = repaint(M, walls=(0.03, 0.03, 0.03), roof=(0.02, 0.02, 0.02), tanks=(0.62, 0.24, 0.02))
    M["rust"] = M["tankpaint"]
    P = pad((2.9, 2.9), M)
    x0, x1, y0, y1 = 0.15, 1.95, -1.2, 1.25
    hall(P, M, lights, x0, x1, y0, y1, wall_h=1.75, top=2.2, roof="gable", windows=False)
    tank_door(P, M, lights, x1)
    # Spherical fuel tank (front-left), legs, hazard equator, ladder.
    sc = (-1.75, -1.6, 1.2)
    P.append(sphere("FuelSphere", 0.88, sc, M["tankpaint"], segs=32))
    P.append(ring("SphereBand", 0.9, 0.82, 0.1, M["team"], axis="Z"))
    P[-1].location = sc
    P.append(ring("SphereBand2", 0.86, 0.75, 0.06, M["dark"], axis="Z"))
    P[-1].location = (sc[0], sc[1], sc[2] + 0.38)
    for k in range(6):
        a = k * math.pi / 3 + 0.3
        lx, ly = sc[0] + 0.72 * math.cos(a), sc[1] + 0.72 * math.sin(a)
        P.append(beam(f"SphereLeg{k}", (lx, ly, 0.1), (lx, ly, sc[2] - 0.3), 0.08, M["steel"]))
    P.append(beam("SphereLadder", (sc[0] + 0.9, sc[1] + 0.2, 0.1), (sc[0] + 0.55, sc[1] + 0.15, sc[2] + 0.75), 0.04,
                  M["metal_high"]))
    P.append(c.cylinder("SphereValve", 0.08, 0.14, (sc[0], sc[1], sc[2] + 0.92), M["metal_high"], segments=12))
    # Two horizontal bullet tanks on saddles along the west, banded amber / black.
    for i, x in enumerate((-2.45, -1.6, -0.75)):
        y, z, r, L = 0.75, 0.62, 0.38, 1.9
        P.append(c.cylinder(f"Bullet{i}", r, L, (x, y, z), M["tankpaint"] if i else M["rust"], axis="Y", segments=24))
        for e in (-1, 1):
            P.append(sphere(f"BulletEnd{i}{e}", r * 0.98, (x, y + e * L / 2, z), M["tankpaint"] if i else M["rust"]))
        for k in range(5):
            P.append(c.cylinder(f"BulletBand{i}{k}", r + 0.01, 0.07, (x, y - 0.6 + k * 0.3, z),
                                M["team"] if k % 2 == 0 else M["dark"], axis="Y", segments=24))
        for k in (-1, 1):
            P.append(c.box(f"Saddle{i}{k}", (0.6, 0.12, 0.3), (x, y + k * 0.6, 0.25), M["concrete"], bevel=0.01))
        P.append(c.cylinder(f"BulletPipe{i}", 0.05, 0.6 + (x0 - x - r), ((x + x0) / 2, y + 0.4, z + 0.25), M["metal"],
                            axis="X", segments=10))
    # Pipe rack from the sphere along the hall's south wall.
    for i, x in enumerate((-0.8, 0.2, 1.1)):
        for s in (-1, 1):
            P.append(c.box(f"RackLeg{i}{s}", (0.06, 0.06, 1.35), (x, -1.55 + s * 0.17, 0.75), M["steel"], bevel=0.0))
        P.append(c.box(f"RackBeam{i}", (0.06, 0.46, 0.06), (x, -1.55, 1.42), M["steel"], bevel=0.0))
    for k, (dz, mat) in enumerate(((0.0, "rust"), (0.12, "metal"), (0.0, "team"))):
        P.append(c.cylinder(f"RackPipe{k}", 0.05, 2.3, (0.05, -1.68 + k * 0.13, 1.5 + dz), M[mat], axis="X", segments=12))
    P.append(beam("SpherePipe", (sc[0] + 0.85, sc[1] + 0.05, 1.5), (-0.95, -1.55, 1.5), 0.1, M["rust"]))
    # Flare stack at the back (north-west), braced, with a scorched burner tip.
    fx, fy, fh = -2.4, 2.3, 4.7
    P.append(c.cylinder("Flare", 0.13, fh - 0.1, (fx, fy, 0.1 + (fh - 0.1) / 2), M["steel_high"], segments=16,
                        radius_top=0.09))
    P.append(c.box("FlareFoot", (0.6, 0.6, 0.2), (fx, fy, 0.2), M["concrete"], bevel=0.02))
    for k in range(3):
        a = k * 2 * math.pi / 3 + 0.4
        P.append(beam(f"FlareStay{k}", (fx + 0.45 * math.cos(a), fy + 0.45 * math.sin(a), 0.1), (fx, fy, 2.6), 0.04,
                      M["steel_high"]))
    for k, z in enumerate((1.6, 3.2)):
        P.append(c.cylinder(f"FlareBand{k}", 0.13, 0.12, (fx, fy, z), M["team"] if k == 0 else M["dark"], segments=16))
    P.append(c.cylinder("FlareTip", 0.13, 0.3, (fx, fy, fh - 0.05), M["soot"], segments=16))
    P.append(c.cylinder("FlarePlatform", 0.32, 0.04, (fx, fy, fh - 0.45), M["steel_high"], segments=16))
    P.append(beam("FlarePipe", (-1.6, 1.15, 0.9), (fx, fy - 0.1, 0.9), 0.08, M["rust"]))
    smoke.append([fx, fy, round(fh + 0.55, 3)])
    lights.append([fx, fy, round(fh + 0.3, 3)])
    # Scorch marks round the flare base, on the pad and up the hall's west wall; low drums near the door corner.
    scorch(P, M, "ScorchFlare", fx, fy, 0.101, 0.7, 1)
    scorch(P, M, "ScorchPad", 0.4, -2.4, 0.101, 0.5, 2)
    P += barrel("FuelDrum1", (-0.4, -2.45, 0.1), M["rust"], M["team"])
    P += barrel("FuelDrum2", (-0.1, -2.55, 0.1), M["tankpaint"], M["team"])
    P += barrel("FuelDrum3", (-0.25, -2.25, 0.1), M["olive"], M["metal"], tilt=(90, 0, 20))
    body = build_object(P, "FactoryFlame")

    # Animated flare flame: nested emissive cones, flickering in height and lean.
    F = [c.cylinder("FlameOuter", 0.28, 1.1, (0, 0, 0.55), M["flame"], segments=12, radius_top=0.02, bevel=0.0),
         c.cylinder("FlameCore", 0.15, 0.7, (0, 0, 0.35), M["light"], segments=10, radius_top=0.01, bevel=0.0)]
    flame = build_object(F, "Flame")
    flame.location = (fx, fy, fh + 0.1)
    flame.rotation_mode = "XYZ"
    rnd = random.Random(42)
    jitter = [(rnd.uniform(0.75, 1.3), rnd.uniform(-12, 12), rnd.uniform(-12, 12)) for _ in range(8)]

    def anim(f):
        h, rx, ry = jitter[f]
        flame.scale = (1.0 + (1.3 - h) * 0.3, 1.0 + (1.3 - h) * 0.3, h)
        flame.rotation_euler = (math.radians(rx), math.radians(ry), 0)

    return dict(objects=[body, flame], frames=8, fps=8, anim=anim, footprint=[3, 3], height_m=2.6, smoke=smoke,
                lights=lights)


def build_factory_siege(M):
    """Siege works: a heavy gable-roofed gun shop, a tall goliath crane over the west yard with a howitzer barrel
    hanging from its trolley and more barrels on a trestle, and a curved-roof ammo bunker with a shell stack
    behind sandbags."""
    lights, smoke = [], []
    M = repaint(M, walls=(0.11, 0.14, 0.04), roof=(0.06, 0.08, 0.03), frame=(0.13, 0.17, 0.05))
    P = pad((2.9, 2.9), M)
    x0, x1, y0, y1 = -0.6, 1.95, -1.05, 1.9
    hall(P, M, lights, x0, x1, y0, y1, wall_h=1.9, top=3.0, roof="gable")
    tank_door(P, M, lights, x1)
    smokestack(P, M, smoke, "Stack", 0.2, 1.55, 2.1, 4.1, r=0.16)
    # Goliath crane: two A-frame leg pairs carrying twin girders along x.
    zt = 3.5
    ya, yb = -2.6, -1.2
    ym = (ya + yb) / 2
    for i, x in enumerate((-2.7, -0.8)):
        for y in (ya, yb):
            P.append(beam(f"CraneLeg{i}{y}", (x, y, 0.1), (x, ym + (y - ym) * 0.25, zt - 0.1), 0.12, M["steel_high"]))
        P.append(beam(f"CraneSill{i}", (x, ya, 0.2), (x, yb, 0.2), 0.12, M["steel_high"]))
        P.append(beam(f"CraneTie{i}", (x, ya + 0.35, 1.6), (x, yb - 0.35, 1.6), 0.07, M["steel_high"]))
        P.append(c.box(f"CraneHead{i}", (0.3, 0.9, 0.22), (x, ym, zt), M["steel_high"], bevel=0.01))
    for s in (-1, 1):
        P.append(c.box(f"Girder{s}", (2.4, 0.16, 0.26), (-1.75, ym + s * 0.25, zt + 0.16), M["team"], bevel=0.01))
        P += hazard(f"GirderHaz{s}", (-1.75, ym + s * 0.34, zt + 0.16), 2.3, 0.2, "Y", M, n=12)
    P.append(c.box("CraneCab", (0.36, 0.3, 0.3), (-0.95, ym - 0.45, zt - 0.1), M["olive"], bevel=0.015))
    P.append(c.box("CraneCabWin", (0.3, 0.02, 0.12), (-0.95, ym - 0.61, zt - 0.06), M["glass"], bevel=0.0))
    P.append(c.box("Trolley", (0.4, 0.66, 0.2), (-1.65, ym, zt + 0.38), M["steel_high"], bevel=0.01))
    # Howitzer barrel slung from the trolley.
    zb = 2.05
    for s in (-1, 1):
        P.append(beam(f"Sling{s}", (-1.65, ym, zt + 0.3), (-1.65 + s * 0.6, ym, zb + 0.09), 0.025, M["metal_high"]))
    P.append(c.cylinder("SlungBarrel", 0.17, 2.3, (-1.65, ym, zb), M["metal"], axis="X", segments=18,
                        radius_top=0.14))
    P.append(c.cylinder("SlungJacket", 0.24, 0.7, (-2.4, ym, zb), M["olive"], axis="X", segments=18))
    P.append(c.box("SlungBrake", (0.34, 0.42, 0.34), (-0.48, ym, zb), M["metal"], bevel=0.015))
    # Barrels on a timber trestle under the crane.
    for i, y in enumerate((ya + 0.25, ya + 0.55)):
        P.append(c.cylinder(f"RackBarrel{i}", 0.12, 1.9, (-1.75, y, 0.52), M["metal"], axis="X", segments=16,
                            radius_top=0.1))
    for x in (-2.35, -1.15):
        P.append(c.box(f"Trestle{x}", (0.14, 0.75, 0.36), (x, ya + 0.4, 0.28), M["wood"], bevel=0.01))
    # Curved-roof ammo bunker at the back (north-west), sandbagged, with shells stacked outside.
    bx, by, br, bl = -1.85, 1.35, 0.72, 1.7
    P.append(c.cylinder("Bunker", br, bl, (bx, by, 0.1), M["roof"], axis="Y", segments=24))
    P.append(c.cylinder("BunkerEnd", br * 0.98, 0.06, (bx, by - bl / 2, 0.1), M["concrete"], axis="Y", segments=24))
    P.append(c.box("BunkerDoor", (0.5, 0.04, 0.55), (bx, by - bl / 2 - 0.03, 0.37), M["steel"], bevel=0.006))
    P += hazard("BunkerHaz", (bx, by - bl / 2 - 0.05, 0.7), 0.6, 0.08, "Y", M, n=6)
    P += lamp("BunkerLamp", (bx, by - bl / 2 - 0.08, 0.82), M, lights=lights)
    P += sandbags("BunkerSbL", (bx - 0.75, by - 0.95), (bx - 0.75, by - 1.4), 3, M["sandbag"], seed=21)
    P += sandbags("BunkerSbR", (bx + 0.72, by - 0.95), (bx + 0.72, by - 1.4), 3, M["sandbag"], seed=22)
    P += sandbags("BunkerSbTop", (bx - 0.5, by + 0.85), (bx + 0.5, by + 0.85), 3, M["sandbag"], seed=23)
    for row in range(3):
        for k in range(4 - row):
            x = bx - 0.2 - 0.18 * (3 - row) / 2 + k * 0.18 + 0.32
            P.append(c.cylinder(f"Shell{row}{k}", 0.075, 0.42, (x, by - 1.35, 0.18 + row * 0.13), M["olive"] if k % 2 else M["rust"],
                                axis="Y", segments=12))
            P.append(c.cylinder(f"ShellTip{row}{k}", 0.075, 0.12, (x, by - 1.62, 0.18 + row * 0.13), M["metal"],
                                axis="Y", segments=12, radius_top=0.015))
    # Sandbag wall along the south edge (low).
    P += sandbags("SouthSb", (-0.4, -2.7), (1.1, -2.7), 2, M["sandbag"], seed=24)
    # margin: the tall crane's faint second shadow (from the HDRI sun) reaches past the fitted sun shadow.
    return dict(objects=[build_object(P, "FactorySiege")], frames=1, fps=0, anim=None, footprint=[3, 3],
                height_m=3.0, smoke=smoke, lights=lights, margin=32)


def build_factory_flak(M):
    """Air-defence plant: a low plum flat-roofed works with a battery of two big twin AA guns pointing at the sky
    on its roof, a large white radome on a short tower, antenna masts, and a search radar array on a tower that turns
    (8 frames, half a turn per loop; the array is symmetric)."""
    lights, smoke = [], []
    white = paint_white(M)
    M = repaint(M, walls=(0.13, 0.07, 0.17), roof=(0.07, 0.05, 0.09))
    P = pad((2.9, 2.9), M)
    x0, x1, y0, y1 = -1.0, 1.95, -1.35, 1.65
    wall_h = 2.0
    hall(P, M, lights, x0, x1, y0, y1, wall_h=wall_h, roof="flat")
    tank_door(P, M, lights, x1)
    rz = wall_h + 0.12
    # Test-fire AA guns on the roof, barrels raised toward the north-east sky.
    elev, yaw = math.radians(55), math.radians(-35)
    d = Vector((math.sin(-yaw) * math.cos(elev), math.cos(yaw) * math.cos(elev), math.sin(elev)))
    side = Vector((math.cos(yaw), math.sin(yaw), 0))
    for gx, gy in ((1.1, -0.75), (-0.1, 0.55)):
        P.append(c.cylinder("GunRing", 0.55, 0.1, (gx, gy, rz + 0.05), M["steel"], segments=24))
        P.append(c.cylinder("GunTurntable", 0.42, 0.14, (gx, gy, rz + 0.16), M["olive"], segments=24))
        for s in (-1, 1):
            P.append(c.box(f"GunCheek{s}", (0.08, 0.4, 0.4), (gx + 0.2 * s, gy, rz + 0.4), M["olive"], bevel=0.01))
        pivot = Vector((gx, gy, rz + 0.48))
        P.append(beam("GunCradle", pivot - d * 0.3, pivot + d * 0.35, 0.26, M["metal"]))
        for s in (-1, 1):
            o = pivot + side * 0.11 * s
            P.append(beam(f"GunBarrel{s}", o, o + d * 1.75, 0.08, M["metal"]))
            P.append(beam(f"GunFlash{s}", o + d * 1.68, o + d * 1.85, 0.12, M["team"]))
    gx, gy = 1.1, -0.75
    P += lamp("GunLamp", (gx + 0.5, gy - 0.5, rz + 0.3), M, lights=lights)
    # Radome on a short braced tower at the back (north-west).
    dx, dy = -2.05, 1.6
    P += lattice("DomeTower", (0.45, 0.45), (0.38, 0.38), 0.1, 1.9, 2, 0.08, M["steel_high"], center=(dx, dy))
    P.append(c.box("DomeDeck", (1.3, 1.3, 0.1), (dx, dy, 1.95), M["steel_high"], bevel=0.01))
    dome = rock("Radome", (1.0, 1.0, 1.0), (dx, dy, 2.45), white, seed=7, subdiv=2)
    dome.rotation_euler = (0, 0, 0)
    for v in dome.data.vertices:
        v.co = v.co.normalized() * 1.0  # keep it a clean faceted dome (rock() jitters)
    P.append(dome)
    P.append(ring("DomeBand", 1.01, 0.92, 0.14, M["team"], axis="Z"))
    P[-1].location = (dx, dy, 2.2)
    P.append(c.cylinder("DomeBeacon", 0.04, 0.06, (dx, dy, 3.47), M["redlight"], segments=10))
    lights.append([dx, dy, 3.47])
    # Antenna masts: a guyed lattice mast at the back, whips on the roof.
    P += lattice("Mast", (0.12, 0.12), (0.05, 0.05), 0.1, 4.6, 5, 0.035, M["steel_high"], center=(-0.6, 2.45))
    P.append(c.box("MastArm", (0.6, 0.03, 0.03), (-0.6, 2.45, 4.2), M["metal_high"], bevel=0.0))
    P.append(c.cylinder("MastBeacon", 0.035, 0.06, (-0.6, 2.45, 4.64), M["redlight"], segments=10))
    lights.append([-0.6, 2.45, 4.64])
    for i, (x, y, h) in enumerate(((-0.6, 1.4, 0.9), (0.0, 1.45, 0.7), (1.6, 1.4, 0.8))):
        P.append(beam(f"Whip{i}", (x, y, rz), (x, y, rz + h), 0.02, M["metal_high"], round_=True))
    P.append(c.box("RoofAC", (0.5, 0.36, 0.3), (-0.4, -0.7, rz + 0.15), M["sheet"], bevel=0.015))
    # Search radar tower at the front-west; the array on top turns.
    sx_, sy_ = -2.1, -1.65
    P += lattice("RadarTower", (0.32, 0.32), (0.18, 0.18), 0.1, 2.25, 3, 0.06, M["steel_high"], center=(sx_, sy_))
    P.append(c.box("RadarDeck", (0.5, 0.5, 0.06), (sx_, sy_, 2.28), M["steel_high"], bevel=0.005))
    P += sandbags("FlakSb", (-2.75, -0.6), (-2.75, 0.6), 2, M["sandbag"], seed=33)
    P += barrel("FlakDrum", (0.9, -2.5, 0.1), M["olive"], M["team"])
    P.append(c.box("AmmoCase", (0.5, 0.3, 0.22), (0.3, -2.5, 0.21), M["olive"], bevel=0.012))
    body = build_object(P, "FactoryFlak")

    A = [c.cylinder("ArrayHub", 0.12, 0.2, (0, 0, 0.1), M["steel_high"], segments=16),
         c.box("ArrayBoom", (1.4, 0.08, 0.08), (0, 0, 0.25), M["steel_high"], bevel=0.006)]
    A.append(c.box("Array", (1.5, 0.06, 0.34), (0, 0, 0.48), M["metal_high"], bevel=0.008))
    for k in range(4):
        A.append(c.box(f"ArrayRib{k}", (1.46, 0.09, 0.025), (0, 0, 0.36 + k * 0.08), M["team"] if k % 3 == 0 else M["steel_high"],
                       bevel=0.0))
    for s in (-1, 1):
        A.append(c.box(f"ArrayEnd{s}", (0.06, 0.12, 0.4), (0.75 * s, 0, 0.48), M["steel_high"], bevel=0.005))
    array = build_object(A, "RadarArray")
    array.location = (sx_, sy_, 2.31)
    array.rotation_mode = "XYZ"

    def anim(f):
        array.rotation_euler = (0, 0, f * math.pi / 8)

    return dict(objects=[body, array], frames=8, fps=8, anim=anim, footprint=[3, 3], height_m=2.6, smoke=smoke,
                lights=lights)


def coil(P, M, glow, name, x, y, h, r):
    """Giant Tesla coil standing on the pad: returns the world position of its glowing top."""
    P.append(c.box(f"{name}Foot", (r * 2.6, r * 2.6, 0.25), (x, y, 0.22), M["concrete"], bevel=0.02))
    P.append(c.cylinder(f"{name}Core", r * 0.45, h - 0.3, (x, y, 0.3 + (h - 0.3) / 2), M["dark"], segments=20, radius_top=r * 0.3))
    n = int(h / 0.32)
    for i in range(n):
        z = 0.5 + i * (h - 0.8) / (n - 1)
        P.append(c.cylinder(f"{name}Disc{i}", r * (1.0 - 0.45 * i / n), 0.1, (x, y, z), M["copper"], segments=28))
    P.append(ring(f"{name}Torus", r * 1.15, r * 0.7, 0.18, M["metal_high"], axis="Z"))
    P[-1].location = (x, y, h)
    P.append(sphere(f"{name}Ball", r * 0.5, (x, y, h + 0.3), glow, segs=20))
    return (x, y, h + 0.3)


def bolt(name, a, b, mat, seed):
    """One jagged bolt of lightning between two points, as a single object."""
    rnd = random.Random(seed)
    a, b = Vector(a), Vector(b)
    n = 7
    pts = [a.lerp(b, i / n) + Vector((rnd.uniform(-0.2, 0.2), rnd.uniform(-0.2, 0.2), rnd.uniform(-0.2, 0.2)))
           for i in range(1, n)]
    pts = [a] + pts + [b]
    return build_object([beam(f"{name}{i}", pts[i], pts[i + 1], 0.08, mat) for i in range(n)], name)


def build_factory_arc(M):
    """Arc works: a low copper-sheathed shed by the tank door and a yard of three giant Tesla coils, far taller than
    the shed, with capacitors between them. Animated: lightning jumps between the coils and their tips pulse
    (8 frames)."""
    lights, smoke = [], []
    M = repaint(M, walls=(0.3, 0.11, 0.035), roof=(0.03, 0.03, 0.03))
    M["copper"] = bake.weathered("Copper", "metal", (0.6, 0.27, 0.09), mud_height=-1.0)
    glow = plain("ArcGlow", (0.3, 0.75, 1.0), rough=0.2, emit=(0.3, 0.75, 1.0), strength=4.0)
    arc_mat = plain("Bolt", (0.6, 0.85, 1.0), rough=0.3, emit=(0.6, 0.85, 1.0), strength=12.0)
    P = pad((2.9, 2.9), M)
    x0, x1, y0, y1 = 0.0, 1.95, -1.25, 1.3
    hall(P, M, lights, x0, x1, y0, y1, wall_h=1.75, roof="flat", windows=False)
    tank_door(P, M, lights, x1)
    tips = [coil(P, M, glow, "CoilA", -1.85, 1.55, 4.3, 0.62), coil(P, M, glow, "CoilB", -1.85, -1.3, 3.2, 0.52),
            coil(P, M, glow, "CoilC", 0.75, 2.35, 2.9, 0.42)]
    lights += [[round(v, 3) for v in t] for t in tips]
    # Capacitor bank and cables between the coils and the shed.
    for i in range(4):
        for k in range(2):
            x, y = -1.9 + k * 0.5, -0.05 + i * 0.32 - 0.3
            P.append(c.cylinder(f"Cap{i}{k}", 0.14, 0.62, (x, y, 0.42), M["copper"], segments=14))
            P.append(c.cylinder(f"CapTop{i}{k}", 0.09, 0.04, (x, y, 0.74), glow, segments=12))
    P.append(beam("CableA", (-1.4, 0.4, 0.6), (x0, 0.4, 1.2), 0.08, M["rubber"]))
    P.append(beam("CableB", (-1.4, -0.3, 0.6), (x0, -0.3, 1.2), 0.08, M["rubber"]))
    P.append(c.box("RoofCap", (0.7, 1.2, 0.3), (1.0, 0.0, 2.2), M["steel_high"], bevel=0.015))
    P += hazard("YardHaz", (-1.3, -2.45, 0.14), 2.4, 0.08, "Y", M, n=12)
    body = build_object(P, "FactoryArc")
    pairs = ((0, 1), (0, 2), (1, 0), (2, 0))
    bolts = [bolt(f"Bolt{i}", tips[a], tips[b], arc_mat, 9 + i) for i, (a, b) in enumerate(pairs)]
    bsdf = next(n for n in glow.node_tree.nodes if n.type == "BSDF_PRINCIPLED")

    def anim(f):
        for i, ob in enumerate(bolts):
            ob.hide_render = i != f % 4
        bsdf.inputs["Emission Strength"].default_value = 2.5 + 3.0 * (0.5 + 0.5 * math.cos(2 * math.pi * f / 4))

    return dict(objects=[body] + bolts, frames=8, fps=8, anim=anim, footprint=[3, 3], height_m=4.6, smoke=smoke,
                lights=lights)


# --- Super Lab, Power Plant, airfields -----------------------------------------------------------------


def lathe(name, profile_rz, mat, segs=32, loc=(0.0, 0.0, 0.0)):
    """Surface of revolution about Z from an open (radius, z) profile; ends on the axis close it."""
    bm = bmesh.new()
    verts = [bm.verts.new((r, 0.0, z)) for r, z in profile_rz]
    edges = [bm.edges.new((verts[i], verts[i + 1])) for i in range(len(verts) - 1)]
    bmesh.ops.spin(bm, geom=verts + edges, cent=(0, 0, 0), axis=(0, 0, 1), angle=2 * math.pi, steps=segs,
                   use_duplicate=False)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = c._link(name, bm, mat, 0.0)
    for p in ob.data.polygons:
        p.use_smooth = True
    ob.location = Vector(loc)
    return ob


def paint_white(M):
    if "white" not in M:
        M["white"] = bake.weathered("PaintWhite", "insignia", (0.55, 0.54, 0.48), mud_height=0.05)
        M["yellow"] = bake.weathered("PaintYellow", "insignia", (0.6, 0.4, 0.03), mud_height=0.05)
    return M["white"]


def build_lab(M):
    """Super Lab: an armoured, chamfered research bunker with cooling fins down its flanks, a reactor dome on the
    roof glowing cyan through a steel cage, an energy coil tower at the north-east whose rings turn and glow,
    heavy blast doors on the east side (1.8 m) with a ramp where the Juggernauts roll out, hazard trim and a
    lattice antenna. Animated: the core pulses and the coil rings turn (8 looping frames)."""
    lights, smoke = [], []
    M = repaint(M, stone=(0.5, 0.5, 0.46))
    core = plain("ReactorCore", (0.1, 0.6, 0.85), rough=0.2, emit=(0.05, 0.65, 1.0), strength=3.0)
    coil_glow = plain("CoilGlow", (0.15, 0.6, 0.9), rough=0.2, emit=(0.1, 0.6, 1.0), strength=2.5)
    P = pad((2.9, 2.9), M)
    x0, x1, y0, y1, top = -2.35, 1.55, -1.9, 2.0, 1.95
    # Bunker: battered, chamfered concrete block with an armoured steel roof deck and parapet.
    ch = 0.45
    outline = [(x0 + ch, y0), (x1 - ch, y0), (x1, y0 + ch), (x1, y1 - ch), (x1 - ch, y1), (x0 + ch, y1), (x0, y1 - ch),
               (x0, y0 + ch)]
    P.append(c.poly_z("Bunker", outline, 0.1, top - 0.1, M["concrete"], top_scale=0.94, bevel=0.03))
    inner = [(x * 0.94 + (x0 + x1) * 0.03, y * 0.94 + (y0 + y1) * 0.03) for x, y in outline]
    P.append(c.poly_z("RoofDeck", inner, top, 0.08, M["steel_high"], top_scale=0.97, bevel=0.01))
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    # Roof edge: hazard band all round the parapet (south and east faces visible).
    P += hazard("RoofHazS", (cx, y0 + 0.1, top - 0.08), x1 - x0 - 2 * ch, 0.12, "Y", M, n=16)
    P += hazard("RoofHazE", (x1 - 0.1, cy, top - 0.08), y1 - y0 - 2 * ch, 0.12, "X", M, n=16)
    # Cooling fins down the south and west flanks.
    for i in range(11):
        x = x0 + ch + 0.15 + i * 0.27
        P.append(c.box(f"FinS{i}", (0.05, 0.28, 1.25), (x, y0 - 0.12, 0.85), M["metal"], bevel=0.0))
    P.append(c.box("FinRailS", (11 * 0.27, 0.32, 0.06), (x0 + ch + 0.15 + 5 * 0.27, y0 - 0.12, 1.5), M["steel"],
                   bevel=0.006))
    for i in range(10):
        y = y0 + ch + 0.2 + i * 0.27
        P.append(c.box(f"FinW{i}", (0.28, 0.05, 1.25), (x0 - 0.12, y, 0.85), M["metal"], bevel=0.0))
    # Team band and a lit observation slot on the south face.
    P.append(c.box("TeamBandS", (x1 - x0 - 2 * ch, 0.03, 0.14), (cx, y0 - 0.0, 0.32), M["team"], bevel=0.0))
    P.append(c.box("ObsSlot", (1.4, 0.04, 0.12), (cx - 0.3, y0 + 0.02, 1.62), M["screen"], bevel=0.0))
    # Blast doors on the east face, centred on y = 0: deep bay, two thick leaves slid half open, hazard frame,
    # lamps, a ramp out onto the pad.
    dw, dh = 1.8, 1.55
    P.append(c.box("BlastBay", (0.12, dw, dh), (x1 + 0.0, 0, 0.1 + dh / 2), M["void"], bevel=0.0))
    P.append(c.box("BayGlow", (0.02, dw * 0.8, 0.08), (x1 - 0.03, 0, 0.1 + dh - 0.12), M["screen"], bevel=0.0))
    for s in (-1, 1):
        P.append(c.box(f"BlastLeaf{s}", (0.2, dw * 0.32, dh), (x1 + 0.14, s * dw * 0.38, 0.1 + dh / 2), M["steel"],
                       bevel=0.02))
        for k in range(3):
            P.append(c.box(f"LeafRib{s}{k}", (0.04, dw * 0.3, 0.06), (x1 + 0.25, s * dw * 0.38, 0.4 + k * 0.45),
                           M["metal"], bevel=0.0))
        P += [c.box(f"BlastJamb{s}{i}", (0.24, 0.2, dh / 8), (x1 + 0.12, s * (dw / 2 + 0.12), 0.1 + (i + 0.5) * dh / 8),
                    M["team"] if i % 2 == 0 else M["dark"], bevel=0.0) for i in range(8)]
    P.append(c.box("BlastHeader", (0.3, dw + 0.5, 0.26), (x1 + 0.12, 0, 0.1 + dh + 0.13), M["steel_high"], bevel=0.02))
    P += hazard("HeaderHaz", (x1 + 0.28, 0, 0.1 + dh + 0.13), dw + 0.4, 0.16, "X", M, n=11)
    P += lamp("BlastLampL", (x1 + 0.3, -0.75, 0.1 + dh + 0.36), M, facing=(1, 0, 0), lights=lights)
    P += lamp("BlastLampR", (x1 + 0.3, 0.75, 0.1 + dh + 0.36), M, facing=(1, 0, 0), lights=lights)
    P.append(c.profile_x("Ramp", [(-1.0, 0.1), (1.0, 0.1), (1.0, 0.17), (-1.0, 0.17)], 1.1, M["concrete"],
                         x=x1 + 0.75, bevel=0.01))
    for i in range(8):
        P.append(c.box(f"RampGroove{i}", (0.02, 1.8, 0.01), (x1 + 0.3 + i * 0.12, 0, 0.175), M["dark"], bevel=0.0))
    # Roof: reactor dome on a collar in a steel cage (the core glows through), pipes to the coil tower.
    rx, ry = -0.7, 0.35
    P.append(c.cylinder("DomeCollar", 0.95, 0.22, (rx, ry, top + 0.17), M["steel_high"], segments=36))
    P.append(ring("DomeTeam", 0.96, 0.9, 0.1, M["team"], axis="Z"))
    P[-1].location = (rx, ry, top + 0.2)
    P.append(c.cylinder("DomeRim", 0.82, 0.06, (rx, ry, top + 0.31), M["metal_high"], segments=36))
    for k in range(10):
        a = k * 2 * math.pi / 10
        pts = [(rx + 0.84 * math.cos(a) * math.cos(t), ry + 0.84 * math.sin(a) * math.cos(t), top + 0.32 + 0.84 * math.sin(t))
               for t in (0.0, 0.5, 1.0, 1.35)]
        for j in range(3):
            P.append(beam(f"Cage{k}{j}", pts[j], pts[j + 1], 0.045, M["steel_high"]))
    P.append(ring("CageHoop", 0.66, 0.6, 0.05, M["steel_high"], axis="Z"))
    P[-1].location = (rx, ry, top + 0.32 + 0.84 * math.sin(0.9))
    P.append(c.cylinder("CageCap", 0.22, 0.08, (rx, ry, top + 1.15), M["steel_high"], segments=20))
    P.append(c.cylinder("CageBeacon", 0.04, 0.06, (rx, ry, top + 1.22), M["redlight"], segments=10))
    lights.append([rx, ry, round(top + 1.22, 3)])
    lights.append([rx, ry, round(top + 0.75, 3)])
    # Coil tower at the north-east roof corner (the rings are animated below).
    kx, ky = 0.85, 1.35
    P.append(c.box("CoilBase", (0.6, 0.6, 0.2), (kx, ky, top + 0.18), M["steel_high"], bevel=0.015))
    P.append(c.cylinder("CoilCore", 0.11, 1.5, (kx, ky, top + 1.0), M["metal_high"], segments=16, radius_top=0.07))
    P.append(sphere("CoilBall", 0.17, (kx, ky, top + 1.85), coil_glow, segs=20))
    lights.append([kx, ky, round(top + 1.85, 3)])
    for k in range(3):
        a = k * 2 * math.pi / 3 + 0.4
        P.append(beam(f"CoilStay{k}", (kx + 0.28 * math.cos(a), ky + 0.28 * math.sin(a), top + 0.2),
                      (kx, ky, top + 0.9), 0.03, M["metal_high"]))
    P.append(c.cylinder("ConduitA", 0.06, 1.2, ((rx + kx) / 2 + 0.2, ry + 0.55, top + 0.2), M["rust"], axis="X",
                        segments=12, rot=(0, 0, 38)))
    # Lattice antenna at the north-west, AC units and a roof hatch, team roof square.
    P += lattice("Antenna", (0.12, 0.12), (0.05, 0.05), top, top + 2.0, 4, 0.035, M["steel_high"], center=(-1.95, 1.6))
    P.append(c.cylinder("AntennaBeacon", 0.035, 0.06, (-1.95, 1.6, top + 2.04), M["redlight"], segments=10))
    lights.append([-1.95, 1.6, round(top + 2.04, 3)])
    P.append(c.box("AC", (0.42, 0.34, 0.26), (0.65, -1.2, top + 0.2), M["sheet"], bevel=0.015))
    P.append(c.cylinder("ACFan", 0.11, 0.02, (0.65, -1.2, top + 0.34), M["dark"], segments=14))
    P.append(c.box("RoofTeam", (0.6, 0.6, 0.01), (-1.75, -1.15, top + 0.09), M["team"], bevel=0.0))
    P.append(c.box("RoofTeamIn", (0.4, 0.4, 0.012), (-1.75, -1.15, top + 0.092), M["dark"], bevel=0.0))
    # Yard: coolant drums, a cable drum, sandbags on the south-west, a lit bollard; the south-east stays clear.
    P += barrel("LabDrum", (-2.55, -1.5, 0.1), M["tankpaint"], M["team"])
    P += barrel("LabDrum2", (-2.55, -2.1, 0.1), M["rust"], M["metal"])
    P.append(c.cylinder("CableDrum", 0.24, 0.22, (-1.4, -2.45, 0.34), M["wood"], axis="Y", segments=18))
    P += sandbags("LabSb", (-2.75, 0.2), (-2.75, 1.6), 2, M["sandbag"], seed=41)
    P.append(jersey("LabJersey", (2.4, 2.4, 0.1), 0, M["concrete"]))
    body = build_object(P, "Lab")

    # Animated coil rings: three glowing rings on spokes, turning (symmetric every 120 degrees).
    R = []
    for k, (z, r) in enumerate(((0.0, 0.34), (0.42, 0.27), (0.8, 0.2))):
        rg = ring(f"CoilRing{k}", r, r - 0.05, 0.06, coil_glow, axis="Z")
        rg.location = (0, 0, z)
        R.append(rg)
        for s in range(3):
            a = s * 2 * math.pi / 3 + k * 0.5
            R.append(beam(f"CoilSpoke{k}{s}", (0, 0, z), (r * math.cos(a), r * math.sin(a), z), 0.025, M["metal_high"]))
            R.append(c.box(f"CoilPod{k}{s}", (0.07, 0.07, 0.07), (r * math.cos(a), r * math.sin(a), z), M["team"],
                           bevel=0.006))
    rings = build_object(R, "CoilRings")
    rings.location = (kx, ky, top + 0.65)
    rings.rotation_mode = "XYZ"
    # The glowing core under the cage.
    dome = sphere("Core", 0.72, (0, 0, 0), core, segs=32)
    dome = build_object([dome], "ReactorDome")
    dome.location = (rx, ry, top + 0.32)
    dome.scale = (1.0, 1.0, 0.82)
    frames = 8
    bsdf_core = next(n for n in core.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf_coil = next(n for n in coil_glow.node_tree.nodes if n.type == "BSDF_PRINCIPLED")

    def anim(f):
        rings.rotation_euler = (0, 0, f * (2 * math.pi / 3) / frames)
        pulse = 0.5 + 0.5 * math.cos(2 * math.pi * f / frames)
        bsdf_core.inputs["Emission Strength"].default_value = 1.6 + 2.4 * pulse
        bsdf_coil.inputs["Emission Strength"].default_value = 1.5 + 2.5 * (1.0 - pulse)

    return dict(objects=[body, rings, dome], frames=frames, fps=8, anim=anim, footprint=[3, 3], height_m=3.2,
                smoke=smoke, lights=lights)


def build_power(M):
    """Power plant: two squat hyperbolic cooling towers (steam rises from their tops), a diesel generator hall
    with a radiator fan on its roof, a transformer yard with finned transformers, insulator stacks and a small
    lattice pylon carrying cables. Animated: the radiator fan turns (8 looping frames)."""
    lights, smoke = [], []
    M = repaint(M, walls=(0.32, 0.4, 0.03), roof=(0.06, 0.07, 0.03), tanks=(0.32, 0.4, 0.03))
    P = pad((1.9, 1.9), M)
    # Cooling towers: concrete hyperboloids with a team band, a dark throat and steel ladders.
    for i, (tx, ty, h, rb) in enumerate(((-0.95, 0.85, 3.1, 0.78), (0.75, 1.05, 2.7, 0.66))):
        prof = [(rb, 0.1), (rb * 0.86, h * 0.3), (rb * 0.66, h * 0.72), (rb * 0.68, h * 0.9), (rb * 0.74, h)]
        shell = lathe(f"Tower{i}", prof, M["concrete"], segs=40, loc=(tx, ty, 0))
        mod = shell.modifiers.new("Solid", "SOLIDIFY")
        mod.thickness = 0.06
        P.append(shell)
        P.append(c.cylinder(f"TowerThroat{i}", rb * 0.7, 0.02, (tx, ty, h - 0.25), M["void"], segments=40))
        P.append(ring(f"TowerBand{i}", rb * 0.72 + 0.02, rb * 0.66, 0.16, M["team"], axis="Z"))
        P[-1].location = (tx, ty, h * 0.82)
        P.append(ring(f"TowerLip{i}", rb * 0.76, rb * 0.7, 0.06, M["metal_high"], axis="Z"))
        P[-1].location = (tx, ty, h - 0.02)
        for k in range(8):  # stilts at the base
            a = k * math.pi / 4
            P.append(c.box(f"TowerLeg{i}{k}", (0.1, 0.1, 0.3), (tx + rb * math.cos(a), ty + rb * math.sin(a), 0.2),
                           M["concrete_dark"], bevel=0.005))
        P.append(c.cylinder(f"TowerBeacon{i}", 0.035, 0.06, (tx + rb * 0.74, ty, h + 0.03), M["redlight"], segments=10))
        lights.append([round(tx + rb * 0.74, 3), ty, round(h + 0.03, 3)])
        smoke.append([tx, ty, round(h + 0.1, 3)])
    # Generator hall at the south-west, roof radiator (fan animated), exhaust stack.
    gx0, gx1, gy0, gy1, gh = -1.75, 0.15, -1.6, -0.15, 1.1
    P.append(c.box("GenHall", (gx1 - gx0, gy1 - gy0, gh), ((gx0 + gx1) / 2, (gy0 + gy1) / 2, 0.1 + gh / 2),
                   M["sheet"], bevel=0.02))
    P.append(c.box("GenRoof", (gx1 - gx0 + 0.12, gy1 - gy0 + 0.12, 0.08), ((gx0 + gx1) / 2, (gy0 + gy1) / 2, gh + 0.14),
                   M["roof"], bevel=0.0))
    P.append(c.box("GenTeam", (gx1 - gx0, 0.02, 0.12), ((gx0 + gx1) / 2, gy0 - 0.005, gh - 0.1), M["team"], bevel=0.0))
    for i in range(4):
        P.append(c.box(f"GenLouvre{i}", (0.34, 0.03, 0.05), (gx0 + 0.35 + i * 0.42, gy0 - 0.01, 0.55), M["dark"],
                       bevel=0.0))
    P.append(c.box("GenDoor", (0.4, 0.04, 0.75), (gx1 - 0.35, gy0 - 0.01, 0.48), M["steel"], bevel=0.006))
    P += hazard("GenDoorHaz", (gx1 - 0.35, gy0 - 0.02, 0.9), 0.5, 0.07, "Y", M, n=5)
    P += lamp("GenLamp", (gx1 - 0.35, gy0 - 0.08, 1.0), M, lights=lights)
    fx, fy = -1.1, -0.88
    P.append(c.box("RadiatorBox", (0.8, 0.8, 0.22), (fx, fy, gh + 0.29), M["steel_high"], bevel=0.015))
    P.append(c.cylinder("FanShroud", 0.34, 0.06, (fx, fy, gh + 0.43), M["metal_high"], segments=28))
    P.append(c.cylinder("FanHole", 0.31, 0.02, (fx, fy, gh + 0.45), M["void"], segments=28))
    P.append(c.cylinder("Exhaust", 0.07, 1.0, (gx1 - 0.25, gy1 - 0.25, gh + 0.6), M["rust"], segments=12))
    P.append(c.cylinder("ExhaustCap", 0.09, 0.05, (gx1 - 0.25, gy1 - 0.25, gh + 1.12), M["metal_high"], segments=12))
    smoke.append([round(gx1 - 0.25, 3), round(gy1 - 0.25, 3), round(gh + 1.15, 3)])
    # Transformer yard on the east: two finned transformers with insulator stacks, a lattice pylon, cables, fence.
    for i, (x, y) in enumerate(((1.15, -0.95), (1.15, -0.05))):
        P.append(c.box(f"Xfmr{i}", (0.55, 0.6, 0.6), (x, y, 0.4), M["tankpaint"], bevel=0.02))
        for k in range(6):
            P.append(c.box(f"XfmrFin{i}{k}", (0.12, 0.025, 0.48), (x + 0.33, y - 0.25 + k * 0.1, 0.38), M["metal"],
                           bevel=0.0))
        P.append(c.box(f"XfmrTeam{i}", (0.02, 0.4, 0.1), (x - 0.28, y, 0.55), M["team"], bevel=0.0))
        for k in range(3):
            ix = x - 0.15 + k * 0.15
            for d in range(4):
                P.append(c.cylinder(f"Ins{i}{k}{d}", 0.05, 0.03, (ix, y, 0.74 + d * 0.06), M["tankpaint"], segments=12))
            P.append(c.cylinder(f"InsRod{i}{k}", 0.015, 0.3, (ix, y, 0.85), M["metal_high"], segments=6))
    P += lattice("Pylon", (0.25, 0.25), (0.08, 0.08), 0.1, 2.4, 4, 0.04, M["steel_high"], center=(1.45, 0.95))
    P.append(c.box("PylonArm", (0.9, 0.05, 0.05), (1.45, 0.95, 2.2), M["metal_high"], bevel=0.0))
    for s in (-1, 1):
        for d in range(3):
            P.append(c.cylinder(f"PylonIns{s}{d}", 0.035, 0.03, (1.45 + 0.4 * s, 0.95, 2.13 - d * 0.05), M["tankpaint"],
                                segments=10))
        P.append(beam(f"Cable{s}", (1.45 + 0.4 * s, 0.95, 2.05), (1.0 + 0.15 * s, -0.05, 0.9), 0.015, M["dark"],
                      round_=True))
        P.append(beam(f"CableB{s}", (1.45 + 0.4 * s, 0.95, 2.05), (1.45 + 0.6 * s, 1.9, 1.6), 0.015, M["dark"],
                      round_=True))
    P.append(beam("CableGen", (1.0, -0.95, 0.9), (gx1, -0.95, 0.9), 0.02, M["dark"], round_=True))
    for i in range(5):  # low chain-link posts round the yard
        P.append(beam(f"FencePost{i}", (1.75, -1.6 + i * 0.4, 0.1), (1.75, -1.6 + i * 0.4, 0.55), 0.03, M["metal"]))
    P.append(c.box("FenceRail", (0.02, 1.6, 0.02), (1.75, -0.8, 0.52), M["metal"], bevel=0.0))
    P.append(c.box("Danger", (0.02, 0.24, 0.18), (1.76, -0.6, 0.38), M["team"], bevel=0.0))
    P += barrel("PwrDrum", (0.45, -1.55, 0.1), M["rust"], M["metal"])
    body = build_object(P, "Power")

    F = [c.cylinder("FanHub", 0.06, 0.05, (0, 0, 0), M["metal_high"], segments=12)]
    for k in range(4):
        a = k * 90
        F.append(c.box(f"FanBlade{k}", (0.27, 0.08, 0.012), (0.15 * math.cos(math.radians(a)),
                                                            0.15 * math.sin(math.radians(a)), 0), M["steel_high"],
                       bevel=0.0, rot=(18, 0, a)))
    fan = build_object(F, "Fan")
    fan.location = (fx, fy, gh + 0.42)
    fan.rotation_mode = "XYZ"

    def anim(f):
        fan.rotation_euler = (0, 0, f * (math.pi / 2) / 8)

    return dict(objects=[body, fan], frames=8, fps=8, anim=anim, footprint=[2, 2], height_m=3.1, smoke=smoke,
                lights=lights)


def quonset(P, M, lights, name, x0, x1, y0, y1, wall, rise, door_frac=0.8):
    """Curved-roof hangar along x, open toward the south (y0) with half-open door leaves and a dark interior."""
    cy = (y0 + y1) / 2
    hy = (y1 - y0) / 2
    arc = [(cy - hy * math.cos(t), wall + rise * math.sin(t)) for t in [i * math.pi / 12 for i in range(13)]]
    outline = [(y0, 0.1), (y1, 0.1), (y1, wall)] + arc[::-1][1:-1] + [(y0, wall)]
    P.append(c.profile_x(f"{name}Shell", outline, x1 - x0, M["roof"], x=(x0 + x1) / 2, bevel=0.0))
    # Ribs over the roof.
    n = max(3, int((x1 - x0) / 0.6))
    for i in range(n + 1):
        x = x0 + i * (x1 - x0) / n
        for j in range(12):
            a, b = arc[j], arc[j + 1]
            P.append(beam(f"{name}Rib{i}{j}", (x, a[0], a[1] + 0.02), (x, b[0], b[1] + 0.02), 0.04, M["steel_high"]))
    # Gable ends.
    for s, x in (("W", x0), ("E", x1)):
        P.append(c.profile_x(f"{name}Gable{s}", outline, 0.06, M["sheet_rust" if s == "W" else "sheet"], x=x,
                             bevel=0.0))
    # South opening: dark bay inside the arch, two door leaves pushed aside, team band over the opening.
    dw = (x1 - x0) * door_frac
    dh = wall + rise * 0.72
    P.append(c.box(f"{name}Bay", (dw, 0.05, dh - 0.1), ((x0 + x1) / 2, y0 + 0.03, 0.1 + (dh - 0.1) / 2), M["void"],
                   bevel=0.0))
    for s in (-1, 1):
        P.append(c.box(f"{name}Leaf{s}", (dw * 0.22, 0.06, dh - 0.15),
                       ((x0 + x1) / 2 + s * (dw / 2 - dw * 0.1), y0 - 0.05, 0.1 + (dh - 0.15) / 2), M["sheet_rust"],
                       bevel=0.0))
    P.append(c.box(f"{name}TeamBand", (dw + 0.2, 0.04, 0.14), ((x0 + x1) / 2, y0 - 0.03, dh + 0.05), M["team"],
                   bevel=0.0))
    P += hazard(f"{name}Sill", ((x0 + x1) / 2, y0 - 0.06, 0.16), dw, 0.1, "Y", M)
    P += lamp(f"{name}Lamp", ((x0 + x1) / 2, y0 - 0.1, dh + 0.25), M, lights=lights)
    # Roof team stripe along the crest.
    P.append(c.box(f"{name}RoofTeam", (x1 - x0 - 0.3, 0.35, 0.02), ((x0 + x1) / 2, cy, wall + rise + 0.03), M["team"],
                   bevel=0.0))


def airstrip(P, M, y_mid, width, seed):
    """Cracked concrete strip across the footprint (east-west) with painted centre dashes and threshold bars."""
    white = paint_white(M)
    rnd = random.Random(seed)
    P.append(c.box("Strip", (6.0, width, 0.06), (0, y_mid, 0.03), M["concrete_dark"], bevel=0.01))
    for s in (-1, 1):
        P.append(c.box(f"StripEdge{s}", (6.0, 0.05, 0.004), (0, y_mid + s * (width / 2 - 0.08), 0.062), white,
                       bevel=0.0))
    for i in range(7):
        P.append(c.box(f"Dash{i}", (0.45, 0.07, 0.004), (-2.6 + i * 0.86, y_mid, 0.062), white, bevel=0.0))
    for s in (-1, 1):
        for k in range(4):
            P.append(c.box(f"Thresh{s}{k}", (0.32, 0.08, 0.004), (s * 2.7, y_mid - 0.36 + k * 0.24, 0.062), white,
                           bevel=0.0))
    for i in range(14):  # cracks and oil stains
        x, y = rnd.uniform(-2.8, 2.8), y_mid + rnd.uniform(-width / 2 + 0.1, width / 2 - 0.1)
        P.append(c.box(f"Crack{i}", (rnd.uniform(0.2, 0.7), 0.012, 0.004), (x, y, 0.063), M["dark"], bevel=0.0,
                       rot=(0, 0, rnd.uniform(-60, 60))))
    for i in range(4):
        x, y = rnd.uniform(-2.5, 2.5), y_mid + rnd.uniform(-0.3, 0.3)
        P.append(c.cylinder(f"Oil{i}", rnd.uniform(0.12, 0.25), 0.004, (x, y, 0.062), M["soot"], segments=14, bevel=0.0))


def fuel_bowser(P, M, x, y, yaw=0.0):
    """Small fuel trailer: tank on a two-axle chassis with a tow bar."""
    def at(dx, dy):
        a = math.radians(yaw)
        return (x + dx * math.cos(a) - dy * math.sin(a), y + dx * math.sin(a) + dy * math.cos(a))
    P.append(c.box("BowserChassis", (0.9, 0.36, 0.06), (*at(0, 0), 0.25), M["steel"], bevel=0.005, rot=(0, 0, yaw)))
    P.append(c.cylinder("BowserTank", 0.2, 0.8, (*at(0, 0), 0.48), M["tankpaint"], axis="X", segments=20,
                        rot=(0, 0, yaw)))
    P.append(c.cylinder("BowserBand", 0.205, 0.08, (*at(0.15, 0), 0.48), M["team"], axis="X", segments=20,
                        rot=(0, 0, yaw)))
    P.append(c.cylinder("BowserHatch", 0.06, 0.06, (*at(-0.1, 0), 0.7), M["metal_high"], segments=10))
    for dx in (-0.28, 0.28):
        for s in (-1, 1):
            P.append(c.cylinder(f"BowserWheel{dx}{s}", 0.11, 0.07, (*at(dx, 0.2 * s), 0.12), M["rubber"], axis="Y",
                                segments=14, rot=(0, 0, yaw)))
    P.append(beam("BowserTow", (*at(0.45, 0), 0.22), (*at(0.75, 0), 0.12), 0.04, M["metal"]))
    P.append(c.cylinder("BowserHose", 0.04, 0.12, (*at(-0.47, 0), 0.4), M["rubber"], axis="X", segments=10,
                        rot=(0, 0, yaw)))


def windsock(P, M, lights, x, y, h=1.6):
    white = paint_white(M)
    P.append(beam("SockPole", (x, y, 0.0), (x, y, h), 0.04, M["steel_high"], round_=True))
    for k in range(4):  # cone of team / white bands blowing west
        r0, r1 = 0.1 - k * 0.018, 0.1 - (k + 1) * 0.018
        P.append(c.cylinder(f"Sock{k}", r0, 0.16, (x - 0.1 - k * 0.16, y, h - 0.06 - k * 0.025),
                            M["team"] if k % 2 == 0 else white, axis="X", segments=14, radius_top=r1,
                            rot=(0, 0, 180)))
    P.append(c.cylinder("SockLight", 0.03, 0.05, (x, y, h + 0.04), M["redlight"], segments=10))
    lights.append([x, y, round(h + 0.04, 3)])


def build_airfield_bomber(M):
    """Bomber airfield: a big curved-roof hangar on the north half (~2.4 m), a cracked strip with painted marks
    across the middle, a sandbagged bomb dump at the north-east, a fuel bowser, crates and a windsock. The south
    edge stays flat for the game's runway lights."""
    lights, smoke = [], []
    P = []
    airstrip(P, M, -0.75, 1.5, seed=5)
    # Apron in front of the hangar.
    P.append(c.box("Apron", (3.8, 1.0, 0.05), (-0.6, 0.55, 0.025), M["concrete"], bevel=0.01))
    quonset(P, M, lights, "Hangar", -2.75, 1.25, 1.05, 2.85, 1.05, 1.3)
    # Bomb dump: sandbag horseshoe with stacked bombs on pallets, a hazard sign.
    bx, by = 2.15, 1.8
    P += sandbags("DumpSbN", (bx - 0.7, by + 0.85), (bx + 0.7, by + 0.85), 3, M["sandbag"], seed=51)
    P += sandbags("DumpSbE", (bx + 0.75, by - 0.6), (bx + 0.75, by + 0.8), 3, M["sandbag"], seed=52)
    P += sandbags("DumpSbW", (bx - 0.75, by - 0.4), (bx - 0.75, by + 0.8), 3, M["sandbag"], seed=53)
    for row in range(2):
        P.append(c.box(f"Pallet{row}", (0.95, 0.55, 0.06), (bx, by - 0.1 + row * 0.62, 0.05), M["wood"], bevel=0.005))
        for layer in range(2 if row == 0 else 1):
            for k in range(3 - layer):
                y = by - 0.1 + row * 0.62
                xk = bx - 0.27 + (k + 0.5 * layer) * 0.27
                z = 0.17 + layer * 0.2
                P.append(c.cylinder(f"Bomb{row}{layer}{k}", 0.1, 0.42, (xk, y, z), M["olive"], axis="Y", segments=16))
                P.append(c.cylinder(f"BombNose{row}{layer}{k}", 0.1, 0.1, (xk, y + 0.26, z), M["olive"], axis="Y",
                                    segments=16, radius_top=0.03))
                P.append(c.cylinder(f"BombBand{row}{layer}{k}", 0.102, 0.04, (xk, y + 0.08, z), M["team"], axis="Y",
                                    segments=16))
                P.append(c.box(f"BombFin{row}{layer}{k}", (0.22, 0.06, 0.02), (xk, y - 0.24, z), M["metal"],
                               bevel=0.0))
    P.append(c.box("DumpSign", (0.3, 0.02, 0.22), (bx - 0.75, by - 0.5, 0.45), M["team"], bevel=0.0))
    P.append(beam("DumpSignPost", (bx - 0.75, by - 0.49, 0.0), (bx - 0.75, by - 0.49, 0.35), 0.03, M["metal"]))
    fuel_bowser(P, M, 2.0, 0.45, yaw=-10)
    P.append(c.box("Crate1", (0.36, 0.3, 0.26), (-2.55, 0.55, 0.15), M["olive"], bevel=0.012, rot=(0, 0, 8)))
    P.append(c.box("Crate2", (0.3, 0.26, 0.22), (-2.5, 0.55, 0.39), M["olive"], bevel=0.012, rot=(0, 0, -5)))
    P += barrel("AfDrum", (-2.0, 0.55, 0.0), M["rust"], M["metal"])
    P += barrel("AfDrum2", (-1.7, 0.6, 0.0), M["tankpaint"], M["team"])
    windsock(P, M, lights, 2.7, 0.45, h=1.6)
    return dict(objects=[build_object(P, "AirfieldBomber")], frames=1, fps=0, anim=None, footprint=[3, 3],
                height_m=2.4, smoke=smoke, lights=lights)


def helipad(P, M, lights, name, x, y, r=0.82):
    white = paint_white(M)
    P.append(c.cylinder(f"{name}Pad", r, 0.08, (x, y, 0.04), M["concrete"], segments=40))
    P.append(ring(f"{name}Ring", r - 0.08, r - 0.15, 0.01, white, axis="Z"))
    P[-1].location = (x, y, 0.085)
    P.append(ring(f"{name}TeamRing", r - 0.2, r - 0.25, 0.01, M["team"], axis="Z"))
    P[-1].location = (x, y, 0.086)
    for s in (-1, 1):
        P.append(c.box(f"{name}H{s}", (0.08, 0.5, 0.006), (x + 0.17 * s, y, 0.085), white, bevel=0.0))
    P.append(c.box(f"{name}Hbar", (0.34, 0.08, 0.006), (x, y, 0.085), white, bevel=0.0))
    for k in range(4):
        a = k * math.pi / 2 + math.pi / 4
        P.append(c.cylinder(f"{name}Light{k}", 0.035, 0.05, (x + r * 0.95 * math.cos(a), y + r * 0.95 * math.sin(a), 0.1),
                            M["light"], segments=10))
    lights.append([x, y, 0.1])


def build_airfield_gunship(M):
    """Gunship airfield: an open concrete heliport, nothing like the bomber field's hangar and strip. Three big
    helipads, a control tower on legs with a round glass cab, a rack of spare rotor blades, a fuel bowser, crates
    and a windsock. The south edge stays flat for the game's runway lights."""
    lights, smoke = [], []
    white = paint_white(M)
    P = [c.box("Apron", (5.9, 5.9, 0.05), (0, 0, 0.025), M["concrete_dark"], bevel=0.01)]
    helipad(P, M, lights, "PadA", -1.45, -1.45, r=1.3)
    helipad(P, M, lights, "PadB", 1.45, -1.45, r=1.3)
    helipad(P, M, lights, "PadC", 1.45, 1.45, r=1.3)
    # Control tower at the north-west: four braced legs, a wide round glass cab, a team roof, a mast.
    tx, ty, tz, tr = -1.5, 1.5, 2.7, 0.8
    for sx_ in (-1, 1):
        for sy_ in (-1, 1):
            P.append(beam(f"TowerLeg{sx_}{sy_}", (tx + sx_ * 0.75, ty + sy_ * 0.75, 0.05), (tx + sx_ * 0.3, ty + sy_ * 0.3, tz), 0.1,
                          M["steel_high"]))
    for z, h in ((0.9, 0.56), (1.8, 0.4)):
        for k in range(4):
            a = k * math.pi / 2 + math.pi / 4
            b = a + math.pi / 2
            r = h * math.sqrt(2)
            P.append(beam(f"TowerTie{z}{k}", (tx + r * math.cos(a), ty + r * math.sin(a), z), (tx + r * math.cos(b), ty + r * math.sin(b), z),
                          0.05, M["steel_high"]))
    P.append(c.cylinder("TowerFloor", tr + 0.1, 0.12, (tx, ty, tz), white, segments=32))
    P.append(c.cylinder("TowerCab", tr, 0.5, (tx, ty, tz + 0.3), M["glass"], segments=32))
    P.append(c.cylinder("TowerRoof", tr + 0.18, 0.1, (tx, ty, tz + 0.6), M["team"], segments=32, radius_top=tr * 0.7))
    for k in range(10):
        a = k * math.pi / 5
        P.append(c.box(f"TowerPost{k}", (0.04, 0.04, 0.5), (tx + tr * math.cos(a), ty + tr * math.sin(a), tz + 0.3), white, bevel=0.0))
    P.append(beam("TowerMast", (tx, ty, tz + 0.65), (tx, ty, tz + 1.5), 0.03, M["metal_high"], round_=True))
    P.append(c.cylinder("TowerBeacon", 0.04, 0.06, (tx, ty, tz + 1.52), M["redlight"], segments=10))
    lights.append([tx, ty, round(tz + 1.52, 3)])
    # Rotor blade rack between the pads, along the middle of the field.
    rx, ry = -0.15, 0.2
    for s in (-1, 1):
        P.append(beam(f"TrestleA{s}", (rx + 0.75 * s, ry - 0.2, 0.0), (rx + 0.75 * s, ry, 0.5), 0.04, M["steel"]))
        P.append(beam(f"TrestleB{s}", (rx + 0.75 * s, ry + 0.2, 0.0), (rx + 0.75 * s, ry, 0.5), 0.04, M["steel"]))
    for k in range(3):
        P.append(c.box(f"Blade{k}", (1.9, 0.12, 0.025), (rx, ry - 0.12 + k * 0.12, 0.52 + k * 0.03), M["dark"], bevel=0.004))
        P.append(c.box(f"BladeTip{k}", (0.12, 0.125, 0.027), (rx + 0.92, ry - 0.12 + k * 0.12, 0.52 + k * 0.03), M["team"], bevel=0.0))
    fuel_bowser(P, M, 0.0, 2.45, yaw=5)
    P.append(c.box("Crate1", (0.36, 0.3, 0.26), (-0.45, -2.6, 0.15), M["olive"], bevel=0.012, rot=(0, 0, 8)))
    P.append(c.box("RocketCrate", (0.5, 0.24, 0.18), (0.1, -2.6, 0.12), M["olive"], bevel=0.01, rot=(0, 0, -4)))
    P.append(c.box("RocketCrateBand", (0.1, 0.245, 0.185), (0.1, -2.6, 0.12), M["team"], bevel=0.0, rot=(0, 0, -4)))
    P += barrel("AfDrum", (-0.1, -0.85, 0.0), M["rust"], M["metal"])
    windsock(P, M, lights, 2.75, -0.05, h=1.5)
    return dict(objects=[build_object(P, "AirfieldGunship")], frames=1, fps=0, anim=None, footprint=[3, 3],
                height_m=4.2, smoke=smoke, lights=lights)


BUILDERS = {"hq": build_hq, "factory": build_factory, "mine": build_mine, "radar": build_radar, "tech": build_tech,
            "factory_battle": build_factory_battle, "factory_flame": build_factory_flame,
            "factory_siege": build_factory_siege, "factory_flak": build_factory_flak, "factory_arc": build_factory_arc,
            "lab": build_lab, "power": build_power, "airfield_bomber": build_airfield_bomber,
            "airfield_gunship": build_airfield_gunship}

# --- Rendering ----------------------------------------------------------------------------------------


def _axes():
    """Camera right / up axes and the sun's travel direction, as render_setup sets them up."""
    rot = Euler((math.radians(90 - render_setup.ELEVATION), 0, math.radians(render_setup.YAW))).to_matrix()
    sun = Euler((math.radians(45), 0, math.radians(-40 + render_setup.YAW))).to_matrix() @ Vector((0, 0, -1))
    return rot.col[0], rot.col[1], sun


def fit_frame(objects, frames, anim, margin=MARGIN_PX):
    """Frame size (px) and camera target that contain every frame's geometry and its ground shadow."""
    R, U, L = _axes()
    lo, hi = [1e9, 1e9], [-1e9, -1e9]
    for f in range(frames):
        if anim:
            anim(f)
        bpy.context.view_layer.update()
        for ob in objects:
            mw = ob.matrix_world
            for v in ob.data.vertices:
                p = mw @ v.co
                pts = [p]
                if p.z > 0.01:
                    pts.append(p - L * (p.z / L.z))
                for q in pts:
                    r, u = q.dot(R), q.dot(U)
                    lo[0], lo[1] = min(lo[0], r), min(lo[1], u)
                    hi[0], hi[1] = max(hi[0], r), max(hi[1], u)
    w = int(math.ceil(((hi[0] - lo[0]) * PPM + 2 * margin) / 4) * 4)
    h = int(math.ceil(((hi[1] - lo[1]) * PPM + 2 * margin) / 4) * 4)
    rc, uc = (lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2
    target = R * rc + U * uc
    anchor = [round(w / 2 - rc * PPM, 2), round(h / 2 + uc * PPM, 2)]
    return w, h, tuple(target), anchor


def set_team(objects, M, team):
    allteam = set(M["teams"].values())
    for ob in objects:
        for slot in ob.material_slots:
            if slot.material in allteam:
                slot.material = M["teams"][team]


def pack(paths, w, h, out_path, normals=False):
    import numpy as np

    n = len(paths)
    cols = min(n, PER_ROW)
    rows = math.ceil(n / PER_ROW)
    sheet = np.zeros((rows * h, cols * w, 4), dtype=np.float32)
    for i, p in enumerate(paths):
        img = bpy.data.images.load(p)
        if normals:
            img.colorspace_settings.name = "Non-Color"
        px = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
        if normals:
            px = render_setup.fill_normals(px)
        else:
            # The frame is fitted with a margin, so its border is empty; clear the faint denoiser / shadow
            # catcher fringe that can appear on the outermost pixels.
            px[:3, :, 3] = px[-3:, :, 3] = px[:, :3, 3] = px[:, -3:, 3] = 0.0
        bpy.data.images.remove(img)
        r, col = divmod(i, PER_ROW)
        y0 = (rows - 1 - r) * h  # Blender pixel rows run bottom-up
        sheet[y0:y0 + h, col * w:(col + 1) * w] = px
    out = bpy.data.images.new("Sheet", cols * w, rows * h, alpha=True, is_data=normals)
    out.pixels = sheet.ravel()
    out.filepath_raw = out_path
    out.file_format = "PNG"
    out.save()
    bpy.data.images.remove(out)
    print("SHEET", out_path)


def render_building(name, out_dir):
    t0 = time.time()
    c.reset_scene()
    M = materials()
    spec = BUILDERS[name](M)
    objects, frames, anim = spec["objects"], spec["frames"], spec["anim"]
    w, h, target, anchor = fit_frame(objects, frames, anim, spec.get("margin", MARGIN_PX))
    print("FRAME", name, w, h, "anchor", anchor)
    # Blender's ortho scale spans the larger image side.
    scene = render_setup.setup(w, h, max(w, h) / PPM, samples=32 if QUICK else 64, target=target)
    bpy.ops.mesh.primitive_plane_add(size=40, location=(0, 0, 0))
    catcher = bpy.context.active_object
    catcher.is_shadow_catcher = True
    frames_dir = os.path.join(out_dir, "_frames", name)
    os.makedirs(frames_dir, exist_ok=True)
    open(os.path.join(out_dir, "_frames", ".gdignore"), "a").close()
    paths = {t: [] for t in TEAMS}
    npaths = []
    teams = ["neutral", "player"] if QUICK else list(TEAMS)
    for f in range(1 if QUICK else frames):
        if anim:
            anim(f)
        for team in teams:
            set_team(objects, M, team)
            p = os.path.join(frames_dir, f"{team}_{f:03d}.png")
            scene.render.filepath = p
            bpy.ops.render.render(write_still=True)
            paths[team].append(p)
        p = os.path.join(frames_dir, f"n_{f:03d}.png")
        render_setup.render_normals(p, hide=[catcher])
        npaths.append(p)
    if QUICK:
        print("QUICK", name, w, h, anchor, f"{time.time() - t0:.1f}s")
        return
    for team in TEAMS:
        pack(paths[team], w, h, os.path.join(out_dir, f"{name}_{team}.png"))
    pack(npaths, w, h, os.path.join(out_dir, f"{name}_n.png"), normals=True)
    meta = {"frame": [w, h], "frames": frames, "per_row": PER_ROW, "fps": spec["fps"], "anchor": anchor,
            "footprint": spec["footprint"], "height_m": spec["height_m"], "smoke": spec["smoke"],
            "lights": spec["lights"]}
    with open(os.path.join(out_dir, f"{name}.json"), "w") as fh:
        json.dump(meta, fh, indent=1)
    print("DONE", name, f"{time.time() - t0:.1f}s", meta)


if __name__ == "__main__":
    args = c.script_args()
    OUT = os.path.abspath(args[0] if args else "assets/sprites")
    names = args[1:] or list(BUILDERS)
    for n in names:
        render_building(n, OUT)
