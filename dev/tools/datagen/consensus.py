"""Consensus among players' contributions (#177): two players never record
the same position for the same NPC, so their reports are grouped, not
matched exactly.

Reports of one thing (KEYS: an NPC on a map; a guard's answer by map, words
and place name; ...) closer than YARDS to each other are one group (a chain:
each within YARDS of another), measured in yards on that map (its size from
the client's tables), not as a share of the map. A group becomes data only
when at least MIN_CONTRIBUTORS different players (their anonymous IDs) are
in it; its point is the median of the players' points (each player's own
median first, so one who reported it many times weighs as one). An NPC with
several groups with enough players (several spawns, a patrol) keeps all of
them. The rest, and anything on a map of unknown size, is left for review.

Our own harvest wins: a group of something the harvest already has there
(within YARDS; a dungeon's entrance, anywhere) adds nothing.

NPCs (#638): every place a player talked to one counts (its report's
"seen", not only its main point). An NPC with two places of the same spawn
farther apart than roams.FAR_YARDS on a map, from one player or several,
walks a route: two players rarely meet it on the same spot, so it is agreed
when MIN_CONTRIBUTORS players reported it on that map, wherever, with all
their places (and spawns) in "seen", so the generator marks it as walking
(roams.py). Places of different spawns are never compared: NPCs that share
an ID (every Ironforge mountaineer) stand still each on its spot.
"""

import statistics
from collections import Counter, OrderedDict

import roams

MIN_CONTRIBUTORS = 2

# Yards within which two reports are the same place, as Core/PackCheck.lua
YARDS = {"npcs": 10, "objects": 10, "directions": 10, "entrances": 20, "graveyards": 20, "sightings": 10}

# What makes two reports about the same thing, per harvest file
KEYS = {
    "npcs": lambda r: (str(r["npc"]), int(r["uiMap"])),
    "objects": lambda r: (r.get("service", ""), str(r.get("object") or ""), int(r["uiMap"])),
    "entrances": lambda r: (str(r["instance"]), int(r["uiMap"])),
    "directions": lambda r: (int(r["uiMap"]), r.get("locale", ""), r.get("asked", ""), r.get("name", "")),
    "graveyards": lambda r: (int(r["uiMap"]),),
    "sightings": lambda r: (str(r["npc"]), int(r["uiMap"])),  # rares and world bosses (#486)
}

# Fields that are not the place: the most common value in a group wins
POSITION = ("uiMap", "x", "y", "seen", "contributor", "at", "key")


def groups(rows, yards, distance):
    """Chains of rows (all on one map) closer than yards: [[row, ...]], or
    None when the map's size isn't known"""
    out = []
    for row in rows:
        near = []
        for group in out:
            for other in group:
                apart = distance(int(row["uiMap"]), float(other["x"]), float(other["y"]), float(row["x"]),
                                 float(row["y"]))
                if apart is None:
                    return None
                if apart <= yards:
                    near.append(group)
                    break
        merged = [row]
        for group in near:
            merged += group
            out.remove(group)
        out.append(merged)
    return out


def middle(group):
    """(x, y): the median of each player's median"""
    by_player = OrderedDict()
    for row in group:
        by_player.setdefault(row["contributor"], []).append((float(row["x"]), float(row["y"])))
    xs = [statistics.median(p[0] for p in points) for points in by_player.values()]
    ys = [statistics.median(p[1] for p in points) for points in by_player.values()]
    return round(statistics.median(xs), 4), round(statistics.median(ys), 4)


def _common(group, field):
    values = Counter(str(r.get(field, "")) for r in group if str(r.get(field, "")) != "")
    if not values:
        return ""
    return sorted(values.items(), key=lambda item: (-item[1], item[0]))[0][0]


def _summary(group):
    row = {field: _common(group, field) for field in group[0] if field not in POSITION}
    row["uiMap"] = int(group[0]["uiMap"])
    row["x"], row["y"] = middle(group)
    return row


def _near_ours(name, key, point, ours, distance):
    """Whether the harvest already has this thing there"""
    yards = YARDS[name]
    for row in ours:
        if name == "npcs" and str(row.get("npc")) != key[0]:
            continue
        if name == "entrances":
            if str(row.get("instance")) == key[0]:
                return True  # the harvest's entries of a dungeon win, wherever
            continue
        if name != "npcs" and KEYS[name](row) != key:
            continue
        places = [(int(row["uiMap"]), float(row["x"]), float(row["y"]))]
        if name == "npcs":
            places += [(m, x, y) for m, x, y, _ in _seen(row.get("seen"))]
        for ui_map, x, y in places:
            if ui_map == point[0]:
                apart = distance(ui_map, x, y, point[1], point[2])
                if apart is not None and apart <= yards:
                    return True
    return False


