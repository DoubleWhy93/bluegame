"""Generate the campaign's mission maps (levels/level_0N.json).

Run:  python tools/make_levels.py [level_01 level_02 ...]     (default: all)

Each mission is laid out in code with a few terrain tools (strokes for rivers, valleys and rock walls, blobs
for plateaus and woods), its buildings, head starts and briefing. The script checks that footprints sit on
open ground and that the player's HQ can reach every building, then writes the JSON the game loads.

On screen north-west is the top of the map, south-east the bottom, north-east the right and south-west the
left, so a west-to-east fight runs from top left to bottom right. Missions use different ends of the map.

Terrain characters: '.' ground, '#' rock, '~' water, '=' bridge, '^' high ground, 'T' woods.
"""
import json
import math
import os
import random
import sys
from collections import deque

SIZES = {"hq": 3, "factory": 3, "lab": 3, "airfield": 3, "mine": 2, "radar": 2, "tech": 2, "power": 2}
OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "levels")
LEGEND = {".": "ground", "#": "rock", "~": "water", "=": "bridge", "^": "high ground", "T": "woods"}
OTHER = {"player": "enemy", "enemy": "player"}


class Level:
    def __init__(self, w, h, seed, fill="."):
        self.w, self.h = w, h
        self.g = [[fill for _ in range(w)] for _ in range(h)]
        self.buildings = []
        self.reserved = set()
        self.rng = random.Random(seed)
        self.extra = {}

    # --- terrain ---------------------------------------------------------
    def ok(self, x, y):
        return 0 <= x < self.w and 0 <= y < self.h

    def set(self, x, y, ch, mirror=False):
        if self.ok(x, y):
            self.g[y][x] = ch
        if mirror:
            mx, my = self.w - 1 - x, self.h - 1 - y
            if self.ok(mx, my):
                self.g[my][mx] = ch

    def get(self, x, y):
        return self.g[y][x] if self.ok(x, y) else "#"

    def stroke(self, points, width, ch, wobble=0.0, only_on=None, mirror=False):
        """Paint a band `width` cells wide along a line through `points`; rivers, valleys, rock walls, roads."""
        for (x0, y0), (x1, y1) in zip(points, points[1:]):
            n = int(max(abs(x1 - x0), abs(y1 - y0), 1))
            for i in range(n + 1):
                t = i / n
                x = x0 + (x1 - x0) * t
                y = y0 + (y1 - y0) * t
                r = width / 2 + wobble * math.sin(i * 0.17 + x0)
                sway = wobble * math.sin(i * 0.09 + y0)
                x, y = x + sway, y - sway
                for yy in range(int(y - r - 1), int(y + r + 2)):
                    for xx in range(int(x - r - 1), int(x + r + 2)):
                        if (xx - x) ** 2 + (yy - y) ** 2 <= r * r and (only_on is None or self.get(xx, yy) in only_on):
                            self.set(xx, yy, ch, mirror)

    def blob(self, cx, cy, rx, ry, ch, rough=0.2, mirror=False, only_on="."):
        """An irregular ellipse of terrain (plateau, woods, lake...)."""
        for y in range(int(cy - ry - 2), int(cy + ry + 3)):
            for x in range(int(cx - rx - 2), int(cx + rx + 3)):
                d = ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2
                if d <= 1.0 + self.rng.uniform(-rough, rough) and self.get(x, y) in only_on:
                    self.set(x, y, ch, mirror)

    def ridges(self, n, length=(5, 12), mirror=False):
        """Short rock outcrops over open ground, so nowhere is an empty plain."""
        for _ in range(n):
            x, y = self.rng.uniform(0, self.w), self.rng.uniform(0, self.h)
            angle = self.rng.uniform(0, math.pi)
            for _ in range(self.rng.randint(*length)):
                cx, cy = int(round(x)), int(round(y))
                if self.get(cx, cy) in ".T" and self.ok(cx, cy) and (cx, cy) not in self.reserved:
                    self.set(cx, cy, "#", mirror)
                x += math.cos(angle) + self.rng.uniform(-0.35, 0.35)
                y += math.sin(angle) + self.rng.uniform(-0.35, 0.35)

    # --- buildings -------------------------------------------------------
    def add(self, kind, team, x, y, mirror=False, **extra):
        """Put a building at the nearest open spot to (x, y). mirror adds the opposite side's copy."""
        s = SIZES[kind]
        spots = [(x, y, team)]
        if mirror:
            spots.append((self.w - x - s, self.h - y - s, OTHER.get(team, team)))
        for wx, wy, bt in spots:
            bx, by = self._free_spot(wx, wy, s)
            b = {"type": kind, "team": bt, "cell": [bx, by]}
            b.update(extra)
            self.buildings.append(b)
            for yy in range(by - 2, by + s + 2):
                for xx in range(bx - 2, bx + s + 2):
                    self.reserved.add((xx, yy))

    def pair(self, kind, team, x, y, **extra):
        """Put a building at (x, y) and at the opposite side of the map, both for the same team."""
        s = SIZES[kind]
        self.add(kind, team, x, y, **extra)
        self.add(kind, team, self.w - x - s, self.h - y - s, **extra)

    def turrets(self, team, spots):
        """Turrets as (kind, x, y), each moved to the nearest open cell."""
        for kind, x, y in spots:
            c = self._free_spot(x, y, 1)
            self.extra.setdefault("turrets", []).append({"team": team, "kind": kind, "cell": list(c)})
            self.reserved.add(c)

    def _fits(self, x, y, s):
        return all(self.ok(xx, yy) and self.g[yy][xx] in ".^T" and (xx, yy) not in self.reserved
                   for yy in range(y, y + s) for xx in range(x, x + s)) and all(
            self.get(xx, yy) in ".^T" for yy in range(y - 1, y + s + 1) for xx in range(x - 1, x + s + 1))

    def _free_spot(self, x, y, s):
        """The nearest cell to (x, y) where a footprint of s cells fits, clearing woods off it."""
        for r in range(0, 40):
            for dy in range(-r, r + 1):
                for dx in range(-r, r + 1):
                    if max(abs(dx), abs(dy)) == r and self._fits(x + dx, y + dy, s):
                        px, py = x + dx, y + dy
                        for yy in range(py, py + s):
                            for xx in range(px, px + s):
                                if self.g[yy][xx] == "T":
                                    self.g[yy][xx] = "."
                        return px, py
        raise AssertionError(("no room", x, y))

    # --- checks / output -------------------------------------------------
    def _foot(self, b, pad=0):
        s = SIZES[b["type"]]
        x0, y0 = b["cell"]
        return [(x, y) for y in range(y0 - pad, y0 + s + pad) for x in range(x0 - pad, x0 + s + pad)]

    def validate(self):
        solid = set()
        for b in self.buildings:
            for (x, y) in self._foot(b):
                assert self.ok(x, y) and self.g[y][x] in ".^", ("footprint blocked", b, x, y, self.get(x, y))
                solid.add((x, y))
        hq = next(b for b in self.buildings if b["type"] == "hq" and b["team"] == "player")
        start = next(c for c in self._foot(hq, 1) if c not in solid and self.get(*c) in ".=^T")
        seen = {start}
        q = deque([start])
        while q:
            x, y = q.popleft()
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                n = (x + dx, y + dy)
                if n not in seen and self.get(*n) in ".=^T" and n not in solid:
                    seen.add(n)
                    q.append(n)
        for b in self.buildings:
            assert any(c in seen for c in self._foot(b, 1)), ("unreachable from player HQ", b)
        for e in self.extra.get("events", []):
            assert tuple(e["cell"]) in seen, ("event cell unreachable", e)

    def write(self, name, meta):
        self.validate()
        level = dict(meta)
        level["legend"] = LEGEND
        level["map"] = ["".join(r) for r in self.g]
        level["buildings"] = self.buildings
        level.update(self.extra)
        with open(os.path.join(OUT_DIR, name + ".json"), "w", encoding="utf-8") as f:
            f.write(json.dumps(level, indent=1, ensure_ascii=False) + "\n")
        print(name, f"{self.w}x{self.h}", len(self.buildings), "buildings")


