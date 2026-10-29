"""Render a patch of battlefield ground as a 2D background, from the same isometric camera as the sprites.

Run:  blender -b --python tools/blender/terrain_patch.py -- <out.png> [width_px] [height_px] [px_per_m]

The image is width_px x height_px, centred on the ground origin, at px_per_m pixels per screen metre.
Also writes <out>_n.png, the screen-space normals used for dynamic 2D lighting.

Art direction: a polluted industrial wasteland — dusty dirt, scorched patches, a cracked concrete road
with mud in its ruts, and scattered junk (barriers, barrels, crates, rims, generators, lamp posts).
"""
import math
import os
import random
import sys

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bake  # noqa: E402
import common as c  # noqa: E402
import render_setup  # noqa: E402

args = c.script_args()
OUT = os.path.abspath(args[0])
WPX = int(args[1]) if len(args) > 1 else 2048
HPX = int(args[2]) if len(args) > 2 else 1152
PPM = float(args[3]) if len(args) > 3 else 64.0
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets")
SIN_EL = math.sin(math.radians(render_setup.ELEVATION))
# Man-made props are real-world size; units are drawn at roughly 0.45 scale, so match them.
PROP_SCALE = 0.45
random.seed(7)


def tex(g, set_id, kind, scale, coords):
    path = os.path.abspath(os.path.join(ROOT, "textures", set_id, f"{set_id}_{kind}_1k.jpg"))
    n = g.node("ShaderNodeTexImage")
    n.image = bpy.data.images.load(path, check_existing=True)
    if kind != "diff":
        n.image.colorspace_settings.name = "Non-Color"
    mp = g.node("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (scale, scale, scale)
    g.link(coords, mp.inputs["Vector"])
    g.link(mp.outputs["Vector"], n.inputs["Vector"])
    return n.outputs["Color"]


def grade(g, col, sat, val, hue=0.5):
    hs = g.node("ShaderNodeHueSaturation")
    hs.inputs["Hue"].default_value = hue
    hs.inputs["Saturation"].default_value = sat
    hs.inputs["Value"].default_value = val
    g.link(col, hs.inputs["Color"])
    return hs.outputs["Color"]


def road_distance(x, y):
    """Distance (m) from the road centre line, which runs along the screen horizontal (ground NE-SW)."""
    s = (x + y) / math.sqrt(2)
    d = (x - y) / math.sqrt(2)
    return abs(d - 0.9 * math.sin(0.16 * s))


def ground_material():
    m = bpy.data.materials.new("Ground")
    try:
        m.use_nodes = True
    except Exception:
        pass
    g = bake.Graph(m)
    bsdf = next(n for n in g.nt.nodes if n.type == "BSDF_PRINCIPLED")
    tc = g.node("ShaderNodeTexCoord")
    co = tc.outputs["Object"]
    sep = g.node("ShaderNodeSeparateXYZ")
    g.link(co, sep.inputs[0])
    x, y = sep.outputs["X"], sep.outputs["Y"]
    r2 = 1.0 / math.sqrt(2)
    s = g.math("MULTIPLY", g.math("ADD", x, y), r2)
    d = g.math("MULTIPLY", g.math("SUBTRACT", x, y), r2)
    dist = g.math("ABSOLUTE", g.math("SUBTRACT", d, g.math("MULTIPLY", g.math("SINE", g.math("MULTIPLY", s, 0.16)), 0.9)))
    edge_noise = g.noise(co, 0.7, 4.0, 0.65)
    ragged = g.math("ADD", dist, g.math("MULTIPLY", edge_noise, 0.9))
    road = g.map_range(ragged, 1.9, 1.5)
    # Drifted dirt half-burying the tarmac in places.
    cover = g.map_range(g.noise(co, 0.22, 4.0, 0.6), 0.44, 0.56)
    road = g.math("MULTIPLY", road, g.math("SUBTRACT", 1.0, g.math("MULTIPLY", cover, 0.9)))
    # Mud ruts worn into the road where vehicles drive, and a muddy verge.
    ruts = g.map_range(g.math("ABSOLUTE", g.math("SUBTRACT", dist, 0.75)), 0.3, 0.1)
    ruts = g.math("MULTIPLY", ruts, g.map_range(g.noise(co, 0.35, 3.0, 0.5), 0.3, 0.5))
    verge = g.math("MULTIPLY", g.map_range(ragged, 2.8, 2.0), g.math("SUBTRACT", 1.0, road))
    scorch = g.map_range(g.noise(co, 0.09, 4.0, 0.55), 0.5, 0.62)
    rocky = g.map_range(g.noise(co, 0.06, 2.0, 0.5), 0.6, 0.7)

    # Burnt earth at two scales, blended by large noise, so the texture doesn't visibly repeat.
    macro = g.map_range(g.noise(co, 0.05, 3.0, 0.5), 0.35, 0.65)
    fine = grade(g, tex(g, "burned_ground_01", "diff", 0.45, co), 0.7, 1.1)
    dusty = grade(g, tex(g, "burned_ground_01", "diff", 0.17, co), 0.55, 0.9, 0.49)
    dirt = g.mix(g.math("MULTIPLY", macro, 0.6), fine, dusty)
    rocks = grade(g, tex(g, "aerial_rocks_02", "diff", 0.16, co), 0.45, 0.65)
    burnt = grade(g, tex(g, "burned_ground_01", "diff", 0.2, co), 0.6, 0.8)
    concrete = grade(g, tex(g, "concrete_floor_worn_001", "diff", 0.32, co), 0.3, 0.85)
    mud = grade(g, tex(g, "muddy_tracks", "diff", 0.25, co), 0.45, 0.6)
    col = g.mix(rocky, dirt, rocks)
    col = g.mix(scorch, col, burnt)
    col = g.mix(verge, col, mud)
    col = g.mix(road, col, concrete)
    col = g.mix(ruts, col, mud)
    g.link(col, bsdf.inputs["Base Color"])
    nm = g.node("ShaderNodeNormalMap")
    nor = g.mix(rocky, tex(g, "burned_ground_01", "nor", 0.45, co), tex(g, "aerial_rocks_02", "nor", 0.16, co))
    nor = g.mix(road, nor, tex(g, "concrete_floor_worn_001", "nor", 0.32, co))
    g.link(nor, nm.inputs["Color"])
    g.link(nm.outputs["Normal"], bsdf.inputs["Normal"])
    g.link(g.lerp(g.math("MAXIMUM", ruts, verge), 0.9, 0.45), bsdf.inputs["Roughness"])
    return m


def place(model_id, loc, scale, yaw):
    path = os.path.abspath(os.path.join(ROOT, "models", model_id, f"{model_id}_1k.gltf"))
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    new = [o for o in bpy.data.objects if o not in before]
    for r in (o for o in new if o.parent is None):
        r.rotation_mode = "XYZ"
        r.location = loc
        r.scale = (scale, scale, scale)
        r.rotation_euler = (0, 0, yaw)


def screen_to_ground(u, v):
    """Screen metres (u right, v down, at ground level) to Blender ground x (east), y (north)."""
    depth = v / SIN_EL
    gx = (u + depth) / math.sqrt(2)
    gy_south = (depth - u) / math.sqrt(2)
    return gx, -gy_south


def random_spot(min_road, max_road=99.0, margin=1.0):
    half_u, half_v = WPX / PPM / 2 + margin, HPX / PPM / 2 + margin
    for _ in range(200):
        x, y = screen_to_ground(random.uniform(-half_u, half_u), random.uniform(-half_v, half_v))
        if min_road <= road_distance(x, y) <= max_road:
            return x, y
    return x, y


c.reset_scene()
bpy.ops.mesh.primitive_plane_add(size=1, location=(0, 0, 0))
plane = bpy.context.active_object
plane.scale = (90, 90, 1)
# Apply the scale so object coordinates (used for texture mapping and the road) are in metres.
bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
plane.data.materials.append(ground_material())

# Road furniture: lamp posts and concrete barriers along the verges.
r2 = math.sqrt(2)
for s in range(-22, 23, 9):
    for side in (-1, 1):
        if random.random() < 0.55:
            d = side * 2.6 + 0.9 * math.sin(0.16 * s)
            x, y = (s + d) / r2, (s - d) / r2
            place("street_lamp_01" if random.random() < 0.35 else "concrete_road_barrier",
                  (x, y, 0.0), PROP_SCALE, math.radians(45 + random.uniform(-12, 12)))

# Junk off the road: barrel and crate clusters, rims, generators, dead trees, rubble.
junk = [("Barrel_01", PROP_SCALE), ("barrel_03", PROP_SCALE), ("rusted_wheel_rim_01", PROP_SCALE),
        ("wooden_military_crate", PROP_SCALE), ("old_military_crate", PROP_SCALE), ("propane_tank", PROP_SCALE),
        ("portable_generator", PROP_SCALE), ("utility_box_01", PROP_SCALE), ("metal_jerrycan_green", PROP_SCALE)]
for _ in range(9):
    cx, cy = random_spot(4.5)
    for _ in range(random.randint(2, 5)):
        model_id, sc = random.choice(junk)
        place(model_id, (cx + random.uniform(-1.2, 1.2), cy + random.uniform(-1.2, 1.2), 0.0), sc,
              random.uniform(0, 2 * math.pi))
nature = [("dead_tree_trunk", 0.6), ("boulder_01", 0.45), ("rock_07", 2.0), ("rock_09", 3.0),
          ("namaqualand_boulder_02", 0.3), ("namaqualand_boulder_05", 0.3), ("shrub_04", 1.6)]
for _ in range(22):
    model_id, sc = random.choice(nature)
    x, y = random_spot(4.0)
    place(model_id, (x, y, 0.0), sc * random.uniform(0.8, 1.25), random.uniform(0, 2 * math.pi))

render_setup.setup(WPX, HPX, WPX / PPM, samples=96, transparent=False)
bpy.context.scene.render.filepath = OUT
bpy.ops.render.render(write_still=True)
normal_path = os.path.splitext(OUT)[0] + "_n.png"
render_setup.render_normals(normal_path)
# Ground covers every pixel, so the normals need no fill; just drop the alpha.
img = bpy.data.images.load(normal_path)
img.colorspace_settings.name = "Non-Color"
import numpy as np  # noqa: E402

px = render_setup.fill_normals(np.array(img.pixels[:], dtype=np.float32).reshape(HPX, WPX, 4))
img.pixels = px.ravel()
img.save()
print("TERRAIN", OUT)
