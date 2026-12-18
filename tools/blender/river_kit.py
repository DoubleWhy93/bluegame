"""First Light real-time meshes. blender -b -P tools/blender/river_kit.py"""

import json
import math
import random
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bomber
import common as c
import dropship
import fighter
import first_light
import gunship
import turrets
import ufo
import unit_sheets
import vehicles_enemy
import vehicles_player

c.reset_scene()
out = Path(__file__).resolve().parents[2] / "assets" / "river"
out.mkdir(exist_ok=True)
parts = []
rng = random.Random(719)


def paint(name, rgb):
    return c.material(name, rgb)


stone = paint("Limestone", (0.48, 0.405, 0.29))
base = paint("Weathered", (0.195, 0.175, 0.143))
brick = paint("Fired clay", (0.285, 0.099, 0.048))
roof = paint("Verdigris", (0.067, 0.119, 0.123))
steel = paint("Gunmetal", (0.068, 0.077, 0.076))
iron = paint("Iron", (0.026, 0.03, 0.033))
dark = paint("Coal", (0.012, 0.014, 0.017))
glass = paint("Glass", (0.046, 0.097, 0.122))
brass = paint("Ochre", (0.72, 0.35, 0.065))
trim = paint("Ivory", (0.78, 0.712, 0.52))
team = paint("Faction", (1, 0, 1))
lamp = paint("Lit", (1, 0.53, 0.005))


def box(mat, pos, size, rot=(0, 0, 0), edge=0.009):
    parts.append(c.box("Part", size, pos, mat, bevel=edge, rot=rot))


def drum(mat, pos, r, h, axis="Z", top=None, n=16, bevel=0.005):
    parts.append(
        c.cylinder(
            "Round", r, h, pos, mat, axis=axis, segments=n, radius_top=top, bevel=bevel
        )
    )


def slab(mat, x, y, z, w, d, height, bevel=0.15, taper=1):
    a, b, k = w / 2, d / 2, bevel
    shape = [
        (-a + k, -b),
        (a - k, -b),
        (a, -b + k),
        (a, b - k),
        (a - k, b),
        (-a + k, b),
        (-a, b - k),
        (-a, -b + k),
    ]
    parts.append(
        c.poly_z(
            "Chamfer",
            [(x + u, y + v) for u, v in shape],
            z,
            height,
            mat,
            top_scale=taper,
            bevel=0.014,
        )
    )


# Opaque vehicle vertex alpha stores finish, not transparency. Leave space
# between codes for the 8-bit colour conversion in the Godot importer.
FINISH = {
    "Iron": 0.61,
    "Pewter": 0.61,
    "Track": 0.61,
    "AgedCopper": 0.61,
    "Rubber": 0.71,
    "Coal": 0.71,
    "Canvas": 0.81,
    "Saddle": 0.81,
    "Glass": 0.91,
}


def patinate(mesh, palette):
    """Short-range contact shading baked into shared vehicle vertex colours."""
    points = [v.co.copy() for v in mesh.vertices]
    tree = BVHTree.FromPolygons(points, [p.vertices[:] for p in mesh.polygons])
    rays = []
    for i in range(20):
        z = (i + 0.5) * 0.1 - 1
        r = math.sqrt(1 - z * z)
        rays.append(Vector((r * math.cos(i * 2.4), r * math.sin(i * 2.4), z)))
    for face in mesh.polygons:
        col = palette[face.material_index]
        if col[0] > 0.94:
            continue  # Shader identifiers for lights and faction paint.
        centre = face.center + face.normal * 0.004
        weight = occlusion = 0.0
        for ray in rays:
            cosine = face.normal.dot(ray)
            if cosine <= 0:
                continue
            weight += cosine
            dist = tree.ray_cast(centre, ray, 0.23)[3]
            if dist is not None:
                occlusion += cosine * (1.0 - dist / 0.23)
        tone = 1 - 0.83 * occlusion / max(weight, 0.01)
        # The opaque river shader reads alpha as a material mask. Narrow
        # bevel strips expose the primer, broad panels take the field paint.
        material = mesh.materials[face.material_index].name.split(".")[0]
        mask = FINISH.get(material, 1.0)
        if material in ("Moss", "Indigo", "Khaki", "Gunmetal") or material.startswith(
            "Enamel_"
        ):
            length = max((points[a] - points[b]).length for a, b in face.edge_keys)
            mask = 0.0 if face.area < 0.014 * length else 0.5
            if material == "Gunmetal" and mask == 0.5:
                mask = 0.61
        yield face, tuple(v * tone for v in col[:3]) + (mask,)


def finish(name):
    # A single vertex-coloured surface per object, with two reserved paint swatches.
    ob = c.join(parts, name)
    parts.clear()
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    mesh = ob.data
    colors = mesh.color_attributes.new(name="Col", type="FLOAT_COLOR", domain="CORNER")
    palette = [
        m.node_tree.nodes.get("Principled BSDF").inputs["Base Color"].default_value[:]
        for m in mesh.materials
    ]
    for face in mesh.polygons:
        color = palette[face.material_index]
        for i in face.loop_indices:
            colors.data[i].color = color
    if name.startswith(
        (
            "Rover",
            "Courier",
            "Crest",
            "Slide",
            "Chassis_",
            "Fort_",
            "Gunship",
            "Dropship",
            "Bomber",
            "Fighter",
            "Drone",
            "Saucer",
            "Salvage",
        )
    ):
        for face, color in patinate(mesh, palette):
            for i in face.loop_indices:
                colors.data[i].color = color
    mesh.materials.clear()
    mesh.materials.append(paint("Porcelain", (1, 1, 1)))
    print(name, len(mesh.polygons))
    return ob


def sash(x, y, z, w, h, n, east=False):
    def pane(offset, depth, size, thickness, height, mat, dz=0):
        pos = (
            (x + depth, y + offset, z + dz) if east else (x + offset, y - depth, z + dz)
        )
        box(
            mat,
            pos,
            (thickness, size, height) if east else (size, thickness, height),
            edge=0,
        )

    pane(0, 0, w, 0.09, h, iron)
    for j in range(n):
        pane(
            w * ((j + 0.5) / n - 0.5),
            0.051,
            w / n - 0.045,
            0.018,
            h - 0.08,
            glass if j % 4 else steel,
        )
    pane(0, 0.075, w, 0.04, 0.045, iron, h * 0.09)
    pane(0, 0.052, w + 0.12, 0.17, 0.066, stone, -h / 2)


def depot():
    slab(base, 0, 0, 0, 5.9, 5.65, 0.15, 0.46)
    for j, y in enumerate((-1.12, 0.98)):
        box(brick if j == 0 else base, (-0.12, y, 1.14), (4.65, 2.08, 2.04))
        parts.append(
            c.profile_x(
                "Gable",
                [(y - 1.04, 2.14), (y + 1.04, 2.14), (y, 2.71)],
                4.65,
                brick,
                x=-0.12,
            )
        )
        for sign in (-1, 1):
            rot = (-sign * 28.7, 0, 0)
            box(roof, (-0.12, y + sign * 0.56, 2.46), (4.91, 1.31, 0.088), rot)
            for k in range(13):
                box(
                    steel,
                    (-2.44 + k * 0.39, y + sign * 0.56, 2.52),
                    (0.026, 1.32, 0.035),
                    rot,
                    0,
                )
        box(steel, (-0.12, y, 2.75), (4.95, 0.16, 0.11))
        box(iron, (2.228, y, 1.01), (0.1, 1.68, 1.78))
        for k in range(6 if j == 0 else 11):
            box(steel, (2.3, y, 1.825 - k * 0.14), (0.07, 1.57, 0.126))
        box(team, (2.324, y, 1.56), (0.056, 1.56, 0.16))
        box(lamp, (2.31, y, 2.02), (0.13, 0.51, 0.065))
        for side in (-1, 1):
            box(stone, (2.26, y + side * 0.917, 1.14), (0.22, 0.144, 2.06))
            drum(brass, (2.58, y + side * 0.84, 0.39), 0.057, 0.5)
    for i in range(5):
        x = -2.43 + i * 1.14
        box(stone, (x, -2.186, 1.17), (0.16, 0.16, 2.11))
        if i < 4:
            sash(x + 0.57, -2.185, 1.46, 0.894, 0.97, 4)
    for x, y, h in [(-1.65, 0.62, 4.94), (-0.86, 0.62, 4.44)]:
        drum(brick, (x, y, h / 2), 0.283, h, top=0.17)
        for k in range(4):
            drum(iron, (x, y, h - 0.1 - k * 0.48), 0.199 + k * 0.012, 0.072)
        drum(dark, (x, y, h), 0.161, 0.02)
    box(steel, (-0.27, -1.08, 2.84), (2.81, 0.68, 0.32))
    sash(-0.27, -1.427, 2.858, 2.64, 0.27, 10)
    box(roof, (-0.27, -1.08, 3.065), (3.01, 0.81, 0.106))
    for i in range(5):
        drum(steel, (-1.96 + i * 0.29, -2.49, 0.35), 0.128, 0.40)
    for x in (-2.24, 1.99):
        drum(iron, (x, -2.315, 1.16), 0.052, 2.05)
    for x in (-1.31, -0.17, 0.97):
        box(steel, (x, -2.29, 0.69), (0.83, 0.07, 0.33))
        for k in range(4):
            box(base, (x, -2.34, 0.56 + k * 0.08), (0.80, 0.054, 0.036))
    for y in (-1.12, 0.98):
        box(steel, (2.47, y, 2.145), (0.56, 1.87, 0.05), (0, 8, 0))
        for j in range(5):
            box(iron, (2.61, y + (j - 2) * 0.28, 0.166), (0.49, 0.026, 0.029))
    finish("Foundry")


