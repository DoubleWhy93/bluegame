"""Texturing pipeline for game assets: procedural weathering shaders baked to real texture maps.

Flow: build meshes with "family" materials (paint, metal, track, ...) -> unwrap all parts into one UV atlas ->
bake albedo / roughness / metal / normal / AO with Cycles -> replace the materials with one "Baked" PBR
material that the glTF exporter embeds. Small special materials (team colours, lights) are kept as they are.
"""
import math
import os

import bpy

# --- Node helpers ---------------------------------------------------------------


def _sock(sockets, name, typ=None):
    for s in sockets:
        if s.name == name and (typ is None or s.type == typ) and s.enabled:
            return s
    for s in sockets:
        if s.name == name and (typ is None or s.type == typ):
            return s
    raise KeyError(name)


class Graph:
    def __init__(self, mat):
        self.nt = mat.node_tree
        self.links = self.nt.links

    def node(self, kind, **props):
        n = self.nt.nodes.new(kind)
        for k, v in props.items():
            setattr(n, k, v)
        return n

    def link(self, a, b):
        self.links.new(a, b)

    def value(self, v):
        n = self.node("ShaderNodeValue")
        n.outputs[0].default_value = v
        return n.outputs[0]

    def math(self, op, a, b=None, clamp=False):
        n = self.node("ShaderNodeMath", operation=op, use_clamp=clamp)
        for i, x in enumerate((a, b)):
            if x is None:
                continue
            if isinstance(x, (int, float)):
                n.inputs[i].default_value = x
            else:
                self.link(x, n.inputs[i])
        return n.outputs[0]

    def map_range(self, x, a, b, c=0.0, d=1.0, clamp=True):
        n = self.node("ShaderNodeMapRange", clamp=clamp)
        self.link(x, n.inputs["Value"])
        n.inputs["From Min"].default_value = a
        n.inputs["From Max"].default_value = b
        n.inputs["To Min"].default_value = c
        n.inputs["To Max"].default_value = d
        return n.outputs["Result"]

    def noise(self, coords, scale, detail=6.0, roughness=0.6, stretch=(1.0, 1.0, 1.0)):
        mp = self.node("ShaderNodeMapping")
        mp.inputs["Scale"].default_value = stretch
        self.link(coords, mp.inputs["Vector"])
        n = self.node("ShaderNodeTexNoise")
        n.inputs["Scale"].default_value = scale
        n.inputs["Detail"].default_value = detail
        n.inputs["Roughness"].default_value = roughness
        self.link(mp.outputs["Vector"], n.inputs["Vector"])
        return n.outputs["Fac"]

    def mix(self, fac, a, b):
        """Colour mix; a/b are sockets or RGB tuples."""
        n = self.node("ShaderNodeMix", data_type="RGBA")
        f = _sock(n.inputs, "Factor", "VALUE")
        if isinstance(fac, (int, float)):
            f.default_value = fac
        else:
            self.link(fac, f)
        for name, x in (("A", a), ("B", b)):
            s = _sock(n.inputs, name, "RGBA")
            if isinstance(x, tuple):
                s.default_value = (*x, 1.0)
            else:
                self.link(x, s)
        return _sock(n.outputs, "Result", "RGBA")

    def lerp(self, fac, a, b):
        """Float mix of two sockets/values."""
        one_minus = self.math("SUBTRACT", 1.0, fac)
        return self.math("ADD", self.math("MULTIPLY", a, one_minus), self.math("MULTIPLY", b, fac))


# --- Weathered materials -----------------------------------------------------------

FAMILIES = {
    # base colour, base roughness, chip amount, mud amount, rust amount, metallic base
    "paint": dict(rough=0.62, chips=1.0, mud=1.0, rust=0.6, metal=0.0),
    "metal": dict(rough=0.5, chips=0.0, mud=0.8, rust=1.0, metal=0.85),
    "track": dict(rough=0.75, chips=0.0, mud=1.6, rust=1.2, metal=0.7),
    "rubber": dict(rough=0.9, chips=0.0, mud=1.4, rust=0.0, metal=0.0),
    "wood": dict(rough=0.8, chips=0.0, mud=0.6, rust=0.0, metal=0.0),
    "canvas": dict(rough=0.95, chips=0.0, mud=0.8, rust=0.0, metal=0.0),
    "insignia": dict(rough=0.6, chips=1.2, mud=0.7, rust=0.3, metal=0.0),
}

# Linear colour values (Blender base colours are linear, roughly sRGB^2.2).
MUD = (0.045, 0.032, 0.02)
DUST = (0.16, 0.135, 0.095)
RUST = (0.11, 0.03, 0.008)
BARE = (0.085, 0.082, 0.078)


