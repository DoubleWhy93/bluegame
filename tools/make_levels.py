"""Generate the campaign's mission maps (levels/level_0N.json).

Run:  python tools/make_levels.py [level_01 level_02 ...]     (default: all)

Each mission is laid out in code with a few terrain tools (rivers, plateaus of high ground, woods, rock
ridges and walls), its buildings, head starts and briefing. The script checks that footprints sit on open
ground and that the player's HQ can reach every building, then writes the JSON the game loads.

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


class Level:
    def __init__(self, w, h, seed):
        self.w, self.h = w, h
        self.g = [["." for _ in range(w)] for _ in range(h)]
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

    def river(self, cx, amp, width, freq=0.2, phase=0.0, rows=None, mirror=False):
        """Vertical river around column cx, wobbling by amp cells."""
        for y in (rows if rows is not None else range(self.h)):
            c = cx + amp * math.sin(y * freq + phase)
            for k in range(width):
                self.set(int(round(c - width / 2 + k)), y, "~", mirror)

    def bridge_rows(self, rows, mirror=False):
        for y in rows:
            for x in range(self.w):
                if self.g[y][x] == "~":
                    self.set(x, y, "=", mirror)

    def blob(self, cx, cy, rx, ry, ch, rough=0.25, mirror=False, only_on="."):
        """An irregular ellipse of terrain (plateau, woods, lake...)."""
        for y in range(int(cy - ry - 2), int(cy + ry + 3)):
            for x in range(int(cx - rx - 2), int(cx + rx + 3)):
                d = ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2
                if d <= 1.0 + self.rng.uniform(-rough, rough) and self.get(x, y) in only_on:
                    self.set(x, y, ch, mirror)

    def ridge(self, x, y, angle, length, mirror=False):
        for _ in range(length):
            cx, cy = int(round(x)), int(round(y))
            if self.ok(cx, cy) and (cx, cy) not in self.reserved and self.g[cy][cx] in ".T":
                self.set(cx, cy, "#", mirror)
            x += math.cos(angle) + self.rng.uniform(-0.35, 0.35)
            y += math.sin(angle) + self.rng.uniform(-0.35, 0.35)

    def wall(self, x0, y0, x1, y1, gaps=(), ch="#"):
        """Rectangular wall of rock with openings at the given cells."""
        for x in range(x0, x1 + 1):
            for y in (y0, y1):
                if (x, y) not in gaps:
                    self.set(x, y, ch)
        for y in range(y0, y1 + 1):
            for x in (x0, x1):
                if (x, y) not in gaps:
                    self.set(x, y, ch)

    def scatter(self, ch, n, x_range, y_range, mirror=False):
        for _ in range(n):
            x, y = self.rng.randrange(*x_range), self.rng.randrange(*y_range)
            if (x, y) not in self.reserved and self.g[y][x] == ".":
                self.set(x, y, ch, mirror)

    # --- buildings -------------------------------------------------------
    def add(self, kind, team, x, y, mirror=False, **extra):
        s = SIZES[kind]
        spots = [(x, y, team)]
        if mirror:
            spots.append((self.w - x - s, self.h - y - s, {"player": "enemy", "enemy": "player"}.get(team, team)))
        for bx, by, bt in spots:
            b = {"type": kind, "team": bt, "cell": [bx, by]}
            b.update(extra)
            self.buildings.append(b)
            for yy in range(by - 2, by + s + 2):
                for xx in range(bx - 2, bx + s + 2):
                    self.reserved.add((xx, yy))
            # Footprints and their surroundings are cleared of whatever terrain was painted there
            # (except high ground, so buildings can stand on plateaus).
            base = "^" if self.get(bx + s // 2, by + s // 2) == "^" else "."
            for yy in range(by - 1, by + s + 1):
                for xx in range(bx - 1, bx + s + 1):
                    if self.ok(xx, yy) and self.g[yy][xx] not in "~=":
                        self.g[yy][xx] = base

    # --- enlarging ---------------------------------------------------------
    def grow(self, k, outposts=(), spread=1.25, base=9):
        """Enlarge the finished layout k times per side. Terrain scales with the map, with wobbled edges.
        Bases stay compact: nearby buildings of one side (with their turrets and units) move as a group,
        spaced `spread` times wider; buildings within `base` cells count as one base. `outposts` then fills
        the new ground; see outpost()."""
        old_w, old_h, old_g = self.w, self.h, self.g
        self.w, self.h = int(old_w * k), int(old_h * k)
        new = []
        for y in range(self.h):
            row = []
            for x in range(self.w):
                ox = (x + 1.8 * math.sin(y * 0.19) + 1.1 * math.sin(y * 0.07 + 2.0)) / k
                oy = (y + 1.8 * math.sin(x * 0.17) + 1.1 * math.sin(x * 0.06 + 1.0)) / k
                row.append(old_g[min(old_h - 1, max(0, int(oy)))][min(old_w - 1, max(0, int(ox)))])
            new.append(row)
        self.g = new
        things = [("b", b) for b in self.buildings]
        things += [("t", t) for t in self.extra.get("turrets", [])] + [("u", u) for u in self.extra.get("units", [])]
        groups = []
        for item in things:
            team, cell = item[1]["team"], item[1]["cell"]
            near = [g for g in groups if g[0][1]["team"] == team and team != "neutral"
                    and any(abs(o[1]["cell"][0] - cell[0]) + abs(o[1]["cell"][1] - cell[1])
                        <= (base if item[0] == o[0] == "b" else 9) for o in g)]
            merged = [item]
            for g in near:
                merged += g
                groups.remove(g)
            groups.append(merged)
        self.buildings, self.reserved = [], set()
        loose = []
        for g in groups:
            cx = sum(i[1]["cell"][0] for i in g) / len(g)
            cy = sum(i[1]["cell"][1] for i in g) / len(g)
            for tag, d in sorted(g, key=lambda i: i[0]):
                x = int(round(cx * k + (d["cell"][0] - cx) * spread))
                y = int(round(cy * k + (d["cell"][1] - cy) * spread))
                if tag == "b":
                    fields = {a: v for a, v in d.items() if a not in ("type", "team", "cell")}
                    bx, by = self._free_spot(x, y, SIZES[d["type"]])
                    self.add(d["type"], d["team"], bx, by, **fields)
                else:
                    loose.append((d, x, y))
        for d, x, y in loose:
            d["cell"] = list(self._free_spot(x, y, 1))
            self.reserved.add(tuple(d["cell"]))
        self._fill(old_w * old_h)
        for o in outposts:
            self.outpost(*o[:4], **(o[4] if len(o) > 4 else {}))

    def _fits(self, x, y, s):
        return all(self.ok(xx, yy) and self.g[yy][xx] in ".^" and (xx, yy) not in self.reserved
                   for yy in range(y - 1, y + s + 1) for xx in range(x - 1, x + s + 1))

    def _free_spot(self, x, y, s):
        """The nearest cell to (x, y) where a footprint of s cells fits on open ground."""
        for r in range(0, 40):
            for dy in range(-r, r + 1):
                for dx in range(-r, r + 1):
                    if max(abs(dx), abs(dy)) == r and self._fits(x + dx, y + dy, s):
                        return x + dx, y + dy
        raise AssertionError(("no room", x, y))

    def _fill(self, old_area):
        """Rock, woods and rubble over the new open ground, so the space between bases isn't empty."""
        extra = self.w * self.h - old_area
        for _ in range(extra // 700):
            self.ridge(self.rng.randrange(self.w), self.rng.randrange(self.h), self.rng.uniform(0, math.pi),
                       self.rng.randint(4, 12))
        for _ in range(extra // 3000):
            self.blob(self.rng.randrange(6, self.w - 6), self.rng.randrange(6, self.h - 6),
                      self.rng.uniform(3, 7), self.rng.uniform(2, 5), "T")
        self.scatter("#", extra // 250, (0, self.w), (0, self.h))
        for b in self.buildings:
            base = "^" if self.get(*b["cell"]) == "^" else "."
            for (x, y) in self._foot(b, 1):
                if self.ok(x, y) and self.g[y][x] in "#T":
                    self.g[y][x] = base
        for t in self.extra.get("turrets", []) + self.extra.get("units", []):
            x, y = t["cell"]
            if self.g[y][x] in "#T":
                self.g[y][x] = "."

    def outpost(self, kind, team, fx, fy, **extra):
        """Add a building at a fraction of the map. kind "guns" instead adds a three-turret battery."""
        x, y = int(fx * self.w), int(fy * self.h)
        if kind == "guns":
            for i, (dx, dy, tk) in enumerate(((-3, -3, "gun"), (3, 0, "cannon"), (-3, 3, "aa"))):
                c = list(self._free_spot(x + dx, y + dy, 1))
                self.extra.setdefault("turrets", []).append({"team": team, "kind": tk, "cell": c})
                self.reserved.add(tuple(c))
            return
        bx, by = self._free_spot(x, y, SIZES[kind])
        self.add(kind, team, bx, by, **extra)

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

    def _building_at(self, cell):
        return next(b for b in self.buildings if b["cell"] == list(cell))

    def apply_campaign(self, name):
        """Make the changes CAMPAIGN lists for this mission."""
        c = CAMPAIGN[name]
        for cell in c.get("remove", []):
            self.buildings.remove(self._building_at(cell))
        for cell, team in c.get("give", []):
            self._building_at(cell)["team"] = team
        for kind, team, x, y, extra in c.get("add", []):
            bx, by = self._free_spot(x, y, SIZES[kind])
            self.add(kind, team, bx, by, **extra)

    def write(self, name, meta):
        self.apply_campaign(name)
        self.validate()
        level = dict(meta)
        level.update(CAMPAIGN[name].get("meta", {}))
        if "rules" in CAMPAIGN[name]:
            level["rules"] = CAMPAIGN[name]["rules"]
        level["legend"] = {".": "ground", "#": "rock", "~": "water", "=": "bridge", "^": "high ground", "T": "woods"}
        level["map"] = ["".join(r) for r in self.g]
        level["buildings"] = self.buildings
        level.update(self.extra)
        with open(os.path.join(OUT_DIR, name + ".json"), "w", encoding="utf-8") as f:
            f.write(json.dumps(level, indent=1, ensure_ascii=False) + "\n")
        print(name, f"{self.w}x{self.h}", len(self.buildings), "buildings")
        print("\n".join(level["map"]))


# =========================================================================================== campaign

# What each mission changes after its map is laid out. Buildings are named by cell, so the rendered maps
# still fit: "give" hands a building to a side, "remove" takes it off the map, "add" places a new one at
# the nearest free spot. "meta" overrides fields of the level file, and "rules" limits what each side may use.
CAMPAIGN = {
    "level_01": {
        "remove": [[44, 26], [72, 42], [42, 8], [72, 59], [6, 54], [108, 12]],
        "rules": {"player": {"turrets": ["gun", "aa"], "aircraft": []},
                  "enemy": {"turrets": ["gun", "aa"], "aircraft": []}},
        "meta": {
            "story": "Part 1 of 8. The Convoy has crossed the wastes for three years on salvaged tanks and stolen fuel. The Rust River is the first clean water in a thousand kilometres, and the Directorate's scouts got here the same morning we did.",
            "outro": "Their outpost is ours and the wells are safe. But the HQ's files show this was only a survey party. Their main force is already dug in on the plateau to the east, and it isn't here for the water alone.",
        },
    },
    "level_02": {
        "give": [([132, 102], "enemy"), ([86, 24], "enemy"), ([123, 12], "enemy"), ([86, 96], "enemy")],
        "rules": {"player": {"turrets": ["gun", "aa", "cannon", "mortar"], "aircraft": ["fighter", "bomber", "gunship"]}},
        "meta": {
            "start_gold": {"player": 2200, "enemy": 500},
            "you_have": ["2200 gold: the Convoy's whole war chest, enough for a real line of turrets",
                         "2 bombers and 1 gunship in reserve", "2 tier-2 siege tanks", "A tier-2 battle factory and a power plant"],
            "enemy_has": ["The fortified plateau: radar, tech center, mine and a bomber airfield",
                          "Three factories, a power plant and two more outlying buildings", "+20% income"],
            "story": "Part 2 of 8. Everything the Convoy owns went into this push. The Directorate holds more ground and more factories than we do, but we have the money to dig in, and they have to come through our guns.",
            "outro": "The plateau is ours. Among the wreckage we found shipping orders for a Super Lab, somewhere past the Black River. Whatever it's building, they want it badly enough to burn this whole front to protect it.",
        },
    },
    "level_03": {
        "rules": {"player": {"ufo": False, "turrets": ["gun", "aa", "missile"], "aircraft": ["fighter", "bomber", "gunship"]},
                  "enemy": {"ufo": False, "turrets": ["gun", "aa", "missile"], "aircraft": ["fighter", "bomber", "gunship"]}},
        "meta": {
            "story": "Part 3 of 8. The Black River runs thick with chemical waste, and something in the fumes scrambles UFO guidance. Neither side can fly them here. This one will be settled by pilots.",
            "outro": "The river is crossed and their airfields are smoke. Our pilots brought back photographs of a walled compound and the first machine to walk out of it. The crews are calling it a Juggernaut.",
        },
    },
    "level_04": {
        "give": [([135, 18], "enemy"), ([81, 75], "enemy")],
        "rules": {"player": {"turrets": ["gun", "aa", "cannon", "mortar"], "aircraft": ["fighter", "bomber", "dropship"]},
                  "enemy": {"lab": ["elite"]}},
        "meta": {
            "start_gold": {"player": 1400, "enemy": 600},
            "you_have": ["A tier-2 siege tank factory", "A power plant (faster production)", "2 bombers", "60 tech", "1400 gold",
                         "Take the neutral airfield and set it to Dropships to land tanks inside the walls"],
            "story": "Part 4 of 8. Every Juggernaut out of that compound costs us a town. We can't match them, so we'll take the machine that makes them. Director Vane has staked the whole eastern command on this lab.",
            "outro": "The lab is ours, and with it the Juggernaut plans. Vane has stopped pretending this is a border war. Every Directorate army in the east has turned around and is marching on us, and our relief is hours away.",
        },
    },
    "level_05": {
        "rules": {"player": {"ufo": False, "aircraft": ["fighter", "bomber"]}},
        "meta": {
            "start_gold": {"player": 3500, "enemy": 900},
            "you_have": ["A fortified high-ground canyon with 5 turrets", "Battle (tier 2) and flak factories, a power plant",
                         "2 fighters and 2 bombers", "3500 gold: spend it on turrets"],
            "story": "Part 5 of 8. Vane's jammers have taken our UFOs out of the sky, and they outnumber us in everything except money: the Convoy's last treasury is here, and every coin of it can become a turret. Hold the canyon until the relief column arrives.",
            "outro": "Twelve minutes. The relief column came through the passes with the sun behind it, and Vane's army broke. For the first time in this war, the Convoy has two commands in the field.",
        },
    },
    "level_06": {
        "add": [("hq", "player", 40, 186, {}), ("factory", "player", 52, 180, {"tank": "siege"})],
        "give": [([90, 189], "player"), ([45, 198], "player")],
        "meta": {
            "objective": "Capture both enemy HQs, north and south. You lose only if both of your HQs fall.",
            "you_have": ["Two HQs (two UFOs): the main base and the relief column in the south",
                         "Battle, flak and siege factories, three mines, a power plant", "2 fighter strikes",
                         "Airfields you capture can now build Dropships and Drone Swarms"],
            "story": "Part 6 of 8. With the relief column in the field we finally have two headquarters, and Vane has split the army to match. Hit both flanks at once and neither of them can help the other. Lose one base and the other fights on.",
            "outro": "Both columns are gone. Vane has burned everything on the way back toward the Citadel: every mine, every road, every well between here and the mountains.",
        },
    },
    "level_07": {
        "remove": [[39, 6], [135, 108]],
        "rules": {"player": {"ufo": False, "aircraft": [], "turrets": ["gun", "cannon"]},
                  "enemy": {"ufo": False, "aircraft": [], "turrets": ["gun", "cannon"]}},
        "meta": {
            "story": "Part 7 of 8. Vane's retreat has left nothing behind. No fuel for aircraft, no parts for UFOs, no mines at home for either side. Two armies are out here with what they carried, and whoever reaches the open gold first gets to keep fighting.",
            "outro": "Their rearguard is finished, and the road ahead is clear as far as the Gauntlet: one valley, three lines of guns, and the Citadel at the far end. Vane is waiting there with everything left.",
        },
    },
    "level_08": {
        "add": [("hq", "enemy", 250, 54, {})],
        "meta": {
            "objective": "Fight up the valley and capture both enemy HQs: the forward command and the Citadel.",
            "enemy_has": ["Three turret lines on high ground", "Tier-2 battle and flame factories, a radar", "A forward HQ halfway up the valley, with its own UFO"],
            "story": "Part 8 of 8. Everything we've captured, everything we've learned and everyone who's left is on this road. Take the forward command, break the lines, and finish it at the Citadel. There's nothing left to hold back, so nothing is.",
            "outro": "The Citadel has fallen and Vane's flag is down. The wells of the Rust River belong to whoever comes to drink from them. For the first time in three years, the Convoy can stop.",
        },
    },
}


# =========================================================================================== missions

def level_01():
    """First Light: a fair, mirrored fight across a river. Teaches capturing, factories and tech."""
    L = Level(60, 36, 21)
    for y in range(L.h // 2):
        c = 29.5 + 2.4 * math.sin((y - 17.5) * 0.22)
        for x in (int(math.floor(c - 0.5)), int(math.floor(c + 0.5))):
            L.set(x, y, "~", mirror=True)
    for y in (6, 7, 17):
        for x in range(L.w):
            if L.g[y][x] == "~":
                L.set(x, y, "=", mirror=True)
    L.add("hq", "player", 3, 16, mirror=True)
    L.add("factory", "player", 9, 9, mirror=True, tank="battle")
    L.add("mine", "player", 9, 23, mirror=True)
    L.add("tech", "neutral", 3, 3, mirror=True)
    L.add("mine", "neutral", 17, 3, mirror=True)
    L.add("mine", "neutral", 15, 29, mirror=True)
    L.add("radar", "neutral", 22, 13, mirror=True)
    L.add("tech", "neutral", 23, 25, mirror=True)
    L.add("factory", "neutral", 15, 15, mirror=True, tank="flame")
    L.add("factory", "neutral", 21, 4, mirror=True, tank="siege")
    L.add("factory", "neutral", 3, 27, mirror=True, tank="flak")
    for _ in range(7):
        L.ridge(L.rng.randrange(2, 26), L.rng.randrange(1, L.h - 1), L.rng.uniform(0, math.pi), L.rng.randint(3, 6), mirror=True)
    L.blob(12, 31, 3, 2, "T", mirror=True)
    L.blob(25, 9, 2, 2, "T", mirror=True)
    L.scatter("#", 10, (1, 27), (0, L.h), mirror=True)
    L.grow(2, [("mine", "neutral", 0.3, 0.5), ("mine", "neutral", 0.7, 0.5), ("power", "neutral", 0.5, 0.12)], base=16)
    L.write("level_01", {
        "name": "First Light",
        "objective": "Capture the enemy HQ (red, east). Don't lose yours.",
        "briefing": [
            "Commander, the wasteland east of the Rust River is up for grabs. Neither side has dug in yet.",
            "Capture neutral buildings by wearing them down: whoever does the most damage takes them. Gold mines pay for turrets, tech centers pay for factory upgrades, and every factory builds one kind of tank.",
        ],
        "you_have": ["HQ with its UFO", "A Battle Tank factory", "A gold mine"],
        "enemy_has": ["The same, mirrored across the river"],
        "start_gold": {"player": 450, "enemy": 450},
    })


def level_02():
    """High Ground: the enemy already holds a fortified central plateau; you get saved-up air power."""
    L = Level(64, 40, 5)
    L.blob(32, 20, 10, 8, "^", rough=0.15)
    L.blob(32, 20, 3, 2, "^")
    for _ in range(6):
        L.ridge(L.rng.randrange(20, 44), L.rng.choice([10, 30]), L.rng.uniform(-0.4, 0.4), 4)
    L.blob(14, 34, 6, 3, "T")
    L.blob(50, 6, 6, 3, "T")
    L.blob(20, 7, 3, 2, "T")
    L.blob(44, 33, 3, 2, "T")
    L.add("hq", "player", 3, 18)
    L.add("factory", "player", 9, 11, tank="battle", tier=2)
    L.add("mine", "player", 9, 27)
    L.add("power", "player", 3, 30)
    L.add("hq", "enemy", 58, 18)
    L.add("factory", "enemy", 52, 26, tank="battle", tier=2)
    L.add("factory", "enemy", 52, 10, tank="siege", tier=2)
    L.add("mine", "enemy", 53, 3)
    # The plateau: the enemy got there first.
    L.add("radar", "enemy", 27, 17)
    L.add("tech", "enemy", 35, 17)
    L.add("mine", "enemy", 31, 23)
    L.add("airfield", "enemy", 30, 12, plane="bomber")
    # Neutral spoils around the edges.
    L.add("mine", "neutral", 18, 3)
    L.add("mine", "neutral", 44, 34)
    L.add("tech", "neutral", 16, 24)
    L.add("factory", "neutral", 20, 31, tank="flame")
    L.add("factory", "neutral", 41, 4, tank="flak")
    L.extra["turrets"] = [
        {"team": "enemy", "kind": "cannon", "cell": [25, 15]}, {"team": "enemy", "kind": "gun", "cell": [25, 20]},
        {"team": "enemy", "kind": "gun", "cell": [26, 24]}, {"team": "enemy", "kind": "aa", "cell": [29, 16]},
        {"team": "enemy", "kind": "aa", "cell": [34, 22]}, {"team": "enemy", "kind": "cannon", "cell": [37, 24]},
    ]
    L.extra["units"] = [{"team": "player", "type": "siege", "tier": 2, "cell": [13, 17]},
                        {"team": "player", "type": "siege", "tier": 2, "cell": [13, 21]}]
    L.extra["air"] = {"player": {"bomber": 2, "gunship": 1}}
    L.extra["ai"] = {"income": 1.2}
    L.grow(3, [("mine", "neutral", 0.3, 0.15), ("mine", "neutral", 0.3, 0.85), ("mine", "neutral", 0.55, 0.5),
           ("tech", "neutral", 0.45, 0.2), ("power", "neutral", 0.45, 0.8), ("guns", "enemy", 0.68, 0.5)], base=16)
    L.write("level_02", {
        "name": "High Ground",
        "objective": "Capture the enemy HQ (east). The plateau in the middle is the key.",
        "briefing": [
            "The enemy reached the central plateau first and fortified it: a radar, a tech center and a bomber airfield, ringed with cannons. From up there their guns reach further and hit harder.",
            "We kept something back for you: two bombers, a gunship and a pair of siege tanks. Soften the plateau before you climb it.",
            "Units on high ground get extra range and accuracy against anything below. Woods slow tanks down but make them harder to hit.",
        ],
        "you_have": ["2 bombers and 1 gunship in reserve", "2 tier-2 siege tanks", "A tier-2 battle factory and a power plant"],
        "enemy_has": ["The fortified plateau: radar, tech center, mine and a bomber airfield", "Two tier-2 factories", "+20% income"],
        "start_gold": {"player": 700, "enemy": 500},
    })


def level_03():
    """Black River: a wide river with few crossings; whoever owns the sky decides the fight."""
    L = Level(64, 40, 9)
    L.river(32, 2.0, 5, freq=0.16)
    # An island in the middle, with a power plant and tech center, joined to both banks.
    L.blob(32, 20, 5, 4, ".", rough=0.1, only_on="~")
    L.bridge_rows([4, 5, 19, 20, 34, 35])
    L.blob(10, 8, 4, 3, "T")
    L.blob(54, 31, 4, 3, "T")
    L.blob(12, 31, 3, 3, "^")
    L.blob(52, 8, 3, 3, "^")
    L.add("hq", "player", 3, 19)
    L.add("factory", "player", 10, 12, tank="flak")
    L.add("airfield", "player", 10, 24, plane="gunship")
    L.add("mine", "player", 4, 4)
    L.add("hq", "enemy", 58, 18)
    L.add("factory", "enemy", 51, 25, tank="battle", tier=2)
    L.add("airfield", "enemy", 51, 11, plane="bomber")
    L.add("airfield", "enemy", 45, 30, plane="gunship")
    L.add("mine", "enemy", 58, 33)
    L.add("power", "neutral", 30, 18)
    L.add("tech", "neutral", 33, 21)
    L.add("mine", "neutral", 20, 3)
    L.add("mine", "neutral", 42, 35)
    L.add("factory", "neutral", 20, 33, tank="siege")
    L.add("factory", "neutral", 41, 2, tank="battle")
    L.add("radar", "neutral", 22, 18)
    L.add("radar", "neutral", 40, 20)
    L.scatter("#", 14, (1, 63), (0, 40))
    L.extra["air"] = {"player": {"gunship": 3, "fighter": 1}, "enemy": {"bomber": 2}}
    L.extra["ai"] = {"income": 1.3}
    L.grow(3, [("mine", "neutral", 0.3, 0.2), ("mine", "neutral", 0.7, 0.8), ("mine", "neutral", 0.3, 0.8),
           ("mine", "neutral", 0.7, 0.2), ("tech", "neutral", 0.42, 0.5), ("power", "neutral", 0.58, 0.5)], base=16)
    L.write("level_03", {
        "name": "Black River",
        "objective": "Capture the enemy HQ across the river.",
        "briefing": [
            "The Black River is too deep and too poisoned to ford. Three bridge lines cross it: north, south, and through the island in the middle, where a power plant and a tech center sit.",
            "The enemy is flying from two airfields. Your flak factory and gunship airfield are your answer: three gunships are fuelled and waiting.",
            "Gunships circle a point and strafe it, and they can be shot down. Bombers carpet-bomb a line. Hold the power plant and everything you build comes faster.",
        ],
        "you_have": ["3 gunships and a fighter strike in reserve", "A flak tank factory and a gunship airfield"],
        "enemy_has": ["A bomber airfield and a gunship airfield", "2 bombers ready to fly", "+30% income"],
        "start_gold": {"player": 600, "enemy": 600},
    })


def level_04():
    """Iron Lab: take the enemy's Super Lab before its walking war machines overwhelm you."""
    L = Level(60, 40, 13)
    # The lab compound: a rock wall with two gates, on the enemy's side of the map.
    L.wall(33, 13, 45, 26, gaps={(33, 19), (33, 20), (39, 26), (40, 26), (39, 13), (40, 13)})
    L.blob(18, 8, 5, 3, "T")
    L.blob(18, 32, 5, 3, "T")
    L.blob(27, 20, 2, 3, "^")
    for _ in range(6):
        L.ridge(L.rng.randrange(8, 30), L.rng.randrange(1, 39), L.rng.uniform(0, math.pi), 4)
    L.add("hq", "player", 3, 18)
    L.add("factory", "player", 9, 11, tank="siege", tier=2)
    L.add("factory", "player", 9, 26, tank="battle")
    L.add("power", "player", 4, 4)
    L.add("mine", "player", 4, 33)
    L.add("lab", "enemy", 38, 18, id="lab")
    L.add("hq", "enemy", 55, 19)
    L.add("factory", "enemy", 50, 8, tank="battle", tier=2)
    L.add("factory", "enemy", 50, 29, tank="flame", tier=2)
    L.add("mine", "enemy", 55, 3)
    L.add("tech", "enemy", 55, 34)
    L.add("mine", "neutral", 22, 2)
    L.add("mine", "neutral", 22, 36)
    L.add("tech", "neutral", 26, 13)
    L.add("radar", "neutral", 27, 25)
    L.add("airfield", "neutral", 14, 17, plane="bomber")
    L.extra["turrets"] = [
        {"team": "enemy", "kind": "cannon", "cell": [35, 17]}, {"team": "enemy", "kind": "cannon", "cell": [35, 22]},
        {"team": "enemy", "kind": "gun", "cell": [37, 24]}, {"team": "enemy", "kind": "gun", "cell": [42, 15]},
        {"team": "enemy", "kind": "aa", "cell": [43, 22]}, {"team": "enemy", "kind": "aa", "cell": [36, 15]},
    ]
    L.extra["start_tech"] = {"player": 60, "enemy": 150}
    L.extra["air"] = {"player": {"bomber": 2}}
    L.extra["goal"] = {"type": "capture", "ids": ["lab"]}
    L.grow(3, [("mine", "neutral", 0.25, 0.15), ("mine", "neutral", 0.25, 0.85), ("mine", "neutral", 0.75, 0.15),
           ("tech", "neutral", 0.3, 0.5), ("guns", "enemy", 0.68, 0.25), ("guns", "enemy", 0.68, 0.75)], base=16)
    L.write("level_04", {
        "name": "Iron Lab",
        "objective": "Capture the enemy's Super Lab inside the walled compound.",
        "briefing": [
            "Behind those walls the enemy has a Super Lab turning out Juggernauts: walking gun platforms with twin cannons and anti-air missiles. Every few minutes another one walks out of the gate.",
            "You don't need their HQ. Take the lab and the machines stop coming. The compound has two gates, west and south, both covered by cannons.",
            "Your tier-2 siege factory and a power plant are ready, and two bombers are fuelled. There's a neutral bomber airfield in the middle of the map.",
        ],
        "you_have": ["A tier-2 siege tank factory", "A power plant (faster production)", "2 bombers", "60 tech"],
        "enemy_has": ["A Super Lab building Juggernauts", "Two tier-2 factories", "Cannons on both gates", "150 tech"],
        "start_gold": {"player": 800, "enemy": 600},
    })


def level_05():
    """Last Stand: hold a canyon base against a much bigger enemy until relief arrives."""
    L = Level(64, 40, 17)
    # Your canyon: high ground walls around a western basin with three passes.
    L.blob(9, 20, 9, 16, "^", rough=0.1)
    L.wall(1, 2, 19, 37, gaps={(19, 9), (19, 10), (19, 19), (19, 20), (19, 21), (19, 30), (19, 31)})
    L.blob(28, 10, 4, 3, "T")
    L.blob(28, 30, 4, 3, "T")
    L.blob(36, 20, 4, 6, "T")
    for _ in range(8):
        L.ridge(L.rng.randrange(22, 50), L.rng.randrange(1, 39), L.rng.uniform(0, math.pi), 4)
    L.add("hq", "player", 5, 18)
    L.add("factory", "player", 11, 9, tank="battle", tier=2)
    L.add("factory", "player", 11, 28, tank="flak")
    L.add("power", "player", 4, 11)
    L.add("mine", "player", 4, 26)
    L.add("tech", "player", 13, 19)
    L.add("hq", "enemy", 58, 6)
    L.add("hq", "enemy", 58, 31)
    L.add("factory", "enemy", 46, 4, tank="battle", tier=2)
    L.add("factory", "enemy", 46, 33, tank="flame", tier=2)
    L.add("factory", "enemy", 50, 18, tank="siege", tier=3)
    L.add("lab", "enemy", 57, 18)
    L.add("airfield", "enemy", 40, 11, plane="bomber")
    L.add("airfield", "enemy", 40, 26, plane="gunship")
    L.add("mine", "enemy", 52, 12)
    L.add("mine", "enemy", 52, 26)
    L.add("mine", "neutral", 26, 19)
    L.add("radar", "neutral", 30, 2)
    L.extra["turrets"] = [
        {"team": "player", "kind": "gun", "cell": [17, 8]}, {"team": "player", "kind": "gun", "cell": [17, 22]},
        {"team": "player", "kind": "cannon", "cell": [17, 19]}, {"team": "player", "kind": "aa", "cell": [15, 15]},
        {"team": "player", "kind": "gun", "cell": [17, 32]},
    ]
    L.extra["air"] = {"player": {"fighter": 2, "bomber": 2}}
    L.extra["ai"] = {"income": 1.6}
    L.extra["goal"] = {"type": "survive", "seconds": 720}
    L.grow(2, [("mine", "neutral", 0.3, 0.2), ("mine", "neutral", 0.3, 0.8), ("tech", "neutral", 0.45, 0.5)])
    L.write("level_05", {
        "name": "Last Stand",
        "objective": "Hold your canyon base for 12 minutes.",
        "briefing": [
            "We're cut off. Two enemy HQs, three factories, a Super Lab and two airfields are closing on our canyon. Relief is twelve minutes out.",
            "The canyon has three passes. Our side is high ground: turrets and tanks up here outrange anything coming up the slopes. Make every gold piece count.",
            "Two fighter strikes and two bombers are standing by. Save the bombers for the big pushes.",
        ],
        "you_have": ["A fortified high-ground canyon with 5 turrets", "Battle (tier 2) and flak factories, a power plant", "2 fighters and 2 bombers", "1500 gold"],
        "enemy_has": ["2 HQs (two UFOs)", "3 factories up to tier 3", "A Super Lab and two airfields", "+60% income"],
        "start_gold": {"player": 1500, "enemy": 900},
    })


def level_06():
    """Pincer: two enemy HQs attack from north and south at once; split your forces or lose one flank."""
    L = Level(56, 48, 31)
    L.river(28, 0.0, 2, rows=range(16, 32))
    L.bridge_rows([23, 24])
    L.blob(28, 7, 6, 3, "^")
    L.blob(28, 41, 6, 3, "^")
    L.blob(12, 12, 4, 3, "T")
    L.blob(12, 36, 4, 3, "T")
    for _ in range(8):
        L.ridge(L.rng.randrange(4, 52), L.rng.randrange(14, 34), L.rng.uniform(0, math.pi), 4)
    L.add("hq", "player", 4, 22)
    L.add("factory", "player", 10, 15, tank="battle")
    L.add("factory", "player", 10, 30, tank="flak")
    L.add("mine", "player", 4, 29)
    L.add("mine", "player", 4, 16)
    L.add("power", "player", 15, 22)
    L.add("hq", "enemy", 47, 3)
    L.add("hq", "enemy", 47, 42)
    L.add("factory", "enemy", 40, 4, tank="battle")
    L.add("factory", "enemy", 40, 41, tank="flame")
    L.add("mine", "enemy", 51, 10)
    L.add("mine", "enemy", 51, 36)
    L.add("airfield", "enemy", 46, 22, plane="gunship")
    L.add("tech", "neutral", 27, 6)
    L.add("tech", "neutral", 27, 40)
    L.add("radar", "neutral", 22, 23)
    L.add("factory", "neutral", 33, 22, tank="siege")
    L.add("mine", "neutral", 20, 4)
    L.add("mine", "neutral", 20, 42)
    L.extra["air"] = {"player": {"fighter": 2}}
    L.extra["ai"] = {"income": 1.15}
    L.grow(4.5, [("factory", "enemy", 0.68, 0.18, {"tank": "siege"}), ("guns", "enemy", 0.6, 0.18),
             ("factory", "enemy", 0.68, 0.82, {"tank": "flak"}), ("guns", "enemy", 0.6, 0.82),
             ("lab", "neutral", 0.5, 0.5), ("power", "neutral", 0.38, 0.5), ("radar", "neutral", 0.3, 0.08),
             ("mine", "neutral", 0.3, 0.3), ("mine", "neutral", 0.3, 0.7), ("mine", "neutral", 0.52, 0.3),
             ("mine", "neutral", 0.52, 0.7), ("tech", "neutral", 0.18, 0.08), ("tech", "neutral", 0.18, 0.92)])
    L.write("level_06", {
        "name": "Pincer",
        "objective": "Capture both enemy HQs, north and south.",
        "briefing": [
            "Two enemy columns are converging on us, one from each flank. Each has its own HQ and factory, and a gunship airfield sits between them in the east.",
            "A single army can't be in two places. Use rally points to send each factory's tanks to its own flank, and turrets to hold the side you're not attacking.",
            "The high ground at the north and south edges overlooks both approaches, with a tech center on each.",
        ],
        "you_have": ["Battle and flak factories, two mines, a power plant", "2 fighter strikes"],
        "enemy_has": ["Two HQs (two UFOs), each with its own factory and mine", "A gunship airfield", "+15% income"],
        "start_gold": {"player": 550, "enemy": 450},
    })


def level_07():
    """Scorched Earth: no mines at home, a big stockpile, and every mine in contested ground."""
    L = Level(60, 40, 41)
    L.blob(30, 20, 7, 5, "T")
    for _ in range(8):
        L.ridge(L.rng.randrange(4, 28), L.rng.randrange(1, 39), L.rng.uniform(0, math.pi), 4, mirror=True)
    L.add("hq", "player", 3, 18, mirror=True)
    L.add("factory", "player", 9, 11, mirror=True, tank="battle")
    L.add("factory", "player", 9, 25, mirror=True, tank="siege")
    L.add("tech", "player", 3, 30, mirror=True)
    L.add("mine", "neutral", 18, 5, mirror=True)
    L.add("mine", "neutral", 22, 18, mirror=True)
    L.add("mine", "neutral", 18, 31, mirror=True)
    L.add("mine", "neutral", 26, 9, mirror=True)
    L.add("radar", "neutral", 13, 2, mirror=True)
    L.add("power", "neutral", 29, 19)
    L.grow(3, [("mine", "neutral", 0.2, 0.5), ("mine", "neutral", 0.8, 0.5), ("mine", "neutral", 0.4, 0.1),
           ("mine", "neutral", 0.6, 0.9), ("tech", "neutral", 0.5, 0.15), ("tech", "neutral", 0.5, 0.85)], base=16)
    L.write("level_07", {
        "name": "Scorched Earth",
        "objective": "Capture the enemy HQ. There are no mines at home; the gold is all out in the open.",
        "briefing": [
            "The war has stripped the land around both bases. Every working gold mine is out in no-man's land, and so is the only power plant, hidden in the dead forest at the centre.",
            "You start rich and so does the enemy. Whoever spends that money winning the mines will own the second half of the battle.",
            "Turrets can only be built next to your own buildings, so each mine you take is also a foothold.",
        ],
        "you_have": ["2000 gold, no income", "Battle and siege factories and a tech center"],
        "enemy_has": ["The same, mirrored"],
        "start_gold": {"player": 2000, "enemy": 2000},
    })


def level_08():
    """The Gauntlet: a long valley with three turret lines and a Super Lab halfway up for whoever takes it."""
    L = Level(80, 28, 51)
    for x in range(L.w):
        for y in list(range(0, 3)) + list(range(25, 28)):
            L.set(x, y, "#")
    for x in (24, 25, 46, 47, 64, 65):
        for y in range(3, 25):
            if not (11 <= y <= 16):
                L.set(x, y, "^")
    L.blob(14, 6, 4, 2, "T")
    L.blob(56, 21, 4, 2, "T")
    for _ in range(10):
        L.ridge(L.rng.randrange(8, 76), L.rng.randrange(4, 24), L.rng.uniform(-0.3, 0.3), 3)
    L.add("hq", "player", 2, 12)
    L.add("factory", "player", 8, 5, tank="battle", tier=2)
    L.add("factory", "player", 8, 19, tank="siege", tier=2)
    L.add("mine", "player", 2, 20)
    L.add("tech", "player", 2, 4)
    L.add("airfield", "player", 15, 12, plane="bomber")
    L.add("lab", "neutral", 35, 12)
    L.add("power", "neutral", 54, 5)
    L.add("mine", "neutral", 54, 20)
    L.add("hq", "enemy", 75, 12)
    L.add("factory", "enemy", 70, 5, tank="battle", tier=2)
    L.add("factory", "enemy", 70, 19, tank="flame", tier=2)
    L.add("mine", "enemy", 76, 20)
    L.add("radar", "enemy", 76, 4)
    L.extra["turrets"] = [
        {"team": "enemy", "kind": "gun", "cell": [27, 11]}, {"team": "enemy", "kind": "gun", "cell": [27, 16]},
        {"team": "enemy", "kind": "aa", "cell": [28, 13]},
        {"team": "enemy", "kind": "cannon", "cell": [49, 11]}, {"team": "enemy", "kind": "cannon", "cell": [49, 16]},
        {"team": "enemy", "kind": "aa", "cell": [50, 13]}, {"team": "enemy", "kind": "gun", "cell": [50, 9]},
        {"team": "enemy", "kind": "cannon", "cell": [67, 11]}, {"team": "enemy", "kind": "cannon", "cell": [67, 16]},
        {"team": "enemy", "kind": "aa", "cell": [68, 13]}, {"team": "enemy", "kind": "aa", "cell": [68, 9]},
    ]
    L.extra["air"] = {"player": {"bomber": 1}}
    L.extra["start_tech"] = {"player": 100}
    L.grow(4.5, [("mine", "neutral", 0.22, 0.25), ("mine", "neutral", 0.22, 0.75), ("tech", "neutral", 0.2, 0.5),
             ("mine", "neutral", 0.45, 0.2), ("factory", "neutral", 0.42, 0.8, {"tank": "flame"}),
             ("airfield", "neutral", 0.5, 0.5, {"plane": "gunship"}), ("guns", "enemy", 0.72, 0.3),
             ("mine", "enemy", 0.76, 0.75), ("guns", "enemy", 0.74, 0.7), ("tech", "neutral", 0.73, 0.5)],
           spread=2.6)
    L.write("level_08", {
        "name": "The Gauntlet",
        "objective": "Fight up the valley and capture the enemy HQ.",
        "briefing": [
            "The only road east runs up a narrow valley. The enemy has blocked it with three ridges of high ground, each pass held by turrets that get stronger the further you go.",
            "Halfway up, between the first and second lines, stands an abandoned Super Lab. Take it and Juggernauts will fight for you.",
            "Siege tanks outrange turrets, so bring them up behind the battle tanks. Your bomber airfield keeps the bombers coming.",
        ],
        "you_have": ["Tier-2 battle and siege factories", "A bomber airfield and one bomber ready", "100 tech"],
        "enemy_has": ["Three turret lines on high ground", "Tier-2 battle and flame factories, a radar"],
        "start_gold": {"player": 900, "enemy": 700},
    })


ALL = {"level_01": level_01, "level_02": level_02, "level_03": level_03, "level_04": level_04, "level_05": level_05,
       "level_06": level_06, "level_07": level_07, "level_08": level_08}

if __name__ == "__main__":
    for name in (sys.argv[1:] or list(ALL)):
        ALL[name]()
