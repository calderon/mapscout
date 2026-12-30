"""How often items drop (#624): what creatures' corpses gave, counted by the
recorder in the game (Core/RecorderLoot.lua, kept by the harvest mode in
MapScout's SavedVariables as "loot", with its "lootBatch"), brought into
harvest/loot_counts.csv, so a card can say how often an item drops (#625).

The game's counts are added up: corpses looted, per quest corpses looted
while it needed an item, per item how many corpses gave it and how many units
in all. Each harvest's counts are one batch (lootBatch, a random ID made with
them; /ms harvest clear starts a new one): importing the same batch again
replaces its rows, so importing twice never counts twice. Batches are added
up by whoever reads the file.

loot_counts.csv: one row per batch and count.
  batch  the harvest's lootBatch
  npc    the creature's NPC ID
  item   the item's ID; empty in a counter's row
  quest  a quest item's quest (it only drops while that quest needs it);
         empty for an item that isn't one
  loots  a counter's row: corpses of the creature looted (quest empty), or
         looted while that quest needed an item (quest set); empty in an
         item's row (its rate is times / the counter of its creature and quest)
  times  an item's row: how many of those corpses gave it
  units  an item's row: how many units in all

What skinning gives (#719) is counted the same way, apart, in
harvest/skinning.csv (SKIN_FILE): kept by the harvest mode as "skinning",
with its "skinBatch"; loots are corpses skinned, and quest is always empty.
"""

import csv
import os
import harvest

COLUMNS = ["batch", "npc", "item", "quest", "loots", "times", "units"]
FILE = "loot_counts.csv"
SKIN_FILE = "skinning.csv"


def _int(value, default=0):
    try:
        return int(value)
    except (TypeError, ValueError):
        return default


def _pairs(table):
    """A Lua table read back: a list (keys 1, 2, 3...) or a dict"""
    if isinstance(table, list):
        return list(enumerate(table, 1))
    return list(table.items()) if isinstance(table, dict) else []


def from_saved(batch, saved):
    """The rows of one harvest's "loot" table, sorted"""
    rows = []
    for key, entry in _pairs(saved):
        if not isinstance(entry, dict):
            continue
        npc = _int(entry.get("npc") or key)
        loots = _int(entry.get("loots"))
        if npc <= 0 or loots <= 0:
            continue
        rows.append({"batch": batch, "npc": npc, "item": "", "quest": "", "loots": loots, "times": "", "units": ""})
        for quest, n in _pairs(entry.get("quests")):
            if _int(quest) > 0 and _int(n) > 0:
                rows.append({"batch": batch, "npc": npc, "item": "", "quest": _int(quest), "loots": _int(n),
                             "times": "", "units": ""})
        for _, item in _pairs(entry.get("items")):
            if not isinstance(item, dict) or _int(item.get("item")) <= 0 or _int(item.get("times")) <= 0:
                continue
            quest = _int(item.get("quest"))
            rows.append({"batch": batch, "npc": npc, "item": _int(item.get("item")), "quest": quest if quest > 0 else "",
                         "loots": "", "times": _int(item.get("times")), "units": max(_int(item.get("units")), 0)})
    return sorted(rows, key=_order)


def _order(row):
    return (str(row["batch"]), _int(row["npc"]), _int(row["item"]), _int(row["quest"]))


def read(folder, extra=True, file=FILE):
    """The rows of harvest/loot_counts.csv (or file: SKIN_FILE) and (extra)
    of players' texts (#486: each text a batch of its own)"""
    rows = []
    for path in harvest.paths(folder, file, extra):
        with open(path, newline="", encoding="utf-8") as source:
            rows += list(csv.DictReader(source))
    return rows


def write(folder, rows, file=FILE):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, file), "w", newline="", encoding="utf-8") as out:
        writer = csv.DictWriter(out, fieldnames=COLUMNS, lineterminator="\n")
        writer.writeheader()
        for row in sorted(rows, key=_order):
            writer.writerow({c: row.get(c, "") for c in COLUMNS})


def write_skinning(folder, rows):
    write(folder, rows, SKIN_FILE)


def import_saved(folder, saved, batch, file=FILE):
    """Puts the harvest's loot counts into harvest/loot_counts.csv (or file:
    SKIN_FILE, its skinning counts), replacing the rows of the same batch:
    (added, updated), where updated is how many rows the batch had before"""
    if not batch or not saved:
        return (0, 0)
    batch = str(batch)
    old = read(folder, extra=False, file=file)
    kept = [row for row in old if row.get("batch") != batch]
    new = from_saved(batch, saved)
    write(folder, kept + new, file)
    before = len(old) - len(kept)
    return (max(len(new) - before, 0), min(before, len(new)))


def totals(rows):
    """{ (npc, item, quest): (loots, times, units) }, every batch added up:
    an item's loots are its creature's corpses (quest None) or those looted
    while its quest needed an item. Items whose counter is missing are left out."""
    counters, items = {}, {}
    for row in rows:
        npc, quest = _int(row.get("npc")), _int(row.get("quest")) or None
        if row.get("item") in ("", None):
            counters[(npc, quest)] = counters.get((npc, quest), 0) + _int(row.get("loots"))
        else:
            key = (npc, _int(row.get("item")), quest)
            times, units = items.get(key, (0, 0))
            items[key] = (times + _int(row.get("times")), units + _int(row.get("units")))
    out = {}
    for (npc, item, quest), (times, units) in items.items():
        loots = counters.get((npc, quest))
        if loots:
            out[(npc, item, quest)] = (loots, times, units)
    return out
