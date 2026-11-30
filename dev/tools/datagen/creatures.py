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

creature_areas.csv: for each creature and map, the points closer than
questitems.AREA_YARDS to each other (also through others) make a group; a
group of at least questitems.MIN_POINTS is an area, its outline the convex hull
of its points widened by questitems.MARGIN_YARDS, as for quest items. A
smaller group stays as points, one row each.
  npc, uiMap, kind ("area" or "point"), quests, points (how many points made
  it), outline ("x:y x:y ...", 0..1)
"""

import csv
import math
import os

import questitems
from questitems import AREA_YARDS, MIN_POINTS, groups, outline

KILLS = ["key", "npc", "locale", "name", "level", "quests", "uiMap", "x", "y"]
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
            "uiMap": int(d["map"]), "x": _num(d["x"]), "y": _num(d["y"])}
    return out


def read(folder):
    path = os.path.join(folder, "creature_kills.csv")
    if not os.path.exists(path):
        return {}
    with open(path, newline="", encoding="utf-8") as source:
        return {row["key"]: row for row in csv.DictReader(source)}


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
    for field in ("locale", "name", "level"):
        if not row.get(field) and new.get(field):
            row[field] = new[field]
    return row


def import_saved(folder, saved):
    """Adds the harvest's kills to harvest/creature_kills.csv: (added, updated)."""
    rows = read(folder)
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


def areas(folder, maps):
    """The rows of creature_areas.csv from creature_kills.csv. Maps whose size
    is not known are left out (and listed: the second value)."""
    by_place = {}
    for row in read(folder).values():
        by_place.setdefault((int(row["npc"]), int(row["uiMap"])), []).append(
            (float(row["x"]), float(row["y"]), _quests(row["quests"])))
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
