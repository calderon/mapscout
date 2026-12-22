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
  price       in copper: the highest seen (without the recorder's reputation
              discount since #618; older ones may carry it: the pack takes the
              client's base price when it has one)
  quantity    how many one purchase gives
  limited     1 when the vendor has only some in stock
  extended    1 when it is paid with something else than money (tokens,
              marks), without what that cost is
  holidays    the game's calendar holidays it was seen during, their event
              IDs joined by "|" (#595), empty when none
  anytime     1 once seen with no holiday on. Rows from before #595 have
              neither: nothing is known, and they count as sold any time.

An item is sold only during a holiday (#609) when there is proof of it:
  - its vendor was also seen with no holiday on (some row of it has
    anytime) and the item wasn't there then (seen during a holiday only), or
  - its vendor only comes during a holiday: manual/holiday_vendors.csv
    (npc, holiday, name, checked), every item it sells.
Without proof, nothing is marked: a vendor first recorded during a holiday
(all of it was seen then) isn't taken for a holiday vendor.

harvest/holidays.csv: each holiday's name, as the game's calendar wrote it
(id, locale, name), for the pack.

For the pack (items.py), sources() turns each row into a "vendor" source of
its item, placed where the NPC was talked to (npcs.csv), with its price and
marks and the NPC's faction; a vendor npcs.csv doesn't place is left out.
"""

import csv
import os

from geo import to_int
import harvest

COLUMNS = ["npc", "item", "price", "quantity", "limited", "extended", "holidays", "anytime"]
HOLIDAY_COLUMNS = ["id", "locale", "name"]
# The seasonal holidays by the calendar's event ID, as the recorder keeps them
# (Core/RecorderStock.lua): battleground weekends, also "holidays" in the
# calendar, never make stock seasonal
SEASONAL = {141, 181, 201, 263, 264, 321, 324, 327, 335, 341}


def _int(value, default=0):
    try:
        return int(value)
    except (TypeError, ValueError):
        return default


def _flag(value):
    return 1 if value in (True, 1, "1", "true") else ""


def _holiday_ids(text):
    return {int(part) for part in str(text or "").split("|") if part.strip().isdigit()}


def _join_ids(ids):
    return "|".join(str(i) for i in sorted(ids))


def from_saved(saved, names=None):
    """{(npc, item): row} of the harvest's "stock" table; names, when given,
    gets {(holiday id, locale): name} of the holidays it saw items in."""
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
            holidays = info.get("holidays")
            if isinstance(holidays, list):
                holidays = {i + 1: name for i, name in enumerate(holidays)}
            ids = set()
            for holiday, name in (holidays or {}).items() if isinstance(holidays, dict) else ():
                holiday = _int(holiday)
                if holiday in SEASONAL:
                    ids.add(holiday)
                    if names is not None and isinstance(name, str) and name:
                        names[(holiday, entry.get("locale") or "esES")] = name
            out[(npc, item)] = {
                "npc": npc, "item": item, "price": max(_int(info.get("price")), 0),
                "quantity": max(_int(info.get("quantity"), 1), 1),
                "limited": _flag(info.get("limited")), "extended": _flag(info.get("extended")),
                "holidays": _join_ids(ids), "anytime": _flag(info.get("anytime"))}
    return out


def read(folder, extra=True):
    """{key: row} of harvest/vendor_items.csv and (extra) of what players agree on (#486);
    ours win"""
    out = {}
    for path in harvest.paths(folder, "vendor_items.csv", extra):
        with open(path, newline="", encoding="utf-8") as source:
            for row in csv.DictReader(source):
                out.setdefault((int(row["npc"]), int(row["item"])), row)
    return out


def write(folder, rows):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "vendor_items.csv"), "w", newline="", encoding="utf-8") as out:
        writer = csv.DictWriter(out, fieldnames=COLUMNS, lineterminator="\n")
        writer.writeheader()
        for key in sorted(rows):
            writer.writerow({c: rows[key].get(c, "") for c in COLUMNS})


def merge(old, new):
    """A row with what new adds to old: a higher price, a flag now seen, the
    holidays it was seen in, added up."""
    if old is None:
        return dict(new)
    row = dict(old)
    if _int(new["price"]) > _int(row.get("price")):
        row["price"] = new["price"]
    for field in ("limited", "extended", "anytime"):
        if new.get(field) and not row.get(field):
            row[field] = new[field]
    ids = _holiday_ids(row.get("holidays")) | _holiday_ids(new.get("holidays"))
    row["holidays"] = _join_ids(ids)
    return row


def holiday_names(folder):
    """{holiday id: {locale: name}} of harvest/holidays.csv."""
    path = os.path.join(folder, "holidays.csv")
    if not os.path.exists(path):
        return {}
    out = {}
    with open(path, newline="", encoding="utf-8") as source:
        for row in csv.DictReader(source):
            if row.get("id", "").isdigit() and row.get("name"):
                out.setdefault(int(row["id"]), {})[row.get("locale") or "esES"] = row["name"]
    return out


def write_holiday_names(folder, names):
    """Adds {(id, locale): name} to harvest/holidays.csv (a newer name wins)."""
    known = {(i, locale): name for i, by in holiday_names(folder).items() for locale, name in by.items()}
    known.update(names)
    if not known:
        return
    with open(os.path.join(folder, "holidays.csv"), "w", newline="", encoding="utf-8") as out:
        writer = csv.DictWriter(out, fieldnames=HOLIDAY_COLUMNS, lineterminator="\n")
        writer.writeheader()
        for (i, locale), name in sorted(known.items()):
            writer.writerow({"id": i, "locale": locale, "name": name})


def import_saved(folder, saved):
    """Adds the harvest's stock to harvest/vendor_items.csv: (added, updated)."""
    rows = read(folder, extra=False)
    added = updated = 0
    names = {}
    for key, row in from_saved(saved, names).items():
        old = rows.get(key)
        merged = merge(old, row)
        if old is None:
            added += 1
        elif {k: str(v) for k, v in merged.items()} != {k: str(v) for k, v in old.items()}:
            updated += 1
        rows[key] = merged
    write(folder, rows)
    write_holiday_names(folder, names)
    return added, updated


def npcs(folder):
    """{npc: row} of harvest/npcs.csv (where each NPC was talked to)."""
    return {int(key): row for key, row in harvest.read(folder, "npcs").items()}


def holiday_vendors(path):
    """{npc: holiday} of manual/holiday_vendors.csv (vendors who only come
    during a holiday, checked in the game); each row needs who checked it."""
    if not path or not os.path.exists(path):
        return {}
    with open(path, newline="", encoding="utf-8") as source:
        lines = [line for line in source if line.strip() and not line.lstrip().startswith("#")]
    found = {}
    for row in csv.DictReader(lines):
        if not (row.get("checked") or "").strip():
            raise ValueError("%s: vendor %s needs who checked it" % (path, row.get("npc")))
        found[int(row["npc"])] = int(row["holiday"])
    return found


def seasonal(rows, holiday_vendors=None):
    """{(npc, item): holiday} of the items sold only during a holiday, with
    proof (see above)."""
    seen_anytime = {npc for (npc, _), row in rows.items() if row.get("anytime")}
    out = {}
    for (npc, item), row in rows.items():
        if holiday_vendors and npc in holiday_vendors:
            out[(npc, item)] = holiday_vendors[npc]
            continue
        ids = _holiday_ids(row.get("holidays"))
        if ids and not row.get("anytime") and npc in seen_anytime:
            out[(npc, item)] = min(ids)
    return out


def base_prices(item_sparse_rows):
    """{item: base price in copper} of the client's ItemSparse rows (BuyPrice,
    what a purchase costs with no reputation discount, #618); items without
    one are left out."""
    out = {}
    for row in item_sparse_rows:
        price = _int(row.get("BuyPrice"))
        if price > 0:
            out[_int(row.get("ID"))] = price
    return out


def sources(folder, npc_rows=None, holiday_vendors=None, prices=None):
    """({item: [source]}, {npc: {locale: name}}, [npc not placed]): each
    vendor of an item as a pack source {"kind": "vendor", "id", "points":
    [[uiMap, x, y]], "price", "quantity", "limited", "extended", "faction"}
    (faction None when neutral), the vendors' names, and the vendors left out
    because npcs.csv has no place for them. The price is the client's base
    one (prices: base_prices()), else the recorded one (#618); none for an
    item paid in tokens."""
    prices = prices or {}
    npc_rows = npcs(folder) if npc_rows is None else npc_rows
    out, names, missing = {}, {}, set()
    rows = read(folder)
    season = seasonal(rows, holiday_vendors)
    for (npc, item), row in sorted(rows.items()):
        place = npc_rows.get(npc)
        if not place or not place.get("uiMap") or place.get("x") in (None, ""):
            missing.add(npc)
            continue
        faction = place.get("faction") or ""
        out.setdefault(item, []).append({
            "kind": "vendor", "id": npc,
            "points": [[int(place["uiMap"]), to_int(float(place["x"])), to_int(float(place["y"]))]],
            # paid in tokens (price 0): no base price in gold
            "price": _int(row.get("price")) and (prices.get(item) or _int(row.get("price"))), "quantity": max(_int(row.get("quantity"), 1), 1),
            "limited": bool(row.get("limited")), "extended": bool(row.get("extended")),
            "faction": faction if faction in ("Alliance", "Horde") else None,
            # only sold during a holiday, with proof (#609)
            "holiday": season.get((npc, item))})
        if place.get("name"):
            names.setdefault(npc, {})[place.get("locale") or "esES"] = place["name"]
    return out, names, sorted(missing)
