"""How much of each connector our data covers, and when each can go (#673).

A development-only report, printed and never saved. It reads two things:
- the counts `/ms debug coverage` (Debug/Coverage.lua, #672) keeps in
  MapScoutDB.coverage, from the SavedVariables file: for each connector loaded
  in the game (QuestieDB, GatherMate2, AllTheThings) and each kind of data it
  gives us, how many entries it has, how many our pack also has, and how many
  only it has, by map;
- AllTheThings' Forever database against our harvest, as att.py (#604) reads
  them (quests, NPCs and items in the game now), when its folder is there.

For each connector it prints the share our data covers per kind, the maps
where we lack most (where to go and record) and a verdict: "can go" when every
kind it feeds is at least THRESHOLD covered, otherwise how far it still is.
With the results the player used in the game (MapScoutDB.coverage.used,
#674), it also says how many of the latest came only from each connector.
And the words players searched most with nothing found (#679), from the
generator's harvest/empty_searches.csv (ours and players' agreed rows): what
to record next.

    python3 dev/tools/coverage/report.py [--saved MapScout.lua] [--att FOLDER] [--no-att]

Run `/ms debug coverage` in the game, then /reload (that writes the file).
"""

import argparse
import glob
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import att  # noqa: E402

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "datagen"))
import searches  # noqa: E402

THRESHOLD = 0.95  # a connector can go when every kind it feeds is covered at least this much
TOP_MAPS = 10
TOP_WORDS = 20
HARVEST = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "datagen", "harvest")
NO_MAP = 0  # Debug/Coverage.lua's key for what has no place (quests, items)
SAVED = "/Applications/World of Warcraft/_forever_/WTF/Account/*/SavedVariables/MapScout.lua"
ORDER = ("questiedb", "gathermate2", "att")
KINDS = ("creatures", "quests", "items", "vendors", "spirithealers", "meetingstones", "ore", "herb",
         "database quests", "database npcs", "database items")
NAMES = {"questiedb": "QuestieDB", "gathermate2": "GatherMate2", "att": "AllTheThings",
         "pack": "Our pack", "player": "Your records", "game": "The game"}
NO_COUNTS = ("No coverage counts yet in %s.\n"
             "In the game: /ms debug coverage, wait for \"guardado\", then /reload; run this again.")


# The SavedVariables file ---------------------------------------------------------------


def block(text, key):
    """The text of the table `["key"] = { ... }` in a SavedVariables file, or
    None: braces counted outside strings and comments"""
    start = text.find('["%s"] = {' % key)
    if start < 0:
        return None
    i = text.index("{", start)
    depth, quote = 0, None
    while i < len(text):
        c = text[i]
        if quote:
            if c == "\\":
                i += 1
            elif c == quote:
                quote = None
        elif c in "\"'":
            quote = c
        elif text.startswith("--", i):
            end = text.find("\n", i)
            i = len(text) if end < 0 else end
            continue
        elif c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                return text[text.index("{", start):i + 1]
        i += 1
    return None


def plain(value):
    """att.Table → dicts and lists (a table with only a list part is a list)"""
    if isinstance(value, att.Table):
        if value.list and not value.fields:
            return [plain(v) for v in value.list]
        out = {k: plain(v) for k, v in value.fields.items()}
        for i, v in enumerate(value.list, 1):
            out[i] = plain(v)
        return out
    return value


def read_coverage(text):
    """MapScoutDB.coverage of a SavedVariables file's text, or None"""
    found = block(text, "coverage")
    if found is None:
        return None
    coverage = plain(att.Parser(att.tokens(found)).expression())
    return coverage if isinstance(coverage, dict) and coverage.get("connectors") else None


def find_saved(pattern=SAVED):
    """The newest SavedVariables file of MapScout (one per account), or None"""
    files = sorted(glob.glob(pattern), key=os.path.getmtime, reverse=True)
    return files[0] if files else None


# AllTheThings' database ----------------------------------------------------------------


def att_counts(att_data, ours):
    """att.py's comparison as coverage counts: { kind: {total, covered, only} },
    only by uiMapID for what sits in a zone, else NO_MAP"""
    counts = {}
    for kind, row in att.totals(att_data, ours).items():
        only = {}
        for (place, key), ids in att.gaps_by_zone(att_data, ours, kind):
            spot = key if place == "zone" else NO_MAP
            only[spot] = only.get(spot, 0) + len(ids)
        counts["database " + kind] = {"total": row[1], "covered": row[2], "only": only}
    return counts


# The report ----------------------------------------------------------------------------


def share(count):
    return count["covered"] / count["total"] if count.get("total") else 1.0


def still_needed(count, threshold=THRESHOLD):
    """How many more entries our data must cover for this kind to reach the threshold"""
    return max(0, math.ceil(threshold * count.get("total", 0) - 1e-9) - count.get("covered", 0))


def verdict(kinds, threshold=THRESHOLD):
    """("can go", []) or ("not yet", [(kind, share, still needed)]), the farthest first"""
    short = [(kind, share(c), still_needed(c, threshold)) for kind, c in kinds.items() if share(c) < threshold]
    short.sort(key=lambda k: (k[1], -k[2]))
    return ("can go" if not short else "not yet"), short


def ordered(kinds):
    """The kinds in KINDS' order, any other after them by name"""
    return sorted(kinds.items(), key=lambda kv: (KINDS.index(kv[0]) if kv[0] in KINDS else len(KINDS), kv[0]))


