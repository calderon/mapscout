"""What vendors sell (#261): what the recorder noted in the game when a
vendor's window opened (Core/RecorderStock.lua, kept by the harvest mode in
MapScout's SavedVariables as "stock"), brought into harvest/vendor_items.csv,
so the search can tell where to buy an item, not only where it drops.

What a vendor shows depends on the player's faction, reputation and the
window's filter: the file is what was seen, added up across looks and imports
(a union per NPC), never a full list. No item names (the client's cache has
them), no stock counts.

vendor_items.csv: one row per NPC and item.
  npc         the vendor's NPC ID (its name and place are in npcs.csv)
  item        the item's ID
  price       in copper: the highest seen (a reputation discount lowers it)
  quantity    how many one purchase gives
  limited     1 when the vendor has only some in stock
  extended    1 when it is paid with something else than money (tokens,
              marks), without what that cost is

For the pack (items.py), sources() turns each row into a "vendor" source of
its item, placed where the NPC was talked to (npcs.csv), with its price and
marks and the NPC's faction; a vendor npcs.csv doesn't place is left out.
"""

import csv
import os

from geo import to_int

COLUMNS = ["npc", "item", "price", "quantity", "limited", "extended"]


def _int(value, default=0):
    try:
        return int(value)
    except (TypeError, ValueError):
        return default


def _flag(value):
    return 1 if value in (True, 1, "1", "true") else ""


def from_saved(saved):
    """{(npc, item): row} of the harvest's "stock" table."""
    out = {}
    for key, entry in (saved or {}).items():
        if not isinstance(entry, dict):
            continue
        npc = _int(entry.get("npc") or key)
        items = entry.get("items")
        if isinstance(items, list):  # IDs 1, 2, 3...: the game writes them as a list
            items = {i + 1: info for i, info in enumerate(items)}
        if npc <= 0 or not isinstance(items, dict):
            continue
        for item, info in items.items():
            item = _int(item)
            if item <= 0 or not isinstance(info, dict):
                continue
            out[(npc, item)] = {
                "npc": npc, "item": item, "price": max(_int(info.get("price")), 0),
                "quantity": max(_int(info.get("quantity"), 1), 1),
                "limited": _flag(info.get("limited")), "extended": _flag(info.get("extended"))}
    return out


def read(folder):
    path = os.path.join(folder, "vendor_items.csv")
    if not os.path.exists(path):
        return {}
    with open(path, newline="", encoding="utf-8") as source:
        return {(int(row["npc"]), int(row["item"])): row for row in csv.DictReader(source)}


def write(folder, rows):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "vendor_items.csv"), "w", newline="", encoding="utf-8") as out:
        writer = csv.DictWriter(out, fieldnames=COLUMNS, lineterminator="\n")
        writer.writeheader()
        for key in sorted(rows):
            writer.writerow({c: rows[key].get(c, "") for c in COLUMNS})


def merge(old, new):
    """A row with what new adds to old: a higher price, a flag now seen."""
    if old is None:
        return dict(new)
    row = dict(old)
    if _int(new["price"]) > _int(row.get("price")):
        row["price"] = new["price"]
    for field in ("limited", "extended"):
        if new.get(field) and not row.get(field):
            row[field] = new[field]
    return row


def import_saved(folder, saved):
    """Adds the harvest's stock to harvest/vendor_items.csv: (added, updated)."""
    rows = read(folder)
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


def npcs(folder):
    """{npc: row} of harvest/npcs.csv (where each NPC was talked to)."""
    path = os.path.join(folder, "npcs.csv")
    if not os.path.exists(path):
        return {}
    with open(path, newline="", encoding="utf-8") as source:
        return {int(row["npc"]): row for row in csv.DictReader(source)}


def sources(folder, npc_rows=None):
    """({item: [source]}, {npc: {locale: name}}, [npc not placed]): each
    vendor of an item as a pack source {"kind": "vendor", "id", "points":
    [[uiMap, x, y]], "price", "quantity", "limited", "extended", "faction"}
    (faction None when neutral), the vendors' names, and the vendors left out
    because npcs.csv has no place for them."""
    npc_rows = npcs(folder) if npc_rows is None else npc_rows
    out, names, missing = {}, {}, set()
    for (npc, item), row in sorted(read(folder).items()):
        place = npc_rows.get(npc)
        if not place or not place.get("uiMap") or place.get("x") in (None, ""):
            missing.add(npc)
            continue
        faction = place.get("faction") or ""
        out.setdefault(item, []).append({
            "kind": "vendor", "id": npc,
            "points": [[int(place["uiMap"]), to_int(float(place["x"])), to_int(float(place["y"]))]],
            "price": _int(row.get("price")), "quantity": max(_int(row.get("quantity"), 1), 1),
            "limited": bool(row.get("limited")), "extended": bool(row.get("extended")),
            "faction": faction if faction in ("Alliance", "Horde") else None})
        if place.get("name"):
            names.setdefault(npc, {})[place.get("locale") or "esES"] = place["name"]
    return out, names, sorted(missing)
