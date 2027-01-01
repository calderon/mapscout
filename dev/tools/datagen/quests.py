"""Quests recorded in the game (Core/RecorderQuests.lua, kept by the harvest
mode in MapScout's SavedVariables), brought into harvest/quests.csv: one row
per quest, and the pack's quests category (Quests.lua) made from it.
Forever's client has almost no quest data (QuestV2 only lists IDs), so this
is our only source.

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
  factions                      ["Alliance", "Horde"]: of the characters who
                                had it (#743); header is the quest log's
                                heading it was under (its zone or dungeon)
Texts keep their line breaks; the player's name, race and class are $N, $R,
$C. gendered() joins the two versions of a text with the game's $g marks.
"""

import csv
import json
import os
import re

import harvest
import lua

COLUMNS = ["quest", "locale", "title", "level", "group", "frequency", "repeatable", "tag", "elite", "dungeon",
           "raid", "timed", "money", "xp", "requiredMoney", "rewards", "choices", "spells", "required", "provided",
           "next", "objectives", "givers", "enders", "text", "objective", "progress", "completion", "sexes", "other",
           "header", "factions"]

SCALARS = ["locale", "title", "level", "group", "frequency", "repeatable", "tag", "elite", "dungeon", "raid", "timed",
           "money", "xp", "requiredMoney", "next", "text", "objective", "progress", "completion", "header"]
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
        row["factions"] = factions_of(q.get("factions"))
        out[row["quest"]] = row
    return out


FACTIONS = ("Alliance", "Horde")


def factions_of(value):
    """The factions of a record: {"Alliance": True} or a list, sorted"""
    if isinstance(value, dict):
        value = [k for k, v in value.items() if v]
    return sorted(f for f in (value or []) if f in FACTIONS)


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
    row["factions"] = factions_of((row.get("factions") or []) + (new.get("factions") or []))
    return row


# CSV ------------------------------------------------------------------------

def _cell(field, value):
    if field in LISTS or field in ("objectives", "givers", "enders", "sexes", "other", "factions"):
        return json.dumps(value or ([] if field not in ("sexes", "other") else {}), ensure_ascii=False,
                          separators=(",", ":")) if value else ""
    if field in FLAGS:
        return "1" if value else ""
    return "" if value is None else value


def _value(field, text):
    if field in LISTS or field in ("objectives", "givers", "enders", "factions"):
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


def read(folder, extra=True):
    """{quest: row} of harvest/quests.csv and (extra) of what players agree
    on (#486); ours win"""
    out = {}
    for path in harvest.paths(folder, "quests.csv", extra):
        with open(path, newline="", encoding="utf-8") as source:
            for r in csv.DictReader(source):
                row = {f: _value(f, r.get(f, "")) for f in COLUMNS}
                known = out.get(row["quest"])
                if known is None:
                    out[row["quest"]] = row
                    continue
                # ours win; what players agree on only adds a missing heading and
                # the factions (#743)
                if not known.get("header") and row.get("header"):
                    known["header"] = row["header"]
                known["factions"] = factions_of((known.get("factions") or []) + (row.get("factions") or []))
    return out


def write(folder, rows):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, "quests.csv"), "w", newline="", encoding="utf-8") as out:
        writer = csv.DictWriter(out, fieldnames=COLUMNS, lineterminator="\n")
        writer.writeheader()
        for quest_id in sorted(rows):
            writer.writerow({f: _cell(f, rows[quest_id].get(f)) for f in COLUMNS})


def import_saved(folder, saved):
    """Adds the harvest's quests to harvest/quests.csv: (added, updated)."""
    rows = read(folder, extra=False)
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


# The pack's quests category -------------------------------------------------

MALE, FEMALE = 2, 3


def text_for_both(row, field):
    """A text as the pack keeps it: both sexes' versions joined with $g when
    the quest was seen by both, else the one seen (also when they can't be
    joined)."""
    seen = row.get(field)
    other = (row.get("other") or {}).get(field)
    if not seen or not other:
        return seen or None
    sex = (row.get("sexes") or {}).get(field, MALE)
    male, female = (seen, other) if sex != FEMALE else (other, seen)
    return gendered(male, female) or seen


def item_chains(starts, drops_from, kills_for):
    """{questA: {(questB, objective), ...}}: the quests that come before quest
    A because A starts with an item (ItemSparse.StartQuestID: starts {item:
    quest}) that drops (drops_from {item: {npc}}) from a creature that quest
    B's objective asks to kill (kills_for {npc: {(quest, objective)}}) (#714)."""
    before = {}
    for item, quest in starts.items():
        for npc in drops_from.get(item, ()):
            for other, objective in kills_for.get(npc, ()):
                if other != quest:
                    before.setdefault(quest, set()).add((other, objective))
    return before


def item_starts(item_rows, wanted):
    """{item: quest} of the client's ItemSparse rows that start a quest, for
    the items in wanted."""
    out = {}
    for row in item_rows:
        item, quest = int(row.get("ID") or 0), int(row.get("StartQuestID") or 0)
        if quest > 0 and item in wanted:
            out[item] = quest
    return out


