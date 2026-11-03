"""Pre-render a tank model into 2D sprite sheets (classic RTS style, rendered with Cycles).

Run:  blender -b --python tools/blender/sprites.py -- <model.glb> <out_dir> <name> <paint|-> [dirs] [px_per_m] [frame_px]

Writes <name>_hull.png and <name>_turret.png: `dirs` frames each, packed 8 per row, frame 0 facing
north and turning counter-clockwise, seen from the isometric camera in render_setup.py; plus matching
<name>_hull_n.png / <name>_turret_n.png screen-space normal sheets for dynamic 2D lighting. The hull frames include its shadow on the ground; the turret is
rendered around its pivot, which sits at TURRET_HEIGHT above the ground point the sprite is anchored to.
`paint` is a linear RGB colour ("0.33,0.25,0.11") applied with weathered materials to models that still
have placeholder materials, or "-" to keep a model's own (baked) materials.
"""
import math
import os
import sys

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bake  # noqa: E402
import common as c  # noqa: E402
import render_setup  # noqa: E402

args = c.script_args()
MODEL, OUT, NAME = os.path.abspath(args[0]), os.path.abspath(args[1]), args[2]
PAINT = None if args[3] == "-" else tuple(float(v) for v in args[3].split(","))
DIRS = int(args[4]) if len(args) > 4 else 32
PPM = float(args[5]) if len(args) > 5 else 64.0
FRAME = int(args[6]) if len(args) > 6 else 192
os.makedirs(OUT, exist_ok=True)


def weather_imported(paint, no_mud=()):
    """Replace placeholder materials (by name) with weathered procedural ones. Objects in `no_mud` (the
    turret: its origin is the pivot, so object-space height says nothing about distance from the ground)
    get mud-free versions."""
    families = {
        "Paint": ("paint", paint, 0.42), "Metal": ("metal", (0.04, 0.04, 0.038), 0.4),
        "Track": ("track", (0.035, 0.032, 0.03), 0.45), "TrackTiled": ("track", (0.035, 0.032, 0.03), 0.45),
        "MetalTiled": ("metal", (0.04, 0.04, 0.038), 0.4), "Rubber": ("rubber", (0.012, 0.012, 0.012), 0.35),
        "Wood": ("wood", (0.1, 0.055, 0.025), 0.3), "Canvas": ("canvas", (0.095, 0.085, 0.04), -1.0),
        "Patch": ("metal", (0.06, 0.058, 0.052), 0.35), "Rust": ("paint", (0.11, 0.035, 0.012), 0.3),
        "Insignia": ("insignia", (0.6, 0.6, 0.53), 0.3), "InsigniaDark": ("insignia", (0.004, 0.004, 0.004), 0.3),
        # Enemy roster type markings: hazard stripes and bright fuel tanks.
        "Hazard": ("insignia", (0.62, 0.4, 0.02), 0.3), "HazardRed": ("insignia", (0.5, 0.035, 0.015), 0.3),
        "FuelTank": ("paint", (0.8, 0.16, 0.025), 0.3),
        # Arc tanks' coils.
        "Copper": ("metal", (0.6, 0.27, 0.09), -1.0),
    }
    cache = {}
    for ob in bpy.data.objects:
        if ob.type != "MESH":
            continue
        clean = ob in no_mud
        for slot in ob.material_slots:
            if slot.material is None:
                continue
            base = slot.material.name.split(".")[0]
            if base not in families or (paint is None and base not in ("TrackTiled", "MetalTiled")):
                continue
            key = (base, clean)
            if key not in cache:
                fam, col, mud = families[base]
                cache[key] = bake.weathered(("WT_" if clean else "W_") + base, fam, col, mud_height=-1.0 if clean else mud)
            slot.material = cache[key]


def render_frames(objects, pivot_z, sheet_name, with_shadow):
    scene = bpy.context.scene
    catcher = None
    if with_shadow:
        bpy.ops.mesh.primitive_plane_add(size=30, location=(0, 0, 0))
        catcher = bpy.context.active_object
        catcher.is_shadow_catcher = True
    frames_dir = os.path.join(OUT, "_frames", sheet_name)
    os.makedirs(frames_dir, exist_ok=True)
    # Keep Godot from importing the per-frame intermediates.
    open(os.path.join(OUT, "_frames", ".gdignore"), "a").close()
    root = objects[0]
    root.rotation_mode = "XYZ"  # glTF import uses quaternions
    for i in range(DIRS):
        root.rotation_euler = (0, 0, i * 2 * math.pi / DIRS)
        scene.render.filepath = os.path.join(frames_dir, f"f{i:03d}.png")
        bpy.ops.render.render(write_still=True)
        render_setup.render_normals(os.path.join(frames_dir, f"n{i:03d}.png"), hide=[catcher] if catcher else [])
    if catcher:
        bpy.data.objects.remove(catcher, do_unlink=True)
    pack(frames_dir, "f", os.path.join(OUT, f"{sheet_name}.png"))
    pack(frames_dir, "n", os.path.join(OUT, f"{sheet_name}_n.png"), normals=True)


