"""Players' contributions (#171, #177): the texts the contribution mode makes
(Core/ContributeExport.lua), read as data and brought into the generator
only where players agree.

Put each text players sent in contributions/ (in folders too), one or more
per file (*.txt), as copied from the game: between "-----BEGIN MAPSCOUT 1 PLAIN-----" (or
DEFLATE: compressed and in Base64) and "-----END MAPSCOUT-----". A text cut,
of an unknown format or malformed is left out and listed.

Each text starts with its anonymous contributor ID; the places it carries
(NPCs, objects, dungeon entrances, guards' directions, graveyards) are
reports, grouped by consensus.py. A group becomes data only when at least
consensus.MIN_CONTRIBUTORS different players agree; our own harvest wins and
counts as checked, as before. The agreed rows are written to
contributions/agreed/ with the columns of the harvest's files (harvest.py
reads them next to its own, never into them) and the rest to
contributions/review.csv, for review. Both are made again on each run.

The other kinds of lines (#486), each with its rule (RULES):
  * added up, every player's (no vote): kills, drops, quest items, objects
    opened, fishing pools (approximate: they only ever make an area), loot
    and skinning counts (each text a batch of its own: a text sent twice
    counts once),
    quest times and deaths (#677: each one a sample), searches that found
    nothing (#679: how many players searched it)
  * grouped like NPCs: sightings of rares and world bosses
  * voted: an item in a vendor's stock, a spell a trainer teaches, enter
    when MIN_CONTRIBUTORS players saw it there; price, level, cost... keep
    the most reported value (the player's own state is never used)
  * quests, per quest: in the language most players sent it in, a text
    enters when MIN_CONTRIBUTORS players sent the same one (spaces
    normalized), per field and character sex; differing texts are left
    for review; a quest without an agreed title is left out
Our harvest wins: something it has (a vendor's item, a trainer's spell, a
quest) takes nothing from players. A kind of line with no rule is reported,
never dropped silently.
"""

import base64
import csv
import glob
import hashlib
import json
import os
import re
import zlib
from collections import Counter, OrderedDict

import consensus
import creatures
import deaths
import drops
import harvest
import lootcounts
import opened
import pools
import questitems
import quests
import questtimes
import searches
import trainerspells
import vendors

FORMAT = "1"
BLOCK = re.compile(r"-----BEGIN MAPSCOUT (\d+) (PLAIN|DEFLATE)-----\s*\n(.*?)\n?-----END MAPSCOUT-----", re.S)
AGREED = "agreed"
REVIEW = "review.csv"
REVIEW_COLUMNS = ["kind", "key", "uiMap", "x", "y", "contributors", "reports", "why"]

# Kinds of line with a place -> (harvest file, their fields after the tag)
PLACES = {
    "npc": ("npcs", ["npc", "locale", "name", "faction", "title", "services", "skill", "uiMap", "x", "y", "seen"]),
    "object": ("objects", ["service", "object", "uiMap", "x", "y"]),
    "entrance": ("entrances", ["instance", "name", "kind", "uiMap", "x", "y"]),
    "direction": ("directions", ["locale", "asked", "name", "poi", "texture", "guard", "uiMap", "x", "y"]),
    "graveyard": ("graveyards", ["how", "npc", "uiMap", "x", "y", "continent", "cx", "cy", "died"]),
}


def blocks(text):
    """([inner text, ...], [problem, ...]) of every marked text in a file"""
    found, problems = [], []
    for marks, how, body in BLOCK.findall(text):
        if marks != "1":
            problems.append("marks version %s unknown" % marks)
            continue
        if how == "PLAIN":
            found.append(body)
            continue
        try:
            packed = base64.b64decode("".join(body.split()), validate=True)
            found.append(zlib.decompress(packed, -15).decode("utf-8"))
        except (ValueError, zlib.error, UnicodeDecodeError) as error:
            problems.append("can't decode a compressed text (%s)" % error)
    begins = text.count("-----BEGIN MAPSCOUT")
    if begins > len(found) + len(problems):
        problems.append("%d text(s) cut: no end mark" % (begins - len(found) - len(problems)))
    return found, problems


