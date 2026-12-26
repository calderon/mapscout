"""Searches that found nothing (#679): the words players searched with no
result, as the recorder told them in the game (Core/RecorderSearches.lua,
kept by the harvest mode in MapScout's SavedVariables as "nothing"), brought
into harvest/empty_searches.csv: the best guide to what to record next. The
coverage report (dev/tools/coverage/report.py) lists the words searched most.

Only words of the game's own names reach here (the recorder checks each
against the pack's known words, words.py). Each search is kept once per
player, under its words, language and map; players' searches (#486) are
added too, every one (no vote): how many players searched it is the point.

empty_searches.csv: one row per search and player.
  key     "nothing:<locale>:<map>:<words>" (players': "contrib:<text>:<n>")
  words   the search's words, normalized, space-separated
  locale  the game's language
  uiMap   the player's map (empty when not known)
"""

import csv
import os

import harvest

COLUMNS = ["key", "words", "locale", "uiMap"]
FILE = "empty_searches.csv"


def _int(value):
    try:
        return int(value)
    except (TypeError, ValueError):
        return None


def from_saved(saved):
    """{key: row} of the harvest's "nothing" table"""
    out = {}
    for key, d in (saved or {}).items():
        if not isinstance(d, dict):
            continue
        words = " ".join(str(d.get("words") or "").split())
        locale = str(d.get("locale") or "")
        if not words or not locale:
            continue
        ui_map = _int(d.get("map"))
        out[str(key)] = {"key": str(key), "words": words, "locale": locale,
                         "uiMap": ui_map if ui_map and ui_map > 0 else ""}
    return out


def read(folder, extra=True):
    """{key: row} of harvest/empty_searches.csv and (extra) of players' texts"""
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
        for row in sorted(rows.values(), key=lambda r: (r["words"], r["key"])):
            writer.writerow({c: row.get(c, "") for c in COLUMNS})


def import_saved(folder, saved):
    """Adds the harvest's searches to harvest/empty_searches.csv: (added, updated)"""
    rows = read(folder, extra=False)
    added = 0
    for key, row in from_saved(saved).items():
        if key not in rows:
            rows[key] = row
            added += 1
    write(folder, rows)
    return added, 0


def most_searched(rows, limit=20):
    """[(word, searches, example search)] of the words in most searches,
    most first; a search counts each of its words once"""
    counts, examples = {}, {}
    for row in rows:
        for word in set(row["words"].split()):
            counts[word] = counts.get(word, 0) + 1
            examples.setdefault(word, row["words"])
    ordered = sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))[:limit]
    return [(word, n, examples[word]) for word, n in ordered]
