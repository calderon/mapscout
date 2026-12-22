"""Where creatures are killed (#241): what the recorder noted in the game
(Core/RecorderKills.lua, kept by the harvest mode in MapScout's SavedVariables
as "kills"), brought into harvest/creature_kills.csv, and the areas the
generator makes of them (harvest/creature_areas.csv), for the search and the
quest objective icons (#192).

creature_kills.csv: one row per creature and place, as the game keeps them (a
creature killed many times leaves a spread of points). Importing again adds
new rows and, to a known one, the quests and names it lacked.
  key         the recorder's key ("116:1429:697:775")
  npc, name   the creature's NPC ID and its name in the client's language
              (locale)
  level       its level, when the game told it
  quests      the kill objectives that name it, "quest:objective"
              space-separated ("7:1 83:2")
  uiMap, x, y where the player stood at the kill
  reaction    hostile (attacks on sight) or neutral (only fights back), when
              the game told it (empty for kills recorded before #302)

creature_sightings.csv (#78, #265): where rares and world bosses were seen,
and creatures the player reached as their focus (Core/RecorderSightings.lua,
kept as "sightings"), one row per creature and place, as kills, plus rank
(rare, rareelite or worldboss; empty for any other) and radius (the yards it
may be off: 10 for the focus, empty for a nameplate, which shows up to ~40
yards away); no quests. x, y are where the player stood.

creature_areas.csv: for each creature and map, the points closer than
questitems.AREA_YARDS to each other (also through others) make a group; a
group of at least questitems.MIN_POINTS is an area, its outline the convex hull
of its points widened by questitems.MARGIN_YARDS, as for quest items. A
smaller group stays as points, one row each.
  npc, uiMap, kind ("area" or "point"), quests, points (how many points made
  it), outline ("x:y x:y ...", 0..1)

The pack's Creatures.lua (#246): for each creature of creature_areas.csv, its
names (in each language some kill was recorded in, the most common spelling),
the quests that ask to kill it, its rank (rare, rareelite or worldboss: what
most of its sightings say), its reaction (hostile when most of its kills
with one say so, else neutral; none when no kill told it), and its areas
(outlines) and single points.
A typo in the game's own name is fixed by hand in manual/creature_names.csv
(with its sources): the pack shows the fixed name and keeps the game's
spelling as a search word ("also").
"""

import csv
import math
import os

import lua
import questitems
from geo import to_int
from questitems import AREA_YARDS, MIN_POINTS, groups, outline
import harvest

KILLS = ["key", "npc", "locale", "name", "level", "quests", "uiMap", "x", "y", "reaction"]
REACTIONS = ("hostile", "neutral")
SIGHTINGS = ["key", "npc", "locale", "name", "level", "rank", "reaction", "uiMap", "x", "y", "radius"]
RANKS = ("rare", "rareelite", "worldboss")  # in this order, a tie takes the last
AREAS = ["npc", "uiMap", "kind", "quests", "points", "outline"]

_num = questitems._num


def _list(value):
    if isinstance(value, dict):
        return [value[k] for k in sorted(value)]
    return list(value or [])


def _objective_key(text):
    quest, _, index = str(text).partition(":")
    return int(quest), int(index or 0)


def _quests(text):
    return sorted({q for q in str(text or "").split() if ":" in q}, key=_objective_key)


def _quests_text(quests):
    return " ".join(sorted(set(quests), key=_objective_key))


def from_saved(saved):
    """{key: row} of the harvest's "kills" table."""
    out = {}
    for key, d in (saved or {}).items():
        if not isinstance(d, dict) or not d.get("npc") or d.get("map") is None or d.get("x") is None \
                or d.get("y") is None:
            continue
        out[str(key)] = {
            "key": str(key), "npc": int(d["npc"]), "locale": d.get("locale") or "", "name": d.get("name") or "",
            "level": int(d["level"]) if d.get("level") else "",
            "quests": _quests_text(str(q) for q in _list(d.get("quests"))),
            "uiMap": int(d["map"]), "x": _num(d["x"]), "y": _num(d["y"]),
            "reaction": d.get("reaction") if d.get("reaction") in REACTIONS else ""}
    return out


def read(folder, extra=True):
    """{key: row} of harvest/creature_kills.csv and (extra) of what players agree on (#486);
    ours win"""
    out = {}
    for path in harvest.paths(folder, "creature_kills.csv", extra):
        with open(path, newline="", encoding="utf-8") as source:
            for row in csv.DictReader(source):
                out.setdefault(row["key"], row)
    return out