def parse(text):
    """(contributor ID, locale, [(tag, [fields])]) of one inner text, or a
    problem (a string) when it isn't a format MapScout knows"""
    lines = text.replace("\r\n", "\n").split("\n")
    header = lines[0].split("\t")
    if len(header) < 3 or header[0] != "contribution":
        return "no contribution header"
    if header[1] != FORMAT:
        return "format %s unknown" % header[1]
    if not header[2]:
        return "no contributor ID"
    records = []
    for line in lines[1:]:
        if line.strip():
            fields = line.split("\t")
            records.append((fields[0], fields[1:]))
    return header[2], header[3] if len(header) > 3 else "", records


def _number(value):
    try:
        return float(value)
    except (TypeError, ValueError):
        return None


# Lines that belong to the line before them
FOLLOWERS = {"objectactivities", "questtext", "questobjective", "questwho"}


def reports(texts, others=None, unknown=None, days=None, weights=None):
    """{harvest file: [row with its "contributor"]} of the places in the
    inner texts, and [problem]. others, when given, gets {kind: [(text ID,
    contributor, saved-like record)]} of the other kinds (see RULES);
    unknown, {tag: lines} of the kinds with no rule. days: {text: the day it
    was sent}; each row gets its "day" and "weight" (consensus.weight, #682),
    and weights, when given, {text ID: (weight, day)}"""
    out = {name: [] for name, _ in PLACES.values()}
    days = days or {}
    newest = max(days.values()) if days else None
    problems = []
    seen_texts = set()
    for text in texts:
        parsed = parse(text)
        if isinstance(parsed, str):
            problems.append(parsed)
            continue
        text_id = hashlib.sha1(text.encode("utf-8")).hexdigest()[:16]
        if text_id in seen_texts:
            continue  # the same text sent twice counts once
        seen_texts.add(text_id)
        day = days.get(text, "")
        heft = consensus.weight(day, newest)
        if weights is not None:
            weights[text_id] = (heft, day)
        contributor, _, records = parsed
        last = None
        quest = None
        for tag, fields in records:
            if tag == "objectactivities" and last is not None:  # the meeting stone just before
                last["activities"] = (fields[0] if fields else "").strip()
                continue
            if tag in ("questtext", "questobjective", "questwho"):
                if quest is not None:
                    _add_to_quest(quest, tag, fields)
                continue
            last = None
            if tag in RULES:
                record = READERS[tag](fields)
                if record is not None and others is not None:
                    others.setdefault(tag, []).append((text_id, contributor, record))
                quest = record if tag == "quest" else None
                continue
            quest = None
            if tag not in PLACES:
                if unknown is not None:
                    unknown[tag] = unknown.get(tag, 0) + 1
                continue
            name, columns = PLACES[tag]
            row = {column: (fields[i] if i < len(fields) else "") for i, column in enumerate(columns)}
            ui_map, x, y = _number(row["uiMap"]), _number(row["x"]), _number(row["y"])
            if not ui_map or x is None or y is None:
                continue
            row.update(uiMap=int(ui_map), x=x, y=y, contributor=contributor, weight=heft, day=day)
            out[name].append(row)
            last = row if tag == "object" else None
    return out, problems


def read_folder(folder, days=None):
    """The inner texts of contributions/**/*.txt (agreed/ apart), and [(file,
    problem)]. days, when given, gets {text: the day in its file's name}
    (the Worker names them "2026-12-22-<id>.txt")"""
    texts, problems = [], []
    for path in sorted(glob.glob(os.path.join(folder, "**", "*.txt"), recursive=True)):
        if os.path.relpath(path, folder).split(os.sep)[0] == AGREED:
            continue
        with open(path, encoding="utf-8") as source:
            found, wrong = blocks(source.read())
        day = re.search(r"(\d{4}-\d{2}-\d{2})", os.path.basename(path))
        if days is not None and day:
            for text in found:
                days.setdefault(text, day.group(1))
        texts += found
        problems += [(os.path.relpath(path, folder), p) for p in wrong]
    return texts, problems


# Bringing in what the Worker kept (#176) ----------------------------------------

BRANCH_FOLDER = "contributions/"  # where the Worker writes on its branch


