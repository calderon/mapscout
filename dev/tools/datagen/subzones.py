"""Where an item drops most, by subzone (#680): "Drops most at: Saldean's
Farm 12 % · Jangolode Mine 8 %" on its card.

Loot counts (lootcounts.py) are per creature, with no place. So a subzone's
rate is that of the creatures found there: a creature is in every subzone
where it was killed or dropped something (creature_kills.csv,
item_drop_points.csv), and in a subzone an item's rate is the times its
creatures gave it out of all the corpses of creatures there that were
looted (those that never gave it too). Each point's subzone comes from the
terrain (terrain.py, #165): the AreaTable area of the ground there, when it
is a subzone (it has a parent area).

Only counts without a quest (a quest item drops only while its quest needs
it, counted apart): an item that is only ever counted on a quest gets none.
Every subzone is kept: the addon shows the best 3 with Items.MIN_LOOTS
corpses or more (the pack keeps the real counts, as for drop rates).
"""

import math

import terrain

def grid(chunks_by_continent):
    """{continent: {(cell x, cell y): areaID}} of the terrain's chunks"""
    out = {}
    for continent, chunks in chunks_by_continent.items():
        cells = out.setdefault(continent, {})
        for area, x, y in chunks:
            # a chunk's centre is half a chunk from the grid lines (as terrain.middles)
            cells[(math.floor(x / terrain.CHUNK), math.floor(y / terrain.CHUNK))] = area
    return out


def parents(area_rows):
    """{areaID: parent areaID} of AreaTable"""
    return {int(r["ID"]): int(r["ParentAreaID"] or 0) for r in area_rows}


def subzone_of(maps, cells, parent_of, ui_map, x, y):
    """The subzone (AreaTable ID) of a point of a map, or None (no terrain
    there, or the ground is the zone itself)"""
    world = maps.world(ui_map, x, y)
    if not world:
        return None
    continent, world_x, world_y = world
    area = cells.get(continent, {}).get((math.floor(world_x / terrain.CHUNK), math.floor(world_y / terrain.CHUNK)))
    return area if area and parent_of.get(area) else None


def creature_subzones(points, locate):
    """{npc: {areaID}} of rows with npc (or source "npc" and sourceID), uiMap,
    x, y; locate(ui_map, x, y) -> areaID or None"""
    out = {}
    for row in points:
        if "npc" in row:
            npc = row.get("npc")
        elif row.get("source") == "npc":
            npc = row.get("sourceID")
        else:
            continue
        try:
            npc, ui_map, x, y = int(npc), int(row["uiMap"]), float(row["x"]), float(row["y"])
        except (TypeError, ValueError, KeyError):
            continue
        area = locate(ui_map, x, y)
        if area:
            out.setdefault(npc, set()).add(area)
    return out


def creature_instances(area_rows):
    """{npc: {instance}} of item_drops.csv's rows inside a dungeon or raid
    (#733): rates() then gives each item's rate per dungeon"""
    out = {}
    for row in area_rows:
        if row.get("kind") == "instance" and row.get("source") == "npc" and row.get("instance") not in (None, ""):
            out.setdefault(int(row["sourceID"]), set()).add(int(row["instance"]))
    return out


def corpses(loot_rows):
    """{npc: corpses looted} of the loot counts' counters without a quest"""
    out = {}
    for row in loot_rows:
        if row.get("item") in ("", None) and not row.get("quest"):
            try:
                out[int(row["npc"])] = out.get(int(row["npc"]), 0) + int(row["loots"])
            except (TypeError, ValueError, KeyError):
                continue
    return out


def rates(in_subzones, looted, totals):
    """{item: [[areaID, loots, times]]}, the best subzones first (rate, then
    loots); in_subzones: creature_subzones; looted: corpses; totals:
    lootcounts.totals"""
    by_area = {}
    for npc, areas in in_subzones.items():
        if looted.get(npc):
            for area in areas:
                by_area.setdefault(area, set()).add(npc)
    gave = {}
    for (npc, item, quest), (_, times, _) in totals.items():
        if quest is None and times:
            gave.setdefault(item, {})[npc] = times
    out = {}
    for item, by_npc in gave.items():
        found = []
        for area, npcs in by_area.items():
            times = sum(by_npc.get(npc, 0) for npc in npcs)
            if times:
                found.append([area, sum(looted[npc] for npc in npcs), times])
        if found:
            found.sort(key=lambda r: (-r[2] / r[1], -r[1], r[0]))
            out[item] = found
    return out