def exchange():
    slab(base, 0, 0, 0, 5.91, 5.91, 0.15, 0.7)
    slab(stone, 0, 0, 0.12, 4.86, 4.6, 1.35, 0.48, 0.94)
    slab(steel, 0, 0, 1.47, 4.73, 4.52, 0.18, 0.48)
    for j in range(6):
        a = -1.75 + j * 0.7
        box(base, (a, -2.26, 0.81), (0.145, 0.26, 1.31))
        box(base, (2.39, a, 0.81), (0.26, 0.145, 1.31))
    for i in (-1, 1):
        sash(i * 1.05, -2.29, 1.06, 1.20, 0.43, 5)
        sash(2.4, i * 1.05, 1.06, 1.20, 0.43, 5, True)
    box(iron, (0, -2.315, 0.65), (0.65, 0.12, 1.05))
    box(team, (0, -2.5, 1.29), (1.04, 0.6, 0.09))
    for i in range(3):
        box(base, (0, -2.5 - i * 0.13, 0.18 - i * 0.032), (1.21, 0.19, 0.065))
    x, y = -0.83, 0.68
    slab(brick, x, y, 1.64, 2.42, 2.30, 1.54)
    for h in (2.15, 2.68, 3.21):
        slab(roof, x, y, h, 2.83, 2.62, 0.085)
        sash(x, y - 1.17, h - 0.25, 2.29, 0.39, 8)
        sash(x + 1.215, y, h - 0.25, 2.16, 0.39, 8, True)
    for u in (-1.16, 1.16):
        box(stone, (x + u, y - 1.2, 2.46), (0.156, 0.21, 1.7))
    slab(steel, x, y, 3.28, 2.64, 2.42, 0.23, taper=0.78)
    drum(base, (x, y, 3.66), 0.61, 0.34)
    drum(roof, (x, y, 4.0), 0.69, 0.45, top=0.22)
    drum(iron, (x, y, 4.64), 0.047, 0.94)
    drum(lamp, (x, y, 5.14), 0.064, 0.09)
    drum(iron, (0.99, -0.97, 1.735), 1.14, 0.19, n=12)
    drum(team, (0.99, -0.97, 1.844), 1.01, 0.038, n=24)
    drum(steel, (0.99, -0.97, 1.865), 0.94, 0.032, n=24)
    for j in range(8):
        a = j * math.pi / 4
        drum(
            lamp,
            (0.99 + 1.07 * math.cos(a), -0.97 + 1.07 * math.sin(a), 1.869),
            0.046,
            0.086,
        )
    for sign in (-1, 1):
        for k in range(5):
            box(steel, (sign * 1.93, -1.8 + k * 0.87, 1.82), (0.039, 0.04, 0.38))
        box(iron, (sign * 1.93, -0.07, 2.0), (0.046, 3.55, 0.046))
    for u in (-1.53, -0.94):
        box(steel, (u, -1.28, 1.84), (0.51, 0.72, 0.41))
        drum(iron, (u, -1.28, 2.06), 0.21, 0.045)
        for j in range(5):
            box(base, (u, -1.28 + 0.06 * (j - 2), 2.09), (0.30, 0.017, 0.015))
    finish("Exchange")


def utility(kind):
    slab(base, 0, 0, 0, 3.94, 3.94, 0.18)
    box(brick, (0, 0, 0.78), (3.24, 2.91, 1.2))
    box(roof, (0, 0, 1.43), (3.49, 3.12, 0.148))
    sash(0, -1.47, 0.99, 2.80, 0.53, 10)
    box(team, (0, -1.52, 0.56), (3.04, 0.09, 0.16))
    box(iron, (1.66, 0, 0.74), (0.1, 1.23, 1.1))
    if kind == "mine":
        for x in (-0.58, 0.58):
            for y in (-0.64, 0.64):
                box(brass, (x, y, 2.64), (0.12, 0.12, 2.39), (y * 15, -x * 19, 0))
        for j in range(4):
            box(
                iron, (0, 0, 1.62 + j * 0.72), (1.81 - j * 0.21, 1.84 - j * 0.22, 0.109)
            )
        drum(brass, (0, 0, 3.89), 0.44, 0.32, "X")
        drum(steel, (0.17, 0, 3.89), 0.32, 0.04, "X")
    elif kind == "power":
        for x in (-0.8, 0.8):
            drum(stone, (x, 0, 2.25), 0.78, 1.54, top=0.49)
            drum(base, (x, 0, 3.22), 0.49, 0.42, top=0.57)
            drum(iron, (x, 0, 3.435), 0.47, 0.018)
    else:
        drum(base, (0, 0, 1.93), 1.05, 0.91)
        drum(team, (0, 0, 2.32), 1.09, 0.13)
        if kind == "tech":
            for i in range(6):
                drum(
                    roof,
                    (0, 0, 2.47 + i * 0.135),
                    1.12 * math.sqrt(1 - (i / 6) ** 2),
                    0.155,
                    top=1.12 * math.sqrt(1 - ((i + 1) / 6) ** 2),
                )
        else:
            drum(iron, (0, 0, 2.89), 0.125, 1.02)
            for j in range(-4, 5):
                box(
                    stone,
                    (j * 0.26, -0.024 * j * j, 3.34),
                    (0.241, 0.088, 0.89),
                    (14, 0, -j * 9),
                )
    finish("Site_" + kind)


def broken_house(style, facade, tiles, detail):
    # An open shell: stepped courses cut around the remaining windows, with
    # a bite out of the street wall and the roof peeled off above it.
    mortar = paint("SmokedPlaster", (0.27, 0.217, 0.159))
    timber = paint("CharredOak", (0.078, 0.045, 0.025))
    courses = [12, 9, 13][style]
    cut = [0.35, -0.36, 0.02][style]
    height = 0.17 + courses * 0.16
    box(iron, (0, 0, 0.17), (3.52, 1.72, 0.04))
    for rear in (False, True):
        y = 0.83 if rear else -0.83
        for row in range(courses):
            z = 0.25 + row * 0.16
            for col in range(13):
                x = (col - 6) * 0.28 + (row % 2 - 0.5) * 0.087
                limit = (0.86 if rear else 0.09) + abs(x - cut) * (
                    0.28 if rear else 0.64
                )
                if row / courses > limit + detail.uniform(-0.11, 0.1):
                    continue
                if abs(abs(x) - 1.05) < 0.29 and (
                    row in range(2, 6) or (courses > 10 and row in range(8, 12))
                ):
                    continue
                if abs(x) < 0.29 and row < 7:
                    continue
                mat = (
                    detail.choice([mortar, base, stone])
                    if row < 2
                    else detail.choice(
                        [facade, stone, mortar, brick]
                        if row > limit * courses - 2
                        else [facade, facade, stone]
                    )
                )
                box(
                    mat,
                    (x, y, z),
                    (0.276, detail.uniform(0.195, 0.229), 0.156),
                    edge=0.006,
                )
        for x in [-1.05, 1.05]:
            box(base, (x, y, 0.486), (0.65, 0.281, 0.069))
            if rear or abs(x - cut) > 1.1:
                box(timber, (x, y, 1.161), (0.79, 0.239, 0.104))
                box(timber, (x + 0.18, y, 0.82), (0.044, 0.054, 0.65), rot=(0, 9, 0))
                for j in range(3):
                    box(
                        roof,
                        (x - 0.39 + j * 0.054, y - 0.142, 0.82),
                        (0.049, 0.04, 0.57),
                        rot=(0, -5, 0),
                    )
    for side in (-1, 1):
        x = side * 1.725
        for j in range(6):
            y = (j - 2.5) * 0.26
            top = (
                courses + int((1 - abs(y)) * 5)
                if side < 0
                else int(courses * (0.67 + 0.49 * y)) + detail.randint(-1, 1)
            )
            for row in range(top):
                if abs(y) < 0.26 and 2 <= row <= 5:
                    continue
                mat = detail.choice(
                    [stone, facade, mortar] if row < top - 2 else [brick, mortar, base]
                )
                box(mat, (x, y, 0.25 + row * 0.16), (0.192, 0.257, 0.155), edge=0.005)
        box(timber, (x, 0, 1.161), (0.205, 0.76, 0.104))
    # Left end retains a ragged patch of the pantile roof.
    for end in (-1, 1):
        for k in range(4):
            box(
                timber,
                (-1.78 + k * 0.381, end * 0.46, height + 0.43),
                (0.088, 1.32, 0.11),
                rot=(-end * 42, 0, 0),
            )
        for j in range(6):
            for k in range(detail.randint(3, 7)):
                box(
                    detail.choice(tiles),
                    (
                        -1.824 + k * 0.164,
                        end * (0.087 + j * 0.171),
                        height + 0.916 - j * 0.157,
                    ),
                    (0.16, 0.271, 0.056),
                    rot=(-end * 37, 0, 0),
                    edge=0.004,
                )
    for row in range(courses + 7):
        box(
            brick if row % 3 else base,
            (-1.39, 0.29, 0.265 + row * 0.157),
            (0.322, 0.316, 0.148),
        )
    box(dark, (-1.39, 0.29, height + 1.116), (0.215, 0.218, 0.044))
    # Broken joists and tile fragments slope down through the open facade.
    for j in range(6):
        box(
            timber,
            (-0.89 + j * 0.39, -0.19, 0.61 + detail.random() * 0.29),
            (0.092, detail.uniform(1.79, 2.4), 0.118),
            rot=(detail.uniform(19, 40), 0, detail.uniform(-28, 28)),
        )
    for j in range(102):
        x = detail.uniform(-1.96, 2.14)
        y = detail.uniform(-1.64, 0.64)
        pile = max(0, 1 - abs(x - cut) * 0.58 - abs(y + 0.42) * 0.57)
        inside = abs(x) < 1.75 and y > -0.88
        z = (0.19 if inside else 0.03) + pile * detail.uniform(0.11, 0.65)
        box(
            detail.choice([stone, base, mortar, brick, *tiles]),
            (x, y, z),
            (detail.uniform(0.14, 0.36), 0.213, detail.uniform(0.07, 0.19)),
            rot=(detail.uniform(-32, 32), detail.uniform(-30, 31), j * 47),
            edge=0.006,
        )
    for j in range(24):
        box(
            rng.choice([brick, iron, base]),
            (rng.uniform(-1.66, 1.68), -0.98, 0.13),
            (0.23, 0.24, 0.15),
            (10, 18, j * 34),
        )
    finish("Ruins" + str(style))


