"""Generate a point-symmetric mission map (both sides get mirror-image terrain and buildings).

Run:  python tools/make_level.py levels/level_01.json

The player's half is laid out by hand below (buildings) plus seeded rock ridges; the enemy half is the
point mirror: cell (x, y) <-> (W-1-x, H-1-y). The script checks that footprints sit on open ground and that
every building can be reached by ground units from both HQs, then writes the level JSON.
"""
import json
import math
import random
import sys
from collections import deque

W, H = 60, 36
SIZES = {"hq": 3, "factory": 3, "mine": 2, "radar": 2, "tech": 2}
random.seed(21)

grid = [["." for _ in range(W)] for _ in range(H)]


def mirror_cell(x, y):
    return W - 1 - x, H - 1 - y


def mirror_building(x, y, s):
    return W - x - s, H - y - s


def put(x, y, ch):
    if 0 <= x < W and 0 <= y < H:
        grid[y][x] = ch
        mx, my = mirror_cell(x, y)
        grid[my][mx] = ch


# River: a two-cell-wide channel winding down the middle. The offset is odd around the centre row, so the
# river is its own point mirror.
# Laid out for the north half and mirrored, so rounding can't break the symmetry.
for y in range(H // 2):
    off = 2.4 * math.sin((y - (H - 1) / 2) * 0.22)
    c = (W - 1) / 2 + off
    for x in (int(math.floor(c - 0.5)), int(math.floor(c + 0.5))):
        put(x, y, "~")
# Bridges: north, centre and (by symmetry) south.
for y in (6, 7, 17):
    for x in range(W):
        if grid[y][x] == "~":
            put(x, y, "=")

# Player-side buildings (west); the enemy gets the mirror image with its own team / neutral kept.
WEST = [
    ("hq", "player", 3, 16, None),
    ("factory", "player", 9, 9, "battle"),
    ("mine", "player", 9, 23, None),
    ("tech", "neutral", 3, 3, None),
    ("mine", "neutral", 17, 3, None),
    ("mine", "neutral", 15, 29, None),
    ("radar", "neutral", 22, 13, None),
    ("tech", "neutral", 23, 25, None),
    ("factory", "neutral", 15, 15, "flame"),
    ("factory", "neutral", 21, 4, "siege"),
    ("factory", "neutral", 3, 27, "flak"),
]
buildings = []
for kind, team, x, y, tank in WEST:
    s = SIZES[kind]
    mx, my = mirror_building(x, y, s)
    for bx, by, bt in ((x, y, team), (mx, my, {"player": "enemy"}.get(team, team))):
        b = {"type": kind, "team": bt, "cell": [bx, by]}
        if tank:
            b["tank"] = tank
        buildings.append(b)


def footprint(b, pad=0):
    s = SIZES[b["type"]]
    x0, y0 = b["cell"]
    return [(x, y) for y in range(y0 - pad, y0 + s + pad) for x in range(x0 - pad, x0 + s + pad)]


reserved = set()
for b in buildings:
    for c in footprint(b, pad=2):
        reserved.add(c)
for y in (5, 6, 7, 8, 16, 17, 18, 19):
    for x in range(W):
        reserved.add((x, y))

# Rock ridges on the west half (mirrored): short wandering lines that make lanes, plus scattered outcrops.
for _ in range(9):
    x, y = random.randrange(2, 27), random.randrange(1, H - 1)
    ang = random.uniform(0, math.pi)
    for _ in range(random.randint(3, 7)):
        cx, cy = int(round(x)), int(round(y))
        if (cx, cy) not in reserved and grid[cy % H][cx % W] == "." and 0 < cx < 27:
            put(cx, cy, "#")
        x += math.cos(ang) + random.uniform(-0.4, 0.4)
        y += math.sin(ang) + random.uniform(-0.4, 0.4)
        if not (0 <= y < H):
            break
for _ in range(14):
    x, y = random.randrange(1, 27), random.randrange(0, H)
    if (x, y) not in reserved:
        put(x, y, "#")
# Map corners are rough ground.
for (x, y) in [(0, 0), (1, 0), (0, 1), (0, H - 1), (1, H - 1), (0, H - 2)]:
    put(x, y, "#")

for b in buildings:
    for (x, y) in footprint(b):
        assert grid[y][x] == ".", (b, x, y, grid[y][x])


def walkable(x, y, blocked):
    return 0 <= x < W and 0 <= y < H and grid[y][x] in ".=" and (x, y) not in blocked


solid = set()
for b in buildings:
    solid.update(footprint(b))


def reach(start):
    seen = {start}
    q = deque([start])
    while q:
        x, y = q.popleft()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            n = (x + dx, y + dy)
            if n not in seen and walkable(*n, solid):
                seen.add(n)
                q.append(n)
    return seen


def door(b):
    s = SIZES[b["type"]]
    x0, y0 = b["cell"]
    return [(x, y) for (x, y) in footprint(b, pad=1) if not (x0 <= x < x0 + s and y0 <= y < y0 + s)]


hqs = [b for b in buildings if b["type"] == "hq"]
for hq in hqs:
    area = reach(next(c for c in door(hq) if walkable(*c, solid)))
    for b in buildings:
        assert any(c in area for c in door(b)), ("unreachable", b, "from", hq["team"])

level = {
    "name": "Operation First Light",
    "objective": "Capture the enemy HQ (red, east). Don't lose yours.",
    "start_gold": {"player": 450, "enemy": 450},
    "legend": {".": "ground", "#": "rock", "~": "water", "=": "bridge"},
    "map": ["".join(r) for r in grid],
    "buildings": buildings,
}
out = sys.argv[1] if len(sys.argv) > 1 else "levels/level_01.json"
with open(out, "w", encoding="utf-8") as f:
    f.write(json.dumps(level, indent=1, ensure_ascii=False) + "\n")
print("\n".join(level["map"]))
print(len(buildings), "buildings ->", out)