def top_maps(kinds, limit=TOP_MAPS):
    """[(uiMapID, total only, { kind: only })] of the maps where only the
    connector has most, and how many have no map"""
    maps, nowhere = {}, 0
    for kind, count in kinds.items():
        for spot, n in (count.get("only") or {}).items():
            if spot == NO_MAP:
                nowhere += n
            else:
                maps.setdefault(spot, {})[kind] = n
    ranked = sorted(((m, sum(k.values()), k) for m, k in maps.items()), key=lambda r: (-r[1], r[0]))
    return ranked[:limit], nowhere


OWN_SOURCES = ("pack", "player", "game")  # Debug/Coverage.lua's sources that are not a connector


def used_last(used):
    """(N, { connector: n }) of the latest results used (MapScoutDB.coverage.used.last)"""
    last = (used or {}).get("last") or []
    if isinstance(last, dict):  # Lua's empty table, or one read with holes
        last = [last[k] for k in sorted(last)]
    only = {}
    for use in last:
        source = str(use).split(" ")[0]
        if source not in OWN_SOURCES:
            only[source] = only.get(source, 0) + 1
    return len(last), only


def used_line(name, used):
    """"Your results: of your last N used, X% came only from it", or None"""
    total, only = used_last(used)
    if not total:
        return None
    return "  Your results: of your last %d used, %s came only from %s" % (
        total, percent(only.get(name, 0) / total), NAMES.get(name, name))


def percent(value):
    return "%d%%" % math.floor(100 * value) if value < 1 else "100%"


def report(coverage, names, out=print, threshold=THRESHOLD, extra=None):
    """extra: { connector: { kind: count } } added to the game's (ATT's database)"""
    connectors = {k: dict(v) for k, v in (coverage.get("connectors") or {}).items()}
    for name, kinds in (extra or {}).items():
        connectors.setdefault(name, {}).update(kinds)
    out("MapScout coverage: how much of each connector our data already has")
    out("Threshold to remove a connector: %s of every kind it feeds\n" % percent(threshold))
    for name in sorted(connectors, key=lambda n: (ORDER.index(n) if n in ORDER else len(ORDER), n)):
        kinds = connectors[name]
        out("%s" % NAMES.get(name, name).upper())
        out("  %-18s %8s %8s %6s %10s" % ("", "ours", "theirs", "share", "to reach"))
        for kind, count in ordered(kinds):
            out("  %-18s %8d %8d %6s %10d" % (kind, count.get("covered", 0), count.get("total", 0),
                                               percent(share(count)), still_needed(count, threshold)))
        maps, nowhere = top_maps(kinds)
        if maps:
            out("  Where we lack most (only %s has them):" % NAMES.get(name, name))
            for map_id, total, by_kind in maps:
                detail = ", ".join("%s %d" % (k, n) for k, n in sorted(by_kind.items(), key=lambda kv: -kv[1]))
                out("    %6d  %-28s %s" % (total, names.get(map_id, "map %d" % map_id)[:28], detail))
        if nowhere:
            out("    %6d  with no map (quests, items)" % nowhere)
        line = used_line(name, coverage.get("used"))
        if line:
            out(line)
        word, short = verdict(kinds, threshold)
        if word == "can go":
            out("  Verdict: can go")
        else:
            out("  Verdict: not yet. %s" % "; ".join("%s at %s, %d more" % (k, percent(s), n) for k, s, n in short))
        out("")
    counts = (coverage.get("used") or {}).get("counts") or {}
    if counts:
        out("RESULTS YOU USED (chosen, looked at or opened in a card; each once a session), all time")
        for source in sorted(counts, key=lambda c: -sum(counts[c].values())):
            kinds = counts[source]
            detail = ", ".join("%s %d" % (k, n) for k, n in sorted(kinds.items(), key=lambda kv: -kv[1]))
            out("  %-14s %6d  %s" % (NAMES.get(source, source), sum(kinds.values()), detail))
        out("")
    if extra:
        out("\"database\" kinds: AllTheThings' Forever database (what is in the game now) against our harvest")
    if coverage.get("skipped"):
        out("Not loaded when counted: %s" % ", ".join(NAMES.get(n, n) for n in coverage["skipped"]))


def searched(rows, out=print, limit=TOP_WORDS):
    """The words searched most with nothing found (#679)"""
    found = searches.most_searched(rows, limit)
    if not found:
        return
    out("SEARCHED WITH NOTHING FOUND: the words in most searches (%d searches in all)" % len(rows))
    for word, n, example in found:
        out("  %6d  %-20s e.g. \"%s\"" % (n, word, example))
    out("")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--saved", help="MapScout's SavedVariables file (default: the newest account's)")
    parser.add_argument("--att", default=att.DEFAULT_ATT, help="the AllTheThings addon folder")
    parser.add_argument("--no-att", action="store_true", help="leave AllTheThings' database out")
    args = parser.parse_args(argv)
    searched(list(searches.read(HARVEST).values()))
    path = args.saved or find_saved()
    if not path or not os.path.exists(path):
        sys.exit(NO_COUNTS % (path or SAVED))
    with open(path, encoding="utf-8", errors="replace") as source:
        coverage = read_coverage(source.read())
    if not coverage:
        sys.exit(NO_COUNTS % path)
    extra = None
    if not args.no_att and os.path.isdir(os.path.join(args.att, att.CAMELOT)):
        extra = {"att": att_counts(att.read_att(args.att), att.read_ours())}
    elif not args.no_att:
        print("(AllTheThings' database not found at %s: only the game's counts)\n" % args.att, file=sys.stderr)
    _, names, _, _ = att.map_tools()
    report(coverage, names, extra=extra)


if __name__ == "__main__":
    main()
