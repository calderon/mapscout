"""Compares our recordings with AllTheThings' Forever database (#604).

A development-only report, printed and never saved: what AllTheThings (ATT)
knows that we haven't recorded yet (quests, NPCs and items, grouped by zone),
and, for what both have, how often ATT agrees with what we recorded in the
game (NPC positions, quest givers, the quests before one, quest levels).

ATT is a list of what to record and a second opinion, never a data source:
nothing of it goes into MapScout_Data_Forever/ or dev/tools/datagen/, and the
report is not committed (ATT's licence files disagree: MIT in LICENSE, "All
Rights Reserved" in LICENSE.txt). We still record everything with /ms harvest.

ATT's files are Lua, read here as data (never run): each category file is
`categories.X = h(-732, { g = { m(1414, { ... }) } })`, calls of short local
names (m = _.CreateMap, q = _.CreateQuest, n = _.CreateNPC, i = _.CreateItem...)
with a table of fields, and `a[n]` for values shared through the file's
`local a = { ... }`. Coordinates are { [uiMapID] = { { x, y }, ... } } in 0-100.

    python3 dev/tools/coverage/att.py [path to AllTheThings] [--examples N]
"""

import argparse
import csv
import json
import math
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
DATAGEN = os.path.join(ROOT, "dev", "tools", "datagen")
HARVEST = os.path.join(DATAGEN, "harvest")
DEFAULT_ATT = "/Applications/World of Warcraft/_forever_/Interface/AddOns/AllTheThings"
CAMELOT = os.path.join("db", "Camelot", "Categories")  # ATT's database for Forever
BUILD = "1.60.1.71139"  # the client tables in datagen's cache (map sizes and names)
PATCH = 16001  # Forever 1.60.1 as ATT writes patches (awp: added, rwp: removed)
HORDE, ALLIANCE = 1, 2  # ATT's r
NEAR_YARDS = (10, 25, 50)

# Lua as data --------------------------------------------------------------------------

TOKEN = re.compile(r'''\s*(?:(--[^\n]*)|("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')|(\d+(?:\.\d+)?(?:[eE][-+]?\d+)?)'''
                   r'''|([A-Za-z_][A-Za-z0-9_]*)|(\S))''')
ESCAPES = {"n": "\n", "t": "\t", "\\": "\\", '"': '"', "'": "'", "r": "\r"}


class Table:
    """A Lua table: its list part and its named or keyed fields"""

    def __init__(self):
        self.list, self.fields = [], {}

    def get(self, key, default=None):
        return self.fields.get(key, default)


class Call:
    """A constructor call: kind ("Quest", "NPC"...: _.Create<kind>) and its arguments"""

    def __init__(self, kind, args):
        self.kind, self.args = kind, args

    def fields(self):
        last = self.args[-1] if self.args else None
        return last if isinstance(last, Table) else Table()


class Ref:
    """A name read and not known (_.OnTooltipDB.X, a function): kept as its text"""

    def __init__(self, text):
        self.text = text


def tokens(text):
    out, position = [], 0
    while position < len(text):
        match = TOKEN.match(text, position)
        if not match or match.end() == position:
            break
        position = match.end()
        comment, string, number, name, symbol = match.groups()
        if comment:
            continue
        if string is not None:
            out.append(("string", re.sub(r"\\(\d{1,3}|.)", _unescape, string[1:-1], flags=re.S)))
        elif number is not None:
            out.append(("number", float(number) if any(c in number for c in ".eE") else int(number)))
        elif name is not None:
            out.append(("name", name))
        elif symbol is not None:
            out.append(("symbol", symbol))
    return out


def _unescape(match):
    code = match.group(1)
    return chr(int(code)) if code.isdigit() else ESCAPES.get(code, code)


