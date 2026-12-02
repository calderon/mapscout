"""Where the items quests ask for come from: other quests (#238). Joins, by
item ID, every item a quest asks for with the quests that give it, into
harvest/quest_item_sources.csv, so the map can send the player to that
quest's giver or ender.

A quest asks for an item when:
  * its turn-in window asked for it (required in quests.csv), or
  * its item was looted for it (the quests of quest_item_drops.csv), or
  * an objective of type item names it (objectives only give a name: it is
    matched with the names the item was looted with, in the quest's language).
A quest gives an item:
  accept   on accepting it (provided in quests.csv, recorded in the game)
  reward   as a reward every player gets (rewards)
  choice   as one of the rewards to choose from (choices)

One row per item, quest that gives it and how, with the quests that ask for
the item (askedBy, space-separated IDs). A quest may ask for what it gives
(a delivery's letter): the row is kept, its giver is where to get it.
"""

import csv
import os

HOW = (("accept", "provided"), ("reward", "rewards"), ("choice", "choices"))
COLUMNS = ["item", "quest", "how", "askedBy"]


def _quests(text):
    return [int(q) for q in str(text or "").split()]


def asked(quest_rows, quest_item_rows=(), item_names=None):
    """{item: {quest, ...}}: the quests that ask for each item. quest_rows from
    quests.read, quest_item_rows the rows of quest_item_drops.csv, item_names
    {item: {locale: name}}."""
    out = {}
    by_name = {}
    for item, names in (item_names or {}).items():
        for locale, name in names.items():
            by_name.setdefault((locale, name), set()).add(item)
    for row in quest_rows:
        quest = row["quest"]
        for item, _ in row.get("required") or []:
            out.setdefault(item, set()).add(quest)
        for objective in row.get("objectives") or []:
            if objective[0] == "item" and objective[2]:
                for item in by_name.get((row.get("locale"), objective[2]), ()):
                    out.setdefault(item, set()).add(quest)
    for row in quest_item_rows:
        for quest in _quests(row.get("quests")):
            out.setdefault(int(row["item"]), set()).add(quest)
    return out


def sources(quest_rows, asked_by):
    """[{item, quest, how, askedBy}]: each item some quest asks for, with each
    quest that gives it, sorted."""
    found = set()
    for row in quest_rows:
        for how, field in HOW:
            for item, _ in row.get(field) or []:
                if item in asked_by:
                    found.add((item, row["quest"], how))
    order = {how: i for i, (how, _) in enumerate(HOW)}
    return [{"item": item, "quest": quest, "how": how, "askedBy": " ".join(str(q) for q in sorted(asked_by[item]))}
            for item, quest, how in sorted(found, key=lambda f: (f[0], f[1], order[f[2]]))]


def write(folder, rows):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "quest_item_sources.csv"), "w", newline="", encoding="utf-8") as out:
        writer = csv.DictWriter(out, fieldnames=COLUMNS, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