def creature_drops(loot_rows):
    """{item: {npc}} of the loot points (drops.loot_points) that came from a creature."""
    out = {}
    for row in loot_rows:
        if row.get("source") == "npc" and row.get("sourceID") not in (None, ""):
            out.setdefault(int(row["item"]), set()).add(int(row["sourceID"]))
    return out


def creature_kills(kill_rows):
    """{npc: {(quest, objective)}} of the kills (creatures.read): the quest
    objectives that name it ("279:1 99128:1")."""
    out = {}
    for row in kill_rows:
        for text in (row.get("quests") or "").split():
            quest, _, objective = text.partition(":")
            if quest.isdigit() and objective.isdigit():
                out.setdefault(int(row["npc"]), set()).add((int(quest), int(objective)))
    return out


def _asks_one(row, objective):
    """Whether a quest's objective asks to kill one creature (a named one, as
    Valraxx), not some of many (whose items drop from any of them)."""
    found = (row.get("objectives") or [])[objective - 1:objective]
    return bool(found) and found[0][1] == 1


def fix_next(rows, before):
    """Checks each quest's next one (recorded: what its NPC offered right
    after the hand-in) against what the items say (item_chains). A quest
    started by an item can be done out of order, and the NPC then offers the
    quest that should have come first: a next quest that comes before it is
    left out. A quest with no next one that asks to kill one creature gets
    the quest its item starts, when that is the only one (an item that drops
    from any of many creatures is no chain: Furlbrow's Deed). Changes rows;
    returns what it did, a line each."""
    by_id = {row["quest"]: row for row in rows}
    said, after = [], {}
    for quest, earlier in sorted(before.items()):
        row = by_id.get(quest)
        if row and row.get("next") in {other for other, _ in earlier}:
            said.append("quests: %d's next quest %d comes before it (it starts with an item that %d's creature "
                        "drops): left out" % (quest, row["next"], row["next"]))
            row["next"] = None
        for other, objective in earlier:
            after.setdefault(other, {})[quest] = objective
    for quest, later in sorted(after.items()):
        row = by_id.get(quest)
        if row and not row.get("next") and len(later) == 1:
            (follow, objective), = later.items()
            if _asks_one(row, objective):
                row["next"] = follow
                said.append("quests: %d's next quest is %d (the item its creature drops starts it)" % (quest, follow))
    return said


PLAY = ("minutes", "handins", "deaths", "players", "killer", "killerDeaths")


def pack(rows, play=None, creature_names=None):
    """{quest: entry} for Quests.lua, and {"npc"|"object": {id: {locale:
    name}}} of their givers and enders. Only quests with a title. play:
    questtimes.stats() (#678), each quest's under "play", its killer's name
    (creature_names: {npc: {locale: name}}) with the NPCs' names."""
    out, names = {}, {"npc": {}, "object": {}}
    seen = {"npc": {}, "object": {}}  # every place each giver and ender was talked to
    for row in rows:
        locale = row.get("locale")
        if not row.get("title") or not locale:
            continue
        texts = {"title": row["title"]}
        for field in TEXTS:
            text = text_for_both(row, field)
            if text:
                texts[field] = text
        objectives = [[o[0] or "", o[1] or 0] for o in row.get("objectives") or []]
        if any(o[2] for o in row.get("objectives") or []):
            texts["objectives"] = [o[2] or "" for o in row["objectives"]]
        if row.get("header"):
            texts["zone"] = row["header"]  # the quest log's heading: its zone or dungeon (#743)
        entry = {"texts": {locale: texts}, "objectives": objectives}
        if row.get("factions"):
            entry["factions"] = list(row["factions"])
        for field in ("level", "money", "xp", "requiredMoney", "next"):
            if row.get(field):
                entry[field] = row[field]
        for field in ("rewards", "choices", "required"):
            entry[field] = [list(i) for i in row.get(field) or []]
        for role in ("givers", "enders"):
            entry[role] = []
            for who in row.get(role) or []:
                if who.get("kind") not in names or not who.get("id"):
                    continue
                entry[role].append([who["kind"], int(who["id"])])
                if who.get("name"):
                    names[who["kind"]].setdefault(int(who["id"]), {})[locale] = who["name"]
                seen[who["kind"]].setdefault(int(who["id"]), []).extend(harvest.spots(who.get("seen")))
            entry[role].sort()
        found = (play or {}).get(int(row["quest"]))
        if found:
            entry["play"] = {field: found[field] for field in PLAY if found.get(field) is not None}
            killer = found.get("killer")
            if killer and (creature_names or {}).get(killer):
                names["npc"].setdefault(killer, {}).update(creature_names[killer])
        out[row["quest"]] = entry
    names["spots"] = {kind: {who: spot for who, found in by_id.items() for spot in [place(found)] if spot}
                      for kind, by_id in seen.items()}
    return out, names


