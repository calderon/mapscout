"""Quests recorded in the game (Core/RecorderQuests.lua, kept by the harvest
mode in MapScout's SavedVariables), brought into harvest/quests.csv: one row
per quest, ready to build a quests category later. Forever's client has
almost no quest data (QuestV2 only lists IDs), so this is our only source.

Importing again only adds what was missing, as the game does: a field still
empty, a giver or ender, a new place of one, an objective's text. Lists are
JSON in their cells:
  rewards, choices, required,  [[item, count], ...]; provided: the items
  provided                      received on accepting the quest
  spells                        [spell, ...]
  objectives                    [[type, amount, text], ...]
  givers, enders                [{"kind", "id", "name", "seen"}, ...], seen as
                                in npcs.csv ("uiMap:x:y:spawn ...")
  sexes                         {"text": 2, ...} the sex of the character each
                                text was seen by (2 male, 3 female)
  other                         {"text": "..."} a text as a character of the
                                other sex saw it
Texts keep their line breaks; the player's name, race and class are $N, $R,
$C. gendered() joins the two versions of a text with the game's $g marks.
"""

import csv
import json
import os
import re

import harvest

COLUMNS = ["quest", "locale", "title", "level", "group", "frequency", "repeatable", "tag", "elite", "dungeon",
           "raid", "timed", "money", "xp", "requiredMoney", "rewards", "choices", "spells", "required", "provided",
           "next", "objectives", "givers", "enders", "text", "objective", "progress", "completion", "sexes", "other"]

SCALARS = ["locale", "title", "level", "group", "frequency", "repeatable", "tag", "elite", "dungeon", "raid", "timed",
           "money", "xp", "requiredMoney", "next", "text", "objective", "progress", "completion"]
LISTS = ["rewards", "choices", "spells", "required", "provided"]
FLAGS = ["repeatable", "elite", "dungeon", "raid", "timed"]
TEXTS = ["text", "objective", "progress", "completion"]

PROGRESS_END = re.compile(r"\s*:?\s*\d+\s*/\s*\d+\s*$")
PROGRESS_START = re.compile(r"^\s*\d+\s*/\s*\d+\s+")
PERCENT_END = re.compile(r"\s*:?\s*\(?\d+\s*%\)?\s*$")


def objective_text(text):
    """What an objective asks for, without the player's progress (as
    Recorder.ObjectiveText): "Boar Meat: 3/4" -> "Boar Meat"; None if empty."""
    if not isinstance(text, str):
        return None
    text = PERCENT_END.sub("", PROGRESS_START.sub("", PROGRESS_END.sub("", text))).strip()
    return text or None


def _list(value):
    """A Lua list read from SavedVariables (a list, or a dict by index)."""
    if isinstance(value, dict):
        return [value[k] for k in sorted(value)]
    return list(value or [])


def _items(value):
    out = []
    for item in _list(value):
        if isinstance(item, dict) and item.get("id"):
            out.append([int(item["id"]), int(item.get("count") or 1)])
    return out


def _who(role):
    out = []
    for key in sorted(role or {}):
        who = role[key]
        seen = [harvest._spot(s) for s in _list(who.get("seen"))]
        out.append({"kind": who.get("kind", ""), "id": who.get("id"), "name": who.get("name") or "",
                    "seen": harvest.spots_text([s for s in seen if s])})
    return out


def from_saved(saved):
    """{quest: row} of the quests in the harvest's SavedVariables table."""
    out = {}
    for quest_id, q in (saved or {}).items():
        if not isinstance(q, dict):
            continue  # a gap: quests with small IDs make the table look like a list to the reader
        row = {"quest": int(quest_id)}
        for field in SCALARS:
            value = q.get(field)
            if field in FLAGS:
                value = True if value else None
            row[field] = value
        row["rewards"], row["choices"], row["required"] = _items(q.get("rewards")), _items(q.get("choices")), \
            _items(q.get("required"))
        row["provided"] = _items(q.get("provided"))
        row["spells"] = [int(s) for s in _list(q.get("spells"))]
        row["objectives"] = [[o.get("type", ""), o.get("amount"), objective_text(o.get("text"))]
                             for o in _list(q.get("objectives")) if isinstance(o, dict)]
        row["givers"], row["enders"] = _who(q.get("givers")), _who(q.get("enders"))
        row["sexes"] = {k: v for k, v in (q.get("sexes") or {}).items() if k in TEXTS}
        row["other"] = {k: v for k, v in (q.get("other") or {}).items() if k in TEXTS}
        out[row["quest"]] = row
    return out


