"""Where players die (#677): each death to a creature, as the recorder noted
it in the game (Core/RecorderDeaths.lua, kept by the harvest mode in
MapScout's SavedVariables as "deaths"), brought into
harvest/player_deaths.csv, for how dangerous a quest is (#678).

Each death is one sample, under the random key the game gave it, so
importing the same harvest twice adds nothing. Players' deaths (#486) are
added too, every one (no vote).

player_deaths.csv: one row per death.
  key          the record's random key ("slain:3f9a0c1d7e2b4a65")
  npc          the creature that dealt the killing blow
  level        the player's level (empty when not known)
  uiMap, x, y  where the player died
  quests       the quests in the player's log, space-separated IDs
  player       who sent it: a contributor's anonymous ID, empty for our harvest
"""

import csv
import os

import harvest

COLUMNS = ["key", "npc", "level", "uiMap", "x", "y", "quests", "player"]
FILE = "player_deaths.csv"


def _int(value):
    try:
        return int(value)
    except (TypeError, ValueError):
        return None


def _list(table):
    """A Lua list read back: a list or a dict keyed 1, 2, 3..."""
    if isinstance(table, dict):
        table = [v for _, v in sorted(table.items(), key=lambda kv: _int(kv[0]) or 0)]
    return table if isinstance(table, list) else []


def from_saved(saved):
    """{key: row} of the harvest's "deaths" table"""
    out = {}
    for key, d in (saved or {}).items():
        if not isinstance(d, dict):
            continue
        npc, ui_map = _int(d.get("npc")), _int(d.get("map"))
        if not npc or npc <= 0 or not ui_map or d.get("x") is None or d.get("y") is None:
            continue
        level = _int(d.get("level"))
        quests = sorted({q for q in (_int(v) for v in _list(d.get("quests"))) if q and q > 0})
        out[str(key)] = {"key": str(key), "npc": npc, "level": level if level and level > 0 else "",
                         "uiMap": ui_map, "x": round(float(d["x"]), 4), "y": round(float(d["y"]), 4),
                         "quests": " ".join(str(q) for q in quests)}
    return out


def read(folder, extra=True):
    """{key: row} of harvest/player_deaths.csv and (extra) of players' texts"""
    out = {}
    for path in harvest.paths(folder, FILE, extra):
        with open(path, newline="", encoding="utf-8") as source:
            for row in csv.DictReader(source):
                out.setdefault(row["key"], row)
    return out


def write(folder, rows):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, FILE), "w", newline="", encoding="utf-8") as out:
        writer = csv.DictWriter(out, fieldnames=COLUMNS, lineterminator="\n")
        writer.writeheader()
        for row in sorted(rows.values(), key=lambda r: (int(r["npc"]), int(r["uiMap"]), r["key"])):
            writer.writerow({c: row.get(c, "") for c in COLUMNS})


def import_saved(folder, saved):
    """Adds the harvest's deaths to harvest/player_deaths.csv: (added, updated)"""
    rows = read(folder, extra=False)
    added = 0
    for key, row in from_saved(saved).items():
        if key not in rows:
            rows[key] = row
            added += 1
    write(folder, rows)
    return added, 0
