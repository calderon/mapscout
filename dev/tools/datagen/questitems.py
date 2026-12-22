"""Where quest items drop (#239): what the recorder noted in the game
(Core/RecorderLoot.lua, kept by the harvest mode in MapScout's SavedVariables
as "questitems"), brought into harvest/quest_item_drops.csv, and the areas
the generator makes of them (harvest/quest_item_areas.csv), ready for the
quest objective icons (#192).

quest_item_drops.csv: one row per item, source and place, as the game keeps
them (an item looted many times leaves a spread of points). Importing again
adds new rows and, to a known one, the quests and names it lacked.
  key         the recorder's key ("2589:npc:40:1429:644:621")
  item, name  the item's ID and its name in the client's language (locale)
  quests      the quests of the log that asked for it, space-separated
  source      "npc" (a creature), "object" (a chest, a plant...) or "item" (a
              container opened from the bags: no place)
  sourceID, sourceName  that creature's, object's or item's ID and name
  uiMap, x, y where the player stood when looting
  instance, difficulty  inside a dungeon or raid (#432), instead of a place:
              its ID and difficulty ID (GetInstanceInfo)

quest_item_areas.csv: for each item and map, the points closer than
AREA_YARDS to each other (also through others: a camp, however long) make a
group, whatever their source (several kinds of creature in one camp make one
area). A group of at least MIN_POINTS is an area: its outline is the convex
hull of its points widened by MARGIN_YARDS. A smaller group stays as points,
one row each. An item found in several camps gives several areas.
  item, uiMap, kind ("area" or "point"), sources ("npc:40 object:1234"),
  quests, points (how many points made it), outline ("x:y x:y ...", 0..1)
"""

import csv
import math
import os
import harvest

DROPS = ["key", "item", "locale", "name", "quests", "source", "sourceID", "sourceName", "uiMap", "x", "y",
         "instance", "difficulty"]
AREAS = ["item", "uiMap", "kind", "sources", "quests", "points", "outline"]

AREA_YARDS = 50  # tried with real data: kobold miners of one camp were 32-77 yards apart, linked by 32 and 46
MARGIN_YARDS = 5  # how much an area's outline is widened around its points
MIN_POINTS = 3  # fewer points stay as points
CIRCLE = 8  # points around each one to widen the outline


def _list(value):
    if isinstance(value, dict):
        return [value[k] for k in sorted(value)]
    return list(value or [])


def _quests(text):
    return sorted({int(q) for q in str(text or "").split()})


def _quests_text(quests):
    return " ".join(str(q) for q in sorted(set(quests)))


def _num(value):
    return ("%.4f" % float(value)).rstrip("0").rstrip(".")


def from_saved(saved):
    """{key: row} of the harvest's "questitems" table."""
    out = {}
    for key, d in (saved or {}).items():
        if not isinstance(d, dict) or not d.get("item") or not d.get("source") or not d.get("sourceID"):
            continue
        placed = d.get("map") is not None and d.get("x") is not None and d.get("y") is not None
        out[str(key)] = {
            "key": str(key), "item": int(d["item"]), "locale": d.get("locale") or "", "name": d.get("name") or "",
            "quests": _quests_text(int(q) for q in _list(d.get("quests"))), "source": d["source"],
            "sourceID": int(d["sourceID"]), "sourceName": d.get("sourceName") or "",
            "uiMap": int(d["map"]) if placed else "", "x": _num(d["x"]) if placed else "",
            "y": _num(d["y"]) if placed else ""}
        out[str(key)].update(instance_of(d))
    return out


def instance_of(d):
    """The instance and difficulty columns of a saved record (#432): empty
    outside an instance."""
    if d.get("map") is None and d.get("instance"):
        return {"instance": int(d["instance"]), "difficulty": int(d.get("difficulty") or 0)}
    return {"instance": "", "difficulty": ""}


def read(folder, extra=True):
    """{key: row} of harvest/quest_item_drops.csv and (extra) of what players agree on (#486);
    ours win"""
    out = {}
    for path in harvest.paths(folder, "quest_item_drops.csv", extra):
        with open(path, newline="", encoding="utf-8") as source:
            for row in csv.DictReader(source):
                out.setdefault(row["key"], row)
    return out


def _sort_key(row):
    return (int(row["item"]), row["source"], int(row["sourceID"]), str(row.get("uiMap", "")), row["key"])


