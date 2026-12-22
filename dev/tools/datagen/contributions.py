"""Players' contributions (#171, #177): the texts the contribution mode makes
(Core/ContributeExport.lua), read as data and brought into the generator
only where players agree.

Put each text players sent in contributions/, one or more per file (*.txt),
as copied from the game: between "-----BEGIN MAPSCOUT 1 PLAIN-----" (or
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

The other kinds of lines (quests, kills, drops, stock, loot counts...) are
read but not used yet (#486).
"""

import base64
import csv
import glob
import os
import re
import zlib

import consensus
import harvest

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


def reports(texts):
    """{harvest file: [row with its "contributor"]} of the places in the
    inner texts, and [problem]"""
    out = {name: [] for name, _ in PLACES.values()}
    problems = []
    for text in texts:
        parsed = parse(text)
        if isinstance(parsed, str):
            problems.append(parsed)
            continue
        contributor, _, records = parsed
        last = None
        for tag, fields in records:
            if tag == "objectactivities" and last is not None:  # the meeting stone just before
                last["activities"] = (fields[0] if fields else "").strip()
                continue
            last = None
            if tag not in PLACES:
                continue  # read, not used yet (#486), or a kind newer than this reader
            name, columns = PLACES[tag]
            row = {column: (fields[i] if i < len(fields) else "") for i, column in enumerate(columns)}
            ui_map, x, y = _number(row["uiMap"]), _number(row["x"]), _number(row["y"])
            if not ui_map or x is None or y is None:
                continue
            row.update(uiMap=int(ui_map), x=x, y=y, contributor=contributor)
            out[name].append(row)
            last = row if tag == "object" else None
    return out, problems


def read_folder(folder):
    """The inner texts of contributions/*.txt, and [(file, problem)]"""
    texts, problems = [], []
    for path in sorted(glob.glob(os.path.join(folder, "*.txt"))):
        with open(path, encoding="utf-8") as source:
            found, wrong = blocks(source.read())
        texts += found
        problems += [(os.path.basename(path), p) for p in wrong]
    return texts, problems


def build(folder, harvest_folder, distance):
    """Reads contributions/, agrees on its places and writes agreed/ and
    review.csv: ({file: agreed rows}, [review rows], [(file, problem)])"""
    texts, problems = read_folder(folder)
    found, wrong = reports(texts)
    problems += [("", p) for p in wrong]
    agreed, review = {}, []
    for name, rows in found.items():
        ours = list(harvest.read(harvest_folder, name, extra=False).values())
        agreed[name], left = consensus.agree(name, rows, ours, distance)
        review += left
    write(folder, agreed, review)
    return agreed, review, problems


def write(folder, agreed, review):
    out = os.path.join(folder, AGREED)
    os.makedirs(out, exist_ok=True)
    for name, columns in harvest.FILES.items():
        path = os.path.join(out, name + ".csv")
        rows = agreed.get(name) or []
        if not rows:
            if os.path.exists(path):
                os.remove(path)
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
