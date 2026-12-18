"""Reusable folded leaf sprays for First Light. All dimensions are local metres."""

import math
import random

import bpy
import common as c
from mathutils import Vector


def spray(style, variant):
    name = f"Spray_{style}_{variant}"
    if name in bpy.data.meshes:
        return bpy.data.meshes[name]
    rng = random.Random(900 + style * 19 + variant)
    mesh = bpy.data.meshes.new(name)
    palette = [(0.087, 0.151, 0.034), (0.18, 0.253, 0.051), (0.036, 0.103, 0.057)]
    for i, factor in enumerate((0.43, 0.72, 1.0, 1.34, 1.78)):
        tint = tuple(ch * factor for ch in palette[style])
        mesh.materials.append(c.material(f"{name}_tone{i}", tint, roughness=0.89))
    verts, faces, tones = [], [], []

    def leaf(center, axis, cross, tone):
        # Fold along a central vein to get light on just one side of the leaf.
        n = len(verts)
        crease = Vector((0, 0, cross.length * 0.5))
        verts.extend((center - axis, center + cross, center + axis, center - cross, center + crease))
        for j in range(4):
            faces.append((n + j, n + (j + 1) % 4, n + 4))
            tones.append(tone)

    for k in range(54 if style != 2 else 34):
        angle = k * 2.39996 + rng.uniform(-0.24, 0.24)
        side = Vector((math.cos(angle), math.sin(angle), 0))
        tangent = Vector((-side.y, side.x, 0))
        z = rng.uniform(-0.73, 0.85)
        r = math.sqrt(1 - z * z) * rng.uniform(0.28, 0.93)
        start = side * r + Vector((0, 0, z))
        if style == 2:
            # Flat, cascading fans, with the outer tips turned up.
            start = Vector((k / 34 - 0.48, rng.uniform(-0.22, 0.22), rng.uniform(-0.1, 0.12)))
            side = Vector((0.52, rng.choice([-0.8, 0.8]), -0.16))
            tangent = Vector((-side.y, side.x, 0))
        for j in range(16):
            t = j / 15
            pt = start + side * (t * 0.39) + tangent * rng.uniform(-0.13, 0.13)
            pt.z += rng.uniform(-0.11, 0.11) + (0.12 if style == 0 else -0.24) * t * t
            spread = rng.uniform(-1.35, 1.35)
            length = rng.uniform(0.085, 0.185) * (0.83 if style == 1 else 1.0)
            axis = side + tangent * spread + Vector((0, 0, rng.uniform(-0.9, 0.8)))
            cross = Vector((-axis.y, axis.x, rng.uniform(-0.6, 0.6)))
            tone = max(0, min(4, round(1.3 + 1.1 * pt.z + t + rng.uniform(-1, 1))))
            leaf(pt, axis.normalized() * length, cross.normalized() * length * 0.64, tone)
    mesh.from_pydata(verts, [], faces)
    mesh.polygons.foreach_set("material_index", tones)
    mesh.update()
    return mesh