def tanks(kind, n, tier=1):
    return {"type": kind, "tier": tier, "n": n}


# =========================================================================================== missions

def level_01():
    """First Light: a fair fight north and south across a river. Teaches capturing, factories and tech."""
    L = Level(100, 130, 21)
    for x in range(L.w):
        y = 64.5 + 5 * math.sin((x - 49.5) * 0.11)
        for k in range(-2, 2):
            L.set(x, int(round(y + k)), "~")
    for x in (14, 15, 16, 49, 50, 83, 84, 85):
        for y in range(52, 78):
            if L.g[y][x] == "~":
                L.g[y][x] = "="
    L.blob(25, 96, 9, 5, "T", mirror=True)
    L.blob(76, 88, 6, 4, "T", mirror=True)
    L.add("hq", "player", 48, 116, mirror=True)
    L.add("factory", "player", 34, 106, mirror=True, tank="battle")
    L.add("mine", "player", 62, 108, mirror=True)
    L.add("tech", "neutral", 8, 118, mirror=True)
    L.add("mine", "neutral", 8, 100, mirror=True)
    L.add("mine", "neutral", 88, 112, mirror=True)
    L.add("mine", "neutral", 50, 84, mirror=True)
    L.add("radar", "neutral", 30, 78, mirror=True)
    L.add("tech", "neutral", 68, 78, mirror=True)
    L.add("factory", "neutral", 14, 84, mirror=True, tank="flame")
    L.add("factory", "neutral", 86, 90, mirror=True, tank="siege")
    L.add("factory", "neutral", 74, 118, mirror=True, tank="flak")
    L.add("power", "neutral", 49, 72)
    L.ridges(26, mirror=True)
    L.write("level_01", {
        "name": "First Light",
        "objective": "Capture the enemy HQ (red, across the river). Don't lose yours.",
        "briefing": [
            "Commander, the land along the Rust River is up for grabs. Neither side has dug in yet.",
            "Capture neutral buildings by wearing them down: whoever does the most damage takes them. Gold mines pay for turrets, tech centers pay for factory upgrades, and every factory builds one kind of tank.",
        ],
        "story": "Part 1 of 8. The Convoy has crossed the wastes for three years on salvaged tanks and stolen fuel, with the families and the rear guard a long way behind the fighting column. The Rust River is the first clean water in a thousand kilometres, and the Directorate's scouts got here the same morning we did.",
        "outro": "Their outpost is ours and the wells are safe. But the HQ's files show this was only a survey party, sent by a Director Vane. Vane's main force is already dug in on a plateau to the north-east, and it isn't here for the water alone.",
        "you_have": ["HQ with its UFO", "A Battle Tank factory", "A gold mine"],
        "enemy_has": ["The same, across the river"],
        "start_gold": {"player": 450, "enemy": 450},
        "rules": {"player": {"turrets": ["gun", "aa"], "aircraft": []}, "enemy": {"turrets": ["gun", "aa"], "aircraft": []}},
    })