def import_new(folder, paths, read):
    """Copies the Worker's files (paths on its branch, read(path) -> text)
    that contributions/ hasn't yet, at the same place under it: the files
    imported before are never read again. Returns the new ones, sorted."""
    new = []
    for path in sorted(paths):
        if not path.startswith(BRANCH_FOLDER) or not path.endswith(".txt"):
            continue
        target = os.path.join(folder, *path[len(BRANCH_FOLDER):].split("/"))
        if os.path.exists(target):
            continue
        os.makedirs(os.path.dirname(target), exist_ok=True)
        with open(target, "w", encoding="utf-8", newline="\n") as out:
            out.write(read(path))
        new.append(path)
    return new


def import_branch(folder, ref="origin/contributions"):
    """import_new from the Worker's branch, through git (fetched before)"""
    import subprocess

    def git(*args):
        return subprocess.run(["git"] + list(args), check=True, capture_output=True, text=True).stdout

    paths = git("ls-tree", "-r", "--name-only", ref, BRANCH_FOLDER).split()
    return import_new(folder, paths, lambda path: git("show", "%s:%s" % (ref, path)))


def build(folder, harvest_folder, distance):
    """Reads contributions/, applies each kind's rule and writes agreed/ and
    review.csv: ({file: agreed rows}, [review rows], [(file, problem)])"""
    days, weights = {}, {}
    texts, problems = read_folder(folder, days)
    others, unknown = {}, {}
    found, wrong = reports(texts, others, unknown, days, weights)
    problems += [("", p) for p in wrong]
    problems += [("", "%d line(s) of kind %r with no rule (newer than this generator?)" % (n, tag))
                 for tag, n in sorted(unknown.items())]
    agreed, review = {}, []
    for name, rows in found.items():
        ours = list(harvest.read(harvest_folder, name, extra=False).values())
        agreed[name], left = consensus.agree(name, rows, ours, distance)
        review += left
    agreed.update(added(others))
    agreed["creature_sightings"], left = grouped_sightings(others, harvest_folder, distance, weights)
    review += left
    agreed["vendor_items"], left = voted("stock", others, vendors.read(harvest_folder, extra=False), weights=weights)
    review += left
    agreed["trainer_spells"], left = voted("training", others, trainerspells.read(harvest_folder, extra=False),
                                           weights=weights)
    review += left
    agreed["quests"], left = agreed_quests(others, quests.read(harvest_folder, extra=False))
    review += left
    write(folder, agreed, review)
    return agreed, review, problems


# How each file of agreed/ is written: the harvest's own writers
WRITERS = {
    "creature_kills": creatures.write, "creature_sightings": creatures.write_sightings,
    "item_drop_points": drops.write, "quest_item_drops": questitems.write, "opened_objects": opened.write,
    "fishing_pools": pools.write, "vendor_items": vendors.write, "trainer_spells": trainerspells.write,
    "quests": quests.write, "loot_counts": lootcounts.write, "skinning": lootcounts.write_skinning,
    "quest_times": questtimes.write,
    "player_deaths": deaths.write, "empty_searches": searches.write,
}


def write(folder, agreed, review):
    out = os.path.join(folder, AGREED)
    os.makedirs(out, exist_ok=True)
    for path in glob.glob(os.path.join(out, "*.csv")):
        os.remove(path)  # made again on every run
    for name, write_rows in WRITERS.items():
        if agreed.get(name):
            write_rows(out, agreed[name])
    for name, columns in harvest.FILES.items():
        path = os.path.join(out, name + ".csv")
        rows = agreed.get(name) or []
        if not rows:
            continue
        with open(path, "w", newline="", encoding="utf-8") as target:
            writer = csv.DictWriter(target, fieldnames=columns, lineterminator="\n")
            writer.writeheader()
            for row in rows:
                writer.writerow({c: row.get(c, "") for c in columns})
    path = os.path.join(folder, REVIEW)
    if not review:
        if os.path.exists(path):
            os.remove(path)
        return
    with open(path, "w", newline="", encoding="utf-8") as target:
        writer = csv.DictWriter(target, fieldnames=REVIEW_COLUMNS, lineterminator="\n")
        writer.writeheader()
        for row in review:
            writer.writerow({c: row.get(c, "") for c in REVIEW_COLUMNS})


# The other kinds of lines (#486) ---------------------------------------------

def _f(fields, i):
    return fields[i] if i < len(fields) else ""


