"""Shared sprite-sheet rendering for the turret / UFO / fighter scripts (models built in the same Blender run).

Same projection and packing as sprites.py: render_setup's isometric camera, frame 0 facing north (+Y),
each next frame turned +360/N degrees counter-clockwise about Z, 8 frames per row, normal sheets saved as
data. Differences: the camera can be centred on a point above the ground (a turret head's pivot) so tall
parts don't waste frame space, and every frame is rendered once per team colour by swapping the
"TeamMark" material, with one normal render per frame.
"""
import json
import math
import os

import bpy
from mathutils import Vector

import bake
import render_setup

PPM = 64.0
PER_ROW = 8
SAMPLES = 64
TEAMS = {"player": (0.95, 0.62, 0.1), "enemy": (0.75, 0.12, 0.08)}

# Placeholder material name -> (bake family, linear colour). Paint colours are set per model.
FAMILIES = {
    "Metal": ("metal", (0.04, 0.04, 0.038)), "Rubber": ("rubber", (0.012, 0.012, 0.012)),
    "Wood": ("wood", (0.1, 0.055, 0.025)), "Canvas": ("canvas", (0.095, 0.085, 0.04)),
    "Sandbag": ("canvas", (0.13, 0.11, 0.065)), "Concrete": ("canvas", (0.11, 0.105, 0.095)),
    "Patch": ("metal", (0.06, 0.058, 0.052)), "Rust": ("paint", (0.11, 0.035, 0.012)),
    "Hazard": ("insignia", (0.62, 0.4, 0.02)), "InsigniaDark": ("insignia", (0.006, 0.006, 0.006)),
    "Glass": ("metal", (0.01, 0.014, 0.02)),
}


def weather(objects, paint, mud_height):
    """Swap placeholder materials on `objects` for weathered procedural ones. TeamMark slots get a weathered
    team material per team (see set_team); Light is kept (emissive)."""
    fams = dict(FAMILIES, Paint=("paint", paint), Paint2=("paint", tuple(v * 0.7 for v in paint)))
    cache = {}
    for ob in objects:
        for slot in ob.material_slots:
            if slot.material is None:
                continue
            base = slot.material.name.split(".")[0]
            if base == "TeamMark":
                slot.material = team_material("player", mud_height)
                continue
            if base not in fams:
                continue
            key = (base, mud_height)
            if key not in cache:
                fam, col = fams[base]
                cache[key] = bake.weathered(f"W_{base}_{mud_height}", fam, col, mud_height=mud_height)
            slot.material = cache[key]


_team_cache = {}


def team_material(team, mud_height=-1.0):
    key = (team, mud_height)
    if key not in _team_cache:
        # Fresh paint (unweathered) so the team colour stays saturated at small sprite sizes.
        m = bpy.data.materials.new(f"TeamMark_{team}_{mud_height}")
        try:
            m.use_nodes = True
        except Exception:
            pass
        bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        bsdf.inputs["Base Color"].default_value = (*TEAMS[team], 1.0)
        bsdf.inputs["Roughness"].default_value = 0.5
        bsdf.inputs["Metallic"].default_value = 0.0
        _team_cache[key] = m
    return _team_cache[key]


def set_team(objects, team):
    for ob in objects:
        for slot in ob.material_slots:
            if slot.material and slot.material.name.startswith("TeamMark_"):
                mud = float(slot.material.name.split("_")[-1])
                slot.material = team_material(team, mud)


def screen_axes():
    """Camera right / up axes in world space (matches render_setup's camera)."""
    el, yaw = math.radians(render_setup.ELEVATION), math.radians(render_setup.YAW)
    right = Vector((math.cos(yaw), math.sin(yaw), 0.0))
    up = Vector((-math.sin(yaw) * math.sin(el), math.cos(yaw) * math.sin(el), math.cos(el)))
    return right, up


def extent(objects, root, target, dirs):
    """Max |x| and |y| (pixels) of all vertices over every rotation of `root`, relative to the projected target."""
    right, up = screen_axes()
    t = Vector(target)
    mx = my = 0.0
    saved = root.rotation_euler.copy()
    for i in range(dirs):
        root.rotation_euler = (0, 0, i * 2 * math.pi / dirs)
        bpy.context.view_layer.update()
        for ob in objects:
            if ob.type != "MESH":
                continue
            mw = ob.matrix_world
            for v in ob.data.vertices:
                p = mw @ v.co - t
                mx = max(mx, abs(p.dot(right)) * PPM)
                my = max(my, abs(p.dot(up)) * PPM)
    root.rotation_euler = saved
    bpy.context.view_layer.update()
    return mx, my


def frame_size(objects, root, target, dirs, margin=6, minimum=64):
    """Smallest square frame (multiple of 16) that holds the model in every direction."""
    mx, my = extent(objects, root, target, dirs)
    half = max(mx, my) + margin
    return max(minimum, int(math.ceil(2 * half / 16.0)) * 16)


def anchor(frame, target):
    """Pixel (x right, y down) where the ground origin lands when the camera is centred on `target`."""
    w, h = frame
    right, up = screen_axes()
    t = Vector(target)
    return [round(w / 2 - t.dot(right) * PPM, 2), round(h / 2 + t.dot(up) * PPM, 2)]