def write(folder, rows):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "creature_kills.csv"), "w", newline="", encoding="utf-8") as out:
        writer = csv.DictWriter(out, fieldnames=KILLS, lineterminator="\n")
        writer.writeheader()
        for row in sorted(rows.values(), key=lambda r: (int(r["npc"]), int(r["uiMap"]), r["key"])):
            writer.writerow({c: row.get(c, "") for c in KILLS})


def merge(old, new):
    """A row with what new adds to old: its quests, and names still empty."""
    if old is None:
        return dict(new)
    row = dict(old)
    row["quests"] = _quests_text(_quests(old.get("quests")) + _quests(new.get("quests")))
    for field in ("locale", "name", "level", "reaction"):
        if not row.get(field) and new.get(field):
            row[field] = new[field]
    return row


def import_saved(folder, saved):
    """Adds the harvest's kills to harvest/creature_kills.csv: (added, updated)."""
    rows = read(folder, extra=False)
    added = updated = 0
    for key, row in from_saved(saved).items():
        old = rows.get(key)
        merged = merge(old, row)
        if old is None:
            added += 1
        elif {k: str(v) for k, v in merged.items()} != {k: str(v) for k, v in old.items()}:
            updated += 1
        rows[key] = merged
    write(folder, rows)
    return added, updated


def sightings_from_saved(saved):
    """{key: row} of the harvest's "sightings" table."""
    out = {}
    for key, d in (saved or {}).items():
        if not isinstance(d, dict) or not d.get("npc") or d.get("map") is None or d.get("x") is None \
                or d.get("y") is None or d.get("rank") not in RANKS + (None, ""):
            continue
        out[str(key)] = {
            "key": str(key), "npc": int(d["npc"]), "locale": d.get("locale") or "", "name": d.get("name") or "",
            "level": int(d["level"]) if d.get("level") else "", "rank": d.get("rank") or "",
            "reaction": d.get("reaction") if d.get("reaction") in REACTIONS else "",
            "uiMap": int(d["map"]), "x": _num(d["x"]), "y": _num(d["y"]),
            "radius": int(d["radius"]) if d.get("radius") else ""}
    return out


def read_sightings(folder, extra=True):
    """{key: row} of harvest/creature_sightings.csv and (extra) of what players agree on (#486);
    ours win"""
    out = {}
    for path in harvest.paths(folder, "creature_sightings.csv", extra):
        with open(path, newline="", encoding="utf-8") as source:
            for row in csv.DictReader(source):
                out.setdefault(row["key"], row)
    return out


def write_sightings(folder, rows):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "creature_sightings.csv"), "w", newline="", encoding="utf-8") as out:
        writer = csv.DictWriter(out, fieldnames=SIGHTINGS, lineterminator="\n")
        writer.writeheader()
        for row in sorted(rows.values(), key=lambda r: (int(r["npc"]), int(r["uiMap"]), r["key"])):
            writer.writerow({c: row.get(c, "") for c in SIGHTINGS})


def import_sightings(folder, saved):
    """Adds the harvest's sightings to harvest/creature_sightings.csv:
    (added, updated). A known row only gets what it lacked."""
    rows = read_sightings(folder, extra=False)
    added = updated = 0
    for key, row in sightings_from_saved(saved).items():
        old = rows.get(key)
        if old is None:
            rows[key] = row
            added += 1
            continue
        merged = dict(old)
        for field in ("locale", "name", "level", "rank", "reaction"):
            if not merged.get(field) and row.get(field):
                merged[field] = row[field]
        if row.get("radius") and not (merged.get("radius") and int(merged["radius"]) <= int(row["radius"])):
            merged["radius"] = row["radius"]
        if {k: str(v) for k, v in merged.items()} != {k: str(v) for k, v in old.items()}:
            updated += 1
        rows[key] = merged
    write_sightings(folder, rows)
    return added, updated


def _all_rows(folder):
    """Kills and sightings: both say a creature was there."""
    return list(read(folder).values()) + list(read_sightings(folder).values())


def levels(folder):
    """{npc: [lowest, highest]}: the levels its kills and sightings recorded
    (#383); creatures with none are left out."""
    out = {}
    for row in _all_rows(folder):
        if row.get("level"):
            level = int(row["level"])
            low, high = out.get(int(row["npc"]), [level, level])
            out[int(row["npc"])] = [min(low, level), max(high, level)]
    return out