def _place(record, fields, at):
    """map, x, y of a line's fields from at on, when given"""
    ui_map, x, y = _number(_f(fields, at)), _number(_f(fields, at + 1)), _number(_f(fields, at + 2))
    if ui_map and x is not None and y is not None:
        record.update(map=int(ui_map), x=x, y=y)
    return record


def _instance(record, text):
    instance, _, difficulty = (text or "").partition(":")
    if instance.isdigit():
        record.update(instance=int(instance), difficulty=int(difficulty) if difficulty.isdigit() else 0)
    return record


def _ints(text):
    return [int(v) for v in (text or "").split() if v.lstrip("-").isdigit()]


def _read_kill(f):
    return _place({"npc": _f(f, 0), "locale": _f(f, 1), "name": _f(f, 2), "level": _f(f, 3),
                   "quests": (_f(f, 4) or "").split(), "reaction": _f(f, 8)}, f, 5)


def _read_sighting(f):
    return _place({"npc": _f(f, 0), "locale": _f(f, 1), "name": _f(f, 2), "level": _f(f, 3), "rank": _f(f, 4),
                   "reaction": _f(f, 5), "radius": _f(f, 9)}, f, 6)


def _read_opened(f):
    return _place({"object": _f(f, 0), "locale": _f(f, 1), "name": _f(f, 2)}, f, 3)


def _read_pool(f):
    return _place({"locale": _f(f, 0), "name": _f(f, 1)}, f, 2)


def _read_drop(f):
    return _instance(_place({"item": _f(f, 0), "locale": _f(f, 1), "name": _f(f, 2), "source": _f(f, 3),
                             "sourceID": _f(f, 4)}, f, 5), _f(f, 8))


def _read_questitem(f):
    return _instance(_place({"item": _f(f, 0), "locale": _f(f, 1), "name": _f(f, 2), "quests": _ints(_f(f, 3)),
                             "source": _f(f, 4), "sourceID": _f(f, 5), "sourceName": _f(f, 6)}, f, 7), _f(f, 10))


def _parts(text, names):
    out = []
    for part in (text or "").split():
        values = part.split(":")
        out.append({name: (values[i] if i < len(values) else "") for i, name in enumerate(names)})
    return out


def _read_stock(f):
    items = {}
    for each in _parts(_f(f, 3), ["item", "price", "quantity", "limited", "extended"]):
        items[each["item"]] = {"price": each["price"], "quantity": each["quantity"] or 1,
                               "limited": each["limited"] == "1", "extended": each["extended"] == "1"}
    return {"npc": _f(f, 0), "locale": _f(f, 1), "name": _f(f, 2), "items": items}


def _read_training(f):
    services = {}
    for each in _parts(_f(f, 4), ["spell", "level", "rank", "cost", "item", "state"]):
        services[each["spell"]] = {"level": each["level"], "rank": each["rank"], "cost": each["cost"],
                                   "item": each["item"]}  # the player's state: never used
    return {"npc": _f(f, 0), "locale": _f(f, 1), "name": _f(f, 2), "skill": _f(f, 3), "services": services}


def _read_loot(f):
    quests_looted = {q["quest"]: q["loots"] for q in _parts(_f(f, 2), ["quest", "loots"])}
    items = {}
    for each in _parts(_f(f, 3), ["item", "quest", "times", "units"]):
        key = each["item"] + (":" + each["quest"] if each["quest"] else "")
        items[key] = {"item": each["item"], "quest": each["quest"], "times": each["times"], "units": each["units"]}
    return {"npc": _f(f, 0), "loots": _f(f, 1), "quests": quests_looted, "items": items}


def _read_skin(f):
    items = {}
    for each in _parts(_f(f, 2), ["item", "times", "units"]):
        items[each["item"]] = {"item": each["item"], "times": each["times"], "units": each["units"]}
    return {"npc": _f(f, 0), "loots": _f(f, 1), "items": items}


def _read_questtime(f):
    return {"quest": _f(f, 0), "minutes": _f(f, 1), "level": _f(f, 2)}


def _read_death(f):
    return _place({"npc": _f(f, 0), "level": _f(f, 1), "quests": _ints(_f(f, 5))}, f, 2)


def _read_nothing(f):
    return {"words": _f(f, 0), "locale": _f(f, 1), "map": _f(f, 2)}


def _items(text):
    return [{"id": int(i), "count": int(c or 1)} for i, _, c in (p.partition(":") for p in (text or "").split())
            if i.isdigit()]