def _seen(text):
    out = []
    for part in (text or "").split():
        fields = part.split(":")
        if len(fields) >= 3:
            out.append((int(fields[0]), float(fields[1]), float(fields[2]), fields[3] if len(fields) > 3 else ""))
    return out


def places(row):
    """[(uiMap, x, y, spawn)] of an NPC's report on its map: its main point
    and every place in its "seen" on that map, each once"""
    ui_map = int(row["uiMap"])
    found = [(ui_map, float(row["x"]), float(row["y"]), "")]
    for spot in _seen(row.get("seen")):
        if spot[0] == ui_map:
            found.append(spot)
    out = []
    for spot in found:
        if not any(o[:3] == spot[:3] and (o[3] == spot[3] or not spot[3]) for o in out):
            out = [o for o in out if not (o[:3] == spot[:3] and not o[3])] + [spot]
    return out


def walks(found, distance):
    """Whether two places of the same spawn are farther apart than
    roams.FAR_YARDS"""
    for i, a in enumerate(found):
        for b in found[i + 1:]:
            if a[3] and a[3] == b[3] and a[0] == b[0]:
                apart = distance(a[0], a[1], a[2], b[1], b[2])
                if apart is not None and apart > roams.FAR_YARDS:
                    return True
    return False


def _walking(key, rows, ours, distance, minimum):
    """(agreed (players, row, places) or None, review row or None) of an
    NPC who walks a route on a map"""
    found = []
    for row in rows:
        found += [spot for spot in places(row) if spot not in found]
    players = len({r["contributor"] for r in rows})
    for row in ours:
        if str(row.get("npc")) == key[0] and (int(row["uiMap"]) == key[1]
                                            or any(s[0] == key[1] for s in _seen(row.get("seen")))):
            return None, None  # ours wins: it has it on that map
    if players < minimum:
        return None, _review("npcs", key, rows, "walks a route: only %d of %d players" % (players, minimum))
    return (players, _summary(rows), found), None


def agree(name, rows, ours, distance, minimum=None):
    """([agreed row], [review row]) of one harvest file's reports. Agreed
    rows have that file's columns (key "contrib:..."; an NPC's own ID, one
    row per NPC with every agreed place in "seen"); ours: the harvest's rows"""
    minimum = MIN_CONTRIBUTORS if minimum is None else minimum
    by_key = OrderedDict()
    for row in rows:
        by_key.setdefault(KEYS[name](row), []).append(row)
    agreed, review, npcs = [], [], OrderedDict()
    for key in sorted(by_key, key=str):
        reports = by_key[key]
        if name == "npcs":
            if walks([spot for row in reports for spot in places(row)], distance):
                found, left = _walking(key, reports, ours, distance, minimum)
                if found:
                    npcs.setdefault(key[0], []).append(found)
                if left:
                    review.append(left)
                continue
            # every place a player talked to it is a report of its own
            reports = [dict(row, x=spot[1], y=spot[2]) for row in reports for spot in places(row)]
        found = groups(reports, YARDS[name], distance)
        if found is None:
            for row in by_key[key]:
                review.append(_review(name, key, [row], "map size unknown"))
            continue
        for group in sorted(found, key=lambda g: (-len({r["contributor"] for r in g}), middle(g))):
            players = len({r["contributor"] for r in group})
            row = _summary(group)
            if _near_ours(name, key, (row["uiMap"], row["x"], row["y"]), ours, distance):
                continue
            if players < minimum:
                review.append(_review(name, key, group, "only %d of %d players" % (players, minimum)))
                continue
            if name == "npcs":
                npcs.setdefault(key[0], []).append((players, row, [(row["uiMap"], row["x"], row["y"], "")]))
                continue
            row["key"] = "contrib:" + ":".join(str(k) for k in key) + ":%.4f:%.4f" % (row["x"], row["y"])
            row["at"] = 0
            agreed.append(row)
    for npc, found in npcs.items():
        found.sort(key=lambda f: -f[0])  # the place most players agree on first
        row = dict(found[0][1], npc=npc, at=0)
        # every agreed place; a walking NPC's with their spawns, so roams.py
        # tells it walks (places of different spawns never count as a route)
        row["seen"] = " ".join("%d:%s:%s" % (m, _num(x), _num(y)) + (":" + spawn if spawn else "")
                               for _, _, spots in found for m, x, y, spawn in spots)
        agreed.append(row)
    return agreed, review


def _num(value):
    return ("%.4f" % value).rstrip("0").rstrip(".")


def _review(name, key, group, why):
    x, y = middle(group)
    return {"kind": name, "key": ":".join(str(k) for k in key), "uiMap": int(group[0]["uiMap"]), "x": x, "y": y,
            "contributors": len({r["contributor"] for r in group}), "reports": len(group), "why": why}
