"""How long quests take (#677): the minutes played between accepting a
quest and handing it in, as the recorder noted them in the game
(Core/RecorderQuestTime.lua, kept by the harvest mode in MapScout's
SavedVariables as "questtimes"), brought into harvest/quest_times.csv, for
the quest card (#678).

Each hand-in is one sample, under the random key the game gave it, so
importing the same harvest twice adds nothing. Players' samples (#486) are
added too, every one (no vote): a card shows a typical value, not one.

quest_times.csv: one row per hand-in.
  key      the record's random key ("questtime:3f9a0c1d7e2b4a65")
  quest    the quest's ID
  minutes  played between accepting and handing it in (sessions added up)
  level    the player's level on handing it in (empty when not known)
"""

import csv
import os

import harvest

COLUMNS = ["key", "quest", "minutes", "level"]
FILE = "quest_times.csv"


def _int(value):
    try:
        return int(value)
    except (TypeError, ValueError):
        return None


def from_saved(saved):
    """{key: row} of the harvest's "questtimes" table"""
    out = {}
    for key, d in (saved or {}).items():
        if not isinstance(d, dict):
            continue
        quest, minutes = _int(d.get("quest")), _int(d.get("minutes"))
        if not quest or quest <= 0 or minutes is None or minutes < 0:
            continue
        level = _int(d.get("level"))
        out[str(key)] = {"key": str(key), "quest": quest, "minutes": minutes,
                         "level": level if level and level > 0 else ""}
    return out


def read(folder, extra=True):
    """{key: row} of harvest/quest_times.csv and (extra) of players' texts"""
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
        for row in sorted(rows.values(), key=lambda r: (int(r["quest"]), r["key"])):
            writer.writerow({c: row.get(c, "") for c in COLUMNS})


def import_saved(folder, saved):
    """Adds the harvest's quest times to harvest/quest_times.csv: (added, updated)"""
    rows = read(folder, extra=False)
    added = 0
    for key, row in from_saved(saved).items():
        if key not in rows:
            rows[key] = row
            added += 1
    write(folder, rows)
    return added, 0