def _read_quest(f):
    if not _f(f, 0).isdigit():
        return None
    record = {"id": int(_f(f, 0)), "locale": _f(f, 1), "title": _f(f, 2), "objectives": [], "givers": {},
              "enders": {}, "sexes": {}, "other": {}}
    for i, field in ((3, "level"), (4, "group"), (5, "frequency"), (7, "tag"), (12, "money"), (13, "xp"),
                     (14, "requiredMoney"), (19, "next")):
        value = _number(_f(f, i))
        record[field] = int(value) if value is not None else None
    for i, field in ((6, "repeatable"), (8, "elite"), (9, "dungeon"), (10, "raid"), (11, "timed")):
        record[field] = _f(f, i) == "1" or None
    record["rewards"], record["choices"] = _items(_f(f, 15)), _items(_f(f, 16))
    record["spells"], record["required"] = _ints(_f(f, 17)), _items(_f(f, 18))
    record["provided"] = _items(_f(f, 20))
    record["header"] = _f(f, 21) or None  # the quest log's heading (#743)
    record["factions"] = {faction: True for faction in (_f(f, 22) or "").split()}
    return record


def _unescape(text):
    return re.sub(r"\\(.)", lambda m: "\n" if m.group(1) == "n" else m.group(1), text or "")


def _add_to_quest(quest, tag, fields):
    if tag == "questtext":
        field, sex, text = _f(fields, 1), _f(fields, 2), _unescape(_f(fields, 3))
        if field not in quests.TEXTS:
            return
        if quest.get(field) in (None, ""):
            quest[field] = text
            if sex.isdigit():
                quest["sexes"][field] = int(sex)
        else:
            quest["other"][field] = text  # as a character of the other sex saw it
    elif tag == "questobjective":
        amount = _number(_f(fields, 3))
        quest["objectives"].append({"type": _f(fields, 2), "amount": int(amount) if amount is not None else None,
                                    "text": _f(fields, 4)})
    elif tag == "questwho":
        role = {"giver": "givers", "ender": "enders"}.get(_f(fields, 1))
        if role and _f(fields, 3):
            spots = []
            for part in (_f(fields, 5) or "").split():
                values = part.split(":")
                if len(values) >= 3 and _number(values[0]) and _number(values[1]) is not None:
                    spots.append([int(_number(values[0])), float(values[1]), float(values[2])]
                                 + ([values[3]] if len(values) > 3 else []))
            who = quest[role]
            who[len(who) + 1] = {"kind": _f(fields, 2), "id": int(_f(fields, 3)) if _f(fields, 3).isdigit()
                                 else _f(fields, 3), "name": _f(fields, 4), "seen": spots}


READERS = {
    "kill": _read_kill, "sighting": _read_sighting, "opened": _read_opened, "pool": _read_pool,
    "drop": _read_drop, "questitem": _read_questitem, "stock": _read_stock, "training": _read_training,
    "loot": _read_loot, "skin": _read_skin, "quest": _read_quest, "questtime": _read_questtime, "death": _read_death,
    "nothing": _read_nothing,
}

# Each kind's rule: "added" (every player's, no vote), "grouped" (like NPCs),
# "voted" (enough players saw it), "texts" (quests)
RULES = {
    "kill": "added", "drop": "added", "questitem": "added", "opened": "added", "pool": "added",
    "loot": "added", "skin": "added", "questtime": "added", "death": "added", "nothing": "added", "sighting": "grouped", "stock": "voted", "training": "voted", "quest": "texts",
}


def _saved(records):
    """{key: record}: one text's records keyed as the harvest's would be"""
    return OrderedDict(("contrib:%s:%d" % (text_id, i), record) for i, (text_id, _, record) in enumerate(records))


