"""Render eight small piles of masonry and timber at the game's isometric angle.

blender -b -P tools/blender/building_rubble.py -- assets/blender/building_rubble.png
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
scene = render_setup.setup(512, 192, 8, samples=24)
scene.cycles.max_bounces = 3
colors = [
    (0.12, 0.105, 0.089),
    (0.26, 0.215, 0.17),
    (0.4, 0.355, 0.28),
    (0.29, 0.091, 0.042),
    (0.09, 0.05, 0.027),
    (0.036, 0.03, 0.026),
]
mats = [c.material(f"Rubble {i}", color, roughness=0.87) for i, color in enumerate(colors)]
for i in range(8):
    rng = random.Random(329 + i)
    u, v = (i % 4 - 1.5) * 2, (0.5 - i // 4) * 3
    origin = Vector((u - v, u + v, 0)) / math.sqrt(2)
    for j in range(42):
        a = rng.random() * math.tau
        radius = rng.uniform(0.12, 0.76) if j < 28 else rng.uniform(0.0, 0.44)
        size = rng.uniform(0.023, 0.072) if j < 28 else rng.uniform(0.072, 0.143)
        pos = origin + Vector(
            (
                radius * math.cos(a),
                radius * math.sin(a),
                size * 0.48 + max(0, 0.42 - radius) * (0.44 if j >= 28 else 0.0),
            )
        )
        rot = (rng.uniform(-26, 26), rng.uniform(-35, 35), rng.uniform(0, 180))
        if j % 3 == 0:
            c.box("Brick", (size * 2, size, size * 0.74), pos, mats[3], bevel=0.009, rot=rot)
        else:
            pts = [
                (size * math.cos(k * 1.257), size * rng.uniform(0.53, 1.2) * math.sin(k * 1.257))
                for k in range(5)
            ]
            pos.z -= 0.4 * size
            stone = c.poly_z("Masonry", pts, 0, size, rng.choice(mats[:3]), top_scale=0.65, bevel=0.006)
            stone.location = pos
            stone.rotation_euler = tuple(math.radians(a) for a in rot)
    for j in range(i % 3):
        c.box(
            "Splinter",
            (0.72, 0.086, 0.065),
            origin + Vector((0.1 * j, 0, 0.215)),
            mats[4 + j],
            bevel=0.005,
            rot=(13, -27, rng.uniform(0, 180)),
        )
bpy.ops.mesh.primitive_plane_add(size=25)
bpy.context.object.is_shadow_catcher = True
scene.render.filepath = str(Path(c.script_args()[0]).resolve())
bpy.ops.render.render(write_still=True)