def village(style, ruin):
    facade = (stone, paint("Limewash", (0.57, 0.43, 0.29)), trim)[style]
    tiles = [
        paint(f"Pantile{i}", (0.31 * v, 0.114 * v, 0.052 * v))
        for i, v in enumerate((0.51, 0.77, 1, 1.22))
    ]
    detail = random.Random(314 + style)
    clay = paint("Russet", (0.31, 0.092, 0.041))
    height = (2.1, 1.49, 2.24)[style]
    slab(base, 0, 0, 0, 3.91, 1.96, 0.18)
    if ruin:
        broken_house(style, facade, tiles, detail)
        return
    box(facade, (0, 0, height / 2), (3.57, 1.73, height))
    for end in (-1, 1):
        parts.append(
            c.profile_x(
                "Peak",
                [(-0.85, height), (0.85, height), (0, height + 0.82)],
                0.114,
                facade,
                x=1.72 * end,
            )
        )
        tile = (clay, brick, tiles[1])[style]
        box(
            tile,
            (0, end * 0.49, height + 0.423),
            (3.82, 1.44, 0.115),
            (-end * 43, 0, 0),
        )
        for j in range(6):
            for k in range(23):
                box(
                    detail.choice(tiles),
                    (
                        (k - 11) * 0.166,
                        end * (0.09 + j * 0.17),
                        height + 0.904 - j * 0.158 + detail.uniform(-0.012, 0.012),
                    ),
                    (0.161, 0.27, 0.054),
                    (-end * 37, 0, 0),
                    edge=0,
                )
    drum(clay, (0, 0, height + 0.946), 0.083, 3.88, "X", n=10)
    for k in range(12):
        box(
            detail.choice([base, stone, brick]),
            ((k - 5.5) * 0.31, -0.92, 0.12),
            (0.30, 0.11, 0.21),
        )
    for k in range(3):
        box(base, (0, -1.25 + k * 0.14, 0.045 + k * 0.05), (0.84, 0.19, 0.11))
    for row in range(4):
        for k in range(8 - row):
            drum(
                base,
                (1.95, (k - 3.5 + row * 0.5) * 0.132, 0.09 + row * 0.115),
                0.065,
                detail.uniform(0.33, 0.42),
                "X",
                n=8,
            )
    for end in (-1, 1):
        box(steel, (end * 1.725, -0.881, height * 0.5), (0.09, 0.09, height))
    for story in range(1 if style == 1 else 2):
        z = 0.719 + story * 0.94
        for x in (-1.05, 1.05):
            sash(x, -0.88, z, 0.54, 0.58, 2)
            for side in (-1, 1):
                box(
                    roof,
                    (x + side * 0.36, -0.93, z),
                    (0.14, 0.08, 0.55),
                )
        sash(1.80, 0, z, 0.72, 0.53, 3, True)
    box(steel, (0, -0.932, 0.67), (0.54, 0.115, 1.13))
    box(roof, (0, -1.005, 1.29), (0.84, 0.42, 0.069), (13, 0, 0))
    box(brick, (-1.11, 0.25, height + 0.7), (0.31, 0.29, 1.19))
    box(base, (-1.11, 0.25, height + 1.28), (0.38, 0.36, 0.12))
    for x in (-1.61, 1.61):
        box(steel, (x, -0.91, height * 0.5), (0.041, 0.044, height))
    if height > 2:
        box(steel, (0, -0.886, 1.18), (3.57, 0.06, 0.058))
        box(steel, (1.79, 0, 1.18), (0.064, 1.76, 0.058))
    finish("House" + str(style))


def motion_tag(part, value):
    """The hull shader reads one constant U per moving island. V is unused."""
    layer = part.data.uv_layers.new(name="Motion")
    for corner in layer.data:
        corner.uv = (value, 0.0)


def belt_links(x, rim, run=1.816, radius=0.207, offset=0.0, width=0.326):
    # Distance along a closed stadium. Match the path in river_surface.gdshader.
    half = run + math.pi * radius
    count = round(half * 20.3)
    for i in range(count):
        fraction = (i + 0.5) / count
        d = fraction * 2 * half
        reverse = d >= half
        if reverse:
            d -= half
        angle = max(0, d - run) / radius
        y = run * 0.5 - min(d, run) - radius * math.sin(angle)
        z = -radius * math.cos(angle)
        if reverse:
            y, z = -y, -z
            angle += math.pi
        box(
            steel if i % 4 == 0 else rim,
            (x, y + offset, radius + 0.021 + z),
            (width, 0.079, 0.045),
            (-math.degrees(angle), 0, 0),
            edge=0,
        )
        motion_tag(parts[-1], 0.5 + fraction * 0.5)


def bedroll(x, z, cloth, strap):
    """Gathered cloth compressed by two straps, with rolled edges at the ends."""
    verts, faces = [], []
    rings = [
        (-0.297, 0.094),
        (-0.282, 0.117),
        (-0.21, 0.123),
        (-0.165, 0.101),
        (-0.116, 0.119),
        (0.027, 0.125),
        (0.114, 0.116),
        (0.165, 0.101),
        (0.208, 0.121),
        (0.277, 0.115),
        (0.296, 0.09),
    ]
    for j, (dx, r) in enumerate(rings):
        for k in range(16):
            a = k * math.tau / 16
            radius = r * (
                1
                + 0.048 * math.cos(5 * a + dx * 6 + x * 8)
                + 0.037 * math.sin(3 * a + j)
            )
            verts.append(
                (x + dx, -1.036 + radius * math.cos(a), z + radius * math.sin(a))
            )
            if j:
                u = (j - 1) * 16 + k
                v = (j - 1) * 16 + (k + 1) % 16
                faces.append((u, v, v + 16, u + 16))
    mesh = bpy.data.meshes.new("Folded cloth")
    mesh.from_pydata(verts, [], faces)
    mesh.materials.append(cloth)
    roll = bpy.data.objects.new("Roll", mesh)
    bpy.context.collection.objects.link(roll)
    parts.append(roll)
    for s in (-1, 1):
        for i in range(4):
            drum(
                cloth if i % 2 else strap,
                (x + s * (0.294 + i * 0.004), -1.036, z),
                0.094 - i * 0.021,
                0.012,
                "X",
                n=12,
                bevel=0,
            )
        cx = x + s * 0.165
        drum(strap, (cx, -1.036, z), 0.119, 0.043, "X", n=16, bevel=0)
        box(rim_metal, (cx, -1.15, z + 0.04), (0.059, 0.017, 0.05), (-20, 0, 0), edge=0)
        box(strap, (cx, -1.16, z + 0.043), (0.033, 0.01, 0.029), (-20, 0, 0), edge=0)


