"""The figures of the site's data page (docs/data/) and of the home page's
section about it, counted from the generated data pack
(MapScout_Data_Forever/*.lua), so they never have to be written by hand:

    python3 dev/tools/site/data_page.py          # writes docs/data/data.json
    python3 dev/tools/site/data_page.py --check  # fails when it isn't up to date (CI)

  data.json   every count the pages show, and how many quests and creatures
              there are for each five levels

Python's standard library only.
"""

import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
PACK = os.path.join(ROOT, "MapScout_Data_Forever")
OUT = os.path.join(ROOT, "docs", "data")

TOKEN = re.compile(r'\s+|--[^\n]*|("(?:\\.|[^"\\])*")|(-?\d+(?:\.\d+)?)|([A-Za-z_]\w*)|([{}\[\]=,;])')
WORDS = {"true": True, "false": False, "nil": None}


class Table:
    """A Lua table: its keyed fields, and its list part"""

    def __init__(self):
        self.fields, self.items = {}, []

    def get(self, key, default=None):
        return self.fields.get(key, default)

    def each(self, key):
        found = self.fields.get(key)
        return found.items if found else []

    def __getitem__(self, i):
        return self.items[i]

    def __len__(self):
        return len(self.fields) + len(self.items)


def read(name, folder=PACK):
    """What one of the pack's files returns"""
    with open(os.path.join(folder, name + ".lua"), encoding="utf-8") as source:
        text = source.read()
    tokens, at = [], text.index("return {") + len("return ")
    while at < len(text):
        found = TOKEN.match(text, at)
        if not found:
            raise ValueError("%s.lua: can't read %r" % (name, text[at:at + 40]))
        at = found.end()
        string, number, word, mark = found.groups()
        if string is not None:
            tokens.append(("value", re.sub(r"\\(.)", lambda m: "\n" if m.group(1) == "n" else m.group(1), string[1:-1])))
        elif number:
            tokens.append(("value", float(number) if "." in number else int(number)))
        elif word == "end":
            break
        elif word:
            tokens.append(("word", word))
        elif mark:
            tokens.append(("mark", mark))
    value, _ = _value(tokens, 0)
    return value


def _value(tokens, i):
    kind, token = tokens[i]
    if (kind, token) != ("mark", "{"):
        return (WORDS[token] if kind == "word" else token), i + 1
    table, i = Table(), i + 1
    while tokens[i] != ("mark", "}"):
        if tokens[i] == ("mark", "["):
            key = tokens[i + 1][1]
            table.fields[key], i = _value(tokens, i + 4)
        elif tokens[i][0] == "word" and tokens[i + 1] == ("mark", "="):
            key = tokens[i][1]
            table.fields[key], i = _value(tokens, i + 2)
        else:
            item, i = _value(tokens, i)
            table.items.append(item)
        if tokens[i] in (("mark", ","), ("mark", ";")):
            i += 1
    return table, i + 1


def by_levels(levels):
    """How many for levels 1-5, 6-10... 56-60"""
    out = [0] * 12
    for level in levels:
        if 1 <= level <= 60:
            out[(level - 1) // 5] += 1
    return out


def tally(values):
    out = {}
    for value in values:
        out[value] = out.get(value, 0) + 1
    return dict(sorted(out.items(), key=lambda kv: (-kv[1], str(kv[0]))))


def counts(pack):
    """data.json's content"""
    quests = pack["Quests"].get("quests").fields.values()
    creatures = pack["Creatures"].get("creatures").fields.values()
    items = pack["Items"].get("items").fields
    spells = pack["Spells"].get("spells").fields.values()
    services = [row for rows in pack["Services"].get("maps").fields.values() for row in rows.items]
    docks = pack["Transport"].get("docks").fields.values()
    places = pack["Places"].get("places").fields.values()
    entrances = pack["Dungeons"].get("entrances").fields.values()
    sources = [(item, source) for item, entry in items.items() for source in entry.each("sources")]
    sold = [(item, source) for item, source in sources if source[0] == "vendor"]
    ranks = tally(c.get("rank") for c in creatures)
    spots = lambda name: sum(len(rows) for rows in pack[name].get("maps").fields.values())  # noqa: E731
    return {
        "build": pack["Quests"].get("build"),
        "quests": {
            "total": len(quests),
            "npcs": len(pack["Quests"].get("npcSpots")),
            "timed": sum(1 for q in quests if q.get("play")),
            "chained": sum(1 for q in quests if q.get("next")),
            "levels": by_levels(q.get("level", 0) for q in quests),
        },
        "creatures": {
            "total": len(creatures),
            "areas": sum(1 for c in creatures if c.get("areas")),
            "rare": ranks.get("rare", 0),
            "rareelite": ranks.get("rareelite", 0),
            "worldboss": ranks.get("worldboss", 0),
            "levels": by_levels(c.get("levels")[0] for c in creatures if c.get("levels")),
        },
        "items": {
            "total": len(items),
            "sold": len({item for item, _ in sold}),
            "sellers": len({source[1] for _, source in sold}),
            "chance": len({item for item, source in sources if source.get("loots")}),
            "farm": sum(1 for entry in items.values() if entry.get("subzones")),
        },
        "learn": {
            "spells": len(spells),
            "classes": sum(1 for s in spells if s.get("classes")),
            "recipes": sum(1 for s in spells if s.get("item")),
            "trainers": len({row[7] for row in pack["Trainers"].get("npcs").items}),
        },
        "services": {
            "total": len(services),
            "kinds": tally(row[0] for row in services),
            "vendors": len(pack["Services"].get("vendors")),
            "healers": spots("SpiritHealers"),
            "stones": spots("MeetingStones"),
        },
        "world": {
            "dungeons": sum(1 for e in entrances if e[0] == "dungeon"),
            "raids": sum(1 for e in entrances if e[0] == "raid"),
            "entrances": sum(1 for e in entrances if e[1]),
            "towns": sum(1 for p in places if p[0] == "town"),
            "places": sum(1 for p in places if p[0] == "place"),
            "subzones": len(pack["Places"].get("areas")),
            "docks": len(docks),
            "lifts": len(pack["Transport"].get("lifts")),
        },
    }


def made(folder=PACK):
    """{file: content} of docs/data/"""
    names = ("Quests", "Creatures", "Items", "Spells", "Trainers", "Services", "SpiritHealers", "MeetingStones",
             "Dungeons", "Places", "Transport")
    pack = {name: read(name, folder) for name in names}
    return {
        "data.json": json.dumps(counts(pack), indent=1, ensure_ascii=False) + "\n",
    }


def main(argv):
    old = []
    for name, content in made().items():
        path = os.path.join(OUT, name)
        if "--check" in argv:
            if not os.path.exists(path) or open(path, encoding="utf-8").read() != content:
                old.append(name)
            continue
        os.makedirs(OUT, exist_ok=True)
        with open(path, "w", encoding="utf-8", newline="\n") as out:
            out.write(content)
        print("docs/data/%s: %d bytes" % (name, len(content.encode("utf-8"))))
    if old:
        print("Not up to date: %s. Run python3 dev/tools/site/data_page.py" % ", ".join(old))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
