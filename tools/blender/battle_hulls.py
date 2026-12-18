"""Detail the existing battle vehicles and bake their 64 hull views in one orthographic pass.

blender -b -P tools/blender/battle_hulls.py -- <output folder> [player_battle_t2 ...]
"""

import json
import math
import os
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bake
import common as c
import render_setup
import vehicles_enemy
import vehicles_player

ASSETS = Path(__file__).resolve().parents[2] / "assets"


def finish(name, rgb, metal=0.0, *, shade=None, rough=0.58):
    mat = c.material(name, rgb, metallic=metal, roughness=0.58)
    g = bake.Graph(mat)
    shader = next(n for n in g.nt.nodes if n.type == "BSDF_PRINCIPLED")
    pos = g.node("ShaderNodeTexCoord").outputs["Object"]
    # Local coordinates keep the paint pattern attached across all 64 rotations.
    grain = g.noise(pos, 14, 3, 0.62)
    stains = g.map_range(g.noise(pos, 5, 3, 0.55), 0.34, 0.67)
    tone = g.mix(stains, tuple(v * 0.74 for v in rgb), tuple(v * 1.23 for v in rgb))
    gloss = g.map_range(grain, 0.3, 0.7, rough - 0.12, rough + 0.08)
    if shade:
        # Broad patches survive minification. Keep the trim and canvas clear.
        field = g.noise(pos, 1.23, 3, 0.51, stretch=(1.38, 0.78, 0.62))
        tone = g.mix(g.map_range(field, 0.49, 0.53), tone, shade)
        tone = g.mix(g.map_range(field, 0.60, 0.63), tone, tuple(v * 0.48 for v in shade))
        # Catch a broken line of pale primer on the exposed bevels.
        bevel = g.node("ShaderNodeBevel", samples=4)
        bevel.inputs["Radius"].default_value = 0.024
        dot = g.node("ShaderNodeVectorMath", operation="DOT_PRODUCT")
        g.link(bevel.outputs["Normal"], dot.inputs[0])
        g.link(g.node("ShaderNodeNewGeometry").outputs["Normal"], dot.inputs[1])
        edge = g.map_range(dot.outputs["Value"], 0.997, 0.915)
        wear = g.math("MULTIPLY", edge, g.map_range(grain, 0.32, 0.68, 0.08, 0.65))
        tone = g.mix(wear, tone, tuple(v * 1.75 + 0.055 for v in rgb))
        gloss = g.lerp(wear, gloss, 0.34)

    height = g.node("ShaderNodeSeparateXYZ")
    g.link(pos, height.inputs[0])
    low = g.map_range(height.outputs["Z"], 0.44, 0.07, 0, 0.63)
    dust = g.math("MULTIPLY", low, g.map_range(grain, 0.36, 0.69, 0.06, 1.0))
    g.link(g.mix(dust, tone, (0.069, 0.047, 0.029)), shader.inputs["Base Color"])
    g.link(g.lerp(dust, gloss, 0.94), shader.inputs["Roughness"])
    if metal:
        g.link(g.lerp(dust, g.value(metal), 0.0), shader.inputs["Metallic"])
    return mat


def fairing(parts, side, scale, sections, material, name):
    """Loft the painted bodywork from cross sections along the length of the sprite."""
    sx, sy, sz = scale
    bm = bmesh.new()
    previous = None
    for y, inner, outer, bottom, top in sections:
        lip = min(0.075, (top - bottom) * 0.42)
        profile = [
            (inner, bottom),
            (outer - 0.04, bottom),
            (outer, bottom + lip),
            (outer - 0.04, top - lip),
            (outer - 0.12, top),
            (inner, top),
        ]
        ring = [bm.verts.new((side * x * sx, y * sy, z * sz)) for x, z in profile]
        if previous is None:
            bm.faces.new(ring)
        else:
            for i in range(len(ring)):
                bm.faces.new((previous[i - 1], previous[i], ring[i], ring[i - 1]))
        previous = ring
    bm.faces.new(previous)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    parts.append(c._link(name, bm, material, 0.009))