rim_metal = paint("Pewter", (0.41, 0.354, 0.245))


def vehicle(enemy, tier):
    leather = paint("Saddle", (0.122, 0.059, 0.027))
    canvas = paint("Canvas", (0.325, 0.209, 0.109))
    rim = paint("Dust", (0.21, 0.156, 0.097))
    enamel = (
        paint("Indigo", (0.095, 0.143, 0.184))
        if enemy
        else paint("Moss", (0.215, 0.212, 0.12))
    )
    accent = steel if enemy else paint("Khaki", (0.29, 0.272, 0.142))
    for side in (-1, 1):
        x = side * 0.595
        if not enemy:
            parts.append(
                c.stadium_x("Belt", 2.22, 0.202, 0.25, (x, 0, 0.228), dark, segments=7)
            )
            belt_links(x, rim)
        count = (4 if tier == 3 else 3) if enemy else 6
        for j in range(count):
            y = (j / (count - 1) - 0.5) * 1.69
            r = 0.277 if enemy else 0.158
            first = len(parts)
            drum(dark, (x, y, r + 0.018), r, 0.29, "X")
            drum(rim, (x + side * 0.148, y, r + 0.018), r * 0.78, 0.024, "X", bevel=0)
            drum(iron, (x + side * 0.165, y, r + 0.018), r * 0.62, 0.019, "X", bevel=0)
            drum(accent, (x + side * 0.178, y, r + 0.018), r * 0.42, 0.022, "X", n=10)
            drum(
                rim,
                (x + side * 0.196, y, r + 0.018),
                r * 0.19,
                0.022,
                "X",
                n=8,
                bevel=0,
            )
            if enemy:
                for k in range(14):
                    a = k * math.tau / 14
                    box(
                        iron,
                        (x, y - r * math.sin(a), r + 0.018 + r * math.cos(a)),
                        (0.292, 0.065, 0.033),
                        (math.degrees(a), 0, 0),
                        edge=0,
                    )
            # Small asymmetric scuffs on the outer rim make rolling readable.
            for k in range(3):
                a = j * 1.7 + k * math.tau / 3
                drum(
                    rim if k else steel,
                    (
                        x + side * 0.194,
                        y + r * 0.48 * math.sin(a),
                        r + 0.018 + r * 0.48 * math.cos(a),
                    ),
                    0.018,
                    0.017,
                    "X",
                    n=5,
                    bevel=0,
                )
            for part in parts[first:]:
                motion_tag(part, 0.25 - y * 0.2)
        for j in range(3):
            slab(
                accent if j == 0 else enamel,
                x,
                (j - 1) * 0.694,
                0.51 if enemy else 0.35,
                0.36,
                0.68,
                0.143,
                0.061,
                0.87,
            )
        top = 0.663 if enemy else 0.505
        box(steel, (side * 0.766, 0, top - 0.065), (0.034, 2.01, 0.042))
        for i in range(6):
            box(
                rim,
                (side * 0.786, i * 0.35 - 0.875, top - 0.066),
                (0.027, 0.06, 0.045),
                edge=0.003,
            )
        box(team, (x, 0.67, top), (0.32, 0.137, 0.026))
        for j in range(tier):
            box(trim, (x, 0.86 + j * 0.058, top), (0.2, 0.028, 0.024))
        if tier >= 2:
            slab(steel, x, -0.49, top, 0.31, 0.85, 0.09, 0.048)
            for j in range(2):
                box(
                    accent,
                    (x, -0.71 + j * 0.419, top + 0.126),
                    (0.28, 0.39, 0.122),
                    edge=0.025,
                )
                for offset in (-0.11, 0.11):
                    box(
                        iron,
                        (x, -0.71 + j * 0.419 + offset, top + 0.133),
                        (0.29, 0.033, 0.136),
                    )
        if tier == 3:
            for j in range(5):
                slab(
                    accent if j % 2 else enamel,
                    x * 1.26,
                    0.37 * j - 0.74,
                    0.43 if enemy else 0.23,
                    0.125,
                    0.36,
                    0.21,
                    0.029,
                    0.83,
                )
        # Two inset lenses in a weather hood, carried on the corner bracket.
        cx = side * 0.406
        box(iron, (cx, 1.047, 0.413), (0.181, 0.208, 0.114), edge=0.015)
        box(enamel, (cx, 1.086, 0.471), (0.189, 0.164, 0.018), edge=0)
        for dx in (-0.04, 0.04):
            drum(rim_metal, (cx + dx, 1.153, 0.418), 0.038, 0.023, "Y", n=10, bevel=0)
            drum(lamp, (cx + dx, 1.167, 0.418), 0.029, 0.01, "Y", n=10, bevel=0)
        for end in (-1, 1):
            # Forged loops on both ends break up the broad sloped panels.
            for off in (-0.057, 0.057):
                box(
                    iron,
                    (side * 0.241 + off, end * 1.094, 0.399),
                    (0.033, 0.19, 0.043),
                    edge=0,
                )
            drum(
                steel,
                (side * 0.241, end * 1.184, 0.399),
                0.021,
                0.155,
                "X",
                n=8,
                bevel=0,
            )
    for end in (-1, 1):
        box(steel, (0, end * 1.168, 0.305), (0.795, 0.07, 0.068))
        for off in (-0.35, -0.134, 0.134, 0.35):
            drum(rim_metal, (off, end * 1.207, 0.306), 0.015, 0.014, "Y", n=6, bevel=0)
    slab(iron, 0, 0, 0.16, 1.11, 2.15, 0.188)
    slab(enamel, 0, 0, 0.325, 1.36, 2.37, 0.276 if enemy else 0.201, 0.28, 0.78)
    for j in range(5):
        box(
            iron,
            (0, -0.926 + j * 0.074, 0.612 if enemy else 0.548),
            (0.744, 0.044, 0.033),
        )
    for i in (-1, 1):
        z = 0.74 if enemy else 0.64
        bedroll(i * 0.34, z, canvas if i == 1 else rim, leather)
        # Mud flaps with a pinned retaining strip.
        box(iron, (i * 0.568, -1.128, 0.31), (0.34, 0.028, 0.284), (-9, 0, 0), edge=0)
        box(steel, (i * 0.568, -1.13, 0.417), (0.35, 0.04, 0.054), edge=0)
        for off in (-0.122, 0, 0.122):
            drum(
                rim_metal,
                (i * 0.568 + off, -1.154, 0.417),
                0.014,
                0.013,
                "Y",
                n=6,
                bevel=0,
            )
        box(iron, (i * 0.39, 0.835, 0.606 if enemy else 0.534), (0.081, 0.238, 0.028))
    finish(("Courier" if enemy else "Rover") + str(tier))
    drum(iron, (0, 0, 0.016), 0.414, 0.1)
    if enemy:
        slab(enamel, 0, -0.046, 0.052, 1.086, 1.096, 0.294, 0.235, 0.69)
    else:
        drum(enamel, (0, -0.046, 0.21), 0.557, 0.34, top=0.44, n=20)
    slab(accent, 0, -0.075, 0.34, 0.72, 0.72, 0.046, 0.14)
    drum(steel, (-0.133, -0.118, 0.398), 0.174, 0.063)
    drum(iron, (-0.133, -0.118, 0.437), 0.139, 0.022)
    drum(accent, (-0.133, -0.118, 0.456), 0.111, 0.027)
    box(iron, (-0.133, -0.118, 0.483), (0.116, 0.033, 0.029))
    for j in range(8):
        a = j * math.tau / 8
        drum(
            rim_metal,
            (-0.133 + 0.153 * math.cos(a), -0.118 + 0.153 * math.sin(a), 0.433),
            0.012,
            0.014,
            n=6,
            bevel=0,
        )
    # Recessed louvres and a lifted grab handle on the roof.
    box(iron, (0.177, -0.117, 0.391), (0.188, 0.298, 0.022), edge=0)
    for j in range(6):
        box(
            enamel,
            (0.177, -0.234 + j * 0.046, 0.406),
            (0.163, 0.026, 0.019),
            (17, 0, 0),
            edge=0,
        )
    for x in (-0.18, 0.0):
        drum(steel, (x, 0.139, 0.415), 0.013, 0.077, n=6, bevel=0)
    drum(rim_metal, (-0.09, 0.139, 0.452), 0.013, 0.2, "X", n=6, bevel=0)
    for s in (-1, 1):
        box(
            canvas if enemy else rim,
            (s * 0.412, -0.362, 0.232),
            (0.223, 0.311, 0.22),
            edge=0.04,
        )
        box(leather, (s * 0.412, -0.362, 0.232), (0.232, 0.048, 0.229))
    drum(steel, (-0.323, -0.262, 0.718), 0.009, 0.79, top=0.004, n=5)
    box(team, (0, -0.562, 0.186), (0.43, 0.046, 0.078), (-21, 0, 0))
    if tier >= 2:
        box(iron, (0, -0.45, 0.353), (0.74, 0.214, 0.108))
        for j in range(tier):
            drum(accent, (-0.29 + 0.19 * j, -0.44, 0.459), 0.074, 0.129)
        drum(iron, (0.32, -0.397, 0.66), 0.013, 0.57, n=6)
    for side in (-1, 1):
        box(
            team,
            (side * (0.473 if enemy else 0.504), -0.035, 0.215),
            (0.036, 0.188, 0.227),
            (0, -side * (30 if enemy else 19), 0),
        )
    box(steel, (0.187, 0.193, 0.41), (0.209, 0.105, 0.113))
    box(glass, (0.187, 0.25, 0.419), (0.168, 0.018, 0.049), edge=0)
    box(enamel, (0.187, 0.209, 0.464), (0.216, 0.141, 0.018), edge=0)
    # Fixed mantlet and sleeves. Higher tiers fire in pairs, so leave
    # independent sockets for the two recoiling tubes.
    half = 0.166 if tier > 1 else 0.0
    box(enamel, (0, 0.431, 0.205), (0.333 + 2 * half, 0.219, 0.297), edge=0.038)
    for x in (-half, half) if half else (0,):
        drum(iron, (x, 0.553, 0.205), 0.134, 0.085, "Y")
        drum(accent, (x, 0.652, 0.205), 0.115, 0.204, "Y")
        drum(steel, (x, 0.746, 0.205), 0.119, 0.038, "Y")
        drum(iron, (x, 0.77, 0.205), 0.088, 0.023, "Y")
    finish(("CrestB" if enemy else "CrestA") + str(tier))
    # One reusable slide per faction and tier. Local origin is the bore.
    tip = 1.56 + (tier - 1) * 0.074
    drum(steel, (0, (tip + 0.57) / 2, 0), 0.058, tip - 0.57, "Y")
    drum(rim_metal, (0, 0.912, 0), 0.067, 0.224, "Y")
    drum(accent, (0, 1.059, 0), 0.074, 0.071, "Y")
    drum(iron, (0, tip - 0.136, 0), 0.082, 0.258, "Y")
    for y in (tip - 0.242, tip - 0.028):
        drum(steel, (0, y, 0), 0.089, 0.04, "Y")
    for j in range(3):
        y = tip - 0.079 - j * 0.055
        box(dark, (0, y, 0), (0.169, 0.028, 0.068), edge=0.003)
    drum(dark, (0, tip, 0), 0.053, 0.012, "Y")
    finish(("SlideB" if enemy else "SlideA") + str(tier))


