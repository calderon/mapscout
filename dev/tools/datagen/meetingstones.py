"""Meeting stones: where they stand and the group finder activities they open.

The client has no table of them (they are game objects the server places),
and the game gives no GUID when one is clicked. They come from our harvest
mode (Debug/Harvest.lua), in harvest/objects.csv with service "meetingstone":
where the player stood on clicking it (a few steps from it), and the group
finder activities it opened (GroupFinderActivity IDs, space-separated).

Clicks of one stone are joined: on the same map and within NEAR of each
other. A stone's point is their average, and its activities all of theirs.
"""

import math

import harvest
import lua
from geo import to_int

NEAR = 0.01  # map units: clicks closer than this are one stone
SERVICE = "meetingstone"


def points(folder):
    """[(uiMap, x, y, activities, clicks)], one per stone, sorted."""
    groups = []  # [(uiMap, [rows])]
    rows = sorted((r for r in harvest.read(folder, "objects").values() if r["service"] == SERVICE),
                  key=lambda r: r["key"])
    for row in rows:
        ui_map, x, y = int(row["uiMap"]), float(row["x"]), float(row["y"])
        for group_map, members in groups:
            if group_map == ui_map and any(math.hypot(x - float(m["x"]), y - float(m["y"])) < NEAR for m in members):
                members.append(row)
                break
        else:
            groups.append((ui_map, [row]))
    out = []
    for ui_map, members in groups:
        x = round(sum(float(m["x"]) for m in members) / len(members), 4)
        y = round(sum(float(m["y"]) for m in members) / len(members), 4)
        activities = sorted({int(a) for m in members for a in (m.get("activities") or "").split()})
        out.append((ui_map, x, y, tuple(activities), len(members)))
    return sorted(out)


def write(path, version, date, found):
    """Writes MeetingStones.lua; returns how many stones."""
    rows = {}
    for ui_map, x, y, activities, _ in found:
        rows.setdefault(ui_map, []).append((to_int(x), to_int(y), activities))
    out = [lua.header("meeting stones", version, date, [
        "harvest/objects.csv (meeting stones clicked, with the group finder activities they opened): "
        "recorded in the game with the harvest mode",
    ])]
    out.append("local _, pack = ...\n")
    out.append("-- Built only when MapScout asks for it (see Pack.lua)")
    out.append("pack.categories.meetingstones = function()")
    out.append("\treturn {")
    out.append("\t\tbuild = %s," % lua.string(version))
    out.append("\t\t-- [uiMapID] = { { \"meetingstone\", x, y, { activity, ... } }, ... }: x, y 0-10000 on the map;")
    out.append("\t\t-- the group finder activities (GroupFinderActivity IDs) the stone opens")
    out.append("\t\tmaps = {")
    for ui_map in sorted(rows):
        out.append("\t\t\t[%d] = {" % ui_map)
        for x, y, activities in sorted(rows[ui_map]):
            listed = "{ %s }" % ", ".join(str(a) for a in activities) if activities else "{}"
            out.append("\t\t\t\t{ %s, %d, %d, %s }," % (lua.string(SERVICE), x, y, listed))
        out.append("\t\t\t},")
    out.append("\t\t},")
    out.append("\t}")
    out.append("end")
    with open(path, "w", encoding="utf-8", newline="\n") as target:
        target.write("\n".join(out) + "\n")
    return sum(len(r) for r in rows.values())