def place(found):
    """One place of a giver or ender from where it was talked to ([(uiMap,
    x, y, spawn)]): on the map it was seen on most, the middle of its x and
    its y (a walking one is found about there); None if never seen."""
    if not found:
        return None
    maps = {}
    for spot in found:
        maps[spot[0]] = maps.get(spot[0], 0) + 1
    best = max(sorted(maps), key=lambda m: maps[m])
    xs = sorted(s[1] for s in found if s[0] == best)
    ys = sorted(s[2] for s in found if s[0] == best)
    return best, round(xs[len(xs) // 2], 4), round(ys[len(ys) // 2], 4)


def _names_text(by_locale):
    return "{ %s }" % ", ".join("%s = %s" % (locale, lua.string(name)) for locale, name in sorted(by_locale.items()))


def write_pack(path, version, date, entries, names):
    """Writes Quests.lua; returns how many quests."""
    out = [lua.header("quests", version, date, [
        "harvest/quests.csv: quest windows recorded in the game with the harvest mode",
    ])]
    out.append("local _, pack = ...\n")
    out.append("-- Built only when MapScout asks for it (see Pack.lua)")
    out.append("pack.categories.quests = function()")
    out.append("\treturn {")
    out.append("\t\tbuild = %s," % lua.string(version))
    out.append("\t\t-- [questID] = { level, money (copper), xp, requiredMoney (copper), next (the quest its")
    out.append("\t\t--   giver offered right after it was handed in: the next of its chain, #605),")
    out.append("\t\t--   rewards, choices, required = { { itemID, count } },")
    out.append('\t\t--   objectives = { { type ("item", "monster", "object", "event", "log"...), amount } },')
    out.append('\t\t--   givers, enders = { { "npc"|"object", id } },')
    out.append("\t\t--   factions = { \"Alliance\", \"Horde\" } (of the players who had it, #743),")
    out.append("\t\t--   texts = { [locale] = { title, text, objective, progress, completion, zone (the quest")
    out.append("\t\t--     log's heading: its zone or dungeon, #743),")
    out.append("\t\t--     objectives = { text of each objective, \"\" when unknown } } } }")
    out.append("\t\t--   play = { minutes (the median played from accepting to handing in), handins (timed),")
    out.append("\t\t--     deaths (players killed with it in their log), players (different ones who sent")
    out.append("\t\t--     either), killer (the creature that killed most), killerDeaths } (#678)")
    out.append("\t\t-- Texts keep $N, $R, $C (the player's name, race, class) and $gmale:female;")
    out.append("\t\tquests = {")
    for quest in sorted(entries):
        entry = entries[quest]
        out.append("\t\t\t[%d] = {" % quest)
        for field in ("level", "money", "xp", "requiredMoney", "next"):
            if entry.get(field):
                out.append("\t\t\t\t%s = %d," % (field, entry[field]))
        for field in ("rewards", "choices", "required", "objectives", "givers", "enders"):
            if entry.get(field):
                out.append("\t\t\t\t%s = { %s }," % (field, ", ".join(lua.row(r) for r in entry[field])))
        if entry.get("factions"):
            out.append("\t\t\t\tfactions = %s," % lua.row(entry["factions"]))
        if entry.get("play"):
            out.append("\t\t\t\tplay = { %s }," % ", ".join(
                "%s = %d" % (field, entry["play"][field]) for field in PLAY if field in entry["play"]))
        out.append("\t\t\t\ttexts = {")
        for locale in sorted(entry["texts"]):
            texts = entry["texts"][locale]
            out.append("\t\t\t\t\t%s = {" % locale)
            for field in ["title"] + TEXTS + ["zone"]:
                if texts.get(field):
                    out.append("\t\t\t\t\t\t%s = %s," % (field, lua.string(texts[field])))
            if texts.get("objectives"):
                out.append("\t\t\t\t\t\tobjectives = %s," % lua.row(texts["objectives"]))
            out.append("\t\t\t\t\t},")
        out.append("\t\t\t\t},")
        out.append("\t\t\t},")
    out.append("\t\t},")
    for kind, field in (("npc", "npcs"), ("object", "objects")):
        out.append("\t\t-- [%s] = { [locale] = name }: the givers' and enders' names" % (
            "npcID" if kind == "npc" else "objectID"))
        out.append("\t\t%s = {" % field)
        for who in sorted(names[kind]):
            out.append("\t\t\t[%d] = %s," % (who, _names_text(names[kind][who])))
        out.append("\t\t},")
    for kind, field in (("npc", "npcSpots"), ("object", "objectSpots")):
        out.append("\t\t-- [%s] = { uiMapID, x, y } (0-1): where players talked to it, one place (#784)" % (
            "npcID" if kind == "npc" else "objectID"))
        out.append("\t\t%s = {" % field)
        spots = names.get("spots", {}).get(kind, {})
        for who in sorted(spots):
            m, x, y = spots[who]
            out.append("\t\t\t[%d] = { %d, %s, %s }," % (who, m, harvest._num(x), harvest._num(y)))
        out.append("\t\t},")
    out.append("\t}")
    out.append("end")
    with open(path, "w", encoding="utf-8", newline="\n") as target:
        target.write("\n".join(out) + "\n")
    return len(entries)
