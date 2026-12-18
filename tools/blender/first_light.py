"""First Light scenery. Layout coordinates are in map cells, with south positive."""

import itertools
import json
import math
import os
import random
import tempfile

import bmesh
import bpy
import farmhouse
import numpy as np

LANES = [
    [(8, 119), (23, 116), (35, 112), (49, 112), (57, 109), (63, 109), (65, 113), (75, 119), (89, 113)],
    [
        (49, 130),
        (49, 112),
        (45, 103),
        (45, 95),
        (50, 85),
        (50, 73),
        (49.5, 63),
        (47, 54),
        (49, 45),
        (44, 34),
        (45, 24),
        (50, 17),
        (50, 0),
    ],
    [(9, 101), (13, 107), (23, 110), (35, 108), (45, 103), (56, 103), (63, 109)],
    [(15, 85), (10, 94), (9, 101)],
    [(35, 108), (37, 100), (37, 95), (32, 89), (31, 79)],
    [(15, 85), (16, 68), (16, 58), (12, 51), (12, 38), (8, 28), (11, 17), (24, 10)],
    [(15, 85), (31, 79), (39, 78), (50, 79), (61, 79), (69, 79), (84, 74), (84.5, 60), (84, 44)],
    [(89, 113), (87, 91), (84, 74)],
    [(63, 109), (65, 94), (69, 79)],
    [(12, 51), (22, 53), (31, 51), (47, 54), (57, 51), (69, 51), (84, 44), (91, 29), (91, 11)],
    [(11, 17), (24, 10), (34, 14), (37, 21), (45, 24), (54, 24), (64, 22), (76, 19), (91, 11)],
    [(50, 17), (59, 17), (64, 22), (64, 29), (59, 35), (55, 39), (49, 45)],
    [(31, 51), (34, 38), (36, 29), (37, 21)],
    [(69, 51), (74, 43), (84, 44)],
]
FIELDS = [
    (28, 114, 41, 125),
    (42, 115, 47, 125),
    (51, 115, 57, 123),
    (49, 96, 58, 102),
    (26, 102, 33, 107),
    (36, 101, 42, 108),
    (13, 87, 20, 91),
    (52, 83, 61, 96),
    (69, 96, 81, 106),
    (75, 110, 85, 116),
    (23, 67, 37, 75),
    (60, 56, 72, 63),
    (20, 46, 27, 51),
    (32, 31, 37, 40),
    (9, 19, 20, 31),
    (48, 26, 59, 33),
    (51, 6, 63, 15),
    (65, 8, 78, 17),
    (28, 5, 40, 13),
    (73, 45, 80, 54),
]
COTTAGES = [
    (27, 19),
    (30, 19),
    (31, 20),
    (57, 37),
    (60, 37),
    (63, 37),
    (52, 45),
    (55, 46),
    (35, 92),
    (38, 92),
    (41, 92),
    (66, 109),
    (68, 110),
    (71, 110),
    (16, 103),
    (15, 107),
]


def crossing(x):
    return min((16, 49, 84), key=lambda centre: abs(centre - x))