def splintered_stump():
    # A flared root collar and jagged sapwood exposed by a snapped trunk.
    detail = random.Random(841)
    bark = paint("SplitBark", (0.118, 0.063, 0.031))
    heart = paint("Sapwood", (0.455, 0.264, 0.112))
    drum(bark, (0, 0, 0.15), 0.34, 0.36, top=0.214, n=13)
    drum(heart, (0, 0, 0.332), 0.179, 0.016, n=13, bevel=0.002)
    drum(base, (0, 0, 0.342), 0.087, 0.01, n=12, bevel=0.001)
    for i in range(17):
        a = i * math.tau / 17
        d = Vector((math.cos(a), math.sin(a), 0))
        root = d * detail.uniform(0.37, 0.69) + Vector((0, 0, -0.035))
        joint = d * 0.174 + Vector((0, 0, detail.uniform(0.19, 0.31)))
        for start, end, r, tone in [
            (joint, root, detail.uniform(0.053, 0.097), bark),
            (
                joint,
                d * detail.uniform(0.15, 0.28)
                + Vector((0, 0, detail.uniform(0.34, 0.61))),
                0.054,
                heart if i % 3 == 0 else bark,
            ),
        ]:
            shard = c.cylinder(
                "Split",
                r,
                (end - start).length,
                (start + end) / 2,
                tone,
                segments=5,
                bevel=0,
                radius_top=0.009,
            )
            shard.rotation_mode = "QUATERNION"
            shard.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(
                (end - start).normalized()
            )
            parts.append(shard)
    finish("Stump")


def grove(style):
    bark = paint("Bark", (0.102, 0.054, 0.027))
    foliage = [(0.166, 0.172, 0.031), (0.45, 0.186, 0.024), (0.048, 0.094, 0.041)]
    greens = [
        paint(f"Leaf{style}{i}", tuple(t * v for v in foliage[style]))
        for i, t in enumerate((0.44, 0.75, 1, 1.27, 1.57))
    ]
    drum(bark, (0, 0, 1.68), 0.148, 3.36, top=0.022, n=8)
    verts, faces, ids = [], [], []
    for j in range(28):
        t = j / 28
        a = j * 2.4
        d = Vector((math.cos(a), math.sin(a), 0))
        rise = Vector((0, 0, 1))
        start = rise * (0.76 + 2.50 * t)
        r = (
            (1.13, 0.72, 1.49)[style]
            * (1 - t ** (1.0 if style == 2 else 3))
            * rng.uniform(0.67, 1.1)
        )
        end = start + d * r + rise * (0.04 if style == 2 else 0.57)
        stem = c.cylinder(
            "Stem",
            0.048,
            (end - start).length,
            (start + end) / 2,
            bark,
            segments=5,
            bevel=0,
            radius_top=0.009,
        )
        stem.rotation_mode = "QUATERNION"
        stem.rotation_quaternion = rise.rotation_difference((end - start).normalized())
        parts.append(stem)
        for i in range(68):
            angle = rng.uniform(0, math.tau)
            axis = Vector((math.cos(angle), math.sin(angle), 0))
            lateral = Vector((-axis.y, axis.x, 0))
            p = end + axis * rng.uniform(0, 0.51) + rise * rng.uniform(-0.41, 0.39)
            if style == 2:
                p = (
                    start
                    + d * r * rng.random()
                    + axis * 0.25
                    + rise * rng.uniform(-0.11, 0.11)
                )
            n = len(verts)
            length = rng.uniform(0.095, 0.197)
            tip = (
                p
                + axis * length
                - rise * (0.17 if style == 1 else rng.uniform(-0.12, 0.12))
            )
            verts.extend(
                (
                    p - axis * length,
                    p + lateral * 0.128,
                    tip,
                    p - lateral * 0.128,
                    p + rise * 0.104,
                )
            )
            for k in range(4):
                faces.append((n + k, n + 4, n + (k + 1) % 4))
                ids.append(rng.choice((0, 1, 1, 2, 3, 4)))
    mesh = bpy.data.meshes.new("Crown")
    mesh.from_pydata(verts, [], faces)
    for m in greens:
        mesh.materials.append(m)
    mesh.polygons.foreach_set("material_index", ids)
    ob = bpy.data.objects.new("Leaves", mesh)
    bpy.context.collection.objects.link(ob)
    parts.append(ob)
    finish("Tree" + str(style))