def level_02():
    """High Ground: storm the fortified central plateau; the enemy counterattacks in waves."""
    L = Level(170, 170, 5)
    L.blob(85, 85, 40, 34, "^", rough=0.12)
    L.stroke([(50, 40), (34, 72)], 5, "#", wobble=1.0)
    L.stroke([(120, 130), (136, 98)], 5, "#", wobble=1.0)
    L.blob(30, 34, 16, 12, "T")
    L.blob(140, 136, 16, 12, "T")
    L.blob(78, 150, 12, 6, "T")
    L.blob(92, 20, 12, 6, "T")
    L.add("hq", "player", 14, 150)
    L.add("factory", "player", 30, 132, tank="battle", tier=2)
    L.add("mine", "player", 12, 128)
    L.add("power", "player", 36, 156)
    L.add("hq", "enemy", 152, 16)
    L.add("factory", "enemy", 130, 22, tank="battle", tier=2)
    L.add("factory", "enemy", 148, 40, tank="siege", tier=2)
    L.add("factory", "enemy", 110, 36, tank="flak")
    L.add("mine", "enemy", 156, 58)
    L.add("power", "enemy", 112, 14)
    # The plateau: the enemy got there first.
    L.add("radar", "enemy", 78, 84, id="plateau_radar")
    L.add("tech", "enemy", 94, 76, id="plateau_tech")
    L.add("mine", "enemy", 82, 100)
    L.add("airfield", "enemy", 104, 92, plane="bomber")
    L.turrets("enemy", [("cannon", 64, 90), ("gun", 68, 104), ("gun", 72, 72), ("aa", 84, 72), ("aa", 92, 96),
                        ("cannon", 62, 76), ("gun", 90, 108), ("gun", 106, 72), ("gun", 118, 56), ("cannon", 122, 62), ("aa", 114, 50)])
    # Neutral spoils on the two flanks.
    L.add("mine", "neutral", 26, 28)
    L.add("tech", "neutral", 46, 18)
    L.add("factory", "neutral", 14, 70, tank="flame")
    L.add("mine", "neutral", 58, 142)
    L.add("mine", "neutral", 142, 142)
    L.add("tech", "neutral", 126, 154)
    L.add("factory", "neutral", 152, 104, tank="flak")
    L.add("mine", "neutral", 44, 104)
    L.ridges(32)
    L.extra["units"] = [{"team": "player", "type": "siege", "tier": 2, "cell": [34, 142]},
                        {"team": "player", "type": "siege", "tier": 2, "cell": [38, 138]}]
    L.extra["air"] = {"player": {"bomber": 2, "gunship": 1}}
    L.extra["ai"] = {"income": 1.2, "doctrine": "waves", "wave": 7, "focus": ["plateau_radar", "plateau_tech"]}
    L.extra["goal"] = {"type": "capture", "ids": ["plateau_radar", "plateau_tech"]}
    L.write("level_02", {
        "name": "High Ground",
        "objective": "Capture the radar and the tech center on the plateau.",
        "briefing": [
            "The enemy reached the central plateau first and fortified it: a radar, a tech center and a bomber airfield, ringed with cannons. From up there their guns reach further and hit harder.",
            "Whoever holds the radar and tech center holds this front. You don't need their HQ: own both and this is over. Expect their tanks to gather and come at you in waves, not one at a time.",
            "Units on high ground get extra range and accuracy against anything below. Woods slow tanks down but make them harder to hit.",
        ],
        "story": "Part 2 of 8. Vane's army holds the plateau, and from up there its guns cover every road to the river. The Directorate has more ground and more factories than we do, but the Convoy still has its war chest. Spend it, break the plateau, and the wells stay ours.",
        "outro": "The plateau is ours. Among the wreckage we found shipping orders for a Super Lab, somewhere past the Black River. Whatever it's building, they want it badly enough to burn this whole front to protect it.",
        "you_have": ["2200 gold, enough for a real line of turrets", "2 bombers and 1 gunship in reserve",
                     "2 tier-2 siege tanks", "A tier-2 battle factory and a power plant"],
        "enemy_has": ["The fortified plateau: radar, tech center, mine and a bomber airfield",
                      "Three factories and a home base in the far corner", "Tanks that attack in waves", "+20% income"],
        "start_gold": {"player": 2200, "enemy": 500},
        "rules": {"player": {"turrets": ["gun", "aa", "cannon", "mortar"], "aircraft": ["fighter", "bomber", "gunship"]}},
    })