class Parser:
    """One expression of ATT's data: numbers, strings, tables, calls of known
    constructors, a[n] and dotted names"""

    def __init__(self, toks, constructors=None, shared=None):
        self.toks, self.i = toks, 0
        self.constructors = constructors or {}
        self.shared = shared or []

    def peek(self):
        return self.toks[self.i] if self.i < len(self.toks) else (None, None)

    def take(self, symbol=None):
        tok = self.peek()
        if symbol is not None and tok != ("symbol", symbol):
            raise ValueError("expected %r, found %r at token %d" % (symbol, tok, self.i))
        self.i += 1
        return tok

    def expression(self):
        kind, value = self.take()
        if kind in ("number", "string"):
            return value
        if (kind, value) == ("symbol", "-"):
            number = self.expression()
            return -number if isinstance(number, (int, float)) else number
        if (kind, value) == ("symbol", "{"):
            return self.table()
        if (kind, value) == ("symbol", "("):
            # (wrapper)(record): ATT adjusts a record through a function; the record is what counts
            inner = self.expression()
            self.take(")")
            if self.peek() == ("symbol", "("):
                args = self.arguments()
                return args[0] if args else None
            return inner
        if kind == "name":
            if value in ("true", "false", "nil"):
                return {"true": True, "false": False, "nil": None}[value]
            if value == "function":
                return self.skip_function()
            return self.postfix(value)
        raise ValueError("unexpected %r at token %d" % ((kind, value), self.i - 1))

    def postfix(self, name):
        text, value = name, None
        while True:
            tok = self.peek()
            if tok == ("symbol", "."):
                self.take()
                text += "." + self.take()[1]
            elif tok == ("symbol", "[") and text == "a":
                self.take()
                index = self.expression()
                self.take("]")
                value = self.shared[index - 1] if isinstance(index, int) and 0 < index <= len(self.shared) else None
                return value
            elif tok == ("symbol", "("):
                return Call(self.constructors.get(text, text), self.arguments())
            else:
                return Ref(text)

    def arguments(self):
        self.take("(")
        args = []
        while self.peek() != ("symbol", ")"):
            args.append(self.expression())
            if self.peek() == ("symbol", ","):
                self.take()
        self.take(")")
        return args

    OPENS = ("function", "if", "do", "repeat")
    CLOSES = ("end", "until")

    def skip_function(self):
        """Skips a function's code (ATT's tooltips and checks: never run)
        up to its end; it stands as a Ref"""
        depth = 1
        while depth and self.i < len(self.toks):
            kind, value = self.take()
            if kind == "name" and value in self.OPENS:
                depth += 1
            elif kind == "name" and value in self.CLOSES:
                depth -= 1
        return Ref("function")

    def table(self):
        table = Table()
        while self.peek() != ("symbol", "}"):
            kind, value = self.peek()
            if (kind, value) == ("symbol", "["):
                self.take()
                key = self.expression()
                self.take("]")
                self.take("=")
                table.fields[key] = self.expression()
            elif kind == "name" and self.toks[self.i + 1:self.i + 2] == [("symbol", "=")]:
                self.i += 2
                table.fields[value] = self.expression()
            else:
                table.list.append(self.expression())
            if self.peek()[1] in (",", ";"):
                self.take()
        self.take("}")
        return table


LOCALS = re.compile(r"^local ([A-Za-z_][\w,]*)=(_\.Create\w+(?:,_\.\w+)*);?$", re.M)
SHARED = re.compile(r"^local a=", re.M)
CATEGORY = re.compile(r"categories\.(\w+)=")


def read_category(text):
    """The trees of one category file: [(name, tree)], [] for a hidden one
    (never implemented, unsorted: OnBuildHiddenDataCache)"""
    if "OnBuildHiddenDataCache" in text:
        return []
    constructors = {}
    for match in LOCALS.finditer(text):
        names, values = match.group(1).split(","), match.group(2).split(",")
        for name, value in zip(names, values):
            if value.startswith("_.Create"):
                constructors[name] = value[len("_.Create"):]
    shared = []
    found = SHARED.search(text)
    if found:
        parser = Parser(tokens(text[found.end():text.index("\n", found.end())]))
        parser.take("{")
        shared = parser.table().list
    out = []
    for match in CATEGORY.finditer(text):
        parser = Parser(tokens(text[match.end():]), constructors, shared)
        out.append((match.group(1), parser.expression()))
    return out


