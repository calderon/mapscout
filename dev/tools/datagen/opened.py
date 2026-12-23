"""Objects opened in the world (#252): treasure chests, books (#387), and
mining veins, herbs and fishing pools (#402).

The client has no table of them (they are game objects the server places).
Two harvested sources say where one stands, both where the player stood when
looting it (a few steps from it):
  * harvest/opened_objects.csv: the recorder's "opened" moments
    (Core/RecorderOpened.lua, kept as "opened"), with the object's name from
    its tooltip just before opening it;
  * harvest/item_drop_points.csv: the loot of an object (source "object"),
    recorded before #252, without a name.
Nothing in them says what an object is, but what its loot gave does
(classify(), #545), from the client's item data (Item and ItemSparse):
  * only quest items (class 12, or bonding 4): a quest object, left out
  * one bind-on-pickup item and nothing else: a book
  * only herbs (class 7, subclass 9): an herb
  * only ore, stone and gems (class 7, subclass 7; class 3): a mining vein
  * at least CHEST_ITEMS different items, none for a quest: a chest
manual/objects.csv corrects or confirms them, by hand, one row per object ID
(kind "chest", "book", "ore", "herb", "fishing", or "skip" for what is none),
its name (in English, or in the row's locale) and who checked it: a manual
row always wins. Objects no rule decides (one ordinary item, nothing
recorded) are left out and counted when generating (undecided()).

opened_objects.csv: one row per object and place, as the game keeps them.
  key            the recorder's key ("106319:1436:484:608")
  object         the object's ID (from the loot window's GUID)
  locale, name   its name in the client's language, when the tooltip told it
  uiMap, x, y    where the player stood when looting it

For a book (#390), the items its loot gave (item_drop_points.csv rows of that
object, with their names) and the quests that start at it (harvest/quests.csv
givers of kind "object"): the game says whether the player has the item or
did the quest.

The pack's Gathering.lua: for each chest, its names (each recorded language,
the most common spelling; the manual name, in English, when none was
recorded) and its points per map, joined when closer than NEAR.
"""

import csv
import json
import math
import os

import lua
from geo import to_int
import harvest

OPENED = ["key", "object", "locale", "name", "uiMap", "x", "y"]
# manual kind -> the pack's kind (books: Providers/Books.lua, #387; veins, herbs
# and pools: Providers/Gathering.lua's categories, #402)
KINDS = {"chest": "treasure", "book": "book", "ore": "ore", "herb": "herb", "fishing": "fishing"}
NEAR = 0.003  # map units: points of one object closer than this are one
CHEST_ITEMS = 3  # different items, none for a quest: a chest (fewer: food crates, bolts, fish...)


def _num(value):
    return round(float(value), 4)


def from_saved(saved):
    """{key: row} of the harvest's "opened" table."""
    out = {}
    for key, d in (saved or {}).items():
        if not isinstance(d, dict) or not d.get("object") or d.get("map") is None or d.get("x") is None \
                or d.get("y") is None:
            continue
        out[str(key)] = {"key": str(key), "object": int(d["object"]), "locale": d.get("locale") or "",
                         "name": d.get("name") or "", "uiMap": int(d["map"]), "x": _num(d["x"]), "y": _num(d["y"])}
    return out


def read(folder, extra=True):
    """{key: row} of harvest/opened_objects.csv and (extra) of what players agree on (#486);
    ours win"""
    out = {}
    for path in harvest.paths(folder, "opened_objects.csv", extra):
        with open(path, newline="", encoding="utf-8") as source:
            for row in csv.DictReader(source):
                out.setdefault(row["key"], row)
    return out


def write(folder, rows):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "opened_objects.csv"), "w", newline="", encoding="utf-8") as out:
        writer = csv.DictWriter(out, fieldnames=OPENED, lineterminator="\n")
        writer.writeheader()
        for row in sorted(rows.values(), key=lambda r: (int(r["object"]), int(r["uiMap"]), r["key"])):
            writer.writerow({c: row.get(c, "") for c in OPENED})


def import_saved(folder, saved):
    """Adds the harvest's opened objects to harvest/opened_objects.csv:
    (added, updated). A known row only gets the name it lacked."""
    rows = read(folder, extra=False)
    added = updated = 0
    for key, row in from_saved(saved).items():
        old = rows.get(key)
        if old is None:
            rows[key] = row
            added += 1
        elif not old.get("name") and row["name"]:
            old["name"], old["locale"] = row["name"], row["locale"]
            updated += 1
    write(folder, rows)
    return added, updated


def _drop_points(folder):
    out = []
    for path in harvest.paths(folder, "item_drop_points.csv"):
        with open(path, newline="", encoding="utf-8") as source:
            out += [r for r in csv.DictReader(source) if r.get("source") == "object" and r.get("uiMap")]
    return out