def field_data(level, *, lane_coordinates=False):
    # Linear data texture: dirt coverage, wheel ruts and ploughed fields.
    scale = 16
    w, h = len(level["map"][0]) * scale, len(level["map"]) * scale
    z, x = np.ogrid[:h, :w]
    x, z = (x + 0.5) / scale, (z + 0.5) / scale
    dist = np.full((h, w), 100, dtype=np.float32)
    if lane_coordinates:
        flow = np.zeros((h, w, 4), dtype=np.float32)
    for lane in LANES:
        travelled = 0.0
        for (a, b), (u, v) in itertools.pairwise(lane):
            dx, dz = u - a, v - b
            region = np.s_[
                max(0, int(min(b, v) - 2) * scale) : int(max(b, v) + 3) * scale,
                max(0, int(min(a, u) - 2) * scale) : int(max(a, u) + 3) * scale,
            ]
            xx, zz = x[:, region[1]] - a, z[region[0], :] - b
            t = np.clip((xx * dx + zz * dz) / (dx * dx + dz * dz), 0, 1)
            distance = np.hypot(xx - t * dx, zz - t * dz)
            if lane_coordinates:
                # Store a circular longitudinal coordinate to keep bilinear samples
                # continuous at the seam between successive texture repeats.
                length = math.hypot(dx, dz)
                phase = (travelled + t * length) * math.tau / 2.65
                lateral = (zz * dx - xx * dz) / length
                take = (distance < dist[region]) & (distance < 1.32)
                patch = flow[region]
                patch[:, :, 0][take] = np.clip(0.5 + lateral[take] / 2.15, 0, 1)
                patch[:, :, 1][take] = 0.5 + 0.5 * np.cos(phase[take])
                patch[:, :, 2][take] = 0.5 + 0.5 * np.sin(phase[take])
                patch[:, :, 3][take] = np.clip((1.03 - distance[take]) * 4.0, 0, 1)
                travelled += length
            dist[region] = np.minimum(dist[region], distance)
    edge = 0.09 * np.sin(x * 4 + np.sin(z * 3)) + 0.06 * np.cos(z * 5 + x)
    data = np.ones((h, w, 4), dtype=np.float32)
    data[:, :, 0] = np.clip((1.14 + edge - dist) * 2.4, 0, 1)
    data[:, :, 1] = np.clip(1 - abs(dist - 0.42) * 6, 0, 1)
    data[:, :, 2] = 0
    for a, b, u, v in FIELDS:
        margin = np.minimum(np.minimum(x - a, u - x), np.minimum(z - b, v - z))
        data[:, :, 2] = np.maximum(data[:, :, 2], np.clip((margin + edge) * 3, 0, 1))
    for building in level["buildings"]:
        a, b = building["cell"]
        r = 1.5 if building["type"] in ("factory", "hq") else 1
        d = np.hypot(np.maximum(abs(x - a - r) - r, 0), np.maximum(abs(z - b - r) - r, 0))
        data[:, :, 0] = np.maximum(data[:, :, 0], np.clip((1.6 + edge - d) * 1.4, 0, 1))
    if lane_coordinates:
        return data, scale, flow
    return data, scale