# What ATT knows ------------------------------------------------------------------------


def _ids(value):
    if isinstance(value, Table):
        return [v for v in value.list if isinstance(v, int) and v > 0]
    return []


def _coords(value):
    """{ uiMapID: [(x, y), ...] } in 0..1"""
    out = {}
    if not isinstance(value, Table):
        return out
    for ui_map, points in value.fields.items():
        if not isinstance(ui_map, int) or not isinstance(points, Table):
            continue
        for point in points.list:
            if isinstance(point, Table) and len(point.list) >= 2:
                x, y = point.list[0], point.list[1]
                if isinstance(x, (int, float)) and isinstance(y, (int, float)) and 0 <= x <= 100 and 0 <= y <= 100:
                    out.setdefault(ui_map, []).append((x / 100, y / 100))
    return out


def unavailable(fields):
    """True for what isn't in the game now: never implemented or removed (u 1,
    2), removed by a patch (rwp) or added by a later one (awp)"""
    u, rwp, awp = fields.get("u"), fields.get("rwp"), fields.get("awp")
    return u in (1, 2) or (isinstance(rwp, int) and rwp <= PATCH) or (isinstance(awp, int) and awp > PATCH)


KINDS = {"Quest": "quests", "NPC": "npcs", "Item": "items"}


LORE_NAME = re.compile(r"^((?:The )?[A-Z][\w'\-]*(?: [A-Z:][\w'\-:]*)*) (?:is|was|are|were|lies|sits|stands)\b")


def _instance_places(fields):
    """How to name an ATT instance: the area IDs (zoneTextAreaID[s]) and maps
    (mapID, maps, coords) it names, and the name its lore starts with ("Dire
    Maul is a three-wing instance...": the client's tables lack dungeon maps)"""
    areas = [fields.get("zoneTextAreaID")] + _ids(fields.get("zoneTextAreaIDs"))
    maps = [m for m in [fields.get("mapID")] if isinstance(m, int)] + _ids(fields.get("maps"))
    maps += sorted(_coords(fields.get("coords")))
    lore = fields.get("lore") if isinstance(fields.get("lore"), str) else None
    named = LORE_NAME.match(lore) if lore else None
    return {"areas": [a for a in areas if isinstance(a, int) and a > 0], "maps": maps,
            "name": named.group(1) if named else None, "lore": lore}


def _merge_places(old, new):
    """The same instance named in several places: what each adds"""
    for key in ("areas", "maps"):
        old[key] += [v for v in new[key] if v not in old[key]]
    for key in ("name", "lore"):
        old[key] = old[key] or new[key]


