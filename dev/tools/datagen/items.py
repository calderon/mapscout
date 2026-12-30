"""Where to get an item (#247): the pack's Items.lua, from the item sources
the generator makes of the loot recorded in the game (harvest/item_drops.csv,
see drops.py, which also takes in the quest items of quest_item_drops.csv).

For each item: its names (in each language it was looted in, the most common
spelling), the quests that asked for it, and its sources, each a creature
("npc"), an object ("object": a chest, a plant...) or a container opened from
the bags ("item"), with the areas (outlines) and single points where it
dropped from that source. Next to them, the names of the creatures (from
their kills, creature_kills.csv, with the typos of manual/creature_names.csv
fixed, else the name a quest item's loot told) and of the objects (the name
a quest item's loot told), so a source can be named; a container is named
by its own item names when the pack has them.

Vendors (#262, from harvest/vendor_items.csv, see vendors.py) are sources
too ("vendor": the NPC's ID, its point, price, quantity, marks and faction),
named with the other NPCs. An item only sold, never looted, takes its names
from the client's ItemSparse table, as nothing names it in the harvest.

Drop rates (#625): a creature's source carries how many of its corpses were
looted ("loots") and how many gave the item ("times"), from the loot counts
(harvest/loot_counts.csv, see lootcounts.py). A quest item counts only the
corpses looted while its quest needed it ("onQuest"). The game shows "15 of
34 loots" below its minimum and "~44 %" from it; no count, nothing.

Skinning (#719): a creature skinned for an item is a source of kind "skin",
at the creature's own places (creature_areas.csv), with the corpses skinned
("loots") and how many gave the item ("times"), from harvest/skinning.csv.
"""

import lua
import questitems
from geo import to_int

# instance: what drops inside a dungeon (#733); skin: a creature skinned for it (#719)
KINDS = ("npc", "object", "item", "vendor", "instance", "skin")
VENDOR_FIELDS = ("price", "quantity", "limited", "extended", "faction", "holiday")


def _most_common(counts):
    """{key: {locale: name}} from {key: {locale: {name: count}}}: per
    language, the most common name (ties: the first in alphabetical order)."""
    return {key: {locale: sorted(by_name.items(), key=lambda item: (-item[1], item[0]))[0][0]
                  for locale, by_name in by_locale.items()}
            for key, by_locale in counts.items()}


def _count(counts, key, locale, name):
    if locale and name:
        by_name = counts.setdefault(key, {}).setdefault(locale, {})
        by_name[name] = by_name.get(name, 0) + 1


def names(point_rows):
    """{item: {locale: name}} of the loot points (drops and quest items)."""
    counts = {}
    for row in point_rows:
        _count(counts, int(row["item"]), row.get("locale"), row.get("name"))
    return _most_common(counts)


def quests(quest_rows):
    """{item: [questID, ...]}: the quests that asked for each item."""
    out = {}
    for row in quest_rows:
        out.setdefault(int(row["item"]), set()).update(questitems._quests(row.get("quests")))
    return {item: sorted(found) for item, found in out.items() if found}


def source_names(quest_rows, creature_names):
    """{"npc": {id: {locale: name}}, "object": {...}}: the creatures' names
    (creature_names first, as fixed), else the names a quest item's loot
    told."""
    counts = {"npc": {}, "object": {}}
    for row in quest_rows:
        if row.get("source") in counts:
            _count(counts[row["source"]], int(row["sourceID"]), row.get("locale"), row.get("sourceName"))
    found = {kind: _most_common(by_id) for kind, by_id in counts.items()}
    for npc, by_locale in creature_names.items():
        found["npc"][npc] = dict(found["npc"].get(npc, {}), **by_locale)
    return found


def client_names(rows_by_locale, items):
    """{item: {locale: name}} of the client's ItemSparse rows ({locale: rows})
    for those items."""
    wanted = {str(item) for item in items}
    out = {}
    for locale, rows in rows_by_locale.items():
        for row in rows:
            if row.get("ID") in wanted and row.get("Display_lang"):
                out.setdefault(int(row["ID"]), {})[locale] = row["Display_lang"]
    return out


def rate(rates, npc, item):
    """(loots, times, onQuest) of a creature and item in lootcounts.totals,
    or None: its count without a quest, else the quest's with most loots"""
    found = (rates or {}).get((npc, item, None))
    if found:
        return (found[0], found[1], False)
    on_quest = [counts for (n, i, quest), counts in (rates or {}).items() if n == npc and i == item and quest]
    if not on_quest:
        return None
    loots, times, _ = max(on_quest)
    return (loots, times, True)