def ranks(folder):
    """{npc: rank}: what most of its sightings say (a tie: the highest of
    RANKS); creatures never seen as rares are left out."""
    counts = {}
    for row in read_sightings(folder).values():
        if row.get("rank") in RANKS:
            by = counts.setdefault(int(row["npc"]), {})
            by[row["rank"]] = by.get(row["rank"], 0) + 1
    return {npc: max(by, key=lambda r: (by[r], RANKS.index(r))) for npc, by in counts.items()}


def areas(folder, maps):
    """The rows of creature_areas.csv from creature_kills.csv and
    creature_sightings.csv. Maps whose size is not known are left out (and
    listed: the second value)."""
    by_place = {}
    for row in _all_rows(folder):
        by_place.setdefault((int(row["npc"]), int(row["uiMap"])), []).append(
            (float(row["x"]), float(row["y"]), _quests(row.get("quests"))))
    out, unknown = [], set()
    for (npc, ui_map), points in sorted(by_place.items()):
        width, height = maps.yards(ui_map, 0, 0, 1, 0), maps.yards(ui_map, 0, 0, 0, 1)
        if not width or not height:
            unknown.add(ui_map)
            continue

        def near(a, b):
            return math.hypot((a[0] - b[0]) * width, (a[1] - b[1]) * height) < AREA_YARDS

        for group in groups(points, near):
            quests = _quests_text(q for p in group for q in p[2])
            if len(group) >= MIN_POINTS:
                shape = outline([(p[0], p[1]) for p in group], width, height)
                out.append({"npc": npc, "uiMap": ui_map, "kind": "area", "quests": quests, "points": len(group),
                            "outline": " ".join("%s:%s" % (_num(x), _num(y)) for x, y in shape)})
                continue
            for p in group:
                out.append({"npc": npc, "uiMap": ui_map, "kind": "point", "quests": _quests_text(p[2]), "points": 1,
                            "outline": "%s:%s" % (_num(p[0]), _num(p[1]))})
    return out, sorted(unknown)


def write_areas(folder, rows):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "creature_areas.csv"), "w", newline="", encoding="utf-8") as out:
        writer = csv.DictWriter(out, fieldnames=AREAS, lineterminator="\n")
        writer.writeheader()
        for row in rows:
            writer.writerow({c: row.get(c, "") for c in AREAS})


def names(folder):
    """{npc: {locale: name}}: per language, the name most kills and sightings
    were recorded with (ties: the first in alphabetical order)."""
    counts = {}
    for row in _all_rows(folder):
        if row.get("locale") and row.get("name"):
            by_name = counts.setdefault(int(row["npc"]), {}).setdefault(row["locale"], {})
            by_name[row["name"]] = by_name.get(row["name"], 0) + 1
    return {npc: {locale: sorted(by_name.items(), key=lambda item: (-item[1], item[0]))[0][0]
                  for locale, by_name in by_locale.items()}
            for npc, by_locale in counts.items()}


def reactions(folder):
    """{npc: "hostile" or "neutral"}: hostile when more of its kills with a
    reaction say hostile than neutral, else neutral; creatures with none are
    left out."""
    counts = {}
    for row in _all_rows(folder):
        if row.get("reaction") in REACTIONS:
            by = counts.setdefault(int(row["npc"]), {"hostile": 0, "neutral": 0})
            by[row["reaction"]] += 1
    return {npc: "hostile" if by["hostile"] > by["neutral"] else "neutral" for npc, by in counts.items()}


def fixes(path):
    """{(npc, locale): (game's name, fixed name)} of manual/creature_names.csv;
    each row needs its sources."""
    if not os.path.exists(path):
        return {}
    with open(path, newline="", encoding="utf-8") as source:
        lines = [line for line in source if line.strip() and not line.lstrip().startswith("#")]
    found = {}
    for row in csv.DictReader(lines):
        if not (row.get("sources") or "").strip():
            raise ValueError("%s: NPC %s needs its sources" % (path, row["npc"]))
        found[(int(row["npc"]), row["locale"])] = (row["game"], row["name"])
    return found