def silhouette(parts, player, tier, scale, paint, panel, dark, stripe):
    """Broad, stepped Convoy sides and a swept Directorate nose. Retain the central pivot."""
    sx, sy, sz = scale
    extra = (tier - 1) * 0.038
    for side in (-1, 1):
        if player:
            # An exposed break between the front and rear shoulders keeps the track visible.
            width = 0.82 + extra
            fairing(
                parts,
                side,
                scale,
                [
                    (-0.98, 0.39, 0.72, 0.35, 0.51),
                    (-0.76, 0.39, width, 0.31, 0.65),
                    (-0.39, 0.39, width, 0.33, 0.68),
                    (-0.23, 0.39, width - 0.05, 0.44, 0.64),
                ],
                paint,
                "Rear saddle",
            )
            fairing(
                parts,
                side,
                scale,
                [
                    (-0.18, 0.35, width - 0.045, 0.45, 0.64),
                    (0.06, 0.35, width + 0.025, 0.33, 0.70),
                    (0.47, 0.33, width + 0.025, 0.32, 0.68),
                    (0.79, 0.31, 0.79, 0.33, 0.53),
                    (1.0, 0.28, 0.68, 0.32, 0.42),
                ],
                panel,
                "Swept cheek",
            )
            for j in range(2):
                parts.append(
                    c.box(
                        "Ochre inset",
                        (0.026, 0.072 * sy, 0.14 * sz),
                        (side * (width + 0.016) * sx, (0.2 + j * 0.114) * sy, 0.465 * sz),
                        stripe,
                        bevel=0.004,
                        rot=(-23, 0, 0),
                    )
                )
            # Split the upper surface into inset walkways, with a contrasting raised lip.
            for j in range(4):
                parts.append(
                    c.box(
                        "Slat",
                        (0.19 * sx, 0.027 * sy, 0.024 * sz),
                        (side * 0.605 * sx, (0.23 + j * 0.056) * sy, (0.70 - j * 0.003) * sz),
                        dark,
                        bevel=0.005,
                    )
                )
        else:
            width = 0.694 + extra
            fairing(
                parts,
                side,
                scale,
                [
                    (-1.04, 0.32, 0.54, 0.47, 0.61),
                    (-0.74, 0.32, width, 0.46, 0.78),
                    (-0.18, 0.33, width, 0.46, 0.75),
                    (0.35, 0.28, width - 0.02, 0.46, 0.72),
                    (0.77, 0.18, 0.55, 0.41, 0.66),
                    (1.16, 0.075, 0.31, 0.36, 0.47),
                ],
                paint,
                "Swept shell",
            )
            fairing(
                parts,
                side,
                scale,
                [
                    (-0.8, 0.46, width - 0.045, 0.52, 0.58),
                    (-0.68, 0.46, width + 0.005, 0.53, 0.6),
                    (0.31, 0.4, width - 0.011, 0.54, 0.61),
                    (0.66, 0.27, 0.595, 0.51, 0.56),
                ],
                stripe,
                "Vermilion belt",
            )
            fairing(
                parts,
                side,
                scale,
                [
                    (0.21, 0.04, 0.43, 0.66, 0.76),
                    (0.53, 0.03, 0.42, 0.61, 0.756),
                    (1.17, 0.025, 0.285, 0.39, 0.475),
                ],
                panel,
                "Split bonnet",
            )
            for j in range(3):
                parts.append(
                    c.box(
                        "Louvre",
                        (0.185 * sx, 0.033 * sy, 0.024 * sz),
                        (side * 0.232 * sx, (0.35 + j * 0.072) * sy, 0.763 * sz),
                        dark,
                        bevel=0.005,
                        rot=(0, 0, -18 * side),
                    )
                )


