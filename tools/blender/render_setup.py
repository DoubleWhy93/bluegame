"""Camera, light and render settings shared by every pre-rendered 2D asset, so units, buildings and
terrain all line up: classic isometric view (orthographic camera YAW degrees round from south, i.e. from
the south-east looking north-west, ELEVATION degrees above the ground), sun from the upper left of the
screen, the project's sky HDRI for ambient light.

Every colour render can be paired with a normal render (render_normals) for dynamic 2D lighting: screen-space
normals, x right, y up, z toward the viewer, encoded as rgb = n * 0.5 + 0.5.
"""
import math
import os

import bpy
from mathutils import Vector

import bake

ELEVATION = 30.0
YAW = 45.0
HDRI = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "hdri",
                    "kloofendal_48d_partly_cloudy_puresky_2k.hdr")


def setup(width, height, ortho_scale, samples=64, transparent=True, target=(0.0, 0.0, 0.0), distance=100.0):
    scene = bpy.context.scene
    bake._setup_cycles(samples)
    scene.cycles.use_denoising = True
    scene.render.film_transparent = transparent
    scene.render.resolution_x = width
    scene.render.resolution_y = height
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    try:
        scene.view_settings.view_transform = "AgX"
    except TypeError:
        scene.view_settings.view_transform = "Filmic"
    world = bpy.data.worlds.new("World")
    scene.world = world
    try:
        world.use_nodes = True
    except Exception:
        pass
    nt = world.node_tree
    bg = next(n for n in nt.nodes if n.type == "BACKGROUND")
    env = nt.nodes.new("ShaderNodeTexEnvironment")
    env.image = bpy.data.images.load(os.path.abspath(HDRI))
    nt.links.new(env.outputs["Color"], bg.inputs["Color"])
    bg.inputs["Strength"].default_value = 0.45
    sun_data = bpy.data.lights.new("Sun", "SUN")
    sun_data.energy = 3.0
    sun_data.angle = math.radians(4)
    # Hazy, slightly smoggy sunlight for the industrial wasteland look.
    sun_data.color = (1.0, 0.88, 0.72)
    sun = bpy.data.objects.new("Sun", sun_data)
    # Light from the upper left of the screen, like classic RTS art.
    sun.rotation_euler = (math.radians(45), 0, math.radians(-40 + YAW))
    scene.collection.objects.link(sun)
    cam_data = bpy.data.cameras.new("Cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = ortho_scale
    cam_data.clip_end = max(300.0, distance * 2.5)
    cam = bpy.data.objects.new("Cam", cam_data)
    scene.collection.objects.link(cam)
    el, yaw = math.radians(ELEVATION), math.radians(YAW)
    toward_cam = Vector((math.sin(yaw) * math.cos(el), -math.cos(yaw) * math.cos(el), math.sin(el)))
    cam.location = Vector(target) + toward_cam * distance
    cam.rotation_euler = (math.radians(90 - ELEVATION), 0, yaw)
    scene.camera = cam
    return scene


def _normal_material(scene):
    """Emission of the shading normal projected onto the camera's right / up / toward-viewer axes."""
    m = bpy.data.materials.get("ScreenNormal")
    if m is not None:
        return m
    m = bpy.data.materials.new("ScreenNormal")
    try:
        m.use_nodes = True
    except Exception:
        pass
    nt = m.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    rot = scene.camera.matrix_world.to_3x3()
    axes = [rot @ Vector((1, 0, 0)), rot @ Vector((0, 1, 0)), rot @ Vector((0, 0, 1))]
    comb = nt.nodes.new("ShaderNodeCombineXYZ")
    for i, axis in enumerate(axes):
        dot = nt.nodes.new("ShaderNodeVectorMath")
        dot.operation = "DOT_PRODUCT"
        dot.inputs[1].default_value = axis
        nt.links.new(geo.outputs["Normal"], dot.inputs[0])
        enc = nt.nodes.new("ShaderNodeMath")
        enc.operation = "MULTIPLY_ADD"
        enc.inputs[1].default_value = 0.5
        enc.inputs[2].default_value = 0.5
        nt.links.new(dot.outputs["Value"], enc.inputs[0])
        nt.links.new(enc.outputs[0], comb.inputs[i])
    em = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(comb.outputs[0], em.inputs["Color"])
    nt.links.new(em.outputs[0], out.inputs["Surface"])
    return m


def flat_ground_normal():
    """Encoded screen normal of flat ground, used to fill pixels with no geometry."""
    el = math.radians(ELEVATION)
    return (0.5, 0.5 + 0.5 * math.cos(el), 0.5 + 0.5 * math.sin(el))


def render_normals(filepath, hide=()):
    """Render the current frame's screen-space normals to `filepath` (linear, unshaded)."""
    scene = bpy.context.scene
    vl = scene.view_layers[0]
    saved = (scene.cycles.samples, scene.cycles.use_denoising, scene.view_settings.view_transform,
             scene.render.film_transparent, scene.cycles.max_bounces, scene.world)
    hidden = [o for o in hide if not o.hide_render]
    for o in hidden:
        o.hide_render = True
    vl.material_override = _normal_material(scene)
    scene.cycles.samples = 16
    scene.cycles.use_denoising = False
    scene.view_settings.view_transform = "Raw"
    scene.render.film_transparent = True
    scene.cycles.max_bounces = 0
    old_path = scene.render.filepath
    scene.render.filepath = filepath
    bpy.ops.render.render(write_still=True)
    scene.render.filepath = old_path
    vl.material_override = None
    (scene.cycles.samples, scene.cycles.use_denoising, scene.view_settings.view_transform,
     scene.render.film_transparent, scene.cycles.max_bounces, scene.world) = saved
    for o in hidden:
        o.hide_render = False


def fill_normals(px):
    """Composite straight-alpha normal pixels (numpy HxWx4) over flat ground; returns opaque pixels."""
    import numpy as np

    flat = np.array(flat_ground_normal(), dtype=np.float32)
    a = px[..., 3:4]
    out = px.copy()
    out[..., :3] = px[..., :3] * a + flat * (1.0 - a)
    out[..., 3] = 1.0
    return out
