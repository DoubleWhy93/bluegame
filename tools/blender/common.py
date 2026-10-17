"""Shared helpers for the Blender asset scripts (run with Blender in background mode).

Blender axes: X right, Y forward, Z up. The glTF exporter turns +Y into Godot's -Z (forward).
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector


def script_args():
    return sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def material(name, color, metallic=0.0, roughness=0.6, emission=None):
    """Simple Principled material. Godot replaces these by name, so they mostly matter for previews."""
    m = bpy.data.materials.get(name)
    if m is not None:
        return m
    m = bpy.data.materials.new(name)
    try:
        m.use_nodes = True
    except Exception:
        pass
    nt = m.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None:
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        out = next((n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"), None) or nt.nodes.new("ShaderNodeOutputMaterial")
        nt.links.new(bsdf.outputs[0], out.inputs[0])
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if emission is not None:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = 4.0
    m.diffuse_color = (*color, 1.0)
    return m


def _link(name, bm, mat, bevel):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    me.materials.append(mat)
    if bevel > 0.0:
        mod = ob.modifiers.new("Bevel", "BEVEL")
        mod.width = bevel
        mod.segments = 2
        mod.limit_method = "ANGLE"
        mod.angle_limit = math.radians(40)
        mod.harden_normals = False
    return ob


def _place(ob, loc, rot_deg):
    ob.location = Vector(loc)
    if rot_deg is not None:
        ob.rotation_euler = tuple(math.radians(a) for a in rot_deg)
    return ob


def box(name, size, loc, mat, bevel=0.012, rot=None):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    return _place(_link(name, bm, mat, bevel), loc, rot)


def cylinder(name, radius, depth, loc, mat, axis="Z", segments=24, bevel=0.006, radius_top=None, rot=None):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segments,
                          radius1=radius, radius2=radius if radius_top is None else radius_top, depth=depth)
    if axis == "X":
        bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(90), 3, "Y"))
    elif axis == "Y":
        bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(90), 3, "X"))
    ob = _link(name, bm, mat, bevel)
    _smooth(ob)
    return _place(ob, loc, rot)


def profile_x(name, pts_yz, width, mat, x=0.0, bevel=0.015):
    """Side profile polygon (y, z) extruded along X, centred on `x`."""
    bm = bmesh.new()
    verts = [bm.verts.new((x - width / 2, y, z)) for y, z in pts_yz]
    face = bm.faces.new(verts)
    ext = bmesh.ops.extrude_face_region(bm, geom=[face])
    moved = [v for v in ext["geom"] if isinstance(v, bmesh.types.BMVert)]
    bmesh.ops.translate(bm, verts=moved, vec=(width, 0, 0))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return _link(name, bm, mat, bevel)


def poly_z(name, pts_xy, z0, height, mat, top_scale=1.0, bevel=0.015):
    """Top-view polygon (x, y) extruded up, optionally tapering towards the top."""
    bm = bmesh.new()
    verts = [bm.verts.new((x, y, z0)) for x, y in pts_xy]
    face = bm.faces.new(verts)
    ext = bmesh.ops.extrude_face_region(bm, geom=[face])
    moved = [v for v in ext["geom"] if isinstance(v, bmesh.types.BMVert)]
    bmesh.ops.translate(bm, verts=moved, vec=(0, 0, height))
    if top_scale != 1.0:
        c = sum((v.co for v in moved), Vector()) / len(moved)
        for v in moved:
            v.co = c + (v.co - c) * Vector((top_scale, top_scale, 1.0))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return _link(name, bm, mat, bevel)


def stadium_x(name, length, radius, width, center, mat, segments=12, bevel=0.01):
    """Rounded-end slab (a tank track run), lying along Y, extruded along X."""
    cx, cy, cz = center
    half = length / 2 - radius
    pts = []
    for i in range(segments + 1):
        a = -math.pi / 2 + math.pi * i / segments
        pts.append((cy + half + math.cos(a) * radius, cz + math.sin(a) * radius))
    for i in range(segments + 1):
        a = math.pi / 2 + math.pi * i / segments
        pts.append((cy - half + math.cos(a) * radius, cz + math.sin(a) * radius))
    return profile_x(name, pts, width, mat, x=cx, bevel=bevel)


def _smooth(ob):
    for p in ob.data.polygons:
        p.use_smooth = True


def join(objs, name):
    """Apply modifiers and merge objects into one mesh with several material slots."""
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.convert(target="MESH")
    bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = name
    ob.data.name = name
    try:
        bpy.ops.object.shade_smooth_by_angle(angle=math.radians(35))
    except Exception:
        pass
    return ob


def empty(name, loc, parent=None):
    e = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(e)
    e.location = Vector(loc)
    if parent is not None:
        e.parent = parent
    return e


def export_glb(path):
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_apply=True, export_yup=True)


def render_preview(path, target=(0, 0, 0.5), distance=4.5, elevation=35, azimuth=-35, size=(1000, 750)):
    scene = bpy.context.scene
    for engine in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT", "BLENDER_WORKBENCH"):
        try:
            scene.render.engine = engine
            break
        except Exception:
            continue
    scene.render.resolution_x, scene.render.resolution_y = size
    scene.render.filepath = path
    world = bpy.data.worlds.new("World")
    scene.world = world
    try:
        world.use_nodes = True
    except Exception:
        pass
    bg = next((n for n in world.node_tree.nodes if n.type == "BACKGROUND"), None)
    if bg is not None:
        bg.inputs[0].default_value = (0.55, 0.62, 0.7, 1)
        bg.inputs[1].default_value = 0.8
    sun_data = bpy.data.lights.new("Sun", "SUN")
    sun_data.energy = 4.0
    sun = bpy.data.objects.new("Sun", sun_data)
    sun.rotation_euler = (math.radians(50), math.radians(10), math.radians(-30))
    bpy.context.collection.objects.link(sun)
    ground = box("PreviewGround", (20, 20, 0.02), (0, 0, -0.01), material("PreviewGround", (0.35, 0.33, 0.28)), bevel=0)
    cam_data = bpy.data.cameras.new("Cam")
    cam_data.lens = 50
    cam = bpy.data.objects.new("Cam", cam_data)
    bpy.context.collection.objects.link(cam)
    el, az = math.radians(elevation), math.radians(azimuth)
    t = Vector(target)
    cam.location = t + Vector((math.sin(az) * math.cos(el), -math.cos(az) * math.cos(el), math.sin(el))) * distance
    cam.rotation_euler = (t - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam
    bpy.ops.render.render(write_still=True)
    for ob in (sun, ground, cam):
        bpy.data.objects.remove(ob, do_unlink=True)