def dress(hull, player, tier):
    shade = (0.055, 0.077, 0.035) if player else (0.024, 0.036, 0.049)
    paint = finish(
        "Enamel", (0.147, 0.148, 0.072) if player else (0.084, 0.105, 0.121), shade=shade, rough=0.61
    )
    panel = finish("Panels", (0.197, 0.181, 0.1) if player else (0.123, 0.148, 0.162), shade=shade)
    black = c.material("Recess", (0.012, 0.014, 0.016))
    rim = finish("Lip", (0.155, 0.143, 0.117), 0.64)
    dark = finish("Iron", (0.048, 0.045, 0.039), 0.48)
    fabric = finish("Pack", (0.12, 0.119, 0.058) if player else (0.058, 0.08, 0.082), rough=0.91)
    stripe = finish("Livery", (0.79, 0.49, 0.095) if player else (0.53, 0.048, 0.022))
    materials = {
        "Paint": paint,
        "Patch": dark,
        "Track": dark,
        "Metal": dark,
        "Rubber": finish("Rubber tread", (0.012, 0.014, 0.016), rough=0.88),
        "TeamMark": stripe,
        "Rust": finish("Oxide", (0.18, 0.067, 0.023)),
        "Canvas": fabric,
    }
    for slot in hull.material_slots:
        key = slot.material.name.split(".")[0]
        if key in materials:
            slot.material = materials[key]
    parts = [hull]
    if player:
        sx, sy, sz = vehicles_player.TIER_SCALE[tier]
        ys = [(-0.66 + i * 1.28 / (tier + 2)) * sy for i in range(tier + 3)]
        r = (0.15, 0.13, 0.12)[tier - 1] * (sy + sz) / 2
        face, z = 0.76 * sx, 0.15 * sz
    else:
        dims = vehicles_enemy.dims("battle", tier)
        sx, sy, sz = dims["sx"], dims["sy"], dims["sz"]
        r = z = dims["tyre"]
        face = 0.65 * sx + (0.03 if tier == 3 else 0)
        ys = [y * sy for y in ((-0.66, -0.06, 0.6) if tier < 3 else (-0.78, -0.273, 0.233, 0.74))]
    for side in (-1, 1):
        for y in ys:
            # Layered rims cast a dark annulus around the hub at actual gameplay scale.
            for depth, radius, mat in [
                (0, 0.79, black),
                (0.011, 0.65, paint),
                (0.022, 0.46, dark),
                (0.031, 0.28, rim),
            ]:
                parts.append(
                    c.cylinder(
                        "Wheel",
                        r * radius,
                        0.023,
                        ((face + depth) * side, y, z),
                        mat,
                        axis="X",
                        segments=24,
                        bevel=0.003,
                    )
                )
            for i in range(6):
                a = math.tau * i / 6
                parts.append(
                    c.cylinder(
                        "Stud",
                        r * 0.07,
                        0.015,
                        ((face + 0.027) * side, y + r * 0.54 * math.cos(a), z + r * 0.54 * math.sin(a)),
                        rim,
                        axis="X",
                        segments=6,
                        bevel=0,
                    )
                )
            if not player:
                for i in range(22):
                    a = i * math.tau / 22
                    parts.append(
                        c.box(
                            "Tread",
                            (0.18 * sx, r * 0.18, 0.024),
                            ((face - 0.09 * sx) * side, y + math.cos(a) * r, z + math.sin(a) * r),
                            black,
                            bevel=0.002,
                            rot=(math.degrees(a) - 90, 0, 0),
                        )
                    )
        if player:
            for end in (-1, 1):
                for i in range(9):
                    angle = (i - 4) * math.pi / 9
                    y = -0.02 + end * (0.81 + 0.17 * math.cos(angle))
                    height = 0.17 + 0.17 * math.sin(angle)
                    parts.append(
                        c.box(
                            "End link",
                            (0.323 * sx, 0.028 * sy, 0.045 * sz),
                            (side * 0.6 * sx, y * sy, height * sz),
                            dark,
                            bevel=0.003,
                            rot=(end * math.degrees(angle), 0, 0),
                        )
                    )
            for i in range(23):
                parts.append(
                    c.box(
                        "Link",
                        (0.032 * sx, 0.059 * sy, 0.038 * sz),
                        (side * 0.757 * sx, (-0.805 + i * 0.071) * sy, 0.029 * sz),
                        dark,
                        bevel=0.003,
                    )
                )
            for i in range(4):
                y = (-0.66 + i * 0.4) * sy
                parts.append(
                    c.box(
                        "Panel trim",
                        (0.038 * sx, 0.35 * sy, 0.041 * sz),
                        (side * 0.78 * sx, y, 0.598 * sz),
                        dark,
                        bevel=0.005,
                    )
                )
                for dy in (-0.131, 0.131):
                    parts.append(
                        c.box(
                            "Panel clip",
                            (0.047 * sx, 0.039 * sy, 0.075 * sz),
                            (side * 0.793 * sx, y + dy * sy, 0.58 * sz),
                            rim,
                            bevel=0.006,
                        )
                    )
        else:
            # Red and ivory unit markings repeat across the three cool-grey silhouettes.
            for j in range(tier):
                parts.append(
                    c.box(
                        "Index",
                        (0.018, 0.036, 0.105),
                        (side * 0.543 * sx, (-0.54 + j * 0.062) * sy, 0.568 * sz),
                        panel if j else stripe,
                        bevel=0.002,
                        rot=(0, 18 * side, 0),
                    )
                )
        # Paired luggage racks, rolled canvas with leather lashings and small enamel ID tabs.
        x = side * (0.62 if player else 0.535) * sx
        top = ((0.635 if tier == 1 else 0.68) if player else 0.74) * sz
        parts.append(
            c.box("Rack", (0.288 * sx, 0.99 * sy, 0.066), (x, -0.26 * sy, top - 0.017), dark, bevel=0.009)
        )
        for j in range(3):
            y = (-0.59 + j * 0.32) * sy
            if j == 0 or (side < 0 and j == 1):
                parts.append(
                    c.box(
                        "Bundle",
                        (0.27 * sx, 0.306 * sy, 0.155 * sz),
                        (x, y, top + 0.084 * sz),
                        fabric,
                        bevel=0.05,
                    )
                )
                for dy in (-0.088, 0.088):
                    parts.append(
                        c.box(
                            "Strap",
                            (0.278 * sx, 0.031, 0.162 * sz),
                            (x, y + dy * sy, top + 0.084 * sz),
                            dark,
                            bevel=0.012,
                        )
                    )
            else:
                parts.append(
                    c.box(
                        "Bin",
                        (0.275 * sx, 0.295 * sy, 0.105 * sz),
                        (x, y, top + 0.057 * sz),
                        paint,
                        bevel=0.014,
                    )
                )
                parts.append(
                    c.box("Rim", (0.287 * sx, 0.303 * sy, 0.023), (x, y, top + 0.112 * sz), dark, bevel=0.004)
                )
                parts.append(
                    c.box(
                        "Lid", (0.267 * sx, 0.283 * sy, 0.027), (x, y, top + 0.131 * sz), panel, bevel=0.006
                    )
                )
                parts.append(
                    c.box(
                        "Latch",
                        (0.032, 0.058, 0.068),
                        (x + side * 0.143 * sx, y, top + 0.093 * sz),
                        rim,
                        bevel=0.004,
                    )
                )
        parts.append(
            c.box("Band", (0.24 * sx, 0.061, 0.01), (x, 0.061 * sy, top + 0.149 * sz), stripe, bevel=0.001)
        )
    silhouette(parts, player, tier, (sx, sy, sz), paint, panel, dark, stripe)
    # Offset the load to break the bilateral silhouette at sprite size.
    flank = -1 if player else 1
    roll_x = flank * (0.70 if player else 0.60) * sx
    roll_z = ((0.84 if tier == 1 else 0.89) if player else 0.94) * sz
    parts.append(c.cylinder("Canvas roll", 0.087, 0.69 * sy,
                            (roll_x, -0.39 * sy, roll_z), fabric, axis="Y", segments=14))
    for band in (-0.62, -0.18):
        parts.append(c.cylinder("Tie", 0.095, 0.043, (roll_x, band * sy, roll_z),
                                dark, axis="Y", segments=14))
    for side in (-1, 1):
        if player:
            for i in range(4):
                width = 0.82 + (tier - 1) * 0.038 + (0.024 if i > 1 else 0.0)
                y = -0.65 + 0.34 * i
                parts.append(c.box("Apron", (0.048 * sx, 0.319 * sy, 0.24 * sz),
                                   (side * width * sx, y * sy, 0.435 * sz),
                                   panel if i % 2 else paint, bevel=0.012, rot=(0, -side * 7, 0)))
                parts.append(c.box("Fold", (0.062 * sx, 0.317 * sy, 0.032 * sz),
                                   (side * width * sx, y * sy, 0.56 * sz), dark, bevel=0.005))
        else:
            for y in ys:
                parts.append(c.box("Brow", (0.236 * sx, r * 1.88, 0.05),
                                   (side * (face - 0.074 * sx), y, r * 2 + 0.029),
                                   paint, bevel=0.017))
    model = c.join(parts, "Hull")
    # Change proportions in model space so the same silhouette is seen from every heading.
    # Keep stack tops, turret seat and the central deck aligned to the original animation.
    for vertex in model.data.vertices:
        p = vertex.co
        # Lengthen the outside contour, leaving the centre and exhaust registration fixed.
        shoulder = min(1.0, max(0.0, (abs(p.x / sx) - 0.34) / 0.23))
        p.y *= 1.0 + 0.105 * shoulder
        p.x *= 1.0 - 0.066 * shoulder
        front = max(0.0, min(1.0, (p.y / sy - 0.32) / 0.8))
        rear = max(0.0, min(1.0, (-p.y / sy - 0.38) / 0.69))
        if player:
            p.x *= 1.0 - front**2 * (0.23 - 0.045 * tier)
            p.y += sy * front * (0.142 - 0.023 * tier)
            p.z *= 1.0 - 0.13 * front**2
        else:
            p.x *= 1.0 - 0.19 * front**2 - 0.11 * rear**2
            p.y += sy * (0.135 * front - 0.085 * rear)
            p.z *= 1.0 - 0.29 * front**2 - 0.08 * rear**2
    model.data.update()
    return model