def weathered(name, family, color, mud_height=0.45):
    """Cycles material: base colour with chipped edges, cavity dirt, mud on the lower parts, rust streaks,
    and a surface-detail bump. A node named METAL carries the metalness for the metal-map bake."""
    f = FAMILIES[family]
    m = bpy.data.materials.new(name)
    try:
        m.use_nodes = True
    except Exception:
        pass
    g = Graph(m)
    for n in list(g.nt.nodes):
        g.nt.nodes.remove(n)
    out = g.node("ShaderNodeOutputMaterial")
    bsdf = g.node("ShaderNodeBsdfPrincipled")
    g.link(bsdf.outputs[0], out.inputs["Surface"])
    tc = g.node("ShaderNodeTexCoord")
    obj = tc.outputs["Object"]
    sep = g.node("ShaderNodeSeparateXYZ")
    g.link(obj, sep.inputs[0])
    # World-ish height: objects are near the origin, so object Z works for hull; turret parts add their offset.
    z = sep.outputs["Z"]

    # Edge mask from the bevel trick: where the rounded normal differs from the true normal.
    bev = g.node("ShaderNodeBevel")
    bev.inputs["Radius"].default_value = 0.012
    geo = g.node("ShaderNodeNewGeometry")
    dot = g.node("ShaderNodeVectorMath", operation="DOT_PRODUCT")
    g.link(bev.outputs["Normal"], dot.inputs[0])
    g.link(geo.outputs["Normal"], dot.inputs[1])
    edge = g.map_range(g.math("SUBTRACT", 1.0, dot.outputs["Value"]), 0.002, 0.06)

    # Cavity dirt from ambient occlusion.
    ao = g.node("ShaderNodeAmbientOcclusion", samples=16)
    ao.inputs["Distance"].default_value = 0.2
    cavity = g.map_range(ao.outputs["AO"], 0.95, 0.4)

    n_big = g.noise(obj, 3.0, 4.0, 0.55)
    n_fine = g.noise(obj, 38.0, 8.0, 0.65)
    streak = g.noise(obj, 6.0, 5.0, 0.6, stretch=(1.0, 1.0, 0.12))

    base = g.mix(g.map_range(n_big, 0.3, 0.7, 0.0, 1.0), tuple(c * 0.86 for c in color), tuple(min(1.0, c * 1.1) for c in color))
    col = base
    rough = g.value(f["rough"])
    metal = g.value(f["metal"])

    if f["chips"] > 0:
        chip = g.map_range(g.math("ADD", g.math("MULTIPLY", edge, 1.3 * f["chips"]), g.math("MULTIPLY", n_fine, 0.55)), 0.78, 0.86)
        col = g.mix(chip, col, BARE)
        rough = g.lerp(chip, rough, 0.35)
        metal = g.lerp(chip, metal, 1.0)
    if f["rust"] > 0:
        rust = g.math("MULTIPLY", g.map_range(streak, 0.6, 0.78), 0.4 * f["rust"], clamp=True)
        rust = g.math("MAXIMUM", rust, g.math("MULTIPLY", cavity, 0.15 * f["rust"]), clamp=True)
        col = g.mix(rust, col, RUST)
        rough = g.lerp(rust, rough, 0.85)
    # Dust settles everywhere a little, dirt in cavities more.
    col = g.mix(g.math("MULTIPLY", cavity, 0.45), col, MUD)
    col = g.mix(g.math("MULTIPLY", g.map_range(n_big, 0.45, 0.8), 0.14), col, DUST)
    # mud_height <= 0 means no mud at all (parts high up, like the turret).
    if f["mud"] > 0 and mud_height > 0:
        low = g.map_range(z, mud_height, 0.08)
        mud = g.map_range(g.math("ADD", low, g.math("MULTIPLY", g.math("SUBTRACT", n_fine, 0.5), 0.8)), 0.45, 0.75)
        mud = g.math("MULTIPLY", mud, min(1.0, f["mud"]), clamp=True)
        col = g.mix(mud, col, MUD)
        rough = g.lerp(mud, rough, 0.92)
        metal = g.lerp(mud, metal, 0.0)

    g.link(col, bsdf.inputs["Base Color"])
    g.link(rough, bsdf.inputs["Roughness"])
    g.link(metal, bsdf.inputs["Metallic"])
    metal_tag = g.node("ShaderNodeMath", operation="ADD", name="METAL", label="METAL")
    g.link(metal, metal_tag.inputs[0])
    metal_tag.inputs[1].default_value = 0.0

    # Surface detail: fine pitting plus chip depth.
    bump = g.node("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.35
    bump.inputs["Distance"].default_value = 0.004
    g.link(g.math("ADD", n_fine, g.math("MULTIPLY", edge, 0.2)), bump.inputs["Height"])
    g.link(bump.outputs["Normal"], bsdf.inputs["Normal"])
    return m


# --- UV + bake -------------------------------------------------------------------------


def unwrap(objs, margin=0.004, keep=("TeamMark", "Light", "TrackTiled", "MetalTiled")):
    """One shared UV atlas for all baked faces. Faces with kept (tiling) materials are collapsed to a
    corner so they take no texture space."""
    import bmesh

    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=margin)
    bpy.ops.uv.average_islands_scale()
    # Select only the faces that will be baked, collapse the others.
    for o in objs:
        kept = {i for i, slot in enumerate(o.material_slots) if slot.material and slot.material.name in keep}
        bm = bmesh.from_edit_mesh(o.data)
        uv = bm.loops.layers.uv.active
        for f in bm.faces:
            is_kept = f.material_index in kept
            f.select = not is_kept
            if is_kept:
                for loop in f.loops:
                    loop[uv].uv = (0.999, 0.999)
        bmesh.update_edit_mesh(o.data)
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(margin=margin)
    bpy.ops.object.mode_set(mode="OBJECT")