def write(folder, rows):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "quest_item_drops.csv"), "w", newline="", encoding="utf-8") as out:
        writer = csv.DictWriter(out, fieldnames=DROPS, lineterminator="\n")
        writer.writeheader()
        for row in sorted(rows.values(), key=_sort_key):
            writer.writerow({c: row.get(c, "") for c in DROPS})


def merge(old, new):
    """A row with what new adds to old: its quests, and names still empty."""
    if old is None:
        return dict(new)
    row = dict(old)
    row["quests"] = _quests_text(_quests(old.get("quests")) + _quests(new.get("quests")))
    for field in ("locale", "name", "sourceName"):
        if not row.get(field) and new.get(field):
            row[field] = new[field]
    return row


def import_saved(folder, saved):
    """Adds the harvest's quest items to harvest/quest_item_drops.csv:
    (added, updated)."""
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


# Areas ----------------------------------------------------------------------

def groups(points, near):
    """The points split into groups: two points closer than near(a, b) says
    are in one group, also through others. Each group keeps the points' order."""
    parent = list(range(len(points)))

    def root(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    for i in range(len(points)):
        for j in range(i + 1, len(points)):
            if near(points[i], points[j]):
                parent[root(j)] = root(i)
    out = {}
    for i, point in enumerate(points):
        out.setdefault(root(i), []).append(point)
    return [out[k] for k in sorted(out)]


def hull(points):
    """The convex hull of (x, y) points, counter-clockwise from the lowest
    (monotone chain); fewer than 3 distinct points come back as they are."""
    found = sorted(set(points))
    if len(found) < 3:
        return found

    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

    lower, upper = [], []
    for p in found:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], p) <= 0:
            lower.pop()
        lower.append(p)
    for p in reversed(found):
        while len(upper) >= 2 and cross(upper[-2], upper[-1], p) <= 0:
            upper.pop()
        upper.append(p)
    return lower[:-1] + upper[:-1]


def outline(points, width, height, margin=MARGIN_YARDS):
    """The hull of the points widened by margin yards (a map width x height
    yards across): the hull of CIRCLE points around each one."""
    around = []
    for x, y in points:
        for k in range(CIRCLE):
            angle = 2 * math.pi * k / CIRCLE
            around.append((min(1.0, max(0.0, round(x + math.cos(angle) * margin / width, 4))),
                           min(1.0, max(0.0, round(y + math.sin(angle) * margin / height, 4)))))
    return hull(around)


def areas(folder, maps):
    """The rows of quest_item_areas.csv from quest_item_drops.csv. Maps whose
    size is not known are left out (and listed: the second value)."""
    by_place = {}
    for row in read(folder).values():
        if row.get("uiMap") in (None, "") or row.get("x") in (None, ""):
            continue  # a container opened from the bags: no place
        by_place.setdefault((int(row["item"]), int(row["uiMap"])), []).append(
            (float(row["x"]), float(row["y"]), "%s:%s" % (row["source"], row["sourceID"]), _quests(row["quests"])))
    out, unknown = [], set()
    for (item, ui_map), points in sorted(by_place.items()):
        width, height = maps.yards(ui_map, 0, 0, 1, 0), maps.yards(ui_map, 0, 0, 0, 1)
        if not width or not height:
            unknown.add(ui_map)
            continue

        def near(a, b):
            return math.hypot((a[0] - b[0]) * width, (a[1] - b[1]) * height) < AREA_YARDS

        for group in groups(points, near):
            sources = " ".join(sorted({p[2] for p in group}, key=lambda s: (s.split(":")[0], int(s.split(":")[1]))))
            quests = _quests_text(q for p in group for q in p[3])
            if len(group) >= MIN_POINTS:
                shape = outline([(p[0], p[1]) for p in group], width, height)
                out.append({"item": item, "uiMap": ui_map, "kind": "area", "sources": sources, "quests": quests,
                            "points": len(group), "outline": " ".join("%s:%s" % (_num(x), _num(y)) for x, y in shape)})
                continue
            for p in group:
                out.append({"item": item, "uiMap": ui_map, "kind": "point", "sources": p[2],
                            "quests": _quests_text(p[3]), "points": 1, "outline": "%s:%s" % (_num(p[0]), _num(p[1]))})
    return out, sorted(unknown)


def write_areas(folder, rows):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "quest_item_areas.csv"), "w", newline="", encoding="utf-8") as out:
        writer = csv.DictWriter(out, fieldnames=AREAS, lineterminator="\n")
        writer.writeheader()
        for row in rows:
            writer.writerow({c: row.get(c, "") for c in AREAS})