def level_03():
    """Black River: a diagonal river with three crossings; the job is to ground the enemy's air force."""
    L = Level(176, 144, 9)
    L.stroke([(-4, 140), (50, 104), (88, 72), (130, 38), (180, 4)], 11, "~", wobble=1.2)
    L.blob(88, 72, 13, 11, ".", rough=0.1, only_on="~")
    L.stroke([(32, 88), (56, 124)], 4, "=", only_on="~")
    L.stroke([(66, 54), (110, 90)], 4, "=", only_on="~")
    L.stroke([(120, 18), (146, 54)], 4, "=", only_on="~")
    L.blob(30, 60, 12, 9, "T")
    L.blob(146, 92, 12, 9, "T")
    L.blob(46, 26, 9, 7, "^")
    L.blob(130, 118, 9, 7, "^")
    L.add("hq", "player", 12, 12)
    L.add("factory", "player", 30, 12, tank="flak")
    L.add("airfield", "player", 14, 32, plane="gunship")
    L.add("mine", "player", 34, 34)
    L.add("mine", "player", 12, 52)
    L.add("factory", "player", 48, 12, tank="battle")
    L.add("hq", "enemy", 160, 128)
    L.add("factory", "enemy", 140, 128, tank="battle")
    L.add("airfield", "enemy", 130, 118, plane="bomber", id="north_field")
    L.add("airfield", "enemy", 112, 134, plane="gunship", id="south_field")
    L.add("airfield", "enemy", 158, 74, plane="fighter")
    L.add("mine", "enemy", 142, 106)
    L.turrets("enemy", [("aa", 124, 112), ("aa", 136, 112), ("gun", 122, 124), ("aa", 108, 128), ("gun", 106, 138), ("missile", 118, 126)])
    L.add("power", "neutral", 85, 69)
    L.add("tech", "neutral", 91, 75)
    L.add("mine", "neutral", 70, 18)
    L.add("mine", "neutral", 106, 124)
    L.add("mine", "neutral", 14, 90)
    L.add("mine", "neutral", 164, 40)
    L.add("factory", "neutral", 72, 34, tank="siege")
    L.add("factory", "neutral", 100, 108, tank="battle")
    L.add("radar", "neutral", 40, 76)
    L.add("radar", "neutral", 136, 66)
    L.add("tech", "neutral", 96, 14)
    L.ridges(26)
    L.extra["air"] = {"player": {"gunship": 3, "fighter": 1}, "enemy": {"bomber": 2}}
    L.extra["ai"] = {"income": 1.1, "doctrine": "raid"}
    L.extra["goal"] = {"type": "capture", "ids": ["north_field", "south_field"]}
    L.write("level_03", {
        "name": "Black River",
        "objective": "Capture the two airfields across the river. They're what keeps the enemy flying.",
        "briefing": [
            "The Black River is too deep and too poisoned to ford. Three bridges cross it, and the middle one runs through an island with a power plant and a tech center.",
            "We don't need their HQ today. Two airfields south of the river are feeding this war: take both and their air force is finished. They're covered by AA, so bombers alone won't do it.",
            "Their raiders will go for your mines rather than your army. Gunships circle a point and strafe it, and they can be shot down. Bombers carpet-bomb a line.",
        ],
        "story": "Part 3 of 8. The Black River runs thick with chemical waste, and something in the fumes scrambles UFO guidance. Neither side can fly them here. This one will be settled by pilots.",
        "outro": "The river is crossed and their airfields fly our colours. Our pilots brought back photographs of a walled compound and the first machine to walk out of it. The crews are calling it a Juggernaut.",
        "you_have": ["3 gunships and a fighter strike in reserve", "Flak and battle tank factories, two mines and a gunship airfield", "900 gold"],
        "enemy_has": ["Three airfields, the two targets ringed with AA", "2 bombers ready to fly", "Raiders hunting your mines", "+10% income"],
        "start_gold": {"player": 900, "enemy": 600},
        "rules": {"player": {"ufo": False, "turrets": ["gun", "aa", "missile"], "aircraft": ["fighter", "bomber", "gunship"]},
                  "enemy": {"ufo": False, "turrets": ["gun", "aa", "missile"], "aircraft": ["fighter", "bomber", "gunship"]}},
    })