def collect(trees):
    """{ "quests"|"npcs"|"items": { id: record }, "instances": { id: places } }
    from ATT's trees ([(category, tree)], or trees alone). A record: zones (the
    ATT maps it is under or placed on), instances (the dungeons or raids it is
    under), categories (ATT's category files it is in), coords, qgs, before,
    lvl, side, forever (added for Forever: awp), unavailable. The same ID
    found in several places is merged."""
    found = {kind: {} for kind in KINDS.values()}
    found["instances"] = {}

    def record(kind, rid):
        return found[kind].setdefault(rid, {"zones": set(), "instances": set(), "categories": set(), "coords": {},
                                            "qgs": set(), "before": set(), "lvl": None, "side": None,
                                            "forever": False, "unavailable": True})

    def place(r, zone, inst, category):
        if zone:
            r["zones"].add(zone)
        if inst:
            r["instances"].add(inst)
        if category:
            r["categories"].add(category)

    def visit(node, zone, gone, inst, category):
        if isinstance(node, Table):
            for child in node.list:
                visit(child, zone, gone, inst, category)
            for child in node.fields.values():
                if isinstance(child, (Table, Call)):
                    visit(child, zone, gone, inst, category)
            return
        if not isinstance(node, Call):
            return
        fields = node.fields()
        rid = node.args[0] if node.args and isinstance(node.args[0], int) else None
        if node.kind == "Map" and rid:
            zone = rid
        if node.kind == "Instance" and rid:
            inst = rid
            places = _instance_places(fields)
            if rid in found["instances"]:
                _merge_places(found["instances"][rid], places)
            else:
                found["instances"][rid] = places
        gone = gone or unavailable(fields)
        kind = KINDS.get(node.kind)
        if kind and rid and rid > 0:
            r = record(kind, rid)
            place(r, zone, inst, category)
            for ui_map, points in _coords(fields.get("coords")).items():
                r["coords"].setdefault(ui_map, []).extend(points)
                r["zones"].add(ui_map)
            r["qgs"].update(_ids(fields.get("qgs")))
            r["before"].update(_ids(fields.get("sourceQuests")))
            if r["lvl"] is None and isinstance(fields.get("lvl"), int):
                r["lvl"] = fields.get("lvl")
            if r["side"] is None and fields.get("r") in (HORDE, ALLIANCE):
                r["side"] = fields.get("r")
            r["forever"] = r["forever"] or fields.get("awp") == PATCH
            r["unavailable"] = r["unavailable"] and gone  # available anywhere: available
        # NPCs named by other records: givers, creatures that drop something
        for field in ("qgs", "crs"):
            for npc in _ids(fields.get(field)):
                r = record("npcs", npc)
                r["unavailable"] = r["unavailable"] and gone
                place(r, zone, inst, category)
        for child in fields.list:
            visit(child, zone, gone, inst, category)
        for key, child in fields.fields.items():
            if key not in ("coords", "sym") and isinstance(child, (Table, Call)):
                visit(child, zone, gone, inst, category)

    for tree in trees:
        category, tree = tree if isinstance(tree, tuple) else (None, tree)
        visit(tree, None, False, None, category)
    return found


def read_att(path):
    folder = os.path.join(path, CAMELOT)
    if not os.path.isdir(folder):
        sys.exit("AllTheThings' Forever database is not at %s\n"
                 "Pass the AllTheThings folder: python3 dev/tools/coverage/att.py <path>" % folder)
    trees = []
    for name in sorted(os.listdir(folder)):
        if name.endswith(".lua"):
            with open(os.path.join(folder, name), encoding="utf-8") as source:
                trees.extend((name[:-len(".lua")], tree) for _, tree in read_category(source.read()))
    return collect(trees)


# What we recorded ----------------------------------------------------------------------


def _rows(name):
    path = os.path.join(HARVEST, name)
    if not os.path.exists(path):
        return []
    with open(path, encoding="utf-8", newline="") as source:
        return list(csv.DictReader(source))


def _int(value):
    try:
        return int(value)
    except (TypeError, ValueError):
        return None


def _seen(text):
    """[(uiMapID, x, y)] of a "map:x:y:hash map:x:y:hash" field"""
    out = []
    for part in (text or "").split():
        bits = part.split(":")
        if len(bits) >= 3 and _int(bits[0]):
            try:
                out.append((int(bits[0]), float(bits[1]), float(bits[2])))
            except ValueError:
                pass
    return out


def _json(text):
    try:
        return json.loads(text) if text else None
    except ValueError:
        return None


