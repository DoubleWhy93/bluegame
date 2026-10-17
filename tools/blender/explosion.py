"""Explosion flipbook: a Mantaflow fire + smoke simulation rendered to an 8x8 sprite sheet.

Run:  blender -b --python tools/blender/explosion.py -- <out_sheet.png> <work_dir> [resolution] [variant] [test]

With "test" as the last argument only frames 6, 16, 32 and 56 are rendered (no sheet), for a quick look.

variant "explosion" (default): fireball that rolls up into dark smoke.
variant "smoke": slow grey smoke puff, no fire (for damage smoke and dust).
"""
import math
import os
import sys

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common as c  # noqa: E402

args = c.script_args()
OUT = os.path.abspath(args[0])
WORK = os.path.abspath(args[1])
RES = int(args[2]) if len(args) > 2 else 72
VARIANT = args[3] if len(args) > 3 else "explosion"
TEST = len(args) > 4 and args[4] == "test"
FRAMES = 64
GRID = 8
TILE = 256
os.makedirs(WORK, exist_ok=True)

c.reset_scene()
scene = bpy.context.scene
scene.frame_start = 1
scene.frame_end = FRAMES

# --- Simulation ---------------------------------------------------------------
# Domain: 3 x 3 x 3.4 m box standing on the ground (z 0..3.4).
bpy.ops.mesh.primitive_cube_add(size=1, location=(0, 0, 1.7))
domain = bpy.context.active_object
domain.name = "Domain"
domain.scale = (3.0, 3.0, 3.4)
dmod = domain.modifiers.new("Fluid", "FLUID")
dmod.fluid_type = "DOMAIN"
ds = dmod.domain_settings
ds.domain_type = "GAS"
ds.resolution_max = RES
ds.cache_type = "ALL"
ds.cache_directory = os.path.join(WORK, "cache_" + VARIANT)
ds.cache_frame_start = 1
ds.cache_frame_end = FRAMES
ds.use_adaptive_domain = False
ds.vorticity = 0.35 if VARIANT == "explosion" else 0.15
ds.alpha = 0.6 if VARIANT == "explosion" else 0.25
ds.beta = 1.6 if VARIANT == "explosion" else 0.4
ds.burning_rate = 0.9
ds.flame_smoke = 1.2
ds.flame_vorticity = 0.6
ds.time_scale = 0.55
ds.use_dissolve_smoke = True
ds.dissolve_speed = 70 if VARIANT == "explosion" else 50
ds.use_dissolve_smoke_log = True
# Upres noise adds the fine turbulent detail.
ds.use_noise = True
ds.noise_scale = 2
ds.noise_strength = 1.4

bpy.ops.mesh.primitive_ico_sphere_add(radius=0.55, subdivisions=3, location=(0, 0, 0.7))
flow = bpy.context.active_object
flow.name = "Flow"
# Lumpy emitter so the first frames aren't a perfect ball.
tex = bpy.data.textures.new("Lumps", "CLOUDS")
tex.noise_scale = 0.35
disp = flow.modifiers.new("Displace", "DISPLACE")
disp.texture = tex
disp.strength = 0.45
fmod = flow.modifiers.new("Fluid", "FLUID")
fmod.fluid_type = "FLOW"
fs = fmod.flow_settings
fs.flow_type = "BOTH" if VARIANT == "explosion" else "SMOKE"
fs.flow_behavior = "INFLOW"
fs.flow_source = "MESH"
fs.surface_distance = 0.6
fs.use_initial_velocity = True
fs.velocity_normal = 7.5 if VARIANT == "explosion" else 0.8
fs.temperature = 3.0 if VARIANT == "explosion" else 1.0
fs.smoke_color = (0.12, 0.11, 0.1) if VARIANT == "explosion" else (0.55, 0.55, 0.55)
# Short burst: emit for a few frames, then stop.
burst_end = 7 if VARIANT == "explosion" else 14
for frame, amount in ((1, 1.0), (burst_end, 1.0), (burst_end + 1, 0.0)):
    scene.frame_set(frame)
    fs.density = amount
    fs.keyframe_insert("density")
    if VARIANT == "explosion":
        fs.fuel_amount = 4.0 * amount
        fs.keyframe_insert("fuel_amount")
flow.hide_render = True
scene.frame_set(1)

bpy.ops.object.select_all(action="DESELECT")
domain.select_set(True)
bpy.context.view_layer.objects.active = domain
print("BAKING", VARIANT, "res", RES)
bpy.ops.fluid.bake_all()
print("BAKED")

# --- Volume material ------------------------------------------------------------
mat = bpy.data.materials.new("Volume")
try:
    mat.use_nodes = True
except Exception:
    pass
nt = mat.node_tree
for n in list(nt.nodes):
    nt.nodes.remove(n)