def render(name, out):
    c.reset_scene()
    bpy.ops.import_scene.gltf(filepath=str(ASSETS / "blender/vehicles" / (name + ".glb")))
    for ob in list(bpy.data.objects):
        if ob.name != "Hull":
            bpy.data.objects.remove(ob, do_unlink=True)
    hull = dress(bpy.data.objects["Hull"], name.startswith("player"), int(name[-1]))
    data = json.loads((ASSETS / "sprites" / (name + ".json")).read_text())
    assert data["frames"] == 64 and data["per_row"] == 8
    frame = data["frame"][0]
    spacing = frame / 64
    scene = render_setup.setup(frame * 8, frame * 8, spacing * 8, samples=12)
    scene.cycles.max_bounces = 2
    scene.render.filter_size = 1.05
    # Invert the isometric projection so every copy sits on the same ground plane.
    for i in range(64):
        model = hull if i == 0 else hull.copy()
        if i:
            scene.collection.objects.link(model)
        u, v = (i % 8 - 3.5) * spacing, (3.5 - i // 8) * spacing * 2
        model.location = Vector((u - v, u + v, 0)) / math.sqrt(2)
        model.rotation_mode = "XYZ"
        model.rotation_euler = (0, 0, i * math.tau / 64)
    bpy.ops.mesh.primitive_plane_add(size=110)
    catcher = bpy.context.active_object
    catcher.is_shadow_catcher = True
    scene.render.filepath = str(out / (name + "_hull.png"))
    bpy.ops.render.render(write_still=True)
    path = str(out / (name + "_hull_n.png"))
    render_setup.render_normals(path, hide=[catcher])
    normal = bpy.data.images.load(path)
    normal.colorspace_settings.name = "Non-Color"
    pixels = np.empty((frame * 8, frame * 8, 4), dtype=np.float32)
    normal.pixels.foreach_get(pixels.ravel())
    normal.pixels.foreach_set(render_setup.fill_normals(pixels).ravel())
    normal.save()


args = c.script_args()
output = Path(args[0]).resolve()
output.mkdir(exist_ok=True, parents=True)
for vehicle in args[1:] or [f"{side}_battle_t{i}" for side in ("player", "enemy") for i in (1, 2, 3)]:
    render(vehicle, output)
