"""Boats, zeppelins, skyships and trams: their docks and where they go.

The client knows the route of each boat and zeppelin: TaxiPath holds one path
per line and TaxiPathNode its points in the world, in order; the points where
it waits (Flags bit 2, with a Delay) are its stops, the docks. The client does
not say which kind of transport runs on a path (that is the server's), nor
which paths players really ride, nor which faction rides them, so
manual/transport.csv lists the lines, one row each, with its kind ("none": a
path left out on purpose) and its faction ("Alliance", "Horde", "Anyone", or
"pending" while nobody has checked it: shown to anyone until then). A path with
stops that is not in that file is reported, so a new build's new lines are not
missed.

The Deeprun Tram is an instance of its own: its two entrances are the area
triggers that send players into it (AreaTrigger), also listed in that file.

Each stop is named after the town or capital next to it (AreaPOI, the names
the world map writes, in every language); a stop with none is named in the
game after its map. Stops of the same kind at the same place (two lines from
one pier) become one dock with every destination.

Lifts (#81): The Great Lift and Thunder Bluff's elevators are in the client's
GameObjects table, with their place in the world and their name in every
language. Each one is a place of its own (which end goes with which can't be
told); those of one name closer than SAME_DOCK are one. Copies on other maps
(not on a continent with a world map) are left out.
"""

import csv
import math

import lua
from geo import to_int

KINDS = ("boat", "zeppelin", "skyship", "tram")
STOP = 2  # TaxiPathNode.Flags: the transport waits here
SAME_DOCK = 30  # yards: closer stops of one kind are the same dock
NEAR_TOWN = 600  # yards: farther, a stop is not named after a town
TOWN, CAPITAL = 5, 29  # AreaPOI.Flags (see places.py)
FLYING = ("zeppelin", "skyship")
HIGH = 40  # yards over the sea: a flying route's middle is higher
FACTIONS = ("Alliance", "Horde")
ANYONE, PENDING = "Anyone", "pending"


def lines(path):
    """[{line, kind, faction, path, triggers}] from manual/transport.csv;
    faction "Alliance", "Horde", "" (anyone) or "pending" (not checked yet)."""
    out = []
    with open(path, newline="", encoding="utf-8") as source:
        for row in csv.DictReader(source):
            kind = row["kind"].strip()
            if kind not in KINDS + ("none",):
                raise ValueError("%s: line %s: unknown kind %r" % (path, row["line"], kind))
            faction = row["faction"].strip()
            if kind != "none" and faction not in FACTIONS + (ANYONE, PENDING):
                raise ValueError("%s: line %s: faction %r is not Alliance, Horde, %s or %s" % (
                    path, row["line"], faction, ANYONE, PENDING))
            out.append({
                "line": int(row["line"]),
                "kind": kind,
                "faction": "" if faction == ANYONE else faction,
                "path": int(row["path"] or 0),
                "triggers": [int(t) for t in row["triggers"].split()],
            })
    return out


def pending(listed):
    """Lines whose faction nobody has checked yet."""
    return [e["line"] for e in listed if e["kind"] in KINDS and e["faction"] == PENDING]