def read_ours():
    """What our harvest CSVs know: quests { id: { level, givers, next } },
    npc_spots { npc: [(uiMapID, x, y)] } (NPCs that stand still: talked to,
    quest givers and enders), npcs and items (every ID recorded)"""
    quests, spots, npcs, items = {}, {}, set(), set()

    def spot(npc, ui_map, x, y):
        if npc and ui_map:
            spots.setdefault(npc, []).append((ui_map, x, y))

    for row in _rows("quests.csv"):
        qid = _int(row.get("quest"))
        if not qid:
            continue
        q = quests.setdefault(qid, {"level": None, "givers": set(), "next": None})
        q["level"] = q["level"] or _int(row.get("level"))
        q["next"] = q["next"] or _int(row.get("next"))
        for role in ("givers", "enders"):
            for who in _json(row.get(role)) or []:
                if isinstance(who, dict) and who.get("kind") == "npc" and _int(who.get("id")):
                    npcs.add(int(who["id"]))
                    if role == "givers":
                        q["givers"].add(int(who["id"]))
                    for ui_map, x, y in _seen(who.get("seen")):
                        spot(int(who["id"]), ui_map, x, y)
        for field in ("rewards", "choices", "required", "provided"):
            for pair in _json(row.get(field)) or []:
                if isinstance(pair, list) and pair and _int(pair[0]):
                    items.add(int(pair[0]))
    for row in _rows("npcs.csv"):
        npc = _int(row.get("npc"))
        if npc:
            npcs.add(npc)
            for ui_map, x, y in _seen(row.get("seen")) or []:
                spot(npc, ui_map, x, y)
            try:
                spot(npc, _int(row.get("uiMap")), float(row["x"]), float(row["y"]))
            except (KeyError, TypeError, ValueError):
                pass
    for name in ("creature_kills.csv", "creature_sightings.csv", "creature_areas.csv", "trainer_spells.csv"):
        npcs.update(n for n in (_int(row.get("npc")) for row in _rows(name)) if n)
    for row in _rows("vendor_items.csv"):
        npcs.update(n for n in [_int(row.get("npc"))] if n)
        items.update(i for i in [_int(row.get("item"))] if i)
    for name in ("item_drops.csv", "item_drop_points.csv", "quest_item_drops.csv"):
        for row in _rows(name):
            items.update(i for i in [_int(row.get("item"))] if i)
            if row.get("source") == "npc":
                npcs.update(n for n in [_int(row.get("sourceID"))] if n)
    return {"quests": quests, "npc_spots": spots, "npcs": npcs, "items": items}


# The comparison ------------------------------------------------------------------------


def totals(att, ours):
    """{ kind: (ours, ATT's available, both, only ATT, only ours) }"""
    out = {}
    for kind, mine in (("quests", set(ours["quests"])), ("npcs", ours["npcs"]), ("items", ours["items"])):
        theirs = {rid for rid, r in att[kind].items() if not r["unavailable"]}
        out[kind] = (len(mine), len(theirs), len(mine & theirs), len(theirs - mine), len(mine - set(att[kind])))
    return out


def place_of(r):
    """Where a record goes in the lists: ("zone", uiMapID), else ("instance",
    ATT's instance ID), else ("category", ATT's category), else ("none", 0)"""
    for kind in ("zones", "instances", "categories"):
        if r[kind]:
            return (kind[:-1] if kind != "categories" else "category", sorted(r[kind])[0])
    return ("none", 0)


def gaps_by_zone(att, ours, kind, side=None):
    """[(place, [ids])] of what only ATT has (available, for this side or
    both), the places with most first (place_of)"""
    mine = set(ours["quests"]) if kind == "quests" else ours[kind]
    zones = {}
    for rid, r in att[kind].items():
        if rid in mine or r["unavailable"] or (side and r["side"] not in (None, side)):
            continue
        zones.setdefault(place_of(r), []).append(rid)
    return sorted(((zone, sorted(ids)) for zone, ids in zones.items()), key=lambda z: (-len(z[1]), str(z[0])))


def forever_gaps(att, ours):
    """Quests added for Forever (awp) that we haven't recorded, available ones"""
    return sorted(rid for rid, r in att["quests"].items()
                  if r["forever"] and not r["unavailable"] and rid not in ours["quests"])


def nearest(ours_points, att_coords, yards):
    """The shortest distance in yards between one of our points and one of
    ATT's on the same map, or None when they share no map of known size"""
    best = None
    for ui_map, x, y in ours_points:
        for ax, ay in att_coords.get(ui_map, []):
            d = yards(ui_map, x, y, ax, ay)
            if d is not None and (best is None or d < best):
                best = d
    return best


def positions(att, ours, yards):
    """[(npc, yards)] for the NPCs both place on the same map, worst first"""
    out = []
    for npc, points in ours["npc_spots"].items():
        r = att["npcs"].get(npc)
        if r and r["coords"]:
            d = nearest(points, r["coords"], yards)
            if d is not None:
                out.append((npc, d))
    return sorted(out, key=lambda p: -p[1])


