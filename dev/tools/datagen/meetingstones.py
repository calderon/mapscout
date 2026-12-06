"""Meeting stones: where they stand and the group finder activities they open.

The client has no table of them (they are game objects the server places),
and the game gives no GUID when one is clicked. They come from our harvest
mode (Debug/Harvest.lua), in harvest/objects.csv with service "meetingstone":
where the player stood on clicking it (a few steps from it), and the group
finder activities it opened (GroupFinderActivity IDs, space-separated).

Clicks of one stone are joined: on the same map and within NEAR of each
other. A stone's point is their average, and its activities all of theirs.
Each activity is named from the client's GroupFinderActivity table (its full
name, in every language of MapScout): the dungeon the stone serves.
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


def activity_names(rows_by_locale, found):
    """{activity: {locale: name}} of the stones' activities, from the
    GroupFinderActivity rows of each language."""
    wanted = {a for stone in found for a in stone[3]}
    out = {}
    for locale, rows in rows_by_locale.items():
        for row in rows:
            activity = int(row["ID"])
            if activity in wanted and row.get("FullName_lang"):
                out.setdefault(activity, {})[locale] = row["FullName_lang"]
    return out


def write(path, version, date, found, names=None):
    """Writes MeetingStones.lua; returns how many stones."""
    names = names or {}
    rows = {}
    for ui_map, x, y, activities, _ in found:
        rows.setdefault(ui_map, []).append((to_int(x), to_int(y), activities))
    out = [lua.header("meeting stones", version, date, [
        "harvest/objects.csv (meeting stones clicked, with the group finder activities they opened): "
        "recorded in the game with the harvest mode",
        "GroupFinderActivity (the activities' names)",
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
    out.append("\t\t-- [activity] = { [locale] = name }: the dungeon an activity is for")
    out.append("\t\tactivities = {")
    for activity in sorted(names):
        listed = ", ".join("%s = %s" % (locale, lua.string(names[activity][locale])) for locale in sorted(names[activity]))
        out.append("\t\t\t[%d] = { %s }," % (activity, listed))
    out.append("\t\t},")
    out.append("\t}")
    out.append("end")
    with open(path, "w", encoding="utf-8", newline="\n") as target:
        target.write("\n".join(out) + "\n")
    return sum(len(r) for r in rows.values())