def fixed_names(creature_names, typos):
    """({npc: {locale: name}}, {npc: [game's names]}): the names with the typos
    of manual/creature_names.csv fixed (only while the game still writes them
    so), and the game's spellings that were replaced."""
    names, also = {}, {}
    for npc, by_locale in creature_names.items():
        names[npc] = dict(by_locale)
        for locale, name in by_locale.items():
            game, fixed = typos.get((npc, locale), (None, None))
            if game == name:
                names[npc][locale] = fixed
                also.setdefault(npc, []).append(game)
    return names, also


def pack(area_rows, creature_names, also=None, reaction=None, rank=None, level=None):
    """{npc: {"names", "also", "rank", "reaction", "quests", "areas",
    "points"}} for the pack, from the rows of creature_areas.csv; creatures
    with no name are left out. also: {npc: [other spellings that find it]};
    reaction: {npc: "hostile" or "neutral"} (reactions()); rank: {npc: rank}
    (ranks())."""
    out = {}
    for row in area_rows:
        npc = int(row["npc"])
        if not creature_names.get(npc):
            continue
        creature = out.setdefault(npc, {"names": creature_names[npc], "also": sorted((also or {}).get(npc, [])),
                                        "reaction": (reaction or {}).get(npc), "rank": (rank or {}).get(npc),
                                        "levels": (level or {}).get(npc),
                                        "quests": set(), "areas": [], "points": []})
        creature["quests"].update(_objective_key(q)[0] for q in _quests(row["quests"]))
        coords = []
        for point in str(row["outline"]).split():
            x, _, y = point.partition(":")
            coords += [to_int(float(x)), to_int(float(y))]
        target = creature["areas"] if row["kind"] == "area" else creature["points"]
        target.append([int(row["uiMap"])] + coords)
    for creature in out.values():
        creature["quests"] = sorted(creature["quests"])
        creature["areas"].sort()
        creature["points"].sort()
    return out


def write_pack(path, version, date, creatures):
    """Writes Creatures.lua; returns how many creatures."""
    out = [lua.header("creatures", version, date, [
        "harvest/creature_areas.csv, harvest/creature_kills.csv (where creatures were killed) and "
        "harvest/creature_sightings.csv (where rares were seen): "
        "recorded in the game with the harvest mode",
    ])]
    out.append("local _, pack = ...\n")
    out.append("-- Built only when MapScout asks for it (see Pack.lua)")
    out.append("pack.categories.creatures = function()")
    out.append("\treturn {")
    out.append("\t\tbuild = %s," % lua.string(version))
    out.append("\t\t-- [npcID] = { names = { [locale] = name }, also = { the game's misspelt names, searchable },")
    out.append("\t\t--   reaction = \"hostile\" or \"neutral\" (none: not known),")
    out.append("\t\t--   rank = \"rare\", \"rareelite\" or \"worldboss\" (none: an ordinary one),")
    out.append("\t\t--   levels = { lowest, highest } recorded,")
    out.append("\t\t--   quests = { questID, ... },")
    out.append("\t\t--   areas = { { uiMapID, x1, y1, x2, y2, ... } } (outlines), points = { { uiMapID, x, y } } }")
    out.append("\t\t-- x, y 0-10000 on the map")
    out.append("\t\tcreatures = {")
    for npc in sorted(creatures):
        creature = creatures[npc]
        out.append("\t\t\t[%d] = {" % npc)
        out.append("\t\t\t\tnames = { %s }," % ", ".join(
            "%s = %s" % (locale, lua.string(name)) for locale, name in sorted(creature["names"].items())))
        if creature.get("also"):
            out.append("\t\t\t\talso = { %s }," % ", ".join(lua.string(n) for n in creature["also"]))
        if creature.get("levels"):
            out.append("\t\t\t\tlevels = %s," % lua.row(creature["levels"]))
        if creature.get("rank"):
            out.append("\t\t\t\trank = %s," % lua.string(creature["rank"]))
        if creature.get("reaction"):
            out.append("\t\t\t\treaction = %s," % lua.string(creature["reaction"]))
        if creature["quests"]:
            out.append("\t\t\t\tquests = %s," % lua.row(creature["quests"]))
        for field in ("areas", "points"):
            if creature[field]:
                out.append("\t\t\t\t%s = {" % field)
                for row in creature[field]:
                    out.append("\t\t\t\t\t%s," % lua.row(row))
                out.append("\t\t\t\t},")
        out.append("\t\t\t},")
    out.append("\t\t},")
    out.append("\t}")
    out.append("end")
    with open(path, "w", encoding="utf-8", newline="\n") as target:
        target.write("\n".join(out) + "\n")
    return len(creatures)