def added(others):
    """{harvest file name: rows} of the kinds added up: every player's"""
    out = {}
    for tag, module, name in (("kill", creatures, "creature_kills"), ("drop", drops, "item_drop_points"),
                              ("questitem", questitems, "quest_item_drops"), ("opened", opened, "opened_objects"),
                              ("pool", pools, "fishing_pools"), ("questtime", questtimes, "quest_times"),
                              ("death", deaths, "player_deaths"), ("nothing", searches, "empty_searches")):
        records = others.get(tag, [])
        found = module.from_saved(_saved(records))
        if tag in ("questtime", "death"):  # who sent each: #678 counts different players
            for i, (text_id, contributor, _) in enumerate(records):
                row = found.get("contrib:%s:%d" % (text_id, i))
                if row is not None:
                    row["player"] = contributor
        if found:
            out[name] = found
    loot = []
    for text_id, _, record in others.get("loot", []):
        loot += lootcounts.from_saved("contrib:" + text_id, {record["npc"]: record})
    if loot:
        out["loot_counts"] = loot
    skinning = []
    for text_id, _, record in others.get("skin", []):  # #719
        skinning += lootcounts.from_saved("contrib:" + text_id, {record["npc"]: record})
    if skinning:
        out["skinning"] = skinning
    return out


def grouped_sightings(others, harvest_folder, distance, weights=None):
    """(agreed sighting rows, review rows): grouped like NPCs (#177)"""
    rows = []
    for key, row in creatures.sightings_from_saved(_saved(others.get("sighting", []))).items():
        text_id = key.split(":")[1]
        row["contributor"] = _contributors(others, "sighting").get(text_id, text_id)
        row["weight"], row["day"] = (weights or {}).get(text_id, (1.0, ""))
        rows.append(row)
    ours = list(creatures.read_sightings(harvest_folder, extra=False).values())
    agreed, review = consensus.agree("sightings", rows, ours, distance)
    return {row["key"]: row for row in agreed}, review


def _contributors(others, tag):
    return {text_id: contributor for text_id, contributor, _ in others.get(tag, [])}


def _most(values):
    counts = Counter(values)
    return sorted(counts.items(), key=lambda item: (-item[1], str(item[0])))[0][0]


def _heaviest(pairs):
    """The value with most weight of [(value, weight)] (#682)"""
    totals = Counter()
    for value, heft in pairs:
        totals[value] += heft
    return sorted(totals.items(), key=lambda item: (-item[1], str(item[0])))[0][0]


def voted(tag, others, ours, minimum=None, weights=None):
    """(agreed rows {(npc, id): row}, review rows) of a vendor's stock or a
    trainer's spells: a row enters when enough players saw it there; each
    field keeps the value with most weight (#682: recent reports weigh more;
    weights: {text ID: (weight, day)}); ours (the harvest's keys) win"""
    minimum = consensus.MIN_CONTRIBUTORS if minimum is None else minimum
    module = vendors if tag == "stock" else trainerspells
    seen = OrderedDict()
    for text_id, contributor, record in others.get(tag, []):
        heft = (weights or {}).get(text_id, (1.0, ""))[0]
        for key, row in module.from_saved({record["npc"]: record}).items():
            seen.setdefault(key, {})[contributor] = (row, heft)  # a player's latest
    agreed, review = {}, []
    for key, by_player in seen.items():
        if key in ours:
            continue
        if len(by_player) < minimum:
            review.append({"kind": tag, "key": "%d:%d" % key, "contributors": len(by_player),
                           "reports": len(by_player), "why": "only %d of %d players" % (len(by_player), minimum)})
            continue
        rows = list(by_player.values())
        agreed[key] = {column: _heaviest((row.get(column, ""), heft) for row, heft in rows) for column in module.COLUMNS}
        agreed[key]["_contributors"] = sorted(by_player)  # who agreed (#681), never written
    return agreed, review


def _clean(text):
    return " ".join((text or "").split())


def agreed_quests(others, ours, minimum=None):
    """(agreed quest rows {quest: row}, review rows): per quest, in the
    language most players sent it in; each text (per field and character
    sex) when enough players sent the same one"""
    minimum = consensus.MIN_CONTRIBUTORS if minimum is None else minimum
    by_quest = OrderedDict()
    for _, contributor, record in others.get("quest", []):
        row = quests.from_saved({record["id"]: record})[record["id"]]
        by_quest.setdefault(record["id"], {}).setdefault(row.get("locale") or "", {})[contributor] = row
    agreed, review = {}, []
    for quest_id, by_locale in by_quest.items():
        if quest_id in ours:
            # a quest we know: only its heading (enough players) and the factions (#743)
            known = _known_quest_row(quest_id, by_locale, minimum)
            if known:
                agreed[quest_id] = known
            continue
        locale = sorted(by_locale, key=lambda loc: (-len(by_locale[loc]), loc))[0]
        rows = list(by_locale[locale].values())
        if len(rows) < minimum:
            review.append({"kind": "quests", "key": "%d:%s" % (quest_id, locale), "contributors": len(rows),
                           "reports": len(rows), "why": "only %d of %d players" % (len(rows), minimum)})
            continue
        row, differing = _quest_row(quest_id, locale, rows, minimum)
        for field in differing:
            review.append({"kind": "quests", "key": "%d:%s:%s" % (quest_id, locale, field),
                           "contributors": len(rows), "reports": len(rows), "why": "players sent different texts"})
        if row.get("title"):
            row["_contributors"] = sorted(by_locale[locale])  # who agreed (#681), never written
            agreed[quest_id] = row
    return agreed, review