def level_04():
    """Iron Lab: a walled compound in the middle of the map; break in or fly in and take the Super Lab."""
    L = Level(170, 170, 13)
    # The compound's rock wall, with gates south and east on your side and a north-west one for the enemy.
    x0, y0, x1, y1 = 60, 60, 110, 110
    L.stroke([(x0, y0), (x1, y0), (x1, y1), (x0, y1), (x0, y0)], 4, "#")
    for gate in ([(84, y1 - 4), (84, y1 + 4)], [(x1 - 4, 84), (x1 + 4, 84)], [(x0 - 4, 76), (x0 + 4, 76)]):
        L.stroke(gate, 7, ".")
    L.blob(136, 60, 14, 10, "T")
    L.blob(60, 136, 14, 10, "T")
    L.blob(124, 124, 8, 8, "^")
    L.add("lab", "enemy", 84, 84, id="lab")
    L.add("hq", "enemy", 14, 14)
    L.add("factory", "enemy", 34, 18, tank="battle", tier=2)
    L.add("factory", "enemy", 16, 36, tank="flame", tier=2)
    L.add("factory", "enemy", 72, 74, tank="siege", tier=2)
    L.add("airfield", "enemy", 96, 72, plane="bomber")
    L.add("mine", "enemy", 36, 38)
    L.add("tech", "enemy", 66, 94)
    L.add("hq", "player", 152, 152)
    L.add("factory", "player", 134, 150, tank="siege", tier=2)
    L.add("factory", "player", 150, 132, tank="battle")
    L.add("power", "player", 130, 134)
    L.add("mine", "player", 154, 112)
    L.turrets("enemy", [("cannon", 80, 104), ("cannon", 90, 104), ("gun", 78, 98), ("cannon", 104, 80), ("cannon", 104, 90),
                        ("gun", 98, 92), ("aa", 92, 92), ("aa", 76, 88), ("gun", 94, 118), ("gun", 118, 94), ("aa", 76, 118)])
    L.add("mine", "neutral", 112, 150)
    L.add("mine", "neutral", 150, 92)
    L.add("mine", "neutral", 30, 112)
    L.add("mine", "neutral", 112, 30)
    L.add("tech", "neutral", 122, 124)
    L.add("radar", "neutral", 136, 40)
    L.add("airfield", "neutral", 44, 150, plane="bomber")
    L.add("factory", "neutral", 152, 36, tank="flak")
    L.ridges(30)
    L.extra["start_tech"] = {"player": 60, "enemy": 150}
    L.extra["air"] = {"player": {"bomber": 2}}
    L.extra["ai"] = {"doctrine": "waves", "wave": 6}
    L.extra["goal"] = {"type": "capture", "ids": ["lab"]}
    L.write("level_04", {
        "name": "Iron Lab",
        "objective": "Capture the Super Lab inside the walled compound in the middle of the map.",
        "briefing": [
            "Behind those walls the enemy has a Super Lab turning out Juggernauts: walking gun platforms with twin cannons and anti-air missiles. Every few minutes another one walks out of the gate.",
            "You don't need their HQ. Take the lab and the machines stop coming. The walls face you with two gates, south and east, both covered by cannons.",
            "The way round the guns is the air. A neutral airfield sits on the far western flank: take it, set it to Dropships, and land tanks inside the walls.",
        ],
        "story": "Part 4 of 8. Every Juggernaut out of that compound costs us a company of tanks. We can't match them, so we'll take the machine that makes them. Vane has staked the whole eastern command on this lab.",
        "outro": "The lab is ours, and in its vaults we found more than Juggernaut plans: a working coil gun, a tank that throws lightning. Vane has stopped pretending this is a border war. Every Directorate army in the east has turned around and is marching on us, and the rear guard is hours away.",
        "you_have": ["A tier-2 siege tank factory", "A power plant (faster production)", "2 bombers", "60 tech", "1400 gold",
                     "Take the neutral airfield and set it to Dropships to land tanks inside the walls"],
        "enemy_has": ["A Super Lab building Juggernauts", "Three tier-2 factories and a bomber airfield", "Cannons on both gates",
                      "Tanks that attack in waves", "150 tech"],
        "start_gold": {"player": 1400, "enemy": 600},
        "rules": {"player": {"turrets": ["gun", "aa", "cannon", "mortar"], "aircraft": ["fighter", "bomber", "dropship"]},
                  "enemy": {"lab": ["elite"]}},
    })


