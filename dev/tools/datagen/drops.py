"""Where items drop (#242): what the recorder noted in the game for every item
looted, not only the ones quests ask for (Core/RecorderLoot.lua, kept by the
harvest mode in MapScout's SavedVariables as "drops"), brought into
harvest/item_drop_points.csv, and the areas the generator makes of them
(harvest/item_drops.csv), so the search can tell where to get an item.

item_drop_points.csv: one row per item, source and place, as the game keeps
them. Importing again adds new rows and, to a known one, the names it lacked.
No creature name: a creature's kill (creature_kills.csv) has it, joined by the
NPC ID and the place.
  key         the recorder's key ("2589:npc:40:1429:644:621")
  item, name  the item's ID and its name in the client's language (locale)
  source      "npc" (a creature), "object" (a chest, a plant...) or "item" (a
              container opened from the bags: no place)
  sourceID    that creature's, object's or item's ID
  uiMap, x, y where the player stood when looting
  instance, difficulty  inside a dungeon or raid (#432), instead of a place:
              its ID and difficulty ID (GetInstanceInfo)

item_drops.csv: for each item, source and map, the points (also those of
quest items, questitems.py: the ones recorded before every drop was) closer than
questitems.AREA_YARDS to each other make a group, as for quest items; a group
of at least questitems.MIN_POINTS is an area (its outline the convex hull
widened by questitems.MARGIN_YARDS), a smaller one stays as points. A
container from the bags has one row without a map nor outline, and so has
each instance a source dropped it in (#432), with that instance's ID.
  item, source, sourceID, uiMap, kind ("area", "point", "container" or
  "instance"), points (how many points made it), outline ("x:y x:y ...",
  0..1), instance
"""

import csv
import math
import os

import questitems
from questitems import AREA_YARDS, MIN_POINTS, groups, outline
import harvest

POINTS = ["key", "item", "locale", "name", "source", "sourceID", "uiMap", "x", "y", "instance", "difficulty"]
AREAS = ["item", "source", "sourceID", "uiMap", "kind", "points", "outline", "instance"]

_num = questitems._num


def from_saved(saved):
    """{key: row} of the harvest's "drops" table."""
    out = {}
    for key, d in (saved or {}).items():
        if not isinstance(d, dict) or not d.get("item") or not d.get("source") or not d.get("sourceID"):
            continue
        placed = d.get("map") is not None and d.get("x") is not None and d.get("y") is not None
        out[str(key)] = {
            "key": str(key), "item": int(d["item"]), "locale": d.get("locale") or "", "name": d.get("name") or "",
            "source": d["source"], "sourceID": int(d["sourceID"]),
            "uiMap": int(d["map"]) if placed else "", "x": _num(d["x"]) if placed else "",
            "y": _num(d["y"]) if placed else ""}
        out[str(key)].update(questitems.instance_of(d))
    return out


def read(folder, extra=True):
    """{key: row} of harvest/item_drop_points.csv and (extra) of what players agree on (#486);
    ours win"""
    out = {}
    for path in harvest.paths(folder, "item_drop_points.csv", extra):
        with open(path, newline="", encoding="utf-8") as source:
            for row in csv.DictReader(source):
                out.setdefault(row["key"], row)
    return out


def _sort_key(row):
    return (int(row["item"]), row["source"], int(row["sourceID"]), str(row.get("uiMap", "")), row["key"])


def write(folder, rows):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "item_drop_points.csv"), "w", newline="", encoding="utf-8") as out:
        writer = csv.DictWriter(out, fieldnames=POINTS, lineterminator="\n")
        writer.writeheader()
        for row in sorted(rows.values(), key=_sort_key):
            writer.writerow({c: row.get(c, "") for c in POINTS})


def merge(old, new):
    """A row with what new adds to old: names still empty."""
    if old is None:
        return dict(new)
    row = dict(old)
    for field in ("locale", "name"):
        if not row.get(field) and new.get(field):
            row[field] = new[field]
    return row


def import_saved(folder, saved):
    """Adds the harvest's drops to harvest/item_drop_points.csv: (added, updated)."""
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


def loot_points(folder):
    """The loot points of item_drop_points.csv and of quest_item_drops.csv,
    once each (both have the recorder's keys)."""
    rows = dict(questitems.read(folder))
    rows.update(read(folder))
    return list(rows.values())


def areas(folder, maps):
    """The rows of item_drops.csv from item_drop_points.csv and the quest
    items' points. Maps whose size is not known are left out (and listed: the
    second value)."""
    by_place, containers, instances = {}, set(), set()
    for row in loot_points(folder):
        source = (int(row["item"]), row["source"], int(row["sourceID"]))
        if row.get("instance") not in (None, ""):
            instances.add(source + (int(row["instance"]),))  # inside a dungeon or raid: no place (#432)
            continue
        if row.get("uiMap") in (None, "") or row.get("x") in (None, ""):
            containers.add(source)  # a container opened from the bags: no place
            continue
        by_place.setdefault(source + (int(row["uiMap"]),), []).append((float(row["x"]), float(row["y"])))
    out, unknown = [], set()
    for item, source, source_id in sorted(containers):
        out.append({"item": item, "source": source, "sourceID": source_id, "uiMap": "", "kind": "container",
                    "points": 0, "outline": ""})
    for item, source, source_id, instance in sorted(instances):
        out.append({"item": item, "source": source, "sourceID": source_id, "uiMap": "", "kind": "instance",
                    "points": 0, "outline": "", "instance": instance})
    for (item, source, source_id, ui_map), points in sorted(by_place.items()):
        width, height = maps.yards(ui_map, 0, 0, 1, 0), maps.yards(ui_map, 0, 0, 0, 1)
        if not width or not height:
            unknown.add(ui_map)
            continue

        def near(a, b):
            return math.hypot((a[0] - b[0]) * width, (a[1] - b[1]) * height) < AREA_YARDS

        base = {"item": item, "source": source, "sourceID": source_id, "uiMap": ui_map}
        for group in groups(points, near):
            if len(group) >= MIN_POINTS:
                shape = outline(group, width, height)
                out.append(dict(base, kind="area", points=len(group),
                                outline=" ".join("%s:%s" % (_num(x), _num(y)) for x, y in shape)))
                continue
            for x, y in group:
                out.append(dict(base, kind="point", points=1, outline="%s:%s" % (_num(x), _num(y))))
    out.sort(key=lambda r: (r["item"], r["source"], r["sourceID"], str(r["uiMap"])))
    return out, sorted(unknown)


def write_areas(folder, rows):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "item_drops.csv"), "w", newline="", encoding="utf-8") as out:
        writer = csv.DictWriter(out, fieldnames=AREAS, lineterminator="\n")
        writer.writeheader()
        for row in rows:
            writer.writerow({c: row.get(c, "") for c in AREAS})