def givers(att, ours):
    """{ "same", "overlap", "different": [(quest, ours, ATT's)] } for quests both name givers of"""
    out = {"same": [], "overlap": [], "different": []}
    for qid, q in ours["quests"].items():
        r = att["quests"].get(qid)
        if not (r and r["qgs"] and q["givers"]):
            continue
        mine, theirs = q["givers"], r["qgs"]
        kind = "same" if mine == theirs else "overlap" if mine & theirs else "different"
        out[kind].append((qid, sorted(mine), sorted(theirs)))
    return out


def chains(att, ours):
    """{ "agree", "missing", "other": [(quest before, quest after, ATT's before)] }
    for each of our "A then B" links where ATT knows B: agree when ATT lists A
    before B, missing when it lists none, other when it lists others"""
    out = {"agree": [], "missing": [], "other": []}
    for qid, q in ours["quests"].items():
        after = q["next"]
        r = att["quests"].get(after) if after else None
        if not r:
            continue
        kind = "agree" if qid in r["before"] else "missing" if not r["before"] else "other"
        out[kind].append((qid, after, sorted(r["before"])))
    return out


def levels(att, ours):
    """[(quest, ours, ATT's)] for quests both give a level"""
    out = []
    for qid, q in ours["quests"].items():
        r = att["quests"].get(qid)
        if r and r["lvl"] and q["level"]:
            out.append((qid, q["level"], r["lvl"]))
    return out


# The report ----------------------------------------------------------------------------


def _share(part, whole):
    return "%d of %d (%d%%)" % (part, whole, round(100 * part / whole)) if whole else "none to compare"


CATEGORY_NAMES = {"WorldDrops": "World drops", "ExpansionFeatures": "Expansion features",
                  "WorldEvents": "World events", "PVP": "PvP"}


def place_name(place, names, areas=None, instances=None, dungeons=()):
    """A place of place_of as the report shows it. A dungeon: by its area, else
    the name its lore starts with, else the first of the client's dungeon
    names (dungeons) its lore says, else its ATT ID"""
    kind, key = place
    if kind == "zone":
        return names.get(key, "map %d" % key)
    if kind == "instance":
        where = (instances or {}).get(key) or {}
        for area in where.get("areas", []):
            if (areas or {}).get(area):
                return "%s (dungeon)" % areas[area]
        if where.get("name"):
            return "%s (dungeon)" % where["name"]
        lore = where.get("lore") or ""
        said = sorted((lore.find(name), name) for name in dungeons if name and name in lore)
        if said:
            return "%s (dungeon)" % said[0][1]
        return "dungeon %d (ATT)" % key
    if kind == "category":
        return "%s (no map)" % CATEGORY_NAMES.get(key, key)
    return "no zone"