def level_05():
    """Last Stand: your base is in the middle of the map and the enemy comes from every side."""
    L = Level(150, 150, 17)
    c = 74
    L.blob(c, c, 31, 31, "^", rough=0.06)
    ring = [(c + 30 * math.cos(a * math.pi / 18), c + 30 * math.sin(a * math.pi / 18)) for a in range(37)]
    L.stroke(ring, 4, "#", wobble=0.6)
    for a, b in (((c, c - 40), (c, c - 22)), ((c + 40, c), (c + 22, c)), ((c, c + 40), (c, c + 22)), ((c - 40, c), (c - 22, c))):
        L.stroke([a, b], 8, ".", only_on="#^")
    for x, y in ((38, 38), (110, 110), (110, 38), (38, 110)):
        L.blob(x, y, 8, 7, "T")
    L.add("hq", "player", c - 1, c - 1, id="home")
    L.add("factory", "player", 62, 62, tank="battle", tier=2)
    L.add("factory", "player", 84, 84, tank="flak")
    L.add("power", "player", 86, 62)
    L.add("mine", "player", 62, 86)
    L.add("mine", "player", 90, 74)
    L.add("tech", "player", 58, 74)
    L.add("factory", "player", 74, 86, tank="arc")
    L.turrets("player", [("gun", c - 3, 56), ("gun", 92, c - 3), ("cannon", c - 3, 92), ("gun", 56, c - 3), ("aa", 68, 68), ("aa", 80, 80)])
    L.add("hq", "enemy", 12, 12)
    L.add("hq", "enemy", 134, 134)
    L.add("factory", "enemy", 30, 14, tank="battle", tier=2)
    L.add("factory", "enemy", 14, 30, tank="flame")
    L.add("factory", "enemy", 118, 134, tank="battle")
    L.add("factory", "enemy", 134, 118, tank="siege", tier=2)
    L.add("lab", "enemy", 134, 14)
    L.add("airfield", "enemy", 116, 18, plane="bomber")
    L.add("airfield", "enemy", 14, 118, plane="gunship")
    L.add("mine", "enemy", 34, 34)
    L.add("mine", "enemy", 114, 114)
    L.add("mine", "enemy", 30, 130)
    L.add("mine", "neutral", 74, 22)
    L.add("mine", "neutral", 126, 74)
    L.add("tech", "neutral", 22, 74)
    L.add("radar", "neutral", 74, 126)
    L.ridges(30)
    L.extra["air"] = {"player": {"fighter": 2, "bomber": 2}}
    L.extra["ai"] = {"income": 1.2, "doctrine": "waves", "wave": 10, "focus": ["home"]}
    L.extra["goal"] = {"type": "survive", "seconds": 720}
    L.extra["events"] = [
        {"at": 180, "repeat": 180, "until": 600, "grow": 1, "team": "enemy", "cell": [140, 8], "units": [tanks("battle", 4, 2)],
         "say": "Enemy column from the north-east"},
        {"at": 270, "repeat": 180, "until": 600, "grow": 1, "team": "enemy", "cell": [8, 140], "units": [tanks("flame", 3, 2), tanks("siege", 1, 2)],
         "say": "Enemy column from the south-west"},
        {"at": 360, "team": "player", "cell": [74, 40], "units": [tanks("battle", 4, 2), tanks("flak", 2)],
         "say": "Scouts from the relief column have broken through to the north"},
    ]
    L.write("level_05", {
        "name": "Last Stand",
        "objective": "You're surrounded. Hold your canyon for 12 minutes.",
        "briefing": [
            "We're cut off, and we're in the worst place possible: the middle. Two enemy HQs hold the top and bottom of the map, with a second Super Lab and two airfields between them. The rear guard's relief column is twelve minutes out.",
            "The canyon has four passes, one on each side. Their tanks gather into assault waves aimed straight at your HQ, and fresh columns march in from the other two corners on a timer. They get bigger.",
            "Our side is high ground: turrets and tanks up here outrange anything coming up the slopes. Two fighter strikes and two bombers are standing by. Save the bombers for the big pushes.",
            "The engineers have the coil gun from the Iron Lab running. Arc Tanks can't reach far, but their lightning ignores armour and jumps through a tight assault wave.",
        ],
        "story": "Part 5 of 8. Vane's jammers have taken our UFOs out of the sky, and they outnumber us in everything except money: the Convoy's last treasury is here, and every coin of it can become a turret. Hold the canyon until the relief column arrives.",
        "outro": "Twelve minutes. The relief column came through the passes with the sun behind it, and Vane's army broke. For the first time in this war, the Convoy has two commands in the field.",
        "you_have": ["A fortified high-ground canyon in the centre with 6 turrets", "Battle (tier 2), flak and arc factories, a power plant",
                     "2 fighters and 2 bombers", "3500 gold: spend it on turrets"],
        "enemy_has": ["2 HQs (two UFOs)", "4 factories up to tier 2", "A Super Lab and two airfields", "Columns that keep arriving, and grow",
                      "+20% income"],
        "start_gold": {"player": 3500, "enemy": 900},
        "rules": {"player": {"ufo": False, "aircraft": ["fighter", "bomber"]}},
    })