def _merge_who(old, new):
    by_key = {(w["kind"], w["id"]): dict(w) for w in old}
    for w in new:
        key = (w["kind"], w["id"])
        if key not in by_key:
            by_key[key] = dict(w)
            old = old + [by_key[key]]
            continue
        known = by_key[key]
        known["name"] = known.get("name") or w.get("name", "")
        known["seen"] = harvest.spots_text(harvest.spots(known.get("seen")) + harvest.spots(w.get("seen")))
    return [by_key[(w["kind"], w["id"])] for w in old]


def merge(old, new):
    """A quest's row with what new adds to old: only what was missing."""
    if old is None:
        return new
    row = dict(old)
    for field in SCALARS:
        if row.get(field) in (None, "") and new.get(field) not in (None, ""):
            row[field] = new[field]
    for field in LISTS:
        if not row.get(field) and new.get(field):
            row[field] = new[field]
    objectives = [list(o) for o in row.get("objectives") or []]
    for i, objective in enumerate(new.get("objectives") or []):
        if i >= len(objectives):
            objectives.append(list(objective))
        elif not objectives[i][2] and objective[2]:
            objectives[i][2] = objective[2]
    row["objectives"] = objectives
    for role in ("givers", "enders"):
        row[role] = _merge_who(row.get(role) or [], new.get(role) or [])
    for field in ("sexes", "other"):
        merged = dict(new.get(field) or {})
        merged.update(row.get(field) or {})
        row[field] = merged
    return row


# CSV ------------------------------------------------------------------------

def _cell(field, value):
    if field in LISTS or field in ("objectives", "givers", "enders", "sexes", "other"):
        return json.dumps(value or ([] if field not in ("sexes", "other") else {}), ensure_ascii=False,
                          separators=(",", ":")) if value else ""
    if field in FLAGS:
        return "1" if value else ""
    return "" if value is None else value


def _value(field, text):
    if field in LISTS or field in ("objectives", "givers", "enders"):
        return json.loads(text) if text else []
    if field in ("sexes", "other"):
        return json.loads(text) if text else {}
    if field in FLAGS:
        return True if text else None
    if text == "":
        return None
    if field in ("quest", "level", "group", "frequency", "tag", "money", "xp", "requiredMoney", "next"):
        return int(float(text))
    return text


def read(folder):
    path = os.path.join(folder, "quests.csv")
    if not os.path.exists(path):
        return {}
    with open(path, newline="", encoding="utf-8") as source:
        return {int(r["quest"]): {f: _value(f, r.get(f, "")) for f in COLUMNS} for r in csv.DictReader(source)}


def write(folder, rows):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "quests.csv"), "w", newline="", encoding="utf-8") as out:
        writer = csv.DictWriter(out, fieldnames=COLUMNS, lineterminator="\n")
        writer.writeheader()
        for quest_id in sorted(rows):
            writer.writerow({f: _cell(f, rows[quest_id].get(f)) for f in COLUMNS})


def import_saved(folder, saved):
    """Adds the harvest's quests to harvest/quests.csv: (added, updated)."""
    rows = read(folder)
    added = updated = 0
    for quest_id, row in from_saved(saved).items():
        old = rows.get(quest_id)
        merged = merge(old, row)
        if old is None:
            added += 1
        elif merged != old:
            updated += 1
        rows[quest_id] = merged
    write(folder, rows)
    return added, updated


# Texts that change with the character's sex ----------------------------------

TOKEN = re.compile(r"\s+|[^\s]+")


def gendered(male, female):
    """One text with the game's marks where the two versions differ: "Hola,
    chico." and "Hola, chica." -> "Hola, $gchico:chica;." Words are compared
    whole; None when the texts differ in more than a few words (not the same
    text with other genders)."""
    if male is None or female is None:
        return male or female
    a, b = TOKEN.findall(male), TOKEN.findall(female)
    if len(a) != len(b):
        return None
    out, changed = [], 0
    for x, y in zip(a, b):
        if x == y:
            out.append(x)
            continue
        changed += 1
        if x.isspace() or y.isspace():
            return None
        # keep what both share around the word ("chico." / "chica.")
        start = 0
        while start < min(len(x), len(y)) and x[start] == y[start] and not x[start].isalpha():
            start += 1
        end = 0
        while end < min(len(x), len(y)) - start and x[-1 - end] == y[-1 - end] and not x[-1 - end].isalpha():
            end += 1
        tail = x[len(x) - end:] if end else ""
        out.append("%s$g%s:%s;%s" % (x[:start], x[start:len(x) - end], y[start:len(y) - end], tail))
    if changed > max(3, len([t for t in a if not t.isspace()]) // 4):
        return None
    return "".join(out)