def report(att, ours, yards, names, examples=5, out=print, areas=None, dungeons=()):
    out("MapScout <-> AllTheThings (Forever) - a list of what to record, never a data source\n")
    out("TOTALS  (ATT: only what is in the game now)")
    out("  %-7s %8s %8s %8s %10s %10s" % ("", "ours", "ATT", "both", "only ATT", "only ours"))
    for kind, row in totals(att, ours).items():
        out("  %-7s %8d %8d %8d %10d %10d" % ((kind,) + row))

    for kind in ("quests", "npcs", "items"):
        zones = gaps_by_zone(att, ours, kind)
        out("\nWHAT WE LACK: %s, by place: zone, dungeon or ATT category (%d places)" % (kind, len(zones)))
        for zone, ids in zones[:15]:
            shown = ", ".join(str(i) for i in ids[:examples])
            name = place_name(zone, names, areas, att.get("instances"), dungeons)
            out("  %5d  %-36s %s%s" % (len(ids), name[:36], shown, ", ..." if len(ids) > examples else ""))
        if len(zones) > 15:
            out("  ... and %d more places" % (len(zones) - 15))

    lacking = forever_gaps(att, ours)
    out("\nFOREVER-ONLY QUESTS WE LACK (added for Forever): %d" % len(lacking))
    for qid in lacking[:40]:
        r = att["quests"][qid]
        side = {HORDE: "Horde", ALLIANCE: "Alliance"}.get(r["side"], "both")
        out("  %6d  %-8s %s" % (qid, side, place_name(place_of(r), names, areas, att.get("instances"), dungeons)))
    if len(lacking) > 40:
        out("  ... and %d more" % (len(lacking) - 40))

    out("\nHOW OFTEN ATT AGREES WITH WHAT WE RECORDED")
    spots = positions(att, ours, yards)
    out("  NPC positions (the nearest of its points to ours, same map): %d NPCs" % len(spots))
    for near in NEAR_YARDS:
        out("    within %2d yards: %s" % (near, _share(sum(1 for _, d in spots if d <= near), len(spots))))
    if spots:
        middle = sorted(d for _, d in spots)[len(spots) // 2]
        out("    median: %d yards; farthest: %s" % (middle, ", ".join("%d (%d yd)" % (n, d) for n, d in spots[:examples])))

    who = givers(att, ours)
    total = sum(len(v) for v in who.values())
    out("  Quest givers: %d quests" % total)
    out("    the same:      %s" % _share(len(who["same"]), total))
    out("    some in common: %s" % _share(len(who["overlap"]), total))
    out("    different:     %s%s" % (_share(len(who["different"]), total), "".join(
        "\n      quest %d: ours %s, ATT %s" % d for d in who["different"][:examples])))

    links = chains(att, ours)
    total = sum(len(v) for v in links.values())
    out("  Quests before (our \"A then B\" against ATT's quests before B): %d links" % total)
    out("    ATT lists A:      %s" % _share(len(links["agree"]), total))
    out("    ATT lists none:   %s" % _share(len(links["missing"]), total))
    out("    ATT lists others: %s%s" % (_share(len(links["other"]), total), "".join(
        "\n      %d then %d: ATT says before it %s" % d for d in links["other"][:examples])))

    lv = levels(att, ours)
    out("  Quest level (ours: the quest's level; ATT's lvl may be the level needed to take it): %d quests" % len(lv))
    out("    the same:       %s" % _share(sum(1 for _, a, b in lv if a == b), len(lv)))
    out("    within 2:       %s" % _share(sum(1 for _, a, b in lv if abs(a - b) <= 2), len(lv)))
    out("    ATT's at or below ours (fits a level needed): %s" % _share(sum(1 for _, a, b in lv if b <= a), len(lv)))
    far = sorted(lv, key=lambda v: -abs(v[1] - v[2]))[:examples]
    if far:
        out("    farthest: %s" % ", ".join("quest %d (ours %d, ATT %d)" % v for v in far))


def map_tools():
    """yards(uiMap, x1, y1, x2, y2), { uiMapID: name }, { areaID: name } and
    the names of dungeons and raids (Map, InstanceType 1 and 2) from datagen's
    cached client tables; without them distances can't be measured (None) and
    places show their IDs"""
    sys.path.insert(0, DATAGEN)
    try:
        from geo import Maps
        from wago import Tables
        tables = Tables(BUILD, os.path.join(DATAGEN, ".cache"))
        maps = Maps(tables.rows("UiMap"), tables.rows("UiMapAssignment"))
        areas = {int(row["ID"]): row["AreaName_lang"] for row in tables.rows("AreaTable")}
        dungeons = sorted({row["MapName_lang"] for row in tables.rows("Map") if row["InstanceType"] in ("1", "2")})
        return maps.yards, maps.names, areas, dungeons
    except Exception as problem:  # noqa: BLE001 - the report still says what it can
        print("(no map sizes: %s; run the generator once to cache the client tables)" % problem, file=sys.stderr)
        return (lambda *_: None), {}, {}, []


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("att", nargs="?", default=DEFAULT_ATT, help="the AllTheThings addon folder")
    parser.add_argument("--examples", type=int, default=5, help="IDs shown per line")
    args = parser.parse_args(argv)
    att = read_att(args.att)
    yards, names, areas, dungeons = map_tools()
    report(att, read_ours(), yards, names, args.examples, areas=areas, dungeons=dungeons)


if __name__ == "__main__":
    main()
