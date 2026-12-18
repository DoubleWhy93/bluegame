"""Render a whole mission map from its level file as one pre-rendered background (plus normal map).

Run:  blender -b --python tools/blender/level_map.py -- <level.json> <out.png> [px_per_m] [samples]

Reads the ASCII map: '.' ground, '#' rock (impassable outcrops), '~' water (a sunken polluted river),
'=' bridge, '^' high ground (a raised plateau with rocky slopes), 'T' woods (dead-tree thickets).
Heights match Game.height_at() so units sit on the rendered ground. Building footprints are kept clear of props. Ground beyond the map edge is filled with rough,
rocky wasteland so the playable area reads clearly.

Also writes <out>_n.png (screen-space normals) and <out>.json: {"size": [w, h], "origin": [x, y], "ppm": p},
where `origin` is the pixel the game-world origin (the map's north-west corner at ground level) lands on.
Game world: x east, z south, TILE metres per map cell. Blender: x east, y north, so y = -z.
"""
import json
import math
import os
import random
import sys

import bmesh
import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bake  # noqa: E402
import common as c  # noqa: E402
import render_setup  # noqa: E402

args = c.script_args()
LEVEL = os.path.abspath(args[0])
COUNTRYSIDE = os.path.basename(LEVEL) == "level_01.json"
if COUNTRYSIDE:
    import first_light
OUT = os.path.abspath(args[1])
PPM = float(args[2]) if len(args) > 2 else 64.0
SAMPLES = int(args[3]) if len(args) > 3 else 64
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets")
TILE = 2.0
FOOTPRINTS = {"hq": (3, 3), "factory": (3, 3), "mine": (2, 2), "radar": (2, 2), "tech": (2, 2)}
MARGIN = 6.0
PROP_SCALE = 0.45
WATER_LEVEL = -0.28
random.seed(5)

level = json.load(open(LEVEL, encoding="utf-8"))
ROWS = level["map"]
NX, NY = len(ROWS[0]), len(ROWS)
W, D = NX * TILE, NY * TILE


def cell(ch_x, ch_y):
    if 0 <= ch_x < NX and 0 <= ch_y < NY:
        return ROWS[ch_y][ch_x]
    return "edge"


HIGH = 2.4  # matches Defs.HIGH_GROUND
_raw = [[HIGH if ROWS[y][x] == "^" else 0.0 for x in range(NX)] for y in range(NY)]
CELL_H = [[0.0] * NX for _ in range(NY)]
for _y in range(NY):
    for _x in range(NX):
        if _raw[_y][_x] > 0.0:
            CELL_H[_y][_x] = _raw[_y][_x]
        else:
            m = 0.0
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    if 0 <= _x + dx < NX and 0 <= _y + dy < NY:
                        m = max(m, _raw[_y + dy][_x + dx])
            CELL_H[_y][_x] = m * 0.3  # matches Game._build_heights()


def terrain_h(gx, gz):
    """Ground height (m) at a world point, bilinear between cell centres, like Game.height_at()."""
    fx, fz = gx / TILE - 0.5, gz / TILE - 0.5
    x0 = min(max(math.floor(fx), 0), NX - 1)
    z0 = min(max(math.floor(fz), 0), NY - 1)
    x1, z1 = min(x0 + 1, NX - 1), min(z0 + 1, NY - 1)
    tx, tz = min(max(fx - x0, 0.0), 1.0), min(max(fz - z0, 0.0), 1.0)
    a = CELL_H[z0][x0] * (1 - tx) + CELL_H[z0][x1] * tx
    b = CELL_H[z1][x0] * (1 - tx) + CELL_H[z1][x1] * tx
    return a * (1 - tz) + b * tz


def cell_at(gx, gz):
    return cell(math.floor(gx / TILE), math.floor(gz / TILE))


reserved = set()
for b in level["buildings"]:
    fx, fy = FOOTPRINTS.get(b["type"], (2, 2))
    for dx in range(-1, fx + 1):
        for dy in range(-1, fy + 1):
            reserved.add((b["cell"][0] + dx, b["cell"][1] + dy))


# Water mask per cell (river and bridge cells), blurred 3x3, so the bank can follow smooth contours.
_WET = [[1.0 if ROWS[y][x] in "~=" else 0.0 for x in range(NX)] for y in range(NY)]
_WET_BLUR = [[sum(_WET[yy][xx] for yy in range(max(0, y - 1), min(NY, y + 2)) for xx in range(max(0, x - 1), min(NX, x + 2)))
              / 9.0 for x in range(NX)] for y in range(NY)]