def sheaf():
    """Three tied bundles leaning against one another, with loose ears and straw."""
    straw = [
        paint(f"Harvest{i}", (0.52 * k, 0.313 * k, 0.108 * k))
        for i, k in enumerate((0.43, 0.65, 0.84, 1.0, 1.29, 1.54))
    ]
    stalks = random.Random(392)
    verts, faces, ids = [], [], []

    def strip(p, q, w, v, tone):
        n = len(verts)
        verts.extend((p - w, p + w, q + v, q - v))
        faces.append((n, n + 1, n + 2, n + 3))
        ids.append(tone)

    up = Vector((0, 0, 1))
    for j, height in enumerate((1.13, 0.86, 1.01)):
        angle = math.tau * j / 3
        lean = Vector((math.cos(angle), math.sin(angle), 0))
        foot = lean * 0.34
        knot = lean * 0.16 + up * height * 0.59
        head = lean * 0.102 + up * height
        for i in range(40):
            a = math.tau * i / 40
            axis = Vector((math.cos(a), math.sin(a), 0))
            w = Vector((-axis.y, axis.x, 0)) * stalks.uniform(0.018, 0.035)
            root = (
                foot + axis * stalks.uniform(0.21, 0.36) - up * stalks.uniform(0, 0.07)
            )
            middle = knot + axis * stalks.uniform(0.091, 0.113)
            tip = (
                head
                + axis * stalks.uniform(0.11, 0.26)
                + up * stalks.uniform(-0.11, 0.11)
            )
            bow = root.lerp(middle, 0.53) + axis * stalks.uniform(-0.024, 0.052)
            tone = stalks.randrange(1, 6)
            strip(root, bow, w, w * 0.83, tone - 1)
            strip(bow, middle, w * 0.83, w * 0.58, tone)
            strip(middle, tip, w * 0.58, w * 0.67, stalks.randrange(1, 6))
            strip(
                tip,
                tip + up * stalks.uniform(0.04, 0.14) + axis * 0.042,
                w * 0.67,
                w * 0.08,
                stalks.randrange(3, 6),
            )
        for i in range(16):
            a = math.tau * i / 16
            b = math.tau * (i + 1) / 16
            p = knot + Vector((math.cos(a), math.sin(a), 0)) * 0.125
            q = knot + Vector((math.cos(b), math.sin(b), 0)) * 0.125
            strip(p, q, up * 0.021, up * 0.021, 0)
            strip(p + up * 0.033, q + up * 0.033, up * 0.012, up * 0.012, 4)
    for i in range(42):
        a = stalks.random() * math.tau
        axis = Vector((math.cos(a), math.sin(a), 0))
        p = axis * stalks.uniform(0.21, 0.59) + up * stalks.uniform(0.034, 0.09)
        w = Vector((-axis.y, axis.x, 0)) * 0.016
        strip(
            p,
            p + axis * stalks.uniform(0.15, 0.44) - up * 0.028,
            w,
            w * 0.28,
            stalks.randrange(1, 6),
        )
    mesh = bpy.data.meshes.new("Wheat")
    mesh.from_pydata(verts, [], faces)
    for tone in straw:
        mesh.materials.append(tone)
    mesh.polygons.foreach_set("material_index", ids)
    ob = bpy.data.objects.new("Stalks", mesh)
    bpy.context.collection.objects.link(ob)
    parts.append(ob)
    bundle = finish("Sheaf").data
    colors = bundle.color_attributes["Col"].data
    for loop in bundle.loops:
        point = bundle.vertices[loop.vertex_index].co
        # Occlusion between the bundles and damp straw near the ground.
        light = min(1.0, 0.18 + max(0, point.z) * 2.8)
        light *= min(1.0, 0.52 + point.xy.length * 1.6)
        r, g, b, a = colors[loop.index].color
        colors[loop.index].color = (r * light, g * light * 0.93, b * light * 0.78, a)


def verge():
    verts, faces, tones = [], [], []
    for i in range(76):
        a = rng.random() * math.tau
        d = Vector((math.cos(a), math.sin(a), 0))
        edge = Vector((-d.y, d.x, 0)) * rng.uniform(0.014, 0.035)
        p = d * rng.uniform(0.0, 0.39)
        apex = p + d * rng.uniform(0.05, 0.22) + Vector((0, 0, rng.uniform(0.09, 0.28)))
        n = len(verts)
        verts.extend((p - edge, p + edge, apex))
        faces.append((n, n + 1, n + 2))
        tones.append(rng.randrange(4))
    mesh = bpy.data.meshes.new("Reeds")
    mesh.from_pydata(verts, [], faces)
    for i, col in enumerate(
        [
            (0.087, 0.118, 0.024),
            (0.195, 0.214, 0.045),
            (0.296, 0.23, 0.085),
            (0.068, 0.105, 0.036),
        ]
    ):
        mesh.materials.append(paint("OchreGrass" + str(i), col))
    mesh.polygons.foreach_set("material_index", tones)
    ob = bpy.data.objects.new("Tufts", mesh)
    bpy.context.collection.objects.link(ob)
    parts.append(ob)
    finish("Grasses")

    for j in range(3):
        for i in range(4):
            bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=2, radius=0.5)
            ob = bpy.context.object
            ob.location = (0.19 * i - 0.28, rng.uniform(-0.23, 0.23), 0)
            ob.scale = (
                rng.uniform(0.58, 0.97),
                rng.uniform(0.48, 0.88),
                rng.uniform(0.69, 1.26),
            )
            ob.data.materials.append(base)
            for v in ob.data.vertices:
                v.co *= rng.uniform(0.8, 1.15)
                v.co.z = min(0.35, v.co.z) + v.co.x * 0.19
            parts.append(ob)
        finish("Crag" + str(j))


def specialist_body(faction, kind, tier, key, palette):
    """Tag the original separate wheel meshes before joining the painted hull."""
    player = faction == "player"
    if player:
        vp = vehicles_player
        sx, sy, sz = (a * b for a, b in zip(vp.TIER_SCALE[tier], vp.TYPE_SCALE[kind]))
        hull, _ = vp.build_hull(
            vp.Kit((sx, sy, sz)), tier, kind, vp.Mats(), separate=True
        )
        gauge = 0.6 * sx
        wheel_y = 0.15 * sz
        radius = (0.15, 0.13, 0.12)[tier - 1] * (sy + sz) * 0.5
        bend = 0.17 * sz + 0.005
        run = 1.96 * sy - 0.34 * sz
        offset = -0.02 * sy
    else:
        ve = vehicles_enemy
        dims = ve.dims(kind, tier)
        hull, _ = ve.hull(ve.mats(), tier, kind, separate=True)
        gauge = 0.56 * dims["sx"] + (0.03 if tier == 3 else 0)
        wheel_y = radius = dims["tyre"]
        run = bend = offset = 0.0
    centres = [ob.location.y for ob in hull if ob.name.startswith("Tyre")]
    for ob in hull:
        name = ob.name
        # Subpixel bevel strips on the small fittings dwarf the main panels
        # in vertex count once they have per-face paint and animation tags.
        for modifier in list(ob.modifiers):
            if modifier.type == "BEVEL":
                if modifier.width <= 0.006:
                    ob.modifiers.remove(modifier)
                else:
                    modifier.segments = 1
        if player and name.startswith("Cleat"):
            bpy.data.objects.remove(ob, do_unlink=True)
            continue
        if player and name.startswith(("Wheel", "Hub")):
            motion_tag(ob, 0.25 - ob.location.y * 0.2)
        elif not player and name.startswith(("Tyre", "Rim", "Lug")):
            centre = min(centres, key=lambda y: abs(y - ob.location.y))
            motion_tag(ob, 0.25 - centre * 0.2)
        for slot in ob.material_slots:
            material = slot.material.name.split(".")[0]
            if material in palette:
                slot.material = palette[material]
        parts.append(ob)
        if name.startswith("Hub" if player else "Rim"):
            side = math.copysign(1, ob.location.x)
            x = ob.location.x + side * (0.045 * sx if player else 0.09 * dims["sx"])
            y = ob.location.y
            start = len(parts)
            drum(rim_metal, (x, y, wheel_y), radius * 0.43, 0.014, "X", n=10, bevel=0)
            drum(
                iron,
                (x + side * 0.01, y, wheel_y),
                radius * 0.28,
                0.016,
                "X",
                n=8,
                bevel=0,
            )
            drum(
                base,
                (x + side * 0.02, y + radius * 0.13, wheel_y),
                radius * 0.11,
                0.012,
                "X",
                n=6,
                bevel=0,
            )
            for cap in parts[start:]:
                motion_tag(cap, 0.25 - y * 0.2)
    if player:
        for side in (-1, 1):
            belt_links(
                side * gauge, bpy.data.materials["Dust"], run, bend, offset, 0.316 * sx
            )
    body = finish("Chassis_" + key)
    body["rolling"] = [gauge, radius, wheel_y, run, bend, offset]


def specialist(faction, kind, tier):
    """Reuse the sprite source art, retaining the original local pivot and scale."""
    key = f"{faction}_{kind}_t{tier}"
    source = out.parent / "blender" / "vehicles" / (key + ".glb")
    bpy.ops.object.select_all(action="DESELECT")
    bpy.ops.import_scene.gltf(filepath=str(source), import_shading="NORMALS")
    imported = {obj.name: obj for obj in bpy.context.selected_objects}
    top = imported["Turret"]
    pivot = top.matrix_world.translation.copy()
    # Retain the class colours from the original sprite palette under the
    # faction paint, with team markings kept independent of both.
    reference = vehicles_player if faction == "player" else vehicles_enemy
    coat = (0.215, 0.212, 0.12) if faction == "player" else (0.095, 0.143, 0.184)
    pigment = tuple(0.43 * a + 0.57 * b for a, b in zip(coat, reference.PAINT[kind]))
    palette = {
        "TeamMark": team,
        "Metal": steel,
        "Patch": base,
        "Light": lamp,
        "Paint": paint(f"Enamel_{faction}_{kind}", pigment),
        "FuelTank": paint("BurntOrange", (0.49, 0.128, 0.046)),
        "Copper": paint("AgedCopper", (0.38, 0.161, 0.061)),
        "ArcGlow": paint("Ion", (0.0, 1.0, 1.0)),
    }
    for name in ("Barrel", "Turret"):
        part = imported.pop(name)
        transform = part.matrix_world.copy()
        transform.translation -= pivot
        part.parent = None
        part.matrix_world = transform
        for slot in part.material_slots:
            keyname = slot.material.name.split(".")[0]
            if keyname in palette:
                slot.material = palette[keyname]
        parts.append(part)
    for obj in imported.values():
        bpy.data.objects.remove(obj, do_unlink=True)
    drum(iron, (0, 0, 0.002), 0.34, 0.087, n=16)
    finish("Crest_" + key)
    specialist_body(faction, kind, tier, key, palette)


