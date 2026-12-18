"""Blender -b -P tools/blender/falling_trees.py -- assets/sprites/first_light_trees.png

Six rows: each tree has a right and left fall with identical standing poses.
The root is at (72, 152) or (184, 152) in a 256 x 192 tile at 40 pixels per metre.
"""

import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Quaternion, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common as c
import render_setup
import woodland

c.reset_scene()
out = Path(c.script_args()[0]).resolve()
scene = render_setup.setup(4096, 1152, 102.4, samples=20)
scene.render.filter_size = 1.0
scene.cycles.max_bounces = 2
bark = c.material("Bark", (0.086, 0.044, 0.016), roughness=0.95)
birch = c.material("Birch", (0.42, 0.365, 0.292), roughness=0.92)
wood = c.material("Splinter", (0.45, 0.265, 0.11), roughness=0.88)
up = Vector((0, 0, 1))
axis = Vector((-1, 1, 0)).normalized()


def limb(a, b, radius, tip, material):
    stem = c.cylinder(
        "Stem", radius, (b - a).length, (a + b) / 2, material, segments=8, bevel=0, radius_top=tip
    )
    stem.rotation_mode = "QUATERNION"
    stem.rotation_quaternion = up.rotation_difference((b - a).normalized())


def pose(style, direction, frame, root):
    rng = random.Random(style + 89)
    # A short hesitation, accelerating fall, then compression and one settling bounce.
    angle = 85 * (frame / 12) ** 2 if frame < 12 else (88, 81, 86, 85)[frame - 12]
    fall_axis = Quaternion(up, math.radians((-19, 0, 8)[style])) @ axis
    turn = Quaternion(fall_axis, math.radians(angle * direction))
    hinge = root + up * 0.31
    limb(root, hinge, 0.166, 0.133, bark)
    limb(hinge, hinge + up * 0.045, 0.128, 0.09, wood)
    for k in range(5):
        a = k * math.tau / 5 + style
        foot = Vector((math.sin(a), math.cos(a), 0))
        limb(root + up * 0.2, root + foot * 0.26, 0.073, 0.016, bark)
        if frame > 5:
            limb(hinge + foot * 0.085, hinge + foot * 0.13 + up * (0.06 + k * 0.015), 0.039, 0.008, wood)
    base = hinge + (turn @ up) * max(0, angle - 48) * 0.005
    base.z -= 0.09 * (angle / 88) ** 4
    trunk = birch if style == 1 else bark
    height = (2.62, 3.03, 3.41)[style]
    limb(base, base + turn @ (up * height), (0.123, 0.081, 0.094)[style], 0.018, trunk)
    count = (15, 18, 42)[style]
    for k in range(count):
        t = k / (count - 1)
        a = k * 2.4 + style
        start = up * (0.58 + (height - 0.69) * t)
        radial = Vector((math.sin(a), math.cos(a), 0))
        reach = (0.92, 0.67, 1.14)[style] * (1 - t ** (1.1 if style == 2 else 3))
        reach *= rng.uniform(0.69, 1.05)
        lift = rng.uniform(0.33, 0.58) if style != 2 else 0.04
        end = start + radial * reach + up * lift
        branch = base + turn @ end
        branch.z = max(root.z + 0.08, branch.z)
        limb(base + turn @ start, branch, 0.039 if style == 0 else 0.023, 0.008, trunk)
        crown = bpy.data.objects.new("Leaves", woodland.spray(style, k % 3))
        scene.collection.objects.link(crown)
        crown.location = base + turn @ (end - radial * reach * (0.48 if style == 2 else 0.15))
        crown.location.z = max(root.z + 0.29, crown.location.z)
        radius = rng.uniform(0.47, 0.64) * (1.0 - 0.47 * (angle / 90) ** 2)
        crown.scale = (radius, radius, radius * 0.81)
        if style == 1:
            crown.scale = (radius * 0.74, radius * 0.74, radius * 0.90)
        elif style == 2:
            # The long lower fans fold toward the trunk as they meet the ground.
            fold = (angle / 88) ** 2
            crown.scale = (
                (reach + 0.16) * (1 - 0.48 * fold),
                (0.52 - t * 0.34) * (1 - 0.32 * fold),
                0.57 - t * 0.27,
            )
            crown.location.z += 0.13 * fold * (1 - t)
        crown.rotation_mode = "QUATERNION"
        crown.rotation_quaternion = turn @ Quaternion(up, math.pi / 2 - a)


for row in range(6):
    sign = 1 if row % 2 == 0 else -1
    for index in range(16):
        u = (index - 7.5) * 6.4 - sign * 1.4
        v = ((2.5 - row) * 4.8 - 1.4) * 2
        pose(row // 2, sign, index, Vector((u - v, u + v, 0)) / math.sqrt(2))
scene.render.filepath = str(out)
bpy.ops.render.render(write_still=True)