def water_depth(gx, gz):
    """0 on dry ground, rising to 1 in the river. The blurred water mask is interpolated between cell
    centres and thresholded, which gives smooth, curving banks; a dry cell's centre stays dry."""
    fx, fz = gx / TILE - 0.5, gz / TILE - 0.5
    x0 = min(max(math.floor(fx), 0), NX - 1)
    z0 = min(max(math.floor(fz), 0), NY - 1)
    x1, z1 = min(x0 + 1, NX - 1), min(z0 + 1, NY - 1)
    tx, tz = min(max(fx - x0, 0.0), 1.0), min(max(fz - z0, 0.0), 1.0)
    a = _WET_BLUR[z0][x0] * (1 - tx) + _WET_BLUR[z0][x1] * tx
    b = _WET_BLUR[z1][x0] * (1 - tx) + _WET_BLUR[z1][x1] * tx
    w = a * (1 - tz) + b * tz
    # Ragged banks: the shoreline wanders a little.
    w += 0.03 * math.sin(gx * 1.3 + gz * 0.4) + 0.02 * math.sin(gz * 2.1 - gx * 0.7)
    t = min(max((w - 0.4) / 0.3, 0.0), 1.0)
    return t * t * (3 - 2 * t)


def tex(g, set_id, kind, scale, coords, turn=0.0):
    path = os.path.abspath(os.path.join(ROOT, "textures", set_id, f"{set_id}_{kind}_1k.jpg"))
    n = g.node("ShaderNodeTexImage")
    n.image = bpy.data.images.load(path, check_existing=True)
    if kind != "diff":
        n.image.colorspace_settings.name = "Non-Color"
    mp = g.node("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (scale, scale, scale)
    mp.inputs["Rotation"].default_value = (0.0, 0.0, math.radians(turn))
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


def ground_material():
    """Wasteland ground; mud wherever the surface dips toward the river (from object Z)."""
    m = bpy.data.materials.new("Ground")
    try:
        m.use_nodes = True
    except Exception:
        pass
    g = bake.Graph(m)
    bsdf = next(n for n in g.nt.nodes if n.type == "BSDF_PRINCIPLED")
    raw = g.node("ShaderNodeTexCoord").outputs["Object"]
    sep = g.node("ShaderNodeSeparateXYZ")
    g.link(raw, sep.inputs[0])
    z = sep.outputs["Z"]
    # Warp texture lookups with low-frequency noise so the scans don't tile visibly.
    warp = g.node("ShaderNodeTexNoise")
    warp.inputs["Scale"].default_value = 0.3
    g.link(raw, warp.inputs["Vector"])
    offset = g.node("ShaderNodeVectorMath")
    offset.operation = "MULTIPLY_ADD"
    g.link(warp.outputs["Color"], offset.inputs[0])
    offset.inputs[1].default_value = (2.4, 2.4, 0.0)
    g.link(raw, offset.inputs[2])
    co = offset.outputs["Vector"]
    macro = g.map_range(g.noise(co, 0.05, 3.0, 0.5), 0.35, 0.65)
    # Two turned, differently scaled lookups of each scan, blended in patches: the repeat of either one
    # never lines up with the other, so large maps don't show a grid.
    patch = g.map_range(g.noise(co, 0.23, 3.0, 0.5), 0.44, 0.56)
    fine = g.mix(patch, tex(g, "burned_ground_01", "diff", 0.45, co), tex(g, "burned_ground_01", "diff", 0.31, co, 37.0))
    fine = grade(g, fine, 0.7, 1.1)
    dusty = g.mix(patch, tex(g, "burned_ground_01", "diff", 0.17, co, 61.0), tex(g, "burned_ground_01", "diff", 0.11, co, 113.0))
    dusty = grade(g, dusty, 0.55, 0.9, 0.49)
    dirt = g.mix(g.math("MULTIPLY", macro, 0.6), fine, dusty)
    rocks = grade(g, tex(g, "aerial_rocks_02", "diff", 0.16, co), 0.45, 0.65)
    rocky = g.map_range(g.noise(co, 0.06, 2.0, 0.5), 0.6, 0.7)
    burnt = grade(g, tex(g, "burned_ground_01", "diff", 0.2, co), 0.6, 0.8)
    scorch = g.map_range(g.noise(co, 0.09, 4.0, 0.55), 0.55, 0.66)
    mud = grade(g, tex(g, "muddy_tracks", "diff", 0.25, co), 0.4, 0.45)
    # Wet mud on the banks: below -0.05 m, darkening toward the water.
    bank = g.map_range(z, -0.02, -0.15)
    # Bare rock on slopes (plateau edges), from how far the surface tilts.
    geo = g.node("ShaderNodeNewGeometry")
    gsep = g.node("ShaderNodeSeparateXYZ")
    g.link(geo.outputs["Normal"], gsep.inputs[0])
    slope = g.map_range(gsep.outputs["Z"], 0.95, 0.75)
    rocky = g.math("MAXIMUM", rocky, slope)
    # Plateau tops: paler, stonier ground, so high ground reads at a glance.
    upland = g.map_range(z, 1.4, 2.2)
    col = g.mix(rocky, dirt, rocks)
    pale = grade(g, tex(g, "aerial_rocks_02", "diff", 0.22, co), 0.35, 1.0)
    col = g.mix(g.math("MULTIPLY", upland, 0.55), col, pale)
    col = g.mix(scorch, col, burnt)
    if COUNTRYSIDE:
        col = first_light.pasture(g, raw, co, patch, macro, tex, grade, level)
    col = g.mix(bank, col, mud)
    g.link(col, bsdf.inputs["Base Color"])
    nm = g.node("ShaderNodeNormalMap")
    nor = g.mix(rocky, tex(g, "burned_ground_01", "nor", 0.45, co), tex(g, "aerial_rocks_02", "nor", 0.16, co))
    g.link(nor, nm.inputs["Color"])
    g.link(nm.outputs["Normal"], bsdf.inputs["Normal"])
    g.link(g.lerp(bank, 0.92, 0.35), bsdf.inputs["Roughness"])
    return m


def water_material():
    """Murky, oily, polluted river water."""
    m = bpy.data.materials.new("Water")
    try:
        m.use_nodes = True
    except Exception:
        pass
    g = bake.Graph(m)
    bsdf = next(n for n in g.nt.nodes if n.type == "BSDF_PRINCIPLED")
    co = g.node("ShaderNodeTexCoord").outputs["Object"]
    if COUNTRYSIDE:
        co = g.node("ShaderNodeNewGeometry").outputs["Position"]
    sheen = g.map_range(g.noise(co, 0.3, 4.0, 0.6), 0.45, 0.6)
    col = g.mix(sheen, (0.018, 0.024, 0.016), (0.035, 0.03, 0.018))
    if COUNTRYSIDE:
        col = g.mix(sheen, (0.018, 0.085, 0.095), (0.046, 0.16, 0.17))
    g.link(col, bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.12
    bump = g.node("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.15
    g.link(g.noise(co, 1.5, 3.0, 0.5), bump.inputs["Height"])
    g.link(bump.outputs["Normal"], bsdf.inputs["Normal"])
    return m


def build_ground():
    # Fine grid over the map (river banks need it), extended well past the frame edges.
    step = 0.25 if W * D < 90000.0 else 0.5
    x0, x1 = -MARGIN - 40.0, W + MARGIN + 40.0
    z0, z1 = -MARGIN - 40.0, D + MARGIN + 40.0
    nx, nz = int((x1 - x0) / step) + 1, int((z1 - z0) / step) + 1
    bm = bmesh.new()
    verts = []
    for j in range(nz):
        gz = z0 + j * step
        row = []
        for i in range(nx):
            gx = x0 + i * step
            h = terrain_h(gx, gz) - 0.75 * water_depth(gx, gz) ** 0.7
            row.append(bm.verts.new((gx, -gz, h)))
        verts.append(row)
    for j in range(nz - 1):
        for i in range(nx - 1):
            bm.faces.new((verts[j][i], verts[j + 1][i], verts[j + 1][i + 1], verts[j][i + 1]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new("Ground")
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new("Ground", me)
    bpy.context.collection.objects.link(ob)
    for p in me.polygons:
        p.use_smooth = True
    me.materials.append(ground_material())
    # Water surface over the river.
    bpy.ops.mesh.primitive_plane_add(size=1, location=(W / 2, -D / 2, WATER_LEVEL))
    water = bpy.context.active_object
    water.scale = (W + 2 * MARGIN + 80, D + 2 * MARGIN + 80, 1)
    water.data.materials.append(water_material())


_library = {}


def _template(model_id):
    """Import a model once; later placements are linked duplicates (much faster than re-importing)."""
    if model_id not in _library:
        path = os.path.abspath(os.path.join(ROOT, "models", model_id, f"{model_id}_1k.gltf"))
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=path)
        new = [o for o in bpy.data.objects if o not in before]
        for o in new:
            o.hide_render = True
            for slot in getattr(o, "material_slots", []):
                if slot.material is not None and not (COUNTRYSIDE and model_id == "shrub_02"):
                    _dull(slot.material)
        _library[model_id] = [o for o in new if o.parent is None]
    return _library[model_id]


_dulled = set()


def _dull(mat):
    """Pull the bright, warm photo-scan colours toward the map's dusty, washed-out palette."""
    if mat.name in _dulled or not mat.node_tree:
        return
    _dulled.add(mat.name)
    nt = mat.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None or not bsdf.inputs["Base Color"].links:
        return
    src = bsdf.inputs["Base Color"].links[0].from_socket
    hs = nt.nodes.new("ShaderNodeHueSaturation")
    hs.inputs["Saturation"].default_value = 0.55
    hs.inputs["Value"].default_value = 0.6
    nt.links.new(src, hs.inputs["Color"])
    nt.links.new(hs.outputs["Color"], bsdf.inputs["Base Color"])


def _duplicate(ob, parent=None):
    copy = ob.copy()
    bpy.context.collection.objects.link(copy)
    copy.hide_render = False
    copy.parent = parent
    for child in ob.children:
        _duplicate(child, copy)
    return copy


def place(model_id, loc, scale, yaw, tilt=0.0):
    for root in _template(model_id):
        r = _duplicate(root)
        r.rotation_mode = "XYZ"
        r.location = loc
        r.scale = (scale, scale, scale)
        r.rotation_euler = (tilt, random.uniform(-tilt, tilt), yaw)


def outcrop(gx, gz, big=True):
    """A pile of boulders and rubble filling one rock cell."""
    boulders = [("namaqualand_boulder_02", 1.5), ("namaqualand_boulder_05", 1.5), ("boulder_01", 1.4),
                ("rock_07", 5.0), ("rock_09", 7.0)]
    model_id, sc = random.choice(boulders[:3])
    place(model_id, (gx, -gz, terrain_h(gx, gz) - 0.05), sc * random.uniform(0.9, 1.3) * (1.0 if big else 0.7), random.uniform(0, 6.28), 0.15)
    for _ in range(random.randint(2, 4)):
        model_id, sc = random.choice(boulders)
        place(model_id, (gx + random.uniform(-0.9, 0.9), -gz + random.uniform(-0.9, 0.9), terrain_h(gx, gz) - 0.02),
              sc * random.uniform(0.4, 0.8), random.uniform(0, 6.28), 0.2)
    if random.random() < 0.3:
        junk = random.choice(["rusted_wheel_rim_01", "Barrel_01", "concrete_road_barrier"])
        place(junk, (gx + random.uniform(-1, 1), -gz + random.uniform(-1, 1), 0.0), PROP_SCALE,
              random.uniform(0, 6.28), 0.3)


_tree_mats = {}


def dead_tree(x, gz, height):
    """A bare, dead tree: tapered trunk and a few crooked branches."""
    if not _tree_mats:
        _tree_mats["bark"] = bake.weathered("Bark", "wood", (0.045, 0.035, 0.028), mud_height=0.3)
    bark = _tree_mats["bark"]
    base = terrain_h(x, gz)
    y = -gz
    lean = (random.uniform(-8, 8), random.uniform(-8, 8), 0)
    c.cylinder("Trunk", 0.09 * height / 2.2, height, (x, y, base + height / 2), bark, segments=7,
               radius_top=0.025, rot=lean)
    for i in range(random.randint(2, 4)):
        z = base + height * random.uniform(0.45, 0.85)
        a = random.uniform(0, 360)
        L = height * random.uniform(0.25, 0.4)
        c.cylinder("Branch", 0.03, L, (x + math.cos(math.radians(a)) * L * 0.4, y + math.sin(math.radians(a)) * L * 0.4, z + L * 0.25),
                   bark, segments=5, radius_top=0.008, rot=(random.uniform(35, 60), 0, a + 90))


def thicket(gx, gz):
    """A woods cell: a clump of dead trees over dark, littered ground and scrub."""
    for _ in range(random.randint(3, 5)):
        dead_tree(gx + random.uniform(-0.85, 0.85), gz + random.uniform(-0.85, 0.85), random.uniform(1.4, 2.4))
    for _ in range(2):
        place(random.choice(["shrub_04", "dead_tree_trunk"]), (gx + random.uniform(-0.8, 0.8), -(gz + random.uniform(-0.8, 0.8)),
              terrain_h(gx, gz)), random.choice([1.2, 0.5]), random.uniform(0, 6.28))


def bridge(cells):
    """Steel-and-concrete bridge deck across the river cells marked '='."""
    if COUNTRYSIDE:
        # First Light crosses north-south. Build in deck coordinates, then turn into world space.
        cells = [(y, x) for x, y in cells]
        before = set(bpy.data.objects)
    xs = [cx for cx, cy in cells]
    ys = [cy for cx, cy in cells]
    gx0, gx1 = min(xs) * TILE - 0.6, (max(xs) + 1) * TILE + 0.6
    gz0, gz1 = min(ys) * TILE + 0.15, (max(ys) + 1) * TILE - 0.15
    cx, cz = (gx0 + gx1) / 2, (gz0 + gz1) / 2
    if COUNTRYSIDE:
        gz0, gz1 = cz - 1.95, cz + 1.95
    concrete = bake.weathered("BridgeDeck", "metal", (0.12, 0.115, 0.1), mud_height=0.2)
    steel = bake.weathered("BridgeSteel", "paint", (0.09, 0.04, 0.02), mud_height=-1.0)
    c.box("Deck", (gx1 - gx0, gz1 - gz0, 0.12), (cx, -cz, -0.04), concrete, bevel=0.02)
    for side in (-1, 1):
        z = cz + side * ((gz1 - gz0) / 2 - 0.06)
        c.box(f"Rail{side}", (gx1 - gx0, 0.06, 0.06), (cx, -z, 0.32), steel, bevel=0.005)
        c.box(f"Kerb{side}", (gx1 - gx0, 0.14, 0.1), (cx, -z, 0.07), concrete, bevel=0.01)
        n = int((gx1 - gx0) / 0.5)
        for i in range(n + 1):
            c.box(f"Post{side}{i}", (0.05, 0.05, 0.3), (gx0 + i * (gx1 - gx0) / n, -z, 0.18), steel, bevel=0.0)
    for gx in (gx0 + 0.6, gx1 - 0.6):
        for side in (-1, 1):
            c.box(f"Pier{gx}{side}", (0.3, 0.3, 0.8), (gx, -(cz + side * 0.9), -0.45), concrete, bevel=0.02)
    # Hazard-striped girders under the deck edge.
    for side in (-1, 1):
        c.box(f"Girder{side}", (gx1 - gx0, 0.08, 0.22), (cx, -(cz + side * ((gz1 - gz0) / 2 - 0.02)), -0.16), steel,
              bevel=0.006)
    if COUNTRYSIDE:
        for obj in set(bpy.data.objects) - before:
            obj.location.x, obj.location.y = -obj.location.y, -obj.location.x
            obj.rotation_euler.z = math.pi / 2


c.reset_scene()
build_ground()

village = first_light.village(ROWS, "--damaged" in args) if COUNTRYSIDE else set()

bridge_groups = {}
for y in range(NY):
    for x in range(NX):
        ch = ROWS[y][x]
        gx, gz = (x + 0.5) * TILE, (y + 0.5) * TILE
        if (x, y) in village:
            continue
        if ch == "#":
            # Deep inside a rock mass a few boulders are enough: the cells around them hide the ground.
            walled = all(ROWS[max(0, min(NY - 1, y + dy))][max(0, min(NX - 1, x + dx))] == "#"
                         for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))
            if not walled or random.random() < 0.3:
                outcrop(gx, gz)
            if COUNTRYSIDE and random.random() < 0.32:
                first_light.tree(gx, gz, _template("shrub_02"))
        elif ch == "T" and COUNTRYSIDE:
            if random.random() < 0.65:
                first_light.tree(gx, gz, _template("shrub_02"))
        elif ch == "T":
            if NX * NY < 12000 or random.random() < 0.5:
                thicket(gx, gz)
        elif ch == "=":
            # Group bridge cells by the river crossing they belong to (adjacent rows).
            key = first_light.crossing(x) if COUNTRYSIDE else next((k for k in bridge_groups if abs(k - y) <= 1), y)
            bridge_groups.setdefault(key, []).append((x, y))
for cells in bridge_groups.values():
    bridge(cells)

# Rough, rocky wasteland just beyond the map edge.
for _ in range(int((W + D) * 1.2)):
    side = random.random()
    if side < 0.5:
        gx = random.uniform(-MARGIN, W + MARGIN)
        gz = random.choice([random.uniform(-MARGIN, -0.5), random.uniform(D + 0.5, D + MARGIN)])
    else:
        gx = random.choice([random.uniform(-MARGIN, -0.5), random.uniform(W + 0.5, W + MARGIN)])
        gz = random.uniform(-MARGIN, D + MARGIN)
    outcrop(gx, gz, big=random.random() < 0.5)

# Scattered junk and dead scrub on open ground, away from buildings and the river.
junk = ["Barrel_01", "barrel_03", "rusted_wheel_rim_01", "wooden_military_crate", "old_military_crate",
        "propane_tank", "metal_jerrycan_green", "dead_tree_trunk", "shrub_04"]
for _ in range(int(NX * NY / (90 if COUNTRYSIDE else 14))):
    x, y = random.randrange(NX), random.randrange(NY)
    if ROWS[y][x] != "." or (x, y) in reserved:
        continue
    gx, gz = (x + random.random()) * TILE, (y + random.random()) * TILE
    if water_depth(gx, gz) > 0.0:
        continue
    model_id = random.choice(junk)
    sc = {"dead_tree_trunk": 0.55, "shrub_04": 1.4}.get(model_id, PROP_SCALE)
    place(model_id, (gx, -gz, terrain_h(gx, gz)), sc, random.uniform(0, 6.28))

# Frame the map's screen bounding box (plus margin) and render.
r2 = math.sqrt(2)
sin_el = math.sin(math.radians(render_setup.ELEVATION))
pad = 2.5
u0, u1 = -D / r2 - pad, W / r2 + pad
v0, v1 = -pad, (W + D) / r2 + pad
width_px = int(round((u1 - u0) * PPM))
height_px = int(round((v1 - v0) * sin_el * PPM))
# The camera centre on screen: (u, v) = midpoints. Convert to a ground point: x = (u + v)/sqrt2, z = (v - u)/sqrt2.
uc, vc = (u0 + u1) / 2, (v0 + v1) / 2
gx_c, gz_c = (uc + vc) / r2, (vc - uc) / r2
# Big maps run deeper along the view axis than the default camera distance, which would clip their corners.
depth = (v1 - v0) * 0.5 * math.cos(math.radians(render_setup.ELEVATION)) + 50.0
render_setup.setup(width_px, height_px, width_px / PPM, samples=SAMPLES, transparent=False, target=(gx_c, -gz_c, 0.0),
                   distance=max(100.0, depth))
OUT = os.path.splitext(OUT)[0] + ".jpg"
scene = bpy.context.scene
if COUNTRYSIDE and "--cottages" in args:
    first_light.render_cottages(scene, OUT, damaged="--damaged" in args)
    sys.exit(0)
scene.render.image_settings.file_format = "JPEG"
scene.render.image_settings.color_mode = "RGB"
scene.render.image_settings.quality = 92
scene.render.filepath = OUT
bpy.ops.render.render(write_still=True)
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGBA"
normal_path = os.path.splitext(OUT)[0] + "_n.png"
render_setup.render_normals(normal_path)
img = bpy.data.images.load(normal_path)
img.colorspace_settings.name = "Non-Color"
import numpy as np  # noqa: E402

pixels = np.empty((height_px, width_px, 4), dtype=np.float32)
img.pixels.foreach_get(pixels.ravel())
px = render_setup.fill_normals(pixels)
img.pixels = px.ravel()
img.file_format = "JPEG"
img.filepath_raw = os.path.splitext(OUT)[0] + "_n.jpg"
scene.render.image_settings.quality = 95
img.save()
os.remove(normal_path)
# Pixel of the world origin: screen offset of (0,0) from the image centre.
origin = (width_px / 2 + (0.0 - uc) * PPM, height_px / 2 + (0.0 - vc) * sin_el * PPM)
meta = {"size": [width_px, height_px], "origin": [round(origin[0], 2), round(origin[1], 2)], "ppm": PPM}
with open(os.path.splitext(OUT)[0] + ".json", "w") as f:
    json.dump(meta, f)
print("LEVELMAP", OUT, meta)