def pack(area_rows, item_names, item_quests=None, vendor_sources=None, sold_names=None, rates=None, entrances=None,
         inside_rates=None):
    """{item: {"names", "quests", "sources": [{"kind", "id", "areas",
    "points"}]}} for the pack, from the rows of item_drops.csv and the
    vendors (vendors.sources); items with no name are left out (an item only
    sold is named by sold_names, the client's). Sources sorted by kind and ID.
    rates (lootcounts.totals): a creature's source gets "loots", "times" and
    "onQuest" (#625). What drops inside a dungeon or raid (#733) is a source
    of kind "instance": the instance's ID, its entrance as its point
    (entrances: {instance: (uiMap, x, y)}, 0-10000; none when not checked),
    the creatures seen dropping it there ("npcs") and, from inside_rates
    ({item: [[instance, loots, times]]}, subzones.rates of the creatures seen
    inside), its loots and times."""
    out = {}
    for row in area_rows:
        item = int(row["item"])
        if not item_names.get(item) or row["source"] not in KINDS:
            continue
        entry = out.setdefault(item, {"names": item_names[item], "quests": list((item_quests or {}).get(item, [])),
                                      "sources": [], "_by": {}})
        if row["kind"] == "instance":  # inside a dungeon or raid (#432): the dungeon is the source (#733)
            instance = int(row["instance"])
            source = entry["_by"].get(("instance", instance))
            if source is None:
                place = (entrances or {}).get(instance)
                source = {"kind": "instance", "id": instance, "areas": [], "points": [list(place)] if place else [],
                          "npcs": set()}
                entry["_by"][("instance", instance)] = source
                entry["sources"].append(source)
            if row["source"] == "npc":
                source["npcs"].add(int(row["sourceID"]))
            continue
        source_key = (row["source"], int(row["sourceID"]))
        source = entry["_by"].get(source_key)
        if source is None:
            source = {"kind": row["source"], "id": int(row["sourceID"]), "areas": [], "points": []}
            entry["_by"][source_key] = source
            entry["sources"].append(source)
        if row["kind"] == "container" or not row.get("outline"):
            continue
        coords = []
        for point in str(row["outline"]).split():
            x, _, y = point.partition(":")
            coords += [to_int(float(x)), to_int(float(y))]
        target = source["areas"] if row["kind"] == "area" else source["points"]
        target.append([int(row["uiMap"])] + coords)
    for item, found in (vendor_sources or {}).items():
        names = item_names.get(item) or (sold_names or {}).get(item)
        if not names:
            continue
        entry = out.setdefault(item, {"names": names, "quests": list((item_quests or {}).get(item, [])),
                                      "sources": [], "_by": {}})
        for source in found:
            entry["sources"].append(dict(source, areas=[], points=list(source["points"])))
    for item, entry in out.items():
        entry.pop("_by", None)
        inside = {r[0]: r for r in (inside_rates or {}).get(item, [])}
        for source in entry["sources"]:
            if source["kind"] == "instance":
                source["npcs"] = sorted(source["npcs"])
                if source["id"] in inside:
                    source["loots"], source["times"] = inside[source["id"]][1], inside[source["id"]][2]
                continue
            found = source["kind"] == "npc" and rate(rates, source["id"], item)
            if found:
                source["loots"], source["times"] = found[0], found[1]
                if found[2]:
                    source["onQuest"] = True
        entry["sources"].sort(key=lambda s: (KINDS.index(s["kind"]), s["id"]))
        for source in entry["sources"]:
            source["areas"].sort()
            source["points"].sort()
    return out


def _places(creature_rows):
    """{npc: (areas, points)} of the rows of creature_areas.csv"""
    out = {}
    for row in creature_rows:
        if not row.get("outline"):
            continue
        coords = []
        for point in str(row["outline"]).split():
            x, _, y = point.partition(":")
            coords += [to_int(float(x)), to_int(float(y))]
        areas, points = out.setdefault(int(row["npc"]), ([], []))
        (areas if row["kind"] == "area" else points).append([int(row["uiMap"])] + coords)
    return out


