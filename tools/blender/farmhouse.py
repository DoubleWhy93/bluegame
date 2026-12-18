"""First Light village kit. Each house and garden fits a pair of 2 m rock cells."""

import math
import random

import bake
import bpy
import common as c


def finish(name, color, scale):
    """World-space mottling keeps the finish continuous across joined trim and walls."""
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    mat = c.material(name, color, roughness=0.84)
    g = bake.Graph(mat)
    shader = next(n for n in g.nt.nodes if n.type == "BSDF_PRINCIPLED")
    pos = g.node("ShaderNodeNewGeometry").outputs["Position"]
    noise = g.noise(pos, scale, 4, 0.65)
    factor = g.map_range(noise, 0.31, 0.68)
    g.link(g.mix(factor, tuple(v * 0.43 for v in color), color), shader.inputs["Base Color"])
    bump = g.node("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.32
    bump.inputs["Distance"].default_value = 0.028
    g.link(noise, bump.inputs["Height"])
    g.link(bump.outputs[0], shader.inputs["Normal"])
    return mat


def model(style, damaged=False):
    """Build one local prototype. The long front faces south, the gable faces east."""
    rng = random.Random(907 + style)
    eave = (2.23, 2.36, 1.56)[style]
    pitch = (36, 42, 39)[style]
    rise = math.tan(math.radians(pitch))
    ridge = eave + 0.69 * rise
    wall = finish(f"Roughcast{style}", [(0.7, 0.53, 0.34), (0.48, 0.48, 0.39), (0.54, 0.29, 0.15)][style], 6)
    tile = [(0.29, 0.082, 0.041), (0.08, 0.112, 0.14), (0.17, 0.091, 0.052)][style]
    tiles = [
        finish(f"Roof{style}_{i}", tuple(v * f for v in tile), 10) for i, f in enumerate((0.72, 1, 1.27))
    ]
    oak = finish("Old oak", (0.18, 0.095, 0.044), 9)
    trim = finish("Fascia", (0.075, 0.045, 0.024), 8)
    stone = finish("Fieldstone", (0.29, 0.265, 0.23), 12)
    brick = finish("Brick", (0.32, 0.105, 0.047), 10)
    paint = finish(f"Joinery{style}", [(0.06, 0.18, 0.16), (0.23, 0.07, 0.035), (0.09, 0.14, 0.18)][style], 9)
    glass = c.material("Dark panes", (0.018, 0.048, 0.061), roughness=0.22)
    pale = c.material("Window trim", (0.66, 0.59, 0.44))
    pieces = []

    def box(name, dims, loc, mat, tilt=0):
        if damaged and name in {"Dormer", "Dormer cap", "Dormer light", "Porch", "Porch post", "Rail"}:
            return
        if damaged and name in {"Shutter", "Panes", "Sash", "Mullion", "Frame", "Door", "Weatherboard"}:
            mat = char if loc[0] < 0.6 else trim
        pieces.append(c.box(name, dims, loc, mat, bevel=0.004, rot=(tilt, 0, 0)))

    box("Plinth", (2.91, 1.43, 0.22), (0, 0.17, 0.11), stone)
    if damaged:
        char = finish("Scorched timber", (0.026, 0.018, 0.013), 14)
        wall = finish("Soot", (0.23, 0.18, 0.13), 5)
        # Leave only the end gables around a sunken, blackened loft.
        box("Loft", (2.79, 1.36, 0.06), (0, 0.17, eave - 0.08), char)
        for x in (-1.375, 1.375):
            pieces.append(
                c.profile_x("End", [(-0.52, eave - 0.1), (0.86, eave - 0.1), (0.17, ridge)], 0.09, wall, x=x)
            )
        for x in (-0.98, -0.47, 0.19, 0.68, 1.04):
            box("Rafter", (0.061, 0.88, 0.08), (x, -0.19, eave + 0.07), trim, rng.uniform(6, 25))
        for _ in range(95):
            x = rng.uniform(-1.64, 1.64)
            y = rng.uniform(-1.02, -0.63)
            pieces.append(
                c.box(
                    "Fragments",
                    (rng.uniform(0.05, 0.27), 0.12, 0.085),
                    (x, y, rng.uniform(0.02, 0.14)),
                    rng.choice([char, brick, stone, tiles[0]]),
                    bevel=0.009,
                    rot=(rng.uniform(-32, 32), 17, rng.uniform(0, 180)),
                )
            )
    pieces.append(
        c.profile_x(
            "Gable",
            [
                (-0.52, 0.19),
                (0.86, 0.19),
                (0.86, eave),
                (0.17, eave - 0.15 if damaged else ridge),
                (-0.52, eave),
            ],
            2.84,
            wall,
            bevel=0.008,
        )
    )
    for side in (-1, 1):
        for i in range(6):
            offset = (i + 0.5) * 0.135
            # Each course overlaps the next, with the exposed lip raised above the one below.
            width = 3.09 + side * 0.006 + (i % 2) * 0.024
            if damaged:
                for end in (-1, 1):
                    length = rng.uniform(0.17, 0.65) + (0.37 if side == 1 else 0)
                    box(
                        "Broken tiles",
                        (length, 0.159 / math.cos(math.radians(pitch)), 0.054),
                        (end * (width - length) / 2, 0.17 + side * offset, ridge - offset * rise + 0.025),
                        rng.choice([tiles[0], tiles[1], char]),
                        -side * (pitch - 5),
                    )
                continue
            for j in range(16):
                # Stagger the clay and slate joints between courses.
                left = max(0, j - 0.5 * (i % 2))
                right = min(15.5, j + 1 - 0.5 * (i % 2))
                x = width * ((left + right) / 31 - 0.5)
                box(
                    "Tile",
                    ((right - left) * width / 15.5, 0.159 / math.cos(math.radians(pitch)), 0.054),
                    (x, 0.17 + side * offset, ridge - offset * rise + rng.uniform(0.022, 0.028)),
                    rng.choice([tiles[0], tiles[1], tiles[1], tiles[1], tiles[2]]),
                    -side * (pitch - 5),
                )
        for j in range(19):
            if not damaged or 1 < j < 17:
                continue
            box(
                "Roof seam",
                (0.022, 0.81 / math.cos(math.radians(pitch)), 0.026),
                ((j - 9) * 0.164, 0.17 + side * 0.405, ridge - 0.405 * rise + 0.057),
                rng.choice(tiles),
                -side * pitch,
            )
        box(
            "Verge",
            (0.073, 0.83 / math.cos(math.radians(pitch)), 0.105),
            (1.54, 0.17 + side * 0.405, ridge - 0.405 * rise + 0.013),
            trim,
            -side * pitch,
        )
        if not damaged:
            box("Eaves", (3.14, 0.065, 0.107), (0, 0.17 + side * 0.81, ridge - 0.81 * rise), trim)
    pieces.append(
        c.cylinder(
            "Ridge cap",
            0.073,
            0.44 if damaged else 3.18,
            (1.35 if damaged else 0, 0.17, ridge + 0.059),
            tiles[2],
            axis="X",
            segments=10,
        )
    )
    chimney = (-0.91, 0.84, -0.62)[style]
    box("Stack", (0.24, 0.25, 0.72), (chimney, 0.33, ridge + 0.09), brick)
    box("Coping", (0.31, 0.31, 0.076), (chimney, 0.33, ridge + 0.46), stone)
    box("Flue", (0.16, 0.16, 0.025), (chimney, 0.33, ridge + 0.503), trim)
    for x in (-1.39, 1.39):
        box("Corner post", (0.09, 0.09, eave - 0.17), (x, -0.52, (eave + 0.17) / 2), trim)
    box("Tie beam", (0.09, 1.44, 0.09), (1.424, 0.17, eave - 0.05), trim)
    box("Loft vent", (0.045, 0.26, 0.25), (1.43, 0.17, eave + 0.109), glass)
    for y in (-0.15, 0.49):
        box("Gable window", (0.05, 0.36, 0.49), (1.426, y, 0.75), pale)
        box("Gable glass", (0.048, 0.29, 0.42), (1.45, y, 0.75), glass)
        box("Gable sash", (0.03, 0.028, 0.43), (1.478, y, 0.75), pale)
    for x in (-0.87, 0.87):
        box("Frame", (0.49, 0.055, 0.62), (x, -0.537, 0.78), pale)
        box("Panes", (0.415, 0.048, 0.54), (x, -0.566, 0.78), glass)
        box("Mullion", (0.032, 0.04, 0.55), (x, -0.595, 0.78), pale)
        box("Sash", (0.43, 0.037, 0.032), (x, -0.596, 0.82), pale)
        box("Sill", (0.58, 0.15, 0.068), (x, -0.575, 0.46), stone)
        for side in (-1, 1):
            box("Shutter", (0.175, 0.066, 0.565), (x + side * 0.338, -0.551, 0.78), paint)
    box("Door frame", (0.57, 0.076, 1.04), (0, -0.54, 0.64), trim)
    box("Door", (0.46, 0.056, 0.95), (0, -0.59, 0.62), paint)
    box("Step", (0.67, 0.39, 0.16), (0, -0.732, 0.08), stone)
    if style != 2:
        box("Floor joist", (2.91, 0.08, 0.09), (0, -0.55, 1.26), trim)
        box("Floor return", (0.08, 1.42, 0.09), (1.43, 0.17, 1.26), trim)
        for x in (-0.91, 0, 0.91):
            if damaged and x == 0:
                box("Burnt opening", (0.51, 0.06, 0.61), (0, -0.54, 1.75), char)
                continue
            box("Frame", (0.46, 0.06, 0.59), (x, -0.54, 1.75), pale)
            box("Panes", (0.39, 0.05, 0.51), (x, -0.57, 1.75), glass)
            box("Mullion", (0.032, 0.04, 0.51), (x, -0.6, 1.75), pale)
            box("Sash", (0.4, 0.04, 0.034), (x, -0.6, 1.81), pale)
            box("Sill", (0.53, 0.14, 0.05), (x, -0.57, 1.43), stone)
            for side in (-1, 1):
                box("Shutter", (0.14, 0.05, 0.55), (x + side * 0.32, -0.55, 1.75), paint)
        for y in (-0.15, 0.49):
            box("Frame", (0.05, 0.38, 0.56), (1.426, y, 1.75), pale)
            box("Panes", (0.05, 0.31, 0.49), (1.45, y, 1.75), glass)
            box("Mullion", (0.03, 0.03, 0.49), (1.48, y, 1.75), pale)
            box("Sill", (0.14, 0.43, 0.045), (1.45, y, 1.45), stone)
        if style == 1:
            for x in (-1.37, -0.45, 0.45, 1.37):
                box("Timber", (0.059, 0.064, 1.0), (x, -0.56, 1.8), oak)
            for y in (-0.49, 0.17, 0.83):
                box("Timber", (0.065, 0.065, 1.0), (1.43, y, 1.8), oak)
    if style != 2:
        box("Porch", (0.89, 0.45, 0.065), (0, -0.744, 1.17), tiles[0], 14)
        for x in (-0.37, 0.37):
            box("Porch post", (0.057, 0.057, 1.12), (x, -0.902, 0.56), oak)
    if style == 1:
        box("Dormer", (0.58, 0.42, 0.44), (0, -0.27, eave + 0.26), wall)
        box("Dormer light", (0.36, 0.05, 0.27), (0, -0.485, eave + 0.27), glass)
        box("Dormer cap", (0.71, 0.57, 0.066), (0, -0.28, eave + 0.49), tiles[1], 10)
    if style == 2:
        for i in range(8):
            box("Weatherboard", (2.83, 0.025, 0.033), (0, -0.524, 0.28 + i * 0.118), oak)
    # The little fenced garden and stacked timber sit inside the same two blocked cells.
    for x in (-1.74, -1.14, -0.53, 0.53, 1.14, 1.74):
        box("Fence post", (0.064, 0.068, 0.39), (x, -0.875, 0.195), oak)
    for side in (-1, 1):
        for z in (0.13, 0.29):
            box("Rail", (1.25, 0.042, 0.047), (side * 1.135, -0.86, z), oak)
        for j in range(3):
            pieces.append(
                c.cylinder(
                    "Firewood",
                    0.076,
                    0.77,
                    (side * 1.62, 0.27, 0.075 + j * 0.138),
                    oak,
                    axis="Y",
                    segments=10,
                )
            )
    return c.join(pieces, f"Farmhouse{style}")


def place(a, b, style, damaged=False):
    name = f"Farmhouse{style}"
    if name in bpy.data.meshes:
        house = bpy.data.objects.new(name, bpy.data.meshes[name])
        bpy.context.collection.objects.link(house)
    else:
        house = model(style, damaged)
    # The plinth is the active object when joining the components.
    house.scale = (1.12, 1.07, 1.0)
    house.location = (2 * a + 2, -2 * b - 1 + 0.17 * house.scale.y, 0.11)
