"""Fishing pools (#462): where players fished in a pool, as the recorder noted
it in the game (Core/RecorderOpened.lua, kept by the harvest mode in
MapScout's SavedVariables as "pools"), brought into
harvest/fishing_pools.csv, and their spawn spots in the pack's Gathering.lua
(kind "fishing").

The game tells no pool in the loot (it comes from the bobber): the pool is the
one an object tooltip named just before fishing, and the point is where the
player stood, within casting range of it (about 20 yards): approximate.
Pools have no object ID we know of, so each one is known by its name in the
language it was recorded in; its ID in the pack is made from that name
(pool_id), the same every time.

fishing_pools.csv: one row per pool and place, as the game keeps them.
  key          the recorder's key ("pool:Sagefish School:1432:409:404")
  locale, name the pool's name in the client's language
  uiMap, x, y  where the player stood when the catch came

The pack: each pool's points on a map closer than NEAR_YARDS to each other
make one spot, their average.
"""

import csv
import math
import os
import zlib

from geo import to_int
import harvest

POOLS = ["key", "locale", "name", "uiMap", "x", "y"]
NEAR_YARDS = 20  # within casting range: points of one pool closer than this are one spot


def _num(value):
    return round(float(value), 4)


def from_saved(saved):
    """{key: row} of the harvest's "pools" table."""
    out = {}
    for key, d in (saved or {}).items():
        if not isinstance(d, dict) or not d.get("name") or d.get("map") is None or d.get("x") is None \
                or d.get("y") is None:
            continue
        out[str(key)] = {"key": str(key), "locale": d.get("locale") or "", "name": d["name"], "uiMap": int(d["map"]),
                         "x": _num(d["x"]), "y": _num(d["y"])}
    return out


def read(folder, extra=True):
    """{key: row} of harvest/fishing_pools.csv and (extra) of what players agree on (#486);
    ours win"""
    out = {}
    for path in harvest.paths(folder, "fishing_pools.csv", extra):
        with open(path, newline="", encoding="utf-8") as source:
            for row in csv.DictReader(source):
                out.setdefault(row["key"], row)
    return out


def write(folder, rows):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "fishing_pools.csv"), "w", newline="", encoding="utf-8") as out:
        writer = csv.DictWriter(out, fieldnames=POOLS, lineterminator="\n")
        writer.writeheader()
        for row in sorted(rows.values(), key=lambda r: (r["name"], int(r["uiMap"]), r["key"])):
            writer.writerow({c: row.get(c, "") for c in POOLS})


def import_saved(folder, saved):
    """Adds the harvest's pools to harvest/fishing_pools.csv: (added, updated)."""
    rows = read(folder, extra=False)
    added = 0
    for key, row in from_saved(saved).items():
        if key not in rows:
            rows[key] = row
            added += 1
    write(folder, rows)
    return added, 0


def pool_id(locale, name):
    """The pool's ID in the pack: made from its name, negative so it never
    clashes with a real object's ID."""
    return -(zlib.crc32(("%s:%s" % (locale, name)).encode("utf-8")) & 0x7fffffff)


def spots(folder, maps):
    """{(locale, name): {uiMap: [(x, y), ...]}}: each pool's spawn spots per
    map, its points closer than NEAR_YARDS joined (their average). Maps whose
    size is not known keep their points as they are."""
    by_pool = {}
    for row in read(folder).values():
        key = (row["locale"], row["name"])
        by_pool.setdefault(key, {}).setdefault(int(row["uiMap"]), []).append((float(row["x"]), float(row["y"])))
    out = {}
    for key, by_map in by_pool.items():
        for ui_map, points in by_map.items():
            width, height = maps.yards(ui_map, 0, 0, 1, 0), maps.yards(ui_map, 0, 0, 0, 1)
            groups = []
            for x, y in sorted(points):
                for group in groups:
                    gx = sum(p[0] for p in group) / len(group)
                    gy = sum(p[1] for p in group) / len(group)
                    if width and height and math.hypot((x - gx) * width, (y - gy) * height) < NEAR_YARDS:
                        group.append((x, y))
                        break
                else:
                    groups.append([(x, y)])
            out.setdefault(key, {})[ui_map] = [
                (sum(p[0] for p in g) / len(g), sum(p[1] for p in g) / len(g)) for g in groups]
    return out


def add_to_pack(data, found):
    """Puts the pools (spots()) in Gathering.lua's data (opened.pack's): their
    names and, per map, kind "fishing". Returns how many pools."""
    for (locale, name), by_map in found.items():
        obj = pool_id(locale, name)
        data["names"][obj] = {locale or "enUS": name}
        for ui_map, points in by_map.items():
            target = data["maps"].setdefault(ui_map, {}).setdefault("fishing", {})
            target[obj] = [v for x, y in sorted(points) for v in (to_int(x), to_int(y))]
    return len(found)