def add_skinned(items, skin_rates, creature_rows, item_names):
    """Adds to the pack's items (pack) the creatures skinned for each (#719):
    a "skin" source per creature, at its places (creature_rows, those of
    creature_areas.csv), with its corpses skinned ("loots") and how many gave
    the item ("times"), from skin_rates (lootcounts.totals of skinning.csv).
    An item not in the pack yet is added when item_names names it. Returns
    how many sources were added."""
    places, added = _places(creature_rows), 0
    for (npc, item, _), (loots, times, _) in sorted((skin_rates or {}).items()):
        entry = items.get(item)
        if entry is None:
            if not item_names.get(item):
                continue
            entry = items[item] = {"names": item_names[item], "quests": [], "sources": []}
        areas, points = places.get(npc, ([], []))
        entry["sources"].append({"kind": "skin", "id": npc, "areas": sorted(areas), "points": sorted(points),
                                 "loots": loots, "times": times})
        entry["sources"].sort(key=lambda s: (KINDS.index(s["kind"]), s["id"]))
        added += 1
    return added


def used_names(items, found_names):
    """Only the names of the sources some item has: {"npc": {...}, "object": {...}}."""
    used = {"npc": {}, "object": {}}
    for entry in items.values():
        for source in entry["sources"]:
            kind = "npc" if source["kind"] in ("vendor", "skin") else source["kind"]  # vendors are NPCs, skinned ones too
            name = found_names.get(kind, {}).get(source["id"])
            if kind in used and name:
                used[kind][source["id"]] = name
            for npc in source.get("npcs") or []:  # the creatures seen dropping it inside a dungeon (#733)
                name = found_names.get("npc", {}).get(npc)
                if name:
                    used["npc"][npc] = name
    return used


def _spot(row):
    """A subzone row as subzones.joined gives it, from a plain [areaID,
    loots, times] too"""
    return row if isinstance(row, dict) else {"row": list(row), "areas": [], "skinned": False}


def _subzone_row(row):
    """{ areaID, loots, times, lowest, highest, areas = {...}, skinned = true }
    (#720: the level range, the areas of the rows the card shows, and
    skinned for what skinning gives)"""
    spot = _spot(row)
    parts = [str(v) for v in spot["row"]]
    if spot["areas"]:
        parts.append("areas = { %s }" % ", ".join(lua.row(r) for r in spot["areas"]))
    if spot["skinned"]:
        parts.append("skinned = true")
    return "{ %s }" % ", ".join(parts)


def _names_text(by_locale):
    return "{ %s }" % ", ".join("%s = %s" % (locale, lua.string(name)) for locale, name in sorted(by_locale.items()))