def masks(g, raw, level):
    data, scale = field_data(level)
    h, w = data.shape[:2]
    image = bpy.data.images.new("Farmland", w, h, alpha=False)
    image.colorspace_settings.name = "Non-Color"
    image.pixels.foreach_set(data.ravel())
    mapping = g.node("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (scale / (2 * w), -scale / (2 * h), 1)
    g.link(raw, mapping.inputs["Vector"])
    tex = g.node("ShaderNodeTexImage", image=image, extension="EXTEND")
    g.link(mapping.outputs[0], tex.inputs[0])
    split = g.node("ShaderNodeSeparateXYZ")
    g.link(tex.outputs[0], split.inputs[0])
    return split.outputs


def pasture(g, raw, co, patch, macro, tex, grade, level):
    road, tracks, field = masks(g, raw, level)
    grass = g.mix(
        patch, tex(g, "grass_ground", "diff", 0.23, co), tex(g, "leafy_grass", "diff", 0.34, co, 31)
    )
    tint = g.mix(macro, (0.17, 0.55, 0.21), (0.56, 0.91, 0.32))
    pigment = g.node("ShaderNodeMixRGB", blend_type="MULTIPLY")
    pigment.inputs[0].default_value = 1.0
    g.link(grass, pigment.inputs[1])
    g.link(tint, pigment.inputs[2])
    meadow = pigment.outputs[0]
    rows = tex(g, "farm_furrows", "diff", 0.115, raw)
    crops = g.mix(macro, grade(g, rows, 1.2, 1.35), grade(g, rows, 1.3, 2.1, 0.55))
    lane = grade(g, tex(g, "dirt_aerial_02", "diff", 0.18, co), 0.72, 1.65)
    lane = g.mix(tracks, lane, grade(g, lane, 0.85, 0.57))
    return g.mix(road, g.mix(field, meadow, crops), lane)


def village(rows, damaged=False):
    occupied = set()
    for i, (a, b) in enumerate(COTTAGES):
        assert rows[b][a : a + 2] == "##"
        farmhouse.place(a, b, i % 3, damaged)
        occupied.update([(a, b), (a + 1, b)])
    return occupied


def render_cottages(scene, out, damaged=False):
    """Render the same scene around each cottage, with trees drawn separately by Godot."""
    from mathutils import Vector

    ppm, size, columns = 72, 640, 4
    atlas = np.empty((size * 4, size * columns, 4), dtype=np.float32)
    camera = scene.camera
    offset = camera.rotation_euler.to_matrix() @ Vector((0, 0, 120))
    camera.data.ortho_scale = size / ppm
    scene.render.resolution_x = scene.render.resolution_y = size
    scene.render.use_persistent_data = True
    scene.render.image_settings.file_format = "PNG"
    # Low garden shrubs behind the fences, leaving the path to each door open.
    rng = random.Random(738)
    for a, b in COTTAGES:
        for side in (-1, 1):
            for j in range(rng.randint(2, 5)):
                plant = bpy.data.objects.new("Garden", foliage(rng.randrange(3)))
                scene.collection.objects.link(plant)
                plant.location = (2 * a + 2 + side * (1.64 - j * 0.23), -2 * b - 1.75, 0.11)
                plant.scale = (0.23, 0.17, rng.uniform(0.14, 0.36))
                plant.rotation_euler.z = rng.uniform(-0.45, 0.45)
    centres = []
    with tempfile.TemporaryDirectory() as work:
        scene.render.filepath = os.path.join(work, "tile.png")
        for i, (a, b) in enumerate(COTTAGES):
            x, z = 2 * a + 2, 2 * b + 1
            centres.append([x, z])
            camera.location = Vector((x, -z, 1.25)) + offset
            bpy.ops.render.render(write_still=True)
            tile = bpy.data.images.load(scene.render.filepath, check_existing=False)
            tile.colorspace_settings.name = "Non-Color"
            pixels = np.empty((size, size, 4), dtype=np.float32)
            tile.pixels.foreach_get(pixels.ravel())
            row, col = divmod(i, columns)
            atlas[row * size : (row + 1) * size, col * size : (col + 1) * size] = pixels[::-1]
            bpy.data.images.remove(tile)
    sheet = bpy.data.images.new("Village", atlas.shape[1], atlas.shape[0], alpha=False)
    sheet.colorspace_settings.name = "Non-Color"
    sheet.pixels.foreach_set(atlas[::-1].ravel())
    sheet.file_format = "JPEG"
    sheet.filepath_raw = out
    scene.render.image_settings.quality = 97
    sheet.save()
    with open(os.path.splitext(out)[0] + ".json", "w") as f:
        if damaged:
            json.dump({"trees": tree_positions}, f)
        else:
            json.dump({"ppm": ppm, "size": size, "centres": centres, "height": 1.25}, f)


def foliage(index):
    name = f"Leaves{index}"
    if name in bpy.data.meshes:
        return bpy.data.meshes[name]
    rng = random.Random(index)
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    # Break up the outline with offset boughs and smaller clusters at the crown.
    for i in range(110):
        angle = i * 2.4
        height = rng.uniform(-0.76, 0.96)
        radius = (1 - height**2) ** 0.5 * rng.uniform(0.35, 0.92)
        radius *= 1 + 0.2 * math.cos(3 * angle + index + height)
        pos = (radius * math.cos(angle) + 0.17 * height, radius * math.sin(angle), height)
        verts = bmesh.ops.create_icosphere(bm, subdivisions=2, radius=rng.uniform(0.14, 0.38))["verts"]
        for vert in verts:
            vert.co *= rng.uniform(0.72, 1.25)
        bmesh.ops.translate(bm, verts=verts, vec=pos)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(
        farmhouse.finish(name, [(0.048, 0.14, 0.029), (0.13, 0.22, 0.037), (0.083, 0.18, 0.054)][index], 8)
    )
    return mesh


tree_positions = []


def tree(x, z, templates):
    """Record the canopy and consume the same layout samples as the original baked trees."""
    size = random.uniform(0.72, 1.27)
    tree_positions.append([x, z, round(size, 3)])
    random.randrange(3)
    random.uniform(0.9, 1.35)
    random.random()
    for _ in range(3):
        random.choice(templates)
        random.random()