def points(folder):
    """{object: {uiMap: [(x, y), ...]}}: every place each object was looted,
    joined when closer than NEAR (their average), sorted."""
    raw = {}
    for row in list(read(folder).values()) + [
            {"object": r["sourceID"], "uiMap": r["uiMap"], "x": r["x"], "y": r["y"]} for r in _drop_points(folder)]:
        raw.setdefault(int(row["object"]), {}).setdefault(int(row["uiMap"]), []).append((float(row["x"]), float(row["y"])))
    out = {}
    for obj, maps in raw.items():
        for ui_map, spots in maps.items():
            groups = []
            for x, y in sorted(spots):
                for group in groups:
                    if any(math.hypot(x - gx, y - gy) < NEAR for gx, gy in group):
                        group.append((x, y))
                        break
                else:
                    groups.append([(x, y)])
            out.setdefault(obj, {})[ui_map] = sorted(
                (round(sum(p[0] for p in g) / len(g), 4), round(sum(p[1] for p in g) / len(g), 4)) for g in groups)
    return out


def names(folder):
    """{object: {locale: name}}: per language, the name most rows have."""
    counts = {}
    for row in read(folder).values():
        if row.get("locale") and row.get("name"):
            by = counts.setdefault(int(row["object"]), {}).setdefault(row["locale"], {})
            by[row["name"]] = by.get(row["name"], 0) + 1
    return {obj: {locale: sorted(by.items(), key=lambda i: (-i[1], i[0]))[0][0] for locale, by in by_locale.items()}
            for obj, by_locale in counts.items()}


def manual(path):
    """{object: (kind, name, locale)} of manual/objects.csv (locale: enUS
    unless the row says); each row needs who checked it."""
    if not os.path.exists(path):
        return {}
    with open(path, newline="", encoding="utf-8") as source:
        lines = [line for line in source if line.strip() and not line.lstrip().startswith("#")]
    found = {}
    for row in csv.DictReader(lines):
        if not (row.get("checked") or "").strip():
            raise ValueError("%s: object %s needs who checked it" % (path, row["object"]))
        found[int(row["object"])] = (row["kind"].strip(), row["name"].strip(),
                                     (row.get("locale") or "").strip() or "enUS")
    return found


def contents(folder):
    """{object: {item: {locale: name}}}: what each object's loot gave, from
    item_drop_points.csv."""
    out = {}
    for row in _drop_points(folder):
        names = out.setdefault(int(row["sourceID"]), {}).setdefault(int(row["item"]), {})
        if row.get("locale") and row.get("name"):
            names.setdefault(row["locale"], row["name"])
    return out


def quests_started(folder):
    """{object: [quest, ...]}: the quests recorded as given by an object
    (harvest/quests.csv, givers of kind "object")."""
    csv.field_size_limit(10 ** 9)
    out = {}
    for path in harvest.paths(folder, "quests.csv"):
        with open(path, newline="", encoding="utf-8") as source:
            for row in csv.DictReader(source):
                for giver in json.loads(row.get("givers") or "[]"):
                    if giver.get("kind") == "object" and giver.get("id"):
                        out.setdefault(int(giver["id"]), set()).add(int(row["quest"]))
    return {obj: sorted(quests) for obj, quests in out.items()}


def item_info(items, sparse):
    """{item: (class, subclass, bonding)} from the client's Item and
    ItemSparse rows."""
    bonding = {int(r["ID"]): int(r.get("Bonding") or 0) for r in sparse}
    return {int(r["ID"]): (int(r.get("ClassID") or 0), int(r.get("SubclassID") or 0), bonding.get(int(r["ID"]), 0))
            for r in items}


def _quest(info):
    return info[0] == 12 or info[2] == 4


def kind_of(gave, info):
    """What an object is ("chest", "book", "ore", "herb", "skip" for a quest
    object) by the items it gave ({item: ...}), or None when no rule says."""
    known = [info[item] for item in gave if item in info]
    if not known or len(known) < len(gave):
        return None
    if all(_quest(i) for i in known):
        return "skip"
    if any(_quest(i) for i in known):
        return None
    if len(known) == 1 and known[0][2] == 1:
        return "book"
    if all(i[:2] == (7, 9) for i in known):
        return "herb"
    if all(i[:2] == (7, 7) or i[0] == 3 for i in known):
        return "ore"
    if len(known) >= CHEST_ITEMS:
        return "chest"
    return None


def classify(found, loot, info, hand):
    """{object: (kind, name, locale)} of every object looted (found): the
    manual row (hand: manual()) when there is one, else what its loot says
    (kind_of(); no name, the recorded ones are used)."""
    out = {}
    for obj in found:
        if obj in hand:
            out[obj] = hand[obj]
        else:
            kind = kind_of((loot or {}).get(obj, {}), info)
            if kind:
                out[obj] = (kind, "", "enUS")
    return out


def undecided(found, kinds, object_names):
    """[(object, places, name)] of the objects looted that neither their loot
    nor manual/objects.csv classify, the most looted first."""
    out = []
    for obj, maps in found.items():
        if obj not in kinds:
            name = next(iter(sorted(object_names.get(obj, {}).values())), "")
            out.append((obj, sum(len(s) for s in maps.values()), name))
    return sorted(out, key=lambda p: (-p[1], p[0]))