def write_pack(path, version, date, items, found_names, holiday_names=None, subzones=None, subzone_names=None,
               instance_names=None):
    """Writes Items.lua; returns how many items. holiday_names: {holiday id:
    {locale: name}} (vendors.holiday_names), those a vendor source uses go in
    the pack (#595). subzones: subzones.rates ({item: [[areaID, loots,
    times]]}, #680), with subzone_names ({locale: {areaID: name}});
    instance_names: {locale: {instance: name}} of the dungeons sources are
    inside (#733)."""
    used = used_names(items, found_names)
    out = [lua.header("items", version, date, [
        "harvest/item_drops.csv, harvest/item_drop_points.csv and harvest/quest_item_drops.csv (where items "
        "drop) and harvest/vendor_items.csv (what vendors sell): recorded in the game with the harvest mode",
        "names of items only sold: the client's ItemSparse table",
    ])]
    out.append("local _, pack = ...\n")
    out.append("-- Built only when MapScout asks for it (see Pack.lua)")
    out.append("pack.categories.items = function()")
    out.append("\treturn {")
    out.append("\t\tbuild = %s," % lua.string(version))
    out.append("\t\t-- [itemID] = { names = { [locale] = name }, quests = { questID, ... },")
    out.append('\t\t--   sources = { { "npc"|"object"|"item", id, areas = { { uiMapID, x1, y1, ... } } (outlines),')
    out.append("\t\t--     points = { { uiMapID, x, y } } } } }")
    out.append("\t\t--   (\"item\": a container from the bags, no place; \"instance\": inside a dungeon or raid, #733,")
    out.append("\t\t--   id its instance, its entrance as its point, npcs the creatures seen dropping it there)")
    out.append("\t\t-- an \"npc\" source may have loots (its corpses looted) and times (how many gave it;")
    out.append("\t\t--   onQuest: counted only while its quest needed it): how often it drops (#625)")
    out.append("\t\t-- a \"skin\" source: a creature skinned for it (#719), at its places, with loots (its")
    out.append("\t\t--   corpses skinned) and times (how many gave it)")
    out.append('\t\t-- a "vendor" source also has price (copper, the highest seen), quantity (when not 1),')
    out.append('\t\t--   limited, extended (paid with tokens), faction ("Alliance"/"Horde"; none: neutral) and')
    out.append('\t\t--   holiday (the calendar holiday it is only sold during, names in holidays below; #595)')
    out.append("\t\t-- subzones = { { areaID, loots, times, lowest, highest, areas = { outlines },")
    out.append("\t\t--   skinned = true } }: where it drops most (#680), the best first: the")
    out.append("\t\t--   corpses looted of the creatures found in that subzone, and how many gave it; the level")
    out.append("\t\t--   range of those that gave it, and their places there in the rows the card shows (#720);")
    out.append("\t\t--   skinned: corpses skinned instead (#719)")
    out.append("\t\t-- x, y 0-10000 on the map")
    out.append("\t\titems = {")
    for item in sorted(items):
        entry = items[item]
        out.append("\t\t\t[%d] = {" % item)
        out.append("\t\t\t\tnames = %s," % _names_text(entry["names"]))
        if entry["quests"]:
            out.append("\t\t\t\tquests = %s," % lua.row(entry["quests"]))
        found = (subzones or {}).get(item)
        if found:
            out.append("\t\t\t\tsubzones = { %s }," % ", ".join(_subzone_row(r) for r in found))
        out.append("\t\t\t\tsources = {")
        for source in entry["sources"]:
            parts = [lua.string(source["kind"]), str(source["id"])]
            for field in ("areas", "points"):
                if source[field]:
                    parts.append("%s = { %s }" % (field, ", ".join(lua.row(r) for r in source[field])))
            if source.get("npcs"):
                parts.append("npcs = %s" % lua.row(source["npcs"]))
            if source.get("loots"):
                parts.append("loots = %d, times = %d" % (source["loots"], source["times"]))
                if source.get("onQuest"):
                    parts.append("onQuest = true")
            if source["kind"] == "vendor":
                parts += ["%s = %s" % (field, lua.value(source[field])) for field in VENDOR_FIELDS
                          if source.get(field) and not (field == "quantity" and source[field] == 1)]
            out.append("\t\t\t\t\t{ %s }," % ", ".join(parts))
        out.append("\t\t\t\t},")
        out.append("\t\t\t},")
    out.append("\t\t},")
    for kind, field in (("npc", "npcs"), ("object", "objects")):
        out.append("\t\t-- [%s] = { [locale] = name }: the sources' names" % ("npcID" if kind == "npc" else "objectID"))
        out.append("\t\t%s = {" % field)
        for source_id in sorted(used[kind]):
            out.append("\t\t\t[%d] = %s," % (source_id, _names_text(used[kind][source_id])))
        out.append("\t\t},")
    holidays = sorted({source["holiday"] for entry in items.values() for source in entry["sources"]
                       if source.get("holiday")})
    out.append("\t\t-- [holiday] = { [locale] = name }: the game's calendar holidays a vendor sells only during (#595)")
    out.append("\t\tholidays = {")
    for holiday in holidays:
        by_locale = (holiday_names or {}).get(holiday)
        if by_locale:
            out.append("\t\t\t[%d] = %s," % (holiday, _names_text(by_locale)))
    out.append("\t\t},")
    areas = sorted({_spot(r)["row"][0] for item in items for r in (subzones or {}).get(item, [])})
    used_instances = sorted({s["id"] for entry in items.values() for s in entry["sources"] if s["kind"] == "instance"})
    out.append("\t\t-- [instanceID] = { [locale] = name }: the dungeons and raids \"instance\" sources are inside (#733)")
    out.append("\t\tinstances = {")
    for instance in used_instances:
        by_locale = {locale: names[instance] for locale, names in (instance_names or {}).items() if names.get(instance)}
        if by_locale:
            out.append("\t\t\t[%d] = %s," % (instance, _names_text(by_locale)))
    out.append("\t\t},")
    out.append("\t\t-- [areaID] = { [locale] = name }: the subzones above (#680)")
    out.append("\t\tsubzoneNames = {")
    for area in areas:
        by_locale = {locale: names[area] for locale, names in (subzone_names or {}).items() if names.get(area)}
        if by_locale:
            out.append("\t\t\t[%d] = %s," % (area, _names_text(by_locale)))
    out.append("\t\t},")
    out.append("\t}")
    out.append("end")
    with open(path, "w", encoding="utf-8", newline="\n") as target:
        target.write("\n".join(out) + "\n")
    return len(items)
