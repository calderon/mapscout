"""What trainers teach (#541): what the recorder noted in the game when a
trainer's window opened (Core/RecorderTraining.lua, kept by the harvest mode
in MapScout's SavedVariables as "training"), brought into
harvest/trainer_spells.csv, so the search can tell where to learn a spell or
a recipe (#542).

What a trainer shows depends on the player's class, faction and race: the
file is what was seen, added up across looks and imports (a union per NPC),
never a full list. No spell names (the client has them), nor what the player
who saw it knew (the record's state).

trainer_spells.csv: one row per NPC and spell.
  npc    the trainer's NPC ID (its name, title and place are in npcs.csv)
  spell  the spell's ID
  level  the character level it needs (0: none or not seen: the game gives 0
         to a player who already meets it; the highest seen is kept)
  rank   the skill rank it needs (a profession's; 0 as level)
  cost   in copper (the newest seen)
  item   what a recipe makes (its item ID), empty for none
"""

import csv
import os
import harvest

COLUMNS = ["npc", "spell", "level", "rank", "cost", "item"]


def _int(value, default=0):
    try:
        return int(value)
    except (TypeError, ValueError):
        return default


def from_saved(saved):
    """{(npc, spell): row} of the harvest's "training" table."""
    out = {}
    for key, entry in (saved or {}).items():
        if not isinstance(entry, dict):
            continue
        npc = _int(entry.get("npc") or key)
        services = entry.get("services")
        if isinstance(services, list):  # IDs 1, 2, 3...: the game writes them as a list
            services = {i + 1: info for i, info in enumerate(services)}
        if npc <= 0 or not isinstance(services, dict):
            continue
        for spell, info in services.items():
            spell = _int(spell)
            if spell <= 0 or not isinstance(info, dict):
                continue
            item = _int(info.get("item"))
            out[(npc, spell)] = {
                "npc": npc, "spell": spell, "level": max(_int(info.get("level")), 0),
                "rank": max(_int(info.get("rank")), 0), "cost": max(_int(info.get("cost")), 0),
                "item": item if item > 0 else ""}
    return out


def read(folder, extra=True):
    """{key: row} of harvest/trainer_spells.csv and (extra) of what players agree on (#486);
    ours win"""
    out = {}
    for path in harvest.paths(folder, "trainer_spells.csv", extra):
        with open(path, newline="", encoding="utf-8") as source:
            for row in csv.DictReader(source):
                out.setdefault((int(row["npc"]), int(row["spell"])), row)
    return out


def write(folder, rows):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "trainer_spells.csv"), "w", newline="", encoding="utf-8") as out:
        writer = csv.DictWriter(out, fieldnames=COLUMNS, lineterminator="\n")
        writer.writeheader()
        for key in sorted(rows):
            writer.writerow({c: rows[key].get(c, "") for c in COLUMNS})


def import_saved(folder, saved):
    """Adds the harvest's training to harvest/trainer_spells.csv: (added,
    updated). A known row takes the newest cost, keeps an item now known, and
    the highest level and rank seen (the game gives 0 for what the player
    already meets)."""
    rows = read(folder, extra=False)
    added = updated = 0
    for key, row in from_saved(saved).items():
        old = rows.get(key)
        if old is not None:
            if not row["item"]:
                row["item"] = old.get("item", "")
            # the game gives 0 for what the player already meets: the highest seen stays
            for field in ("level", "rank"):
                row[field] = max(row[field], _int(old.get(field)))
        if old is None:
            added += 1
        elif {k: str(v) for k, v in row.items()} != {k: str(old.get(k, "")) for k in COLUMNS}:
            updated += 1
        rows[key] = row
    write(folder, rows)
    return added, updated