out = nt.nodes.new("ShaderNodeOutputMaterial")
vol = nt.nodes.new("ShaderNodeVolumePrincipled")
dens = nt.nodes.new("ShaderNodeAttribute")
dens.attribute_name = "density"
flame = nt.nodes.new("ShaderNodeAttribute")
flame.attribute_name = "flame"
dmul = nt.nodes.new("ShaderNodeMath")
dmul.operation = "MULTIPLY"
dmul.inputs[1].default_value = 18.0
nt.links.new(dens.outputs["Fac"], dmul.inputs[0])
nt.links.new(dmul.outputs[0], vol.inputs["Density"])
vol.inputs["Color"].default_value = (0.08, 0.075, 0.07, 1) if VARIANT == "explosion" else (0.6, 0.6, 0.6, 1)
if VARIANT == "explosion":
    # Fire: flame amount -> colour ramp (deep red -> orange -> yellow-white) and emission strength.
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    els = ramp.color_ramp.elements
    els[0].position = 0.0
    els[0].color = (0.0, 0.0, 0.0, 1)
    els[1].position = 1.0
    els[1].color = (1.0, 0.9, 0.6, 1)
    for pos, col in ((0.12, (0.35, 0.03, 0.0, 1)), (0.35, (1.0, 0.25, 0.02, 1)), (0.65, (1.0, 0.55, 0.12, 1))):
        e = els.new(pos)
        e.color = col
    nt.links.new(flame.outputs["Fac"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], vol.inputs["Emission Color"])
    fmul = nt.nodes.new("ShaderNodeMath")
    fmul.operation = "MULTIPLY"
    fmul.inputs[1].default_value = 14.0
    nt.links.new(flame.outputs["Fac"], fmul.inputs[0])
    nt.links.new(fmul.outputs[0], vol.inputs["Emission Strength"])
nt.links.new(vol.outputs[0], out.inputs["Volume"])
domain.data.materials.clear()
domain.data.materials.append(mat)

# --- Render setup ------------------------------------------------------------------
scene.render.engine = "CYCLES"
scene.cycles.samples = 24
scene.cycles.use_denoising = True
scene.cycles.volume_bounces = 1
try:
    prefs = bpy.context.preferences.addons["cycles"].preferences
    for backend in ("OPTIX", "CUDA", "HIP", "ONEAPI", "METAL"):
        try:
            prefs.compute_device_type = backend
            prefs.get_devices()
            if any(d.type != "CPU" for d in prefs.devices):
                for d in prefs.devices:
                    d.use = True
                scene.cycles.device = "GPU"
                print("GPU backend", backend)
                break
        except Exception:
            continue
except Exception as e:
    print("GPU setup skipped:", e)
scene.render.film_transparent = True
scene.render.resolution_x = TILE
scene.render.resolution_y = TILE
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGBA"
scene.view_settings.view_transform = "Standard"

world = bpy.data.worlds.new("World")
scene.world = world
try:
    world.use_nodes = True
except Exception:
    pass
bg = next((n for n in world.node_tree.nodes if n.type == "BACKGROUND"), None)
if bg is not None:
    bg.inputs[0].default_value = (0.6, 0.65, 0.75, 1)
    bg.inputs[1].default_value = 0.6
sun_data = bpy.data.lights.new("Sun", "SUN")
sun_data.energy = 3.5
sun = bpy.data.objects.new("Sun", sun_data)
sun.rotation_euler = (math.radians(40), math.radians(20), math.radians(30))
scene.collection.objects.link(sun)

cam_data = bpy.data.cameras.new("Cam")
cam_data.type = "ORTHO"
cam_data.ortho_scale = 3.4
cam = bpy.data.objects.new("Cam", cam_data)
scene.collection.objects.link(cam)
cam.location = (0, -8, 1.7)
cam.rotation_euler = (math.radians(90), 0, 0)
scene.camera = cam

frames_dir = os.path.join(WORK, "frames_" + VARIANT)
os.makedirs(frames_dir, exist_ok=True)
for f in ((6, 16, 32, 56) if TEST else range(1, FRAMES + 1)):
    scene.frame_set(f)
    scene.render.filepath = os.path.join(frames_dir, f"f{f:03d}.png")
    bpy.ops.render.render(write_still=True)
    print("RENDERED", f)

# --- Pack into an 8x8 sheet (frame 1 at the top-left) -------------------------------
if TEST:
    print("TEST DONE")
    raise SystemExit(0)
import numpy as np  # noqa: E402

sheet = np.zeros((GRID * TILE, GRID * TILE, 4), dtype=np.float32)
for i in range(FRAMES):
    img = bpy.data.images.load(os.path.join(frames_dir, f"f{i + 1:03d}.png"))
    px = np.array(img.pixels[:], dtype=np.float32).reshape(TILE, TILE, 4)
    bpy.data.images.remove(img)
    row, col = divmod(i, GRID)
    # Blender image rows start at the bottom.
    y0 = (GRID - 1 - row) * TILE
    sheet[y0:y0 + TILE, col * TILE:(col + 1) * TILE] = px
out_img = bpy.data.images.new("Sheet", GRID * TILE, GRID * TILE, alpha=True)
out_img.pixels = sheet.ravel()
out_img.filepath_raw = OUT
out_img.file_format = "PNG"
out_img.save()
print("SHEET", OUT)
