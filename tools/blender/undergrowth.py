"""Render four by two 192 x 128 woodland floor tiles at 64 px/m."""

import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as c
import render_setup
import woodland

c.reset_scene()
scene = render_setup.setup(768, 256, 12, samples=32)
scene.cycles.max_bounces = 3
stone = c.material("Granite", (0.19, 0.17, 0.146), roughness=0.91)
colors = [(0.058, 0.088, 0.018), (0.14, 0.19, 0.036), (0.32, 0.29, 0.094), (0.39, 0.31, 0.134)]
grasses = [c.material(f"Blade{i}", color, roughness=0.92) for i, color in enumerate(colors)]
for i in range(8):
    rng = random.Random(945 + i)
    u, v = (i % 4 - 1.5) * 3, (0.5 - i // 4) * 4
    origin = Vector((u - v, u + v, 0)) / math.sqrt(2)
    verts, faces, tones = [], [], []
    for j in range(44):
        angle = j * 2.4 + i
        r = rng.uniform(0.28, 1.04)
        foot = origin + Vector((math.cos(angle), math.sin(angle), 0)) * r
        if j < 2 + i % 3:
            shrub = bpy.data.objects.new("Bramble", woodland.spray((i + j) % 2, j % 3))
            scene.collection.objects.link(shrub)
            shrub.location = foot + Vector((0, 0, 0.14))
            shrub.scale = (0.29, 0.28, rng.uniform(0.18, 0.34))
            shrub.rotation_euler.z = angle
        elif j < 9:
            size = rng.uniform(0.046, 0.135)
            points = [(size * math.cos(k * 1.257), size * 0.76 * math.sin(k * 1.257)) for k in range(5)]
            rock = c.poly_z("Granite", points, 0, size * 0.82, stone, top_scale=0.57, bevel=0.012)
            rock.location = foot
            rock.rotation_euler.z = angle
        height = rng.uniform(0.07, 0.31)
        for k in range(19):
            a = rng.random() * math.tau
            d = Vector((math.sin(a), math.cos(a), 0))
            edge = Vector((-d.y, d.x, 0)) * 0.016
            base = foot + d * rng.uniform(0, 0.067)
            tip = base + (d * rng.uniform(0.1, 0.92) + Vector((0, 0, rng.uniform(0.5, 1)))) * height
            n = len(verts)
            verts.extend((base - edge, base + edge, tip))
            faces.append((n, n + 1, n + 2))
            tones.append(rng.choice((0, 1, 1, 2, i % 4)))
    mesh = bpy.data.meshes.new("Tussocks")
    mesh.from_pydata(verts, [], faces)
    for mat in grasses:
        mesh.materials.append(mat)
    mesh.polygons.foreach_set("material_index", tones)
    scene.collection.objects.link(bpy.data.objects.new("Tussocks", mesh))
bpy.ops.mesh.primitive_plane_add(size=25)
bpy.context.object.is_shadow_catcher = True
scene.render.filepath = str(Path(c.script_args()[0]).resolve())
bpy.ops.render.render(write_still=True)
