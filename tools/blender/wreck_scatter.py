"""Bake tumbling scrap and its settled footprint for the isometric wreck effect.

blender -b -P tools/blender/wreck_scatter.py -- assets/blender/wreck_scatter.png
"""

import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Euler, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as c
import render_setup

c.reset_scene()
output = Path(c.script_args()[0]).resolve()
scene = render_setup.setup(1920, 768, 36, samples=12)
scene.cycles.max_bounces = 2
materials = [
    c.material("Cinder", (0.018, 0.014, 0.012), roughness=0.95),
    c.material("Iron", (0.074, 0.076, 0.083), metallic=0.63, roughness=0.49),
    c.material("Oxide", (0.19, 0.062, 0.023), metallic=0.24, roughness=0.72),
    c.material("Flake", (0.22, 0.196, 0.155), metallic=0.76, roughness=0.41),
]


def pose(frame):
    # Fixed samples per tile give each fragment a continuous path and a stable landing.
    rng = random.Random(412)
    u, v = (frame % 6 - 2.5) * 6, (1.5 - frame // 6) * 7.2
    center = Vector((u - v, u + v, 0)) / math.sqrt(2)
    verts, faces, indices = [], [], []
    for i in range(69):
        angle = rng.random() * math.tau
        extent = rng.uniform(0.68, 2.36)
        span = rng.uniform(0.064, 0.18) if i < 15 else rng.uniform(0.016, 0.065)
        thickness = span * rng.uniform(0.12, 0.4)
        length = rng.randint(10, 17)
        t = min(1.0, frame / length)
        bounce = min(1.0, max(0, frame - length) / 5)
        z = (1 - t) * (0.46 + rng.uniform(0.32, 0.87) * 4 * t)
        z += 0.32 * bounce * (1 - bounce)
        r = extent * (0.22 + 0.69 * t + 0.09 * bounce)
        spin = (1 - t) + 0.08 * math.sin(bounce * math.pi)
        rotation = Euler((rng.uniform(-8, 8) * spin, rng.uniform(-9, 9) * spin, angle + spin * 4)).to_matrix()
        points = []
        for side in (-1, 1):
            for k in range(5):
                a = k * math.tau / 5
                radius = span * rng.uniform(0.72, 1.2)
                points.append(
                    rotation
                    @ Vector(
                        (
                            radius * math.cos(a),
                            0.65 * radius * math.sin(a),
                            thickness * (side + 0.65 * math.cos(2 * a)),
                        )
                    )
                )
        origin = center + Vector((math.cos(angle) * r, math.sin(angle) * r, z - min(p.z for p in points)))
        start = len(verts)
        verts.extend(origin + p for p in points)
        faces.append(tuple(start + k for k in reversed(range(5))))
        faces.append(tuple(start + 5 + k for k in range(5)))
        indices.extend([0, rng.choice([0, 1, 1, 2, 3])])
        for k in range(5):
            a, b = start + k, start + (k + 1) % 5
            faces.append((a, b, b + 5, a + 5))
            indices.append(3 if k == 1 else 0)
    mesh = bpy.data.meshes.new("Scrap")
    mesh.from_pydata(verts, [], faces)
    for material in materials:
        mesh.materials.append(material)
    mesh.polygons.foreach_set("material_index", indices)
    scene.collection.objects.link(bpy.data.objects.new(f"Scatter {frame}", mesh))


for index in range(24):
    pose(index)
bpy.ops.mesh.primitive_plane_add(size=90)
bpy.context.object.is_shadow_catcher = True
scene.render.filepath = str(output)
bpy.ops.render.render(write_still=True)