def unnamed(kinds, object_names):
    """[object, ...] classified for the pack but with no name recorded nor
    given by hand: left out until one is."""
    return sorted(obj for obj, k in kinds.items()
                  if KINDS.get(k[0]) and not k[1] and not object_names.get(obj))


def pack(found, kinds, object_names, loot=None, started=None):
    """{"names": {object: {locale: name}}, "maps": {uiMap: {kind: {object:
    [x, y, ...]}}}, "books": {object: {"items": [item, ...], "quests": [quest,
    ...]}}, "items": {item: {locale: name}}} of the classified objects of a
    pack kind; loot: contents(), started: quests_started()."""
    out = {"names": {}, "maps": {}, "books": {}, "items": {}}
    for obj, maps in found.items():
        kind = KINDS.get(kinds.get(obj, ("", "", ""))[0])
        if not kind:
            continue
        manual_name = kinds[obj][1]
        manual_locale = kinds[obj][2] if len(kinds[obj]) > 2 else "enUS"
        name = dict(object_names.get(obj) or {})
        if manual_name:
            name[manual_locale] = manual_name  # by hand: it also corrects a recorded one (a stale tooltip)
        if not name:
            continue
        out["names"][obj] = dict(name)
        if kind == "book":
            gives = (loot or {}).get(obj, {})
            quests = (started or {}).get(obj, [])
            if gives or quests:
                out["books"][obj] = {"items": sorted(gives), "quests": list(quests)}
                for item in gives:
                    out["items"][item] = gives[item]
        for ui_map, spots in maps.items():
            target = out["maps"].setdefault(ui_map, {}).setdefault(kind, {})
            target[obj] = [v for x, y in spots for v in (to_int(x), to_int(y))]
    return out


def write_pack(path, version, date, data):
    """Writes Gathering.lua; returns how many objects."""
    out = [lua.header("gathering", version, date, [
        "harvest/opened_objects.csv and harvest/item_drop_points.csv (objects looted): recorded in the game "
        "with the harvest mode; manual/objects.csv (what each object is, checked by hand); "
        "harvest/fishing_pools.csv (pools fished in, approximate: within casting range); "
        "manual/node_skills.csv (the skill each vein and herb needs, from public sources)",
    ])]
    out.append("local _, pack = ...\n")
    out.append("-- Built only when MapScout asks for it (see Pack.lua)")
    out.append("pack.categories.gathering = function()")
    out.append("\treturn {")
    out.append("\t\tbuild = %s," % lua.string(version))
    out.append("\t\t-- [objectID] = { [locale] = name } (a fishing pool's ID, negative, is made from its name)")
    out.append("\t\tnames = {")
    for obj in sorted(data["names"]):
        out.append("\t\t\t[%d] = { %s }," % (obj, ", ".join(
            "%s = %s" % (locale, lua.string(name)) for locale, name in sorted(data["names"][obj].items()))))
    out.append("\t\t},")
    out.append("\t\t-- [uiMapID] = { [kind] = { [objectID] = { x1, y1, x2, y2, ... } } }: x, y 0-10000 on the map")
    out.append("\t\tmaps = {")
    for ui_map in sorted(data["maps"]):
        out.append("\t\t\t[%d] = {" % ui_map)
        for kind in sorted(data["maps"][ui_map]):
            out.append("\t\t\t\t%s = {" % kind)
            for obj in sorted(data["maps"][ui_map][kind]):
                out.append("\t\t\t\t\t[%d] = %s," % (obj, lua.row(data["maps"][ui_map][kind][obj])))
            out.append("\t\t\t\t},")
        out.append("\t\t\t},")
    out.append("\t\t},")
    out.append("\t\t-- [objectID] = { items = { itemID, ... }, quests = { questID, ... } }: what a book gives,")
    out.append("\t\t-- and the quests that start at it (#390)")
    out.append("\t\tbooks = {")
    for obj in sorted(data.get("books", {})):
        book = data["books"][obj]
        out.append("\t\t\t[%d] = { items = %s, quests = %s }," % (obj, lua.row(book["items"]), lua.row(book["quests"])))
    out.append("\t\t},")
    out.append("\t\t-- [kind] = { [English name] = skill }: the profession skill a vein (ore) or herb needs (#669)")
    out.append("\t\tskills = {")
    for kind in sorted(data.get("skills", {})):
        out.append("\t\t\t%s = {" % kind)
        for name in sorted(data["skills"][kind]):
            out.append("\t\t\t\t[%s] = %d," % (lua.string(name), data["skills"][kind][name]))
        out.append("\t\t\t},")
    out.append("\t\t},")
    out.append("\t\t-- [itemID] = { [locale] = name }")
    out.append("\t\titems = {")
    for item in sorted(data.get("items", {})):
        names = ", ".join("%s = %s" % (locale, lua.string(n)) for locale, n in sorted(data["items"][item].items()))
        out.append("\t\t\t[%d] = { %s }," % (item, names))
    out.append("\t\t},")
    out.append("\t}")
    out.append("end")
    with open(path, "w", encoding="utf-8", newline="\n") as target:
        target.write("\n".join(out) + "\n")
    return len(data["names"])
