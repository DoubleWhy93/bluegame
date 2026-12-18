"""Render a four-by-four impact sequence. The last tile doubles as a persistent decal.

blender -b -P tools/blender/impact_soil.py -- assets/blender/impact_soil.png
"""

import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as c
import render_setup

c.reset_scene()
out = Path(c.script_args()[0]).resolve()
scene = render_setup.setup(1024, 1024, 16, samples=12)
scene.cycles.max_bounces = 2
earth = [
    c.material(f"Soil {i}", (v, v * 0.69, v * 0.44), roughness=0.94)
    for i, v in enumerate((0.014, 0.035, 0.063, 0.095, 0.136, 0.19))
]


def tile(frame):
    # Identical random samples across time keep the final rim and settling clumps stable.
    rng = random.Random(721)
    u, v = (frame % 4 - 1.5) * 4, (1.5 - frame // 4) * 8
    origin = Vector((u - v, u + v, 0)) / math.sqrt(2)
    t = frame / 15
    grow = 1 - (1 - min(1, (t + 0.06) * 3)) ** 3
    points = [(0, 0, -0.24 * grow)]
    faces, colors = [], []
    steps = 96
    for ring in range(1, 23):
        for k in range(steps):
            a = math.tau * k / steps
            d = ring / 22
            r = d * (1.22 + 0.085 * math.sin(7 * a) + 0.055 * math.cos(11 * a))
            r *= grow * (1 + rng.uniform(-0.11, 0.11) * d)
            z = 0.125 * math.exp(-(((d - 0.58) / 0.14) ** 2)) - 0.24 * max(0, 1 - d * 2)
            z += rng.uniform(-0.056, 0.055) * math.sin(d * math.pi)
            points.append((r * math.cos(a), r * math.sin(a), grow * z))
            i = 1 + (ring - 1) * steps + k
            j = 1 + (ring - 1) * steps + (k + 1) % steps
            if d < 0.73 or rng.random() > (d - 0.73) * 3.4:
                faces.append((0, i, j) if ring == 1 else (i - steps, i, j, j - steps))
                colors.append(round(min(5, max(0, d * 6 - 1 + rng.uniform(-1, 1)))))
    # Angular clods follow individual arcs, then remain scattered outside the lip.
    for _ in range(115):
        a = rng.uniform(0, math.tau)
        flight = min(1, t / rng.uniform(0.37, 0.98))
        r = 0.25 + rng.uniform(0.57, 1.49) * flight
        h = rng.uniform(0.19, 1.06) * 4 * flight * (1 - flight)
        s = rng.uniform(0.012, 0.064)
        i = len(points)
        for x, y, z in ((1, 0, 0), (0, 0.8, 0), (-1, 0, 0), (0, -1, 0), (0.2, 0, 1.3)):
            points.append(
                (
                    (r + s * x) * math.cos(a) - s * y * math.sin(a),
                    (r + s * x) * math.sin(a) + s * y * math.cos(a),
                    h + s * z,
                )
            )
        for k in range(4):
            faces.append((i + k, i + (k + 1) % 4, i + 4))
            colors.append(rng.randrange(1, 5))
    mesh = bpy.data.meshes.new("Broken earth")
    mesh.from_pydata(points, [], faces)
    for mat in earth:
        mesh.materials.append(mat)
    mesh.polygons.foreach_set("material_index", colors)
    obj = bpy.data.objects.new(f"Impact {frame}", mesh)
    obj.location = origin
    scene.collection.objects.link(obj)


for index in range(16):
    tile(index)
scene.render.filepath = str(out)
bpy.ops.render.render(write_still=True)