def standard():
    # Cast stone footing, stepped brass ferrule, rope and finial.
    box(base, (0, 0, 0.065), (0.62, 0.62, 0.18), edge=0.026)
    box(stone, (0, 0, 0.186), (0.50, 0.50, 0.09), edge=0.019)
    drum(steel, (0, 0, 0.32), 0.173, 0.21, top=0.111, n=8)
    drum(brass, (0, 0, 0.418), 0.125, 0.044, n=8)
    drum(steel, (0, 0, 1.51), 0.047, 2.2, top=0.03, n=10, bevel=0)
    drum(trim, (-0.069, 0, 1.59), 0.008, 1.86, n=5, bevel=0)
    for z in (0.67, 1.75, 2.52):
        drum(brass, (0, 0, z), 0.058, 0.044, n=10)
    drum(brass, (0, 0, 2.622), 0.078, 0.104, top=0.021, n=10)
    for sx in (-1, 1):
        for sy in (-1, 1):
            drum(iron, (sx * 0.177, sy * 0.177, 0.24), 0.021, 0.025, n=6, bevel=0)
    finish("Standard")


def aircraft_palette(body):
    palette = {
        "Paint": paint("Enamel_Olive", (0.105, 0.116, 0.071)),
        "Paint2": paint("Enamel_Engine", (0.063, 0.073, 0.054)),
        "Metal": steel,
        "TeamMark": team,
        "Glass": glass,
        "Light": lamp,
        "InsigniaDark": dark,
        "Patch": base,
    }
    for slot in body.material_slots:
        name = slot.material.name.split(".")[0]
        if name in palette:
            slot.material = palette[name]
    parts.append(body)


def ordnance():
    # Local +Z points downrange. The exhaust sits immediately behind the base.
    for rocket in [False, True]:
        length = 0.64 if rocket else 0.33
        drum(steel, (0, 0, 0), 0.085, length, n=12)
        drum(brass, (0, 0, length / 2 - 0.055), 0.089, 0.058, n=12)
        drum(base, (0, 0, length / 2 + 0.076), 0.085, 0.153, top=0.022, n=12)
        drum(iron, (0, 0, -length / 2), 0.09, 0.067, n=12)
        if rocket:
            drum(trim, (0, 0, 0.055), 0.086, 0.29, n=12)
            for a in (0, 90):
                box(
                    steel,
                    (0, 0, -0.217),
                    (0.385, 0.023, 0.142),
                    rot=(0, 0, a),
                    edge=0.005,
                )
        drum(lamp, (0, 0, -length / 2 - 0.04), 0.067, 0.022, n=12)
        finish("Rocket" if rocket else "HowitzerRound")


def wreck_parts():
    # Model each fragment flat on Z=0, so the same pivot works for its
    # last bounce and its resting pose on the terrain.
    for name, r in [("Hub", 0.185), ("Wheel", 0.27)]:
        drum(dark, (0, 0, 0.088), r, 0.176, n=20, bevel=0.017)
        drum(steel, (0, 0, 0.163), r * 0.71, 0.054, n=20)
        drum(iron, (0, 0, 0.191), r * 0.51, 0.012, n=16)
        drum(base, (0, 0, 0.203), r * 0.28, 0.051, n=8)
        for a in range(0, 360, 60):
            ang = math.radians(a)
            drum(
                steel,
                (r * 0.4 * math.cos(ang), r * 0.4 * math.sin(ang), 0.205),
                0.014,
                0.023,
                n=6,
            )
        finish("Salvage" + name)
    parts.append(
        c.poly_z(
            "Skirt",
            [
                (-0.36, -0.18),
                (0.18, -0.18),
                (0.31, -0.06),
                (0.235, 0.014),
                (0.34, 0.16),
                (-0.32, 0.16),
            ],
            0.0,
            0.049,
            base,
            bevel=0.009,
        )
    )
    box(team, (-0.168, 0, 0.052), (0.11, 0.319, 0.009), edge=0.002)
    box(iron, (-0.062, 0.138, 0.067), (0.5, 0.037, 0.048))
    for x in (-0.272, 0.138):
        drum(steel, (x, -0.121, 0.057), 0.026, 0.018, n=6)
    finish("SalvagePlate")
    for y in (-0.162, 0, 0.162):
        box(steel, (0, y, 0.037), (0.278, 0.147, 0.072))
        box(iron, (0, y, 0.083), (0.23, 0.063, 0.033))
        drum(base, (0, y + 0.078, 0.04), 0.029, 0.31, "X", n=8)
    finish("SalvageTread")


def saucer():
    aircraft_palette(ufo.build())
    # Recessed radial cooling banks, paired fasteners and a ventral projector.
    for i in range(8):
        angle = 22.5 + i * 45
        a = math.radians(angle)
        for k in range(4):
            r = 0.83 + k * 0.059
            box(
                iron,
                (r * math.cos(a), r * math.sin(a), 0.228 - 0.015 * k),
                (0.028, 0.213, 0.019),
                rot=(0, 14, angle),
                edge=0.003,
            )
        for side in (-1, 1):
            b = a + 0.101 * side
            drum(
                base,
                (1.096 * math.cos(b), 1.096 * math.sin(b), 0.151),
                0.023,
                0.024,
                n=6,
            )
        b = a + math.pi / 8
        box(
            team,
            (1.213 * math.cos(b), 1.213 * math.sin(b), 0.101),
            (0.156, 0.207, 0.023),
            rot=(0, 16, angle + 22.5),
        )
    drum(steel, (0, 0, -0.349), 0.342, 0.103, top=0.38, n=32)
    drum(iron, (0, 0, -0.427), 0.25, 0.081, n=24)
    drum(lamp, (0, 0, -0.478), 0.157, 0.04, n=24)
    finish("Saucer")


def attack_drone():
    olive = paint("Enamel_Drone", (0.142, 0.15, 0.091))
    parts.append(
        unit_sheets.loft(
            "Pod",
            [
                (0.75, 0.048, 0.045, 0),
                (0.62, 0.118, 0.115, 0),
                (0.19, 0.16, 0.135, 0.015),
                (-0.21, 0.14, 0.115, 0.021),
                (-0.53, 0.074, 0.071, 0.025),
            ],
            olive,
            sides=14,
        )
    )
    drum(brass, (0, 0.588, 0), 0.125, 0.065, "Y")
    drum(iron, (0, 0.709, 0), 0.088, 0.096, "Y")
    drum(glass, (0, 0.769, 0), 0.067, 0.044, "Y")
    drum(steel, (0, -0.511, 0.025), 0.095, 0.13, "Y")
    drum(iron, (0, -0.59, 0.025), 0.068, 0.078, "Y")
    drum(lamp, (0, -0.657, 0.025), 0.038, 0.068, "Y")
    for i in range(5):
        box(
            iron,
            (0, 0.14 - i * 0.063, 0.15 - i * 0.002),
            (0.155, 0.028, 0.017),
            edge=0.003,
        )
    for side in (-1, 1):

        def panel(mat, points, z, h, side=side):
            path = [(side * x, y) for x, y in points]
            parts.append(c.poly_z("Panel", path, z, h, mat, bevel=min(0.007, h / 3)))

        panel(
            olive,
            [(0.06, 0.35), (0.96, -0.362), (0.93, -0.546), (0.08, -0.188)],
            -0.025,
            0.062,
        )
        panel(
            team,
            [(0.48, 0.019), (0.744, -0.192), (0.744, -0.47), (0.48, -0.356)],
            -0.031,
            0.075,
        )
        panel(
            trim,
            [(0.772, -0.217), (0.817, -0.252), (0.817, -0.49), (0.772, -0.469)],
            0.037,
            0.009,
        )
        box(
            steel,
            (side * 0.501, -0.298, 0.052),
            (0.754, 0.02, 0.017),
            rot=(0, 0, -side * 23),
            edge=0.002,
        )
        fin = c.profile_x(
            "Winglet",
            [(-0.55, 0), (-0.33, 0), (-0.47, 0.21), (-0.578, 0.22)],
            0.036,
            steel,
            bevel=0.006,
        )
        fin.location = (side * 0.927, 0, 0)
        fin.rotation_euler.y = side * 0.24
        parts.append(fin)
        box(
            team,
            (side * 0.127, 0.258, 0.071),
            (0.041, 0.21, 0.064),
            rot=(0, side * 32, 0),
        )
    finish("Drone")