def level_06():
    """Crossfire: four bases in four corners, split by two rivers; each of yours sits between two of theirs."""
    L = Level(200, 200, 31)
    L.stroke([(100, -4), (100, 204)], 7, "~", wobble=1.5)
    L.stroke([(-4, 100), (204, 100)], 7, "~", wobble=1.5)
    L.blob(100, 100, 13, 13, ".", rough=0.1, only_on="~")
    for a, b in (((46, 90), (46, 110)), ((154, 90), (154, 110)), ((90, 46), (110, 46)), ((90, 154), (110, 154)),
                 ((80, 100), (92, 100)), ((108, 100), (120, 100)), ((100, 80), (100, 92)), ((100, 108), (100, 120))):
        L.stroke([a, b], 4, "=", only_on="~")
    for x, y in ((62, 62), (138, 138), (62, 138), (138, 62)):
        L.blob(x, y, 10, 10, "^")
    L.blob(36, 72, 10, 8, "T", mirror=True)
    L.blob(72, 36, 8, 10, "T", mirror=True)
    # You: top and bottom of the screen. Enemy: left and right.
    L.pair("hq", "player", 14, 14)
    L.pair("factory", "player", 34, 16, tank="battle")
    L.add("factory", "player", 16, 34, tank="flak")
    L.add("factory", "player", 181, 163, tank="arc")
    L.pair("mine", "player", 36, 36)
    L.pair("hq", "enemy", 14, 182)
    L.pair("factory", "enemy", 34, 182, tank="battle")
    L.pair("factory", "enemy", 14, 164, tank="flame")
    L.pair("mine", "enemy", 36, 164)
    L.add("power", "player", 14, 56)
    L.add("airfield", "enemy", 46, 150, plane="gunship")
    L.add("airfield", "enemy", 150, 46, plane="bomber")
    L.add("lab", "neutral", 98, 98)
    L.add("tech", "neutral", 62, 62, mirror=True)
    L.add("tech", "neutral", 62, 138, mirror=True)
    L.add("mine", "neutral", 70, 20, mirror=True)
    L.add("mine", "neutral", 20, 70, mirror=True)
    L.add("mine", "neutral", 130, 20, mirror=True)
    L.add("radar", "neutral", 84, 84, mirror=True)
    L.add("factory", "neutral", 116, 84, mirror=True, tank="siege")
    L.turrets("enemy", [("gun", 38, 170), ("cannon", 30, 164), ("aa", 28, 176), ("gun", 170, 38), ("cannon", 164, 30), ("aa", 176, 28)])
    L.ridges(44, mirror=True)
    L.extra["air"] = {"player": {"fighter": 2}}
    L.extra["ai"] = {"income": 1.15, "doctrine": "expand"}
    L.write("level_06", {
        "name": "Crossfire",
        "objective": "Capture both enemy HQs, left and right. You lose only if both of your HQs fall.",
        "briefing": [
            "Two rivers split this country into four. We hold the top and bottom corners. Vane holds the left and right, so each of our bases has an enemy on both sides, and so does each of theirs.",
            "A single army can't be in two places. Use rally points to send each factory's tanks to its own front, and turrets to hold the side you're not attacking.",
            "All four bases can reach the island where the rivers meet, and there's an abandoned Super Lab on it. Whoever gets there first gets Juggernauts.",
        ],
        "story": "Part 6 of 8. With the relief column in the field we finally have two headquarters, and Vane has split the army to match. Hit both at once and neither of them can help the other. Lose one base and the other fights on.",
        "outro": "Both enemy commands are gone. Vane's retreat toward the Citadel has burned every mine, road and well it could reach, and it dragged our wrecked Arc Tanks along with it. Vane's engineers will be taking them apart.",
        "you_have": ["Two HQs (two UFOs) at the top and bottom of the map", "A battle factory at each, plus flak at the top and arc at the bottom", "A power plant",
                     "2 fighter strikes", "Airfields you capture can now build Dropships and Drone Swarms"],
        "enemy_has": ["Two HQs (two UFOs) at the left and right of the map", "Battle and flame factories at each, with turrets",
                      "Bomber and gunship airfields", "+15% income"],
        "start_gold": {"player": 550, "enemy": 450},
    })


def level_07():
    """Scorched Earth: a dead lake in the middle, every mine around its shore, and no income at home."""
    L = Level(170, 170, 41)
    L.blob(84, 84, 26, 26, "~", rough=0.08)
    for _ in range(5):
        L.blob(L.rng.randrange(44, 124), L.rng.randrange(44, 124), 5, 4, "T", mirror=True)
    # You start at the right of the screen, the enemy at the left.
    L.add("hq", "player", 152, 14, mirror=True)
    L.add("factory", "player", 132, 14, mirror=True, tank="battle")
    L.add("factory", "player", 152, 34, mirror=True, tank="siege")
    L.add("tech", "player", 130, 34, mirror=True)
    L.add("mine", "neutral", 118, 50, mirror=True)
    L.add("mine", "neutral", 84, 42, mirror=True)
    L.add("mine", "neutral", 124, 84, mirror=True)
    L.add("mine", "neutral", 42, 42, mirror=True)
    L.add("mine", "neutral", 40, 86, mirror=True)
    L.add("mine", "neutral", 84, 14, mirror=True)
    L.add("radar", "neutral", 60, 22, mirror=True)
    L.add("tech", "neutral", 14, 14, mirror=True)
    L.add("power", "neutral", 148, 84, mirror=True)
    L.ridges(30, mirror=True)
    L.extra["ai"] = {"doctrine": "raid"}
    L.write("level_07", {
        "name": "Scorched Earth",
        "objective": "Capture the enemy HQ. There are no mines at home; the gold is all around the lake.",
        "briefing": [
            "The war has stripped the land around both bases. Twelve gold mines still work, all of them around the dead lake in the middle of the map, and there's no way across it.",
            "This is a race for the gold. The enemy's tanks are heading for the mines now, and whichever side loses them runs out of money first.",
            "You start rich and so does the enemy. Turrets can only be built next to your own buildings, so each mine you take is also a foothold.",
        ],
        "story": "Part 7 of 8. Vane's retreat has left nothing behind. No fuel for aircraft, no parts for UFOs, no mines at home for either side. Only the old workings around the dead lake ran too deep to burn. Two armies are out here with what they carried, and whoever reaches the open gold first gets to keep fighting.",
        "outro": "Their rearguard is finished, and the road ahead is clear as far as the Gauntlet: one winding valley, four lines of guns, and the Citadel at the far end. Vane is waiting there with everything left.",
        "you_have": ["2000 gold, no income", "Battle and siege factories and a tech center"],
        "enemy_has": ["The same, across the lake", "Tanks that go straight for the mines"],
        "start_gold": {"player": 2000, "enemy": 2000},
        "rules": {"player": {"ufo": False, "aircraft": [], "turrets": ["gun", "cannon"]},
                  "enemy": {"ufo": False, "aircraft": [], "turrets": ["gun", "cannon"]}},
    })