def pack(frames_dir, prefix, out_path, per_row=8, normals=False):
    import numpy as np

    rows = math.ceil(DIRS / per_row)
    sheet = np.zeros((rows * FRAME, per_row * FRAME, 4), dtype=np.float32)
    for i in range(DIRS):
        img = bpy.data.images.load(os.path.join(frames_dir, f"{prefix}{i:03d}.png"))
        if normals:
            img.colorspace_settings.name = "Non-Color"
        px = np.array(img.pixels[:], dtype=np.float32).reshape(FRAME, FRAME, 4)
        if normals:
            px = render_setup.fill_normals(px)
        bpy.data.images.remove(img)
        r, col = divmod(i, per_row)
        y0 = (rows - 1 - r) * FRAME
        sheet[y0:y0 + FRAME, col * FRAME:(col + 1) * FRAME] = px
    out = bpy.data.images.new("Sheet", per_row * FRAME, rows * FRAME, alpha=True, is_data=normals)
    out.pixels = sheet.ravel()
    out.filepath_raw = out_path
    out.file_format = "PNG"
    out.save()
    print("SHEET", out_path)


if __name__ == "__main__":
    c.reset_scene()
    bpy.ops.import_scene.gltf(filepath=MODEL)
    hull = bpy.data.objects["Hull"]
    turret = bpy.data.objects["Turret"]
    pivot = turret.matrix_world.translation.copy()
    weather_imported(PAINT, set(turret.children_recursive + [turret]))
    # SPRITES_ONLY=turret re-renders just the turret sheets (e.g. after a material fix).
    only = os.environ.get("SPRITES_ONLY", "")
    render_setup.setup(FRAME, FRAME, FRAME / PPM)
    # Hull pass (with ground shadow), turret hidden. glTF import parents everything to the scene root;
    # rotate hull around the origin.
    for ob in turret.children_recursive + [turret]:
        ob.hide_render = True
    if only != "turret":
        render_frames([hull], 0.0, f"{NAME}_hull", True)
    for ob in turret.children_recursive + [turret]:
        ob.hide_render = False
    hull.hide_render = True
    for ob in hull.children_recursive:
        ob.hide_render = True
    # Turret pass: pivot moved over the anchor point, keeping its height.
    turret.location = (0, 0, turret.location.z)
    render_frames([turret], pivot.z, f"{NAME}_turret", False)
    # Sheet metadata for scripts/view/sheet.gd. Pivot: turret pivot relative to the hull origin in Blender
    # metres (x right, y forward, z up). Muzzle: forward distance from the pivot and height above ground.
    import json

    muzzle = bpy.data.objects.get("Muzzle")
    muzzle_m = [0.0, round(pivot.z, 3)]
    # The render loops leave hull and turret turned to the last frame's heading; face them north again so the
    # muzzle is measured straight ahead of the pivot.
    hull.rotation_euler = (0, 0, 0)
    turret.rotation_euler = (0, 0, 0)
    bpy.context.view_layer.update()
    if muzzle is not None:
        mw = muzzle.matrix_world.translation
        muzzle_m = [round(mw.y, 3), round(mw.z, 3)]
    meta = {"frame": [FRAME, FRAME], "frames": DIRS, "per_row": 8, "anchor": [FRAME / 2, FRAME / 2],
            "pivot": [round(pivot.x, 3), round(pivot.y, 3), round(pivot.z, 3)], "muzzle": muzzle_m, "exhaust": []}
    meta_path = os.path.join(OUT, f"{NAME}.json")
    if os.path.exists(meta_path):
        # Keep hand-authored extras (exhaust stack positions, muzzle_override, ...).
        old = json.load(open(meta_path))
        meta["exhaust"] = old.get("exhaust", [])
        for k, v in old.items():
            meta.setdefault(k, v)
    with open(meta_path, "w") as f:
        json.dump(meta, f)
    print("DONE", NAME, "pivot", tuple(round(v, 3) for v in pivot))