def _known_quest_row(quest_id, by_locale, minimum):
    """For a quest we know: the quest log's heading enough players sent (in the
    language most sent it in) and the factions of everyone who had it, or None"""
    locale = sorted(by_locale, key=lambda loc: (-len(by_locale[loc]), loc))[0]
    rows = list(by_locale[locale].values())
    header, _ = _vote_text([r.get("header") for r in rows], minimum)
    factions = quests.factions_of([f for r in by_locale.values() for row in r.values() for f in row.get("factions") or []])
    if not header and not factions:
        return None
    return {"quest": quest_id, "locale": locale, "header": header, "factions": factions,
            "_contributors": sorted(by_locale[locale])}


def _vote_text(values, minimum):
    """(the text enough players sent, whether they sent different ones)"""
    values = [v for v in values if _clean(v)]
    if not values:
        return None, False
    counts = Counter(_clean(v) for v in values)
    best, n = sorted(counts.items(), key=lambda item: (-item[1], item[0]))[0]
    if n < minimum:
        return None, len(counts) > 1
    original = next(v for v in values if _clean(v) == best)
    return original, len(counts) > 1


def _quest_row(quest_id, locale, rows, minimum):
    row = {"quest": quest_id, "locale": locale}
    differing = []
    title, wrong = _vote_text([r.get("title") for r in rows], minimum)
    row["title"] = title
    if wrong:
        differing.append("title")
    for field in quests.SCALARS:
        if field in ("locale", "title") or field in quests.TEXTS:
            continue
        values = [r.get(field) for r in rows if r.get(field) not in (None, "")]
        row[field] = _most(values) if values else None
    for field in quests.LISTS + ["objectives"]:
        values = [json.dumps(r.get(field) or [], ensure_ascii=False) for r in rows if r.get(field)]
        row[field] = json.loads(_most(values)) if values else []
    row["sexes"], row["other"] = {}, {}
    for field in quests.TEXTS:
        by_sex = {}
        for r in rows:
            sex = (r.get("sexes") or {}).get(field)
            if r.get(field):
                by_sex.setdefault(sex, []).append(r[field])
            if (r.get("other") or {}).get(field):
                by_sex.setdefault(5 - sex if sex in (2, 3) else None, []).append(r["other"][field])
        versions = {}
        for sex, values in by_sex.items():
            text, wrong = _vote_text(values, minimum)
            if wrong:
                differing.append(field)
            if text:
                versions[sex] = text
        if versions:
            first = sorted(versions, key=lambda s: (s is None, s or 0))[0]
            row[field] = versions[first]
            if first is not None:
                row["sexes"][field] = first
                other = versions.get(5 - first)
                if other:
                    row["other"][field] = other
        else:
            row[field] = None
    for role in ("givers", "enders"):
        found = OrderedDict()
        for r in rows:
            for who in {(w["kind"], w["id"]): w for w in r.get(role) or []}.values():
                found.setdefault((who["kind"], who["id"]), []).append(who)
        row[role] = []
        for (kind, who_id), reports in found.items():
            if len(reports) >= minimum:
                spots = []
                for w in reports:
                    spots += harvest.spots(w.get("seen"))
                row[role].append({"kind": kind, "id": who_id, "name": _most(w.get("name") or "" for w in reports),
                                  "seen": harvest.spots_text(spots)})
    row["factions"] = quests.factions_of([f for r in rows for f in r.get("factions") or []])  # (#743)
    return row, sorted(set(differing))