def level_08():
    """The Gauntlet: one valley switching back three times through the mountains, up the screen to the Citadel."""
    L = Level(160, 190, 51, fill="#")
    # The road runs from the bottom of the screen (south-east) to the top (north-west).
    L.stroke([(144, 166), (40, 166), (24, 150), (24, 118), (40, 100), (118, 100), (136, 84), (136, 54), (118, 34), (22, 34)], 30, ".", wobble=2.0)
    for pass_x, pass_y, along_x in ((24, 134, False), (72, 100, True), (136, 70, False)):
        # Each pass is a ridge of high ground across the road with the way through its middle.
        if along_x:
            L.stroke([(pass_x, pass_y - 18), (pass_x, pass_y + 18)], 6, "^", only_on=".")
        else:
            L.stroke([(pass_x - 18, pass_y), (pass_x + 18, pass_y)], 6, "^", only_on=".")
    L.blob(92, 170, 12, 7, "T")
    L.blob(90, 94, 10, 7, "T")
    L.blob(70, 30, 12, 7, "T")
    L.add("hq", "player", 144, 164)
    L.add("factory", "player", 128, 156, tank="battle", tier=2)
    L.add("factory", "player", 128, 174, tank="siege", tier=2)
    L.add("mine", "player", 112, 176)
    L.add("tech", "player", 112, 156)
    L.add("airfield", "player", 96, 158, plane="bomber")
    L.add("factory", "player", 96, 176, tank="arc")
    L.add("mine", "neutral", 44, 176)
    L.add("tech", "neutral", 62, 156)
    L.add("lab", "neutral", 26, 112)
    L.add("mine", "neutral", 52, 110)
    L.add("factory", "neutral", 52, 90, tank="flame")
    L.add("airfield", "neutral", 92, 104, plane="gunship")
    L.add("hq", "enemy", 128, 96, id="forward")
    L.add("factory", "enemy", 112, 90, tank="battle", tier=2)
    L.add("factory", "enemy", 112, 104, tank="arc")
    L.add("mine", "enemy", 148, 92)
    L.add("power", "neutral", 120, 56)
    L.add("mine", "neutral", 148, 44)
    L.add("tech", "neutral", 112, 44)
    L.add("hq", "enemy", 14, 32)
    L.add("factory", "enemy", 32, 24, tank="battle", tier=2)
    L.add("factory", "enemy", 32, 42, tank="flame", tier=2)
    L.add("mine", "enemy", 48, 24)
    L.add("radar", "enemy", 48, 42)
    L.turrets("enemy", [
        ("gun", 14, 130), ("gun", 34, 130), ("aa", 24, 128), ("gun", 24, 126),
        ("cannon", 68, 90), ("cannon", 68, 110), ("aa", 66, 100), ("gun", 66, 95), ("gun", 66, 105),
        ("cannon", 126, 64), ("cannon", 146, 64), ("aa", 136, 62), ("aa", 130, 62), ("gun", 142, 62), ("gun", 136, 58),
        ("cannon", 62, 26), ("cannon", 62, 42), ("aa", 60, 34), ("gun", 60, 30), ("gun", 60, 38),
    ])
    L.ridges(16)
    L.extra["air"] = {"player": {"bomber": 1}}
    L.extra["start_tech"] = {"player": 100}
    L.extra["ai"] = {"doctrine": "waves", "wave": 8}
    L.extra["events"] = [
        {"on_capture": "forward", "team": "enemy", "cell": [118, 34], "units": [tanks("battle", 6, 2), tanks("flame", 3, 2), tanks("siege", 2, 2)],
         "say": "Vane has thrown the Citadel guard at you"},
    ]
    L.write("level_08", {
        "name": "The Gauntlet",
        "objective": "Fight up the valley and capture both enemy HQs: the forward command and the Citadel.",
        "briefing": [
            "One road leads to the Citadel: a valley that doubles back on itself between the mountains, from the bottom of the map to the top. There's no way over the rock on foot, and the enemy has blocked each turn with turrets on high ground.",
            "Past the first line stands an abandoned Super Lab. Take it and Juggernauts will fight for you. Past the second is their forward command: take that and expect the Citadel guard to come down the road at you.",
            "Siege tanks outrange turrets, so bring them up behind the battle tanks. Your bomber airfield keeps the bombers coming.",
        ],
        "story": "Part 8 of 8. Everything we've captured, everything we've learned and everyone who's left is on this road. Take the forward command, break the lines, and finish it at the Citadel. There's no one left behind us to call on.",
        "outro": "The Citadel has fallen and Vane's flag is down. The families are on their way to the Rust River, and its wells belong to whoever comes to drink from them. For the first time in three years, the Convoy can stop.",
        "you_have": ["Tier-2 battle and siege factories, and an arc factory", "A bomber airfield and one bomber ready", "100 tech"],
        "enemy_has": ["Four turret lines on high ground", "Tier-2 battle and flame factories, a radar", "Its own copy of our Arc Tank", "A forward HQ halfway up the valley, with its own UFO",
                      "A reserve that attacks when the forward HQ falls"],
        "start_gold": {"player": 900, "enemy": 700},
    })


ALL = {"level_01": level_01, "level_02": level_02, "level_03": level_03, "level_04": level_04, "level_05": level_05,
       "level_06": level_06, "level_07": level_07, "level_08": level_08}

if __name__ == "__main__":
    for name in (sys.argv[1:] or list(ALL)):
        ALL[name]()