def _setup_cycles(samples):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = samples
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
                    break
            except Exception:
                continue
    except Exception:
        pass


def bake(objs, out_dir, prefix, size=2048, samples=48, keep=("TeamMark", "Light", "TrackTiled", "MetalTiled")):
    """Bake all non-kept materials on `objs` into one texture set and swap in a "Baked" material."""
    import numpy as np

    os.makedirs(out_dir, exist_ok=True)
    _setup_cycles(samples)
    scene = bpy.context.scene
    scene.render.bake.margin = 8
    images = {}
    for key, color in (("albedo", True), ("rough", False), ("metal", False), ("normal", False), ("ao", False)):
        img = bpy.data.images.new(f"{prefix}_{key}", size, size, alpha=False)
        img.colorspace_settings.name = "sRGB" if color else "Non-Color"
        images[key] = img

    mats = []
    for o in objs:
        for slot in o.material_slots:
            if slot.material and slot.material.name not in keep and slot.material not in mats:
                mats.append(slot.material)
    targets = {}
    for m in mats:
        node = m.node_tree.nodes.new("ShaderNodeTexImage")
        node.name = "BakeTarget"
        targets[m] = node

    def target(img):
        for m, node in targets.items():
            node.image = img
            node.select = True
            m.node_tree.nodes.active = node

    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]

    target(images["albedo"])
    bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"}, margin=8)
    target(images["rough"])
    bpy.ops.object.bake(type="ROUGHNESS", margin=8)
    target(images["normal"])
    bpy.ops.object.bake(type="NORMAL", normal_space="TANGENT", margin=8)
    target(images["ao"])
    bpy.ops.object.bake(type="AO", margin=8)
    # Metalness: temporarily route the METAL value to an emission shader and bake EMIT.
    restore = []
    for m in mats:
        nt = m.node_tree
        out = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
        old = out.inputs["Surface"].links[0].from_socket
        em = nt.nodes.new("ShaderNodeEmission")
        nt.links.new(nt.nodes["METAL"].outputs[0], em.inputs["Color"])
        nt.links.new(em.outputs[0], out.inputs["Surface"])
        restore.append((nt, out, old, em))
    target(images["metal"])
    bpy.ops.object.bake(type="EMIT", margin=8)
    for nt, out, old, em in restore:
        nt.links.new(old, out.inputs["Surface"])
        nt.nodes.remove(em)

    def arr(img):
        return np.array(img.pixels[:], dtype=np.float32).reshape(size, size, 4)

    albedo, ao_px, rough, metal = arr(images["albedo"]), arr(images["ao"]), arr(images["rough"]), arr(images["metal"])
    # Darken the albedo with baked AO (games keep this in the colour map), and pack ORM = AO / rough / metal.
    albedo[..., :3] *= (0.3 + 0.7 * ao_px[..., :1])
    orm = np.ones_like(albedo)
    orm[..., 0] = ao_px[..., 0]
    orm[..., 1] = rough[..., 0]
    orm[..., 2] = metal[..., 0]

    def save(name, px, srgb):
        img = bpy.data.images.new(f"{prefix}_{name}_out", size, size, alpha=False)
        img.colorspace_settings.name = "sRGB" if srgb else "Non-Color"
        img.pixels = px.ravel()
        path = os.path.join(out_dir, f"{prefix}_{name}.png")
        img.filepath_raw = path
        img.file_format = "PNG"
        img.save()
        img.filepath = path
        return img

    alb_img = save("albedo", albedo, True)
    orm_img = save("orm", orm, False)
    nor_img = save("normal", arr(images["normal"]), False)

    baked = bpy.data.materials.new("Baked")
    try:
        baked.use_nodes = True
    except Exception:
        pass
    g = Graph(baked)
    bsdf = next(n for n in g.nt.nodes if n.type == "BSDF_PRINCIPLED")
    t_alb = g.node("ShaderNodeTexImage", image=alb_img)
    t_orm = g.node("ShaderNodeTexImage", image=orm_img)
    t_nor = g.node("ShaderNodeTexImage", image=nor_img)
    sep = g.node("ShaderNodeSeparateColor")
    nmap = g.node("ShaderNodeNormalMap")
    g.link(t_alb.outputs["Color"], bsdf.inputs["Base Color"])
    g.link(t_orm.outputs["Color"], sep.inputs["Color"])
    g.link(sep.outputs["Green"], bsdf.inputs["Roughness"])
    g.link(sep.outputs["Blue"], bsdf.inputs["Metallic"])
    g.link(t_nor.outputs["Color"], nmap.inputs["Color"])
    g.link(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    for o in objs:
        for slot in o.material_slots:
            if slot.material and slot.material.name not in keep:
                slot.material = baked
    return baked