def strike_jet():
    aircraft_palette(fighter.build())
    # Recessed exhausts, hinge lines and engine cooling slots.
    for side in (-1, 1):
        x = side * 0.13
        drum(iron, (x, -1.3, 0.02), 0.124, 0.09, "Y")
        drum(steel, (x, -1.432, 0.02), 0.119, 0.033, "Y")
        for i in range(6):
            box(
                iron,
                (x, -0.62 - i * 0.063, 0.161 - i * 0.003),
                (0.119, 0.026, 0.017),
                edge=0.003,
            )
        box(steel, (side * 0.565, -0.722, 0.022), (0.54, 0.018, 0.01), edge=0.002)
        box(steel, (side * 0.802, -0.619, 0.022), (0.018, 0.45, 0.01), edge=0.002)
        box(trim, (side * 1.085, -0.752, 0.023), (0.042, 0.194, 0.012), edge=0.002)
    box(steel, (0, 0.657, 0.229), (0.177, 0.02, 0.016), edge=0.003)
    finish("Fighter")


def bomber_run():
    aircraft_palette(bomber.build())
    # Cockpit bows, wing hinges and nacelle collars on the 5 m airframe.
    for y, z, w in [(1.28, 0.342, 0.31), (1.08, 0.366, 0.32)]:
        box(steel, (0, y, z), (w, 0.026, 0.022), edge=0.004)
    drum(steel, (0, 1.712, 0.02), 0.153, 0.034, "Y")
    drum(iron, (0, 0.45, 0.334), 0.18, 0.034)
    for side in (-1, 1):
        box(
            steel,
            (1.29 * side, -0.141, 0.077),
            (1.8, 0.021, 0.014),
            rot=(0, 0, side * 6),
            edge=0.003,
        )
        for x in (0.54, 1.26, 2.09):
            box(
                steel,
                (x * side, 0.088, 0.077),
                (0.019, 0.79 - 0.18 * x, 0.013),
                edge=0.002,
            )
        for x in (0.9 * side, 1.65 * side):
            drum(steel, (x, 0.64, -0.02), 0.163, 0.05, "Y")
            drum(iron, (x, -0.484, -0.02), 0.119, 0.12, "Y")
            drum(steel, (x, -0.628, -0.02), 0.105, 0.043, "Y")
            drum(steel, (x, 0.98, -0.02), 0.044, 0.065, "Y")
        box(
            iron, (side * 0.154, 0, -0.346), (0.042, 1.06, 0.175), rot=(0, side * 16, 0)
        )
    finish("Bomber")

    # Vertical ordnance, with a light identification band and cruciform tail.
    drum(iron, (0, 0, 0), 0.113, 0.48)
    drum(steel, (0, 0, -0.29), 0.046, 0.124, top=0.114)
    drum(brass, (0, 0, -0.165), 0.118, 0.064)
    drum(steel, (0, 0, 0.276), 0.11, 0.135, top=0.053)
    for angle in (0, 90):
        box(steel, (0, 0, 0.347), (0.346, 0.03, 0.194), rot=(0, 0, angle))
    finish("Bomb")


def helicopter():
    body, _ = gunship.build(moving_rotors=True)
    aircraft_palette(body)
    for side in (-1, 1):
        for i in range(7):
            box(
                iron,
                (side * 0.171, -0.43 + i * 0.061, 0.705),
                (0.108, 0.027, 0.013),
                edge=0.002,
            )
        box(steel, (side * 0.25, -0.09, 0.64), (0.024, 0.73, 0.034))
        box(
            team,
            (side * 0.33, -0.30, 0.45),
            (0.072, 0.24, 0.024),
            rot=(0, side * 39, 0),
        )
        drum(iron, (side * 0.079, 1.45, 0.08), 0.037, 0.24, "Y")
    for y, z, w in [(0.55, 0.606, 0.35), (0.939, 0.487, 0.374), (1.25, 0.404, 0.31)]:
        box(steel, (0, y, z), (w, 0.028, 0.018), edge=0.003)
    finish("Gunship")

    body, _, _ = dropship.build_dropship(moving_rotors=True)
    aircraft_palette(body)
    for y, z in [(1.6, 1.26), (-1.75, 1.68)]:
        drum(iron, (0, y, z - 0.08), 0.117, 0.09)
        drum(steel, (0, y, z), 0.14, 0.084)
        drum(dark, (0, y, z + 0.055), 0.08, 0.033)
    for side in (-1, 1):
        x = side * 0.42
        for y in (-1.62, -1.38, -0.86, -0.75):
            drum(steel, (x, y, 1.02), 0.18, 0.042, "Y")
        drum(dark, (x, -0.718, 1.02), 0.143, 0.031, "Y")
        drum(steel, (x, -0.692, 1.02), 0.052, 0.042, "Y")
        drum(iron, (x, -1.72, 1.02), 0.138, 0.14, "Y")
        drum(dark, (x, -1.794, 1.02), 0.106, 0.015, "Y")
        box(iron, (x, -1.2, 0.81), (0.18, 0.71, 0.19))
        for y in (0.5, -0.3):
            drum(steel, (side * 0.816, y, -0.42), 0.08, 0.024, "X")
        for y in (-1.13, -0.75, 0.74, 1.24):
            box(steel, (side * 0.619, y, 0.22), (0.035, 0.032, 0.81))
        for z in (-0.025, 0.33):
            box(iron, (side * 0.628, -0.21, z), (0.026, 1.86, 0.027))
        for i in range(8):
            box(iron, (side * 0.32, -0.55 + i * 0.08, 0.797), (0.24, 0.039, 0.035))
        box(
            glass,
            (side * 0.353, 1.94, 0.514),
            (0.18, 0.37, 0.094),
            rot=(-28, side * 25, 0),
        )
        drum(lamp, (side * 0.21, 2.35, 0.097), 0.048, 0.055, "Y")
    box(glass, (0, 2.108, 0.536), (0.59, 0.38, 0.082), rot=(-34, 0, 0))
    box(steel, (0, 2.132, 0.571), (0.032, 0.42, 0.032), rot=(-34, 0, 0))
    finish("Dropship")


def fortifications():
    # Keep the original footprint, pivot height and barrel offsets. Both
    # meshes share a ground origin, with the head free to turn about Z.
    materials = turrets.mats()
    materials.update(
        team=team,
        metal=steel,
        rubber=dark,
        light=lamp,
        glass=glass,
        dark=iron,
        paint=paint("Enamel_Fort", (0.225, 0.206, 0.123)),
        paint2=paint("Enamel_Hatch", (0.147, 0.138, 0.093)),
        sandbag=paint("Canvas", (0.36, 0.274, 0.155)),
        concrete=paint("Cement", (0.284, 0.255, 0.206)),
        wood=paint("Oak", (0.246, 0.141, 0.058)),
    )
    for kind, build in turrets.BUILD.items():
        foundation, mount, _, _ = build(materials)
        parts.append(foundation)
        finish("Fort_base_" + kind)
        parts.append(mount)
        finish("Fort_head_" + kind)


standard()
sheaf()
verge()
depot()
exchange()
for kind in ("mine", "tech", "power", "radar"):
    utility(kind)
for style in range(3):
    village(style, False)
    village(style, True)
    grove(style)
for tier in (1, 2, 3):
    vehicle(False, tier)
    vehicle(True, tier)
for faction in ("player", "enemy"):
    for kind in ("flame", "flak", "siege", "arc"):
        for tier in (1, 2, 3):
            specialist(faction, kind, tier)
fortifications()
helicopter()
bomber_run()
strike_jet()
attack_drone()
saucer()
wreck_parts()
splintered_stump()
ordnance()
bpy.ops.export_scene.gltf(
    filepath=str(out / "river.glb"),
    export_format="GLB",
    export_yup=True,
    export_materials="EXPORT",
    export_vertex_color="ACTIVE",
    export_apply=True,
    export_extras=True,
)

# Keep road ruts, farm plots and riverbeds tied to the mission grid.
level = json.loads(
    (out.parents[1] / "levels/level_01.json").read_text(encoding="utf-8")
)
pixels, scale, flow = first_light.field_data(level, lane_coordinates=True)
water = np.array(
    [[ch in "~=" for ch in line] for line in level["map"]], dtype=np.float32
)
water = water.repeat(scale, axis=0).repeat(scale, axis=1)
for stride in (6, 4, 3, 2, 1):
    for axis in (0, 1):
        water = (
            water * 2 + np.roll(water, stride, axis) + np.roll(water, -stride, axis)
        ) * 0.25
pixels[:, :, 3] = water
height, width = water.shape
image = bpy.data.images.new("Landscape", width, height, alpha=True)
image.colorspace_settings.name = "Non-Color"
image.alpha_mode = "CHANNEL_PACKED"
image.file_format = "PNG"
for filename, values in [("fields.png", pixels), ("flow.png", flow)]:
    image.pixels.foreach_set(values[::-1].ravel())
    image.filepath_raw = str(out / filename)
    image.save()