def path_stops(path_nodes):
    """{pathID: [(continent, x, y, z)]} of the stops of every path, in order,
    and {pathID: median height of the whole path}."""
    by_path = {}
    for row in path_nodes:
        by_path.setdefault(int(row["PathID"]), []).append(row)
    stops, heights = {}, {}
    for path, rows in by_path.items():
        rows.sort(key=lambda r: int(r["NodeIndex"]))
        found = [(int(r["ContinentID"]), float(r["Loc_0"]), float(r["Loc_1"]), float(r["Loc_2"]))
                 for r in rows if int(r["Flags"]) & STOP]
        if found:
            stops[path] = found
            z = sorted(float(r["Loc_2"]) for r in rows)
            heights[path] = z[len(z) // 2]
    return stops, heights


def check(listed, stops, heights):
    """Problems with the list: missing paths, kinds that do not fit the height,
    and paths with stops the list does not have."""
    problems = []
    used = set()
    for entry in listed:
        if entry["path"]:
            used.add(entry["path"])
            if entry["path"] not in stops:
                problems.append("line %d: path %d has no stops" % (entry["line"], entry["path"]))
                continue
            if entry["kind"] == "none":
                continue
            flying = heights[entry["path"]] > HIGH
            if flying != (entry["kind"] in FLYING):
                problems.append("line %d: a %s, but its path is %s" % (
                    entry["line"], entry["kind"], "high in the air" if flying else "at sea level"))
    for path in sorted(set(stops) - used):
        problems.append("path %d has stops and is not in manual/transport.csv (a new line? or add it as 'none')" % path)
    return problems


def town(pois, continent, x, y):
    """AreaPOI ID of the capital near the point, else of the nearest town; 0."""
    best = {}
    for row in pois:
        flags = int(row["Flags"])
        if int(row["ContinentID"]) != continent or flags not in (TOWN, CAPITAL):
            continue
        if int(row["PlayerConditionID"] or 0) or int(row["WorldStateID"] or 0):
            continue
        distance = math.hypot(float(row["Pos_0"]) - x, float(row["Pos_1"]) - y)
        if distance <= NEAR_TOWN and (flags not in best or distance < best[flags][0]):
            best[flags] = (distance, int(row["ID"]))
    for flags in (CAPITAL, TOWN):
        if flags in best:
            return best[flags][1]
    return 0


def docks(maps, listed, stops, triggers, pois):
    """[(dockID, kind, uiMapID, x, y, townPOI, faction, [destination dockIDs])]
    sorted. A dock's faction is its lines' when they all have the same one,
    else "" (anyone); a pending line counts as anyone.

    A dock's ID is its first line's ID * 10 + the stop's number on it (1, 2...),
    so it stays the same while that line does."""
    trigger_at = {int(r["ID"]): (int(r["ContinentID"]), float(r["Pos_0"]), float(r["Pos_1"])) for r in triggers}
    found = []  # {id, kind, continent, x, y, lines: set}
    faction_of = {e["line"]: (e["faction"] if e["faction"] in FACTIONS else "") for e in listed}
    for entry in sorted(listed, key=lambda e: e["line"]):
        if entry["kind"] not in KINDS:
            continue
        if entry["path"]:
            points = [(c, x, y) for c, x, y, _ in stops.get(entry["path"], [])]
        else:
            points = [trigger_at[t] for t in entry["triggers"]]
        for number, (continent, x, y) in enumerate(points, 1):
            dock = next((d for d in found if d["kind"] == entry["kind"] and d["continent"] == continent
                         and math.hypot(d["x"] - x, d["y"] - y) <= SAME_DOCK), None)
            if not dock:
                dock = {"id": entry["line"] * 10 + number, "kind": entry["kind"],
                        "continent": continent, "x": x, "y": y, "lines": []}
                found.append(dock)
            if entry["line"] not in dock["lines"]:
                dock["lines"].append(entry["line"])
    out = []
    for dock in found:
        place = maps.place(dock["continent"], dock["x"], dock["y"])
        if not place:
            raise ValueError("dock %d: no map holds it" % dock["id"])
        to = sorted({d["id"] for d in found if d is not dock and set(d["lines"]) & set(dock["lines"])})
        ui_map, x, y = place
        sides = {faction_of[line] for line in dock["lines"]}
        faction = sides.pop() if len(sides) == 1 else ""
        out.append((dock["id"], dock["kind"], ui_map, to_int(x), to_int(y),
                    town(pois, dock["continent"], dock["x"], dock["y"]), faction, to))
    out.sort()
    return out


LIFT_WORDS = ("lift", "elevator")  # in GameObjects' English name, as whole words


def _is_lift(name):
    words = (name or "").lower().replace("'", " ").split()
    return any(word in words for word in LIFT_WORDS) and "lever" not in words


def lifts(maps, objects):
    """[(objectID, uiMapID, x, y)] of the lifts in the GameObjects rows (English),
    sorted; objects of one name within SAME_DOCK yards are one (the first ID)."""
    found = []  # (id, name, continent, x, y)
    for row in sorted(objects, key=lambda r: int(r["ID"])):
        if not _is_lift(row["Name_lang"]):
            continue
        continent, x, y = int(row["OwnerID"]), float(row["Pos_0"]), float(row["Pos_1"])
        if any(n == row["Name_lang"] and c == continent and math.hypot(px - x, py - y) <= SAME_DOCK
               for _, n, c, px, py in found):
            continue
        found.append((int(row["ID"]), row["Name_lang"], continent, x, y))
    out = []
    for object_id, _, continent, x, y in found:
        place = maps.place(continent, x, y)
        if place:
            ui_map, px, py = place
            out.append((object_id, ui_map, to_int(px), to_int(py)))
    return sorted(out)


def lift_names(rows_by_locale, found):
    """{locale: {objectID: name}} of the lifts found."""
    wanted = {f[0] for f in found}
    return {locale: {int(r["ID"]): r["Name_lang"] for r in rows if int(r["ID"]) in wanted and r["Name_lang"]}
            for locale, rows in rows_by_locale.items()}


def names(rows_by_locale, ids):
    wanted = set(i for i in ids if i)
    return {locale: {int(r["ID"]): r["Name_lang"] for r in rows if int(r["ID"]) in wanted and r["Name_lang"]}
            for locale, rows in rows_by_locale.items()}


def write(path, version, date, found, names_by_locale, found_lifts=(), lift_names_by_locale=None):
    lift_names_by_locale = lift_names_by_locale or {}
    lines_out = [lua.header("boats, zeppelins, skyships, trams and lifts", version, date, [
        "the client's TaxiPath and TaxiPathNode (the stops of each route), AreaTrigger (the tram's entrances), "
        "AreaPOI (town names), GameObjects (lifts), UiMapAssignment and UiMap tables, through wago.tools",
        "manual/transport.csv (which routes players ride, their kind and faction)",
    ])]
    lines_out.append("local _, pack = ...\n")
    lines_out.append("-- Built only when MapScout asks for it (see Pack.lua)")
    lines_out.append("pack.categories.transport = function()")
    lines_out.append("\treturn {")
    lines_out.append("\t\tbuild = %s," % lua.string(version))
    lines_out.append("\t\t-- [dock] = { kind, uiMapID, x, y, town, faction, destination docks... }: kind \"boat\",")
    lines_out.append("\t\t-- \"zeppelin\", \"skyship\" or \"tram\"; x, y 0-10000 on the map; town = AreaPOI ID of the")
    lines_out.append("\t\t-- town it is named after, 0 if none (the game names it after its map); faction \"Alliance\",")
    lines_out.append("\t\t-- \"Horde\" or \"\" (anyone)")
    lines_out.append("\t\tdocks = {")
    for dock, kind, ui_map, x, y, town_id, faction, to in found:
        lines_out.append("\t\t\t[%d] = %s," % (dock, lua.row([kind, ui_map, x, y, town_id, faction] + to)))
    lines_out.append("\t\t},")
    lines_out.append("\t\t-- Town names in MapScout's languages; any other uses enUS")
    lines_out.append("\t\tnames = {")
    for locale in sorted(names_by_locale):
        lines_out.append("\t\t\t%s = {" % locale)
        for poi in sorted(names_by_locale[locale]):
            lines_out.append("\t\t\t\t[%d] = %s," % (poi, lua.string(names_by_locale[locale][poi])))
        lines_out.append("\t\t\t},")
    lines_out.append("\t\t},")
    lines_out.append("\t\t-- [object] = { uiMapID, x, y }: a lift (GameObjects), x, y 0-10000 on the map")
    lines_out.append("\t\tlifts = {")
    for object_id, ui_map, x, y in found_lifts:
        lines_out.append("\t\t\t[%d] = %s," % (object_id, lua.row([ui_map, x, y])))
    lines_out.append("\t\t},")
    lines_out.append("\t\t-- The lifts' names in MapScout's languages; any other uses enUS")
    lines_out.append("\t\tliftNames = {")
    for locale in sorted(lift_names_by_locale):
        lines_out.append("\t\t\t%s = {" % locale)
        for object_id in sorted(lift_names_by_locale[locale]):
            lines_out.append("\t\t\t\t[%d] = %s," % (object_id, lua.string(lift_names_by_locale[locale][object_id])))
        lines_out.append("\t\t\t},")
    lines_out.append("\t\t},")
    lines_out.append("\t}")
    lines_out.append("end")
    with open(path, "w", encoding="utf-8", newline="\n") as out:
        out.write("\n".join(lines_out) + "\n")