def render_sheet(objects, root, out_dir, sheet, dirs, frame, target=(0, 0, 0), shadow=False, teams=True,
                 normal_hide=()):
    """Render `dirs` frames of `objects` turning `root` about Z. With teams, writes <sheet>_player.png and
    <sheet>_enemy.png, else <sheet>.png; always <sheet>_n.png. Objects in `normal_hide` (e.g. a translucent
    rotor disc) are left out of the normal pass."""
    scene = render_setup.setup(frame, frame, frame / PPM, samples=SAMPLES, target=target)
    catcher = None
    if shadow:
        bpy.ops.mesh.primitive_plane_add(size=30, location=(0, 0, 0))
        catcher = bpy.context.active_object
        catcher.is_shadow_catcher = True
    frames_dir = os.path.join(out_dir, "_frames", sheet)
    os.makedirs(frames_dir, exist_ok=True)
    open(os.path.join(out_dir, "_frames", ".gdignore"), "a").close()
    variants = list(TEAMS) if teams else ["f"]
    root.rotation_mode = "XYZ"
    for i in range(dirs):
        root.rotation_euler = (0, 0, i * 2 * math.pi / dirs)
        for v in variants:
            if teams:
                set_team(objects, v)
            scene.render.filepath = os.path.join(frames_dir, f"{v}{i:03d}.png")
            bpy.ops.render.render(write_still=True)
        render_setup.render_normals(os.path.join(frames_dir, f"n{i:03d}.png"),
                                    hide=([catcher] if catcher else []) + list(normal_hide))
    root.rotation_euler = (0, 0, 0)
    if catcher:
        bpy.data.objects.remove(catcher, do_unlink=True)
    # Remove this pass's camera / sun / world so the next pass starts clean.
    for name in ("Cam", "Sun"):
        ob = bpy.data.objects.get(name)
        if ob:
            bpy.data.objects.remove(ob, do_unlink=True)
    for v in variants:
        pack(frames_dir, v, dirs, frame, os.path.join(out_dir, f"{sheet}_{v}.png" if teams else f"{sheet}.png"))
    pack(frames_dir, "n", dirs, frame, os.path.join(out_dir, f"{sheet}_n.png"), normals=True)


def pack(frames_dir, prefix, dirs, frame, out_path, normals=False):
    import numpy as np

    per_row = min(PER_ROW, dirs)
    rows = math.ceil(dirs / per_row)
    sheet = np.zeros((rows * frame, per_row * frame, 4), dtype=np.float32)
    for i in range(dirs):
        img = bpy.data.images.load(os.path.join(frames_dir, f"{prefix}{i:03d}.png"))
        if normals:
            img.colorspace_settings.name = "Non-Color"
        px = np.array(img.pixels[:], dtype=np.float32).reshape(frame, frame, 4)
        if normals:
            px = render_setup.fill_normals(px)
        bpy.data.images.remove(img)
        r, col = divmod(i, per_row)
        y0 = (rows - 1 - r) * frame
        sheet[y0:y0 + frame, col * frame:(col + 1) * frame] = px
    out = bpy.data.images.new("Sheet", per_row * frame, rows * frame, alpha=True, is_data=normals)
    out.pixels = sheet.ravel()
    out.filepath_raw = out_path
    out.file_format = "PNG"
    out.save()
    bpy.data.images.remove(out)
    print("SHEET", out_path)


def write_json(out_dir, name, data):
    with open(os.path.join(out_dir, f"{name}.json"), "w") as f:
        json.dump(data, f, indent=1)
    print("JSON", name, data)


def lathe(name, profile_rz, mat, segments=32, bevel=0.0, loc=(0, 0, 0)):
    """Surface of revolution about Z from an open (radius, z) profile; ends on the axis close it."""
    import bmesh
    import common as c

    bm = bmesh.new()
    verts = [bm.verts.new((r, 0.0, z)) for r, z in profile_rz]
    edges = [bm.edges.new((verts[i], verts[i + 1])) for i in range(len(verts) - 1)]
    bmesh.ops.spin(bm, geom=verts + edges, cent=(0, 0, 0), axis=(0, 0, 1), angle=2 * math.pi,
                   steps=segments, use_duplicate=False)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = c._link(name, bm, mat, bevel)
    c._smooth(ob)
    ob.location = Vector(loc)
    return ob


def loft(name, sections, mat, sides=12, bevel=0.0, squareness=(0.7, 0.8)):
    """Solid through elliptical cross-sections (y, half_width, half_height, z_centre), slightly squared off."""
    import bmesh
    import common as c

    bm = bmesh.new()
    rings = []
    for y, hw, hh, zc in sections:
        ring = []
        for i in range(sides):
            a = 2 * math.pi * i / sides
            ca, sa = math.cos(a), math.sin(a)
            x = hw * math.copysign(abs(ca) ** squareness[0], ca)
            z = zc + hh * math.copysign(abs(sa) ** squareness[1], sa)
            ring.append(bm.verts.new((x, y, z)))
        rings.append(ring)
    for r0, r1 in zip(rings, rings[1:]):
        for i in range(sides):
            j = (i + 1) % sides
            bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = c._link(name, bm, mat, bevel)
    c._smooth(ob)
    return ob


def translucent(name, color, alpha):
    """Unweathered see-through material (rotor blur discs)."""
    m = bpy.data.materials.new(name)
    try:
        m.use_nodes = True
    except Exception:
        pass
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Alpha"].default_value = alpha
    bsdf.inputs["Roughness"].default_value = 0.6
    return m
