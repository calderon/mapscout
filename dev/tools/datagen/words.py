"""Known words (#679): every word of the game's own names, as short hashes,
so the recorder can tell a search that found nothing only when each of its
words is one of them (Core/RecorderSearches.lua). A player's name or
anything typed by mistake is then never recorded.

The words come from the client's tables in MapScout's languages (items,
zones, places, maps, objects, group finder activities) and from the names
recorded in the game (NPCs and their titles, creatures killed, quest
titles). Each is normalized as the addon does (ns.Normalize, Core/Util.lua:
normalize here) and hashed as the addon does (Searches.Hash: hash here).

Words.lua: pack.categories.words = { build, count, hashes }, hashes the
sorted 8-letter hex hashes one after the other in a single string (written
in lines, joined when the category is built) (the addon
looks a word up with a binary search, without building a table).
"""

import csv
import os
import re

import harvest
import lua

PRIME = 4294967291  # the largest prime below 2^32 (Searches.PRIME)
HASH_SIZE = 8
PER_LINE = 16  # hashes per line of Words.lua

# Client tables and their name columns
TABLES = [("ItemSparse", "Display_lang"), ("AreaTable", "AreaName_lang"), ("Map", "MapName_lang"),
          ("AreaPOI", "Name_lang"), ("GameObjects", "Name_lang"), ("GroupFinderActivity", "FullName_lang")]
# Harvest files and their name columns (with players' agreed rows)
HARVEST = [("npcs.csv", "name"), ("npcs.csv", "title"), ("creature_kills.csv", "name"),
           ("creature_sightings.csv", "name"), ("quests.csv", "title")]

# ns.Normalize ---------------------------------------------------------------------

# U+00C0 .. U+00FF in order (Core/Util.lua's LATIN1)
_LATIN1 = [
    "a", "a", "a", "a", "a", "a", "ae", "c", "e", "e", "e", "e", "i", "i", "i", "i",
    "d", "n", "o", "o", "o", "o", "o", " ", "o", "u", "u", "u", "u", "y", "th", "ss",
    "a", "a", "a", "a", "a", "a", "ae", "c", "e", "e", "e", "e", "i", "i", "i", "i",
    "d", "n", "o", "o", "o", "o", "o", " ", "o", "u", "u", "u", "u", "y", "th", "y",
]
_ACCENTS = {bytes([195, 128 + i]): plain.encode() for i, plain in enumerate(_LATIN1)}
_ACCENTS[b"\xc5\x92"] = b"oe"
_ACCENTS[b"\xc5\x93"] = b"oe"
_APOSTROPHES = [b"\xe2\x80\x99", b"\xe2\x80\x98", b"\xc2\xb4"]
_PUNCT = set(b"!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~") | set(range(0, 32)) | {127}
_SPACE = set(b" \t\n\v\f\r")


def _strip_codes(text):
    text = re.sub(rb"\|c[0-9a-fA-F]{8}", b"", text)
    text = text.replace(b"|r", b"")
    text = re.sub(rb"\|T.*?\|t", b" ", text)
    text = re.sub(rb"\|A.*?\|a", b" ", text)
    text = re.sub(rb"\|H.*?\|h(.*?)\|h", rb"\1", text)
    return text.replace(b"||", b" ")


def normalize(text):
    """The text as ns.Normalize leaves it (bytes in, bytes out, as Lua)"""
    if isinstance(text, str):
        text = text.encode("utf-8")
    if b"|" in text:
        text = _strip_codes(text)
    text = text.replace(b"'", b"").replace(b"`", b"")
    if any(b >= 128 for b in text):
        for mark in _APOSTROPHES:
            text = text.replace(mark, b"")
        out = bytearray()
        i = 0
        while i < len(text):
            b = text[i]
            nxt = text[i + 1] if i + 1 < len(text) else None
            if b in (195, 197) and nxt is not None and 128 <= nxt <= 191:
                pair = text[i:i + 2]
                out += _ACCENTS.get(pair, pair)
                i += 2
            elif b == 226 and nxt == 128 and i + 2 < len(text) and 128 <= text[i + 2] <= 191:
                out += b" "
                i += 3
            elif b == 194 and nxt is not None and 128 <= nxt <= 191:
                out += b" "
                i += 2
            else:
                out.append(b)
                i += 1
        text = bytes(out)
    text = bytes(b + 32 if 65 <= b <= 90 else b for b in text)  # ASCII only, as Lua's lower
    text = bytes(32 if b in _PUNCT else b for b in text)
    return b" ".join(w for w in _split(text))


def _split(text):
    word = bytearray()
    for b in text:
        if b in _SPACE:
            if word:
                yield bytes(word)
                word = bytearray()
        else:
            word.append(b)
    if word:
        yield bytes(word)


def split(text):
    """The normalized words of a text (ns.SplitWords of ns.Normalize)"""
    return list(_split(normalize(text)))


def hash_word(word):
    """Searches.Hash: 8 hex letters"""
    if isinstance(word, str):
        word = word.encode("utf-8")
    h = 0
    for b in word:
        h = (h * 131 + b) % PRIME
    return "%08x" % h


# The list -------------------------------------------------------------------------

def collect(tables, locales, folder):
    """The set of known words (bytes) of the client's tables (tables.rows)
    and the harvest's names"""
    words = set()
    for name, column in TABLES:
        for locale in locales:
            for row in tables.rows(name, locale):
                words.update(split(row.get(column) or ""))
    for file, column in HARVEST:
        for path in harvest.paths(folder, file, True):
            with open(path, newline="", encoding="utf-8") as source:
                for row in csv.DictReader(source):
                    words.update(split(row.get(column) or ""))
    return words


def hashes(words):
    return sorted({hash_word(w) for w in words})


def write_pack(path, version, date, words):
    """Writes Words.lua; returns (words, hashes, bytes written)"""
    found = hashes(words)
    out = [lua.header("words", version, date, [
        "the names of ItemSparse, AreaTable, Map, AreaPOI, GameObjects and GroupFinderActivity in MapScout's "
        "languages; harvest/npcs.csv, creature_kills.csv, creature_sightings.csv and quests.csv (names recorded "
        "in the game): every word, normalized and hashed (dev/tools/datagen/words.py)",
    ])]
    out.append("local _, pack = ...\n")
    out.append("-- Built only when MapScout asks for it (see Pack.lua)")
    out.append("pack.categories.words = function()")
    out.append("\treturn {")
    out.append("\t\tbuild = %s," % lua.string(version))
    out.append("\t\t-- the words of the game's names, as Searches.Hash makes them (Core/RecorderSearches.lua):")
    out.append("\t\t-- %d hashes of %d letters, sorted, one after the other" % (len(found), HASH_SIZE))
    out.append("\t\tcount = %d," % len(found))
    out.append("\t\thashes = table.concat({")
    for i in range(0, len(found), PER_LINE):
        out.append("\t\t\t\"%s\"," % "".join(found[i:i + PER_LINE]))
    out.append("\t\t}),")
    out.append("\t}")
    out.append("end\n")
    text = "\n".join(out)
    with open(path, "w", encoding="utf-8", newline="\n") as target:
        target.write(text)
    return len(words), len(found), len(text.encode("utf-8"))
