"""What players' contributions have added (#681), for the website's page
docs/impact/: docs/impact/data.json, made by the weekly import
(.github/workflows/contributions.yml runs `datagen.py --impact`).

Only counts, never the data itself:
  updated  the day it was made
  totals   { players, texts, agreed: { creatures, quests, items, places } }:
           different players who ever sent a text, texts, and what players
           agree on now (contributions.build's agreed rows): creatures,
           quests and items by ID, places by row
  weeks    [{ week (its Monday), until, players, texts, total, added }],
           oldest first: each run sets its own week's (players and texts
           that came in since the week before's run, by the day in each
           file's name, up to until; total, the agreed counts then; added,
           what grew since the week before), the weeks before are kept as
           they were
  ids      { hash: { texts, records, agreed, first, last } }: per player,
           under the first 16 hex letters of the SHA-256 of their anonymous
           ID (the page hashes what is pasted the same way), never the ID
           itself: texts sent, records in them, how many of those records
           are part of what is agreed (a place or a vote counts once for
           each player in it), first and last day
"""

import datetime
import hashlib
import json
import os

import contributions

# Agreed files -> what the page counts, and the field that tells one apart
# (None: each row is one)
CATEGORIES = {
    "creatures": [("creature_kills", "npc"), ("creature_sightings", "npc")],
    "quests": [("quests", "quest")],
    "items": [("item_drop_points", "item"), ("quest_item_drops", "item"), ("vendor_items", "item")],
    "places": [("npcs", None), ("objects", None), ("entrances", None), ("directions", None), ("graveyards", None),
               ("opened_objects", None), ("fishing_pools", None)],
}


def id_hash(contributor):
    """How an anonymous ID is listed: the first 16 hex letters of its SHA-256"""
    return hashlib.sha256(str(contributor).encode("utf-8")).hexdigest()[:16]


def monday(day):
    day = day if isinstance(day, datetime.date) else datetime.date.fromisoformat(str(day)[:10])
    return day - datetime.timedelta(days=day.weekday())


def _rows(found):
    return list(found.values()) if isinstance(found, dict) else list(found or [])


def counts(agreed):
    """{category: how many} of contributions.build's agreed rows"""
    out = {}
    for category, files in CATEGORIES.items():
        seen, n = set(), 0
        for name, field in files:
            for row in _rows(agreed.get(name)):
                if field is None:
                    n += 1
                else:
                    seen.add(str(row.get(field)))
        out[category] = n + len(seen)
    return out


def texts(folder):
    """[(text ID, contributor, day, records)] of contributions/: each text
    once (as contributions.reports counts them)"""
    days = {}
    found, _ = contributions.read_folder(folder, days)
    out, seen = [], set()
    for text in found:
        parsed = contributions.parse(text)
        if isinstance(parsed, str):
            continue
        text_id = hashlib.sha1(text.encode("utf-8")).hexdigest()[:16]
        if text_id in seen:
            continue
        seen.add(text_id)
        contributor, _, records = parsed
        n = sum(1 for tag, _ in records if tag not in contributions.FOLLOWERS)
        out.append((text_id, contributor, days.get(text, ""), n))
    return out


def agreed_by(agreed, sent):
    """{contributor: their records in what is agreed}: a place's or a vote's
    players (_contributors) once each; else the record its key names
    ("contrib:<text>:<n>"; loot counts: their text's batch, once per creature)"""
    by_text = {text_id: contributor for text_id, contributor, _, _ in sent}
    found = {}
    for name, rows in agreed.items():
        for i, row in enumerate(_rows(rows)):
            who = row.get("_contributors")
            if who:
                for contributor in set(who):
                    found.setdefault(contributor, set()).add((name, i))
                continue
            parts = str(row.get("key") or row.get("batch") or "").split(":")
            if len(parts) > 1 and parts[0] == "contrib" and parts[1] in by_text:
                record = row.get("key") or (row.get("batch"), row.get("npc"))
                found.setdefault(by_text[parts[1]], set()).add((name, record))
    return {contributor: len(records) for contributor, records in found.items()}


def build(previous, agreed, sent, today):
    """data.json's content: previous (the last one, or None) with today's
    week set"""
    today = today if isinstance(today, datetime.date) else datetime.date.fromisoformat(str(today))
    week = monday(today).isoformat()
    total = counts(agreed)
    weeks = [w for w in (previous or {}).get("weeks", []) if w.get("week") < week]
    before = weeks[-1]["total"] if weeks else {}
    since = weeks[-1].get("until", "") if weeks else ""
    this_week = [s for s in sent if not since or (s[2] and s[2] > since)]
    weeks.append({
        "week": week,
        "until": today.isoformat(),
        "players": len({s[1] for s in this_week}),
        "texts": len(this_week),
        "total": total,
        "added": {category: max(n - before.get(category, 0), 0) for category, n in total.items()},
    })
    agreed_counts = agreed_by(agreed, sent)
    ids = {}
    for _, contributor, day, records in sent:
        entry = ids.setdefault(id_hash(contributor), {"texts": 0, "records": 0, "agreed": 0, "first": "", "last": ""})
        entry["texts"] += 1
        entry["records"] += records
        if day:
            entry["first"] = min(entry["first"] or day, day)
            entry["last"] = max(entry["last"], day)
    for contributor, n in agreed_counts.items():
        if id_hash(contributor) in ids:
            ids[id_hash(contributor)]["agreed"] = n
    return {
        "updated": today.isoformat(),
        "totals": {"players": len({s[1] for s in sent}), "texts": len(sent), "agreed": total},
        "weeks": weeks,
        "ids": dict(sorted(ids.items())),
    }


def write(path, previous_path, agreed, folder, today=None):
    """Writes data.json (path), from the one there before (previous_path)"""
    previous = None
    if os.path.exists(previous_path):
        with open(previous_path, encoding="utf-8") as source:
            previous = json.load(source)
    data = build(previous, agreed, texts(folder), today or datetime.date.today())
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as out:
        json.dump(data, out, indent=1, sort_keys=False)
        out.write("\n")
    return data
