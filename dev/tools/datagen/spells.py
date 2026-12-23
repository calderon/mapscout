"""Where to learn a spell or a recipe (#542): the pack's Spells.lua, from
what trainers teach (harvest/trainer_spells.csv, see trainerspells.py) and
the recipes vendors sell (harvest/vendor_items.csv, see vendors.py).

For each spell a trainer was seen teaching: the item it makes (a recipe;
none for a class spell or a profession's rank), its trainers (NPC ID, the
level and skill rank it needs there, its cost) and, for a recipe, the
vendors that sell an item teaching it (NPC ID, that item, its price), so a
recipe both taught and sold shows both. Which item teaches which spell comes
from the client: ItemXItemEffect and ItemEffect, an effect with TriggerType 6
("learn") whose SpellID is the spell taught.

Next to them, the NPCs: where each one was talked to (harvest/npcs.csv), its
faction (the addon leaves out the other faction's) and its name and title
per language. An NPC npcs.csv doesn't place is left out (and listed). No
spell names: the client gives them from the ID.
"""

import csv

import harvest
import lua
from geo import to_int

FACTIONS = ("Alliance", "Horde")
LEARN = "6"  # ItemEffect.TriggerType: using the item teaches its spell


def _int(value, default=0):
    try:
        return int(value)
    except (TypeError, ValueError):
        return default


def taught_by(item_effects, item_x_effects):
    """{spell: [item, ...]}: the items that teach each spell, from the
    client's ItemEffect and ItemXItemEffect rows."""
    learns = {r["ID"]: _int(r["SpellID"]) for r in item_effects if r.get("TriggerType") == LEARN}
    out = {}
    for row in item_x_effects:
        spell = learns.get(row.get("ItemEffectID"))
        if spell:
            out.setdefault(spell, set()).add(_int(row["ItemID"]))
    return {spell: sorted(items) for spell, items in out.items()}


def _read(folder, name):
    if name in harvest.FILES:  # with what players agree on (#177)
        return harvest.rows(folder, name)
    rows = []  # ours, then what players agree on (#486: only what ours hasn't)
    for path in harvest.paths(folder, name + ".csv"):
        with open(path, newline="", encoding="utf-8") as source:
            rows += list(csv.DictReader(source))
    return rows


def abilities(rows):
    """{spellID: {"skill", "tier", "classes"}} from the client's
    SkillLineAbility rows (#666): its skill line (197 Tailoring, 333
    Enchanting...), to compare a recipe's rank with the player's own; tier
    when it is a profession's rank (Apprentice, Journeyman...: no recipe
    category, not learnt by itself, for any class); classes, the ClassMask
    of a class's spell (1 Warrior, 16 Priest...; 0: any)."""
    found = {}
    for row in rows:
        spell, skill = _int(row.get("Spell")), _int(row.get("SkillLine"))
        if spell <= 0 or skill <= 0 or spell in found:
            continue
        classes = _int(row.get("ClassMask"))
        found[spell] = {
            "skill": skill,
            "tier": classes == 0 and _int(row.get("TradeSkillCategoryID")) == 0 and _int(row.get("AcquireMethod")) == 0,
            "classes": classes,
        }
    return found


def pack(folder, teaches, base_prices=None, skills=None):
    """({spell: {"item", "trainers", "vendors"}}, {npc: {...}}, [npc not
    placed]) from the harvest (teaches: taught_by()). Prices are the base
    ones (#618): a recipe's, the client's (base_prices: vendors.base_prices());
    a spell's cost, the highest any trainer was seen asking (it is the same
    everywhere; lower ones carry a reputation discount)."""
    base_prices = base_prices or {}
    skills = skills or {}
    npc_rows = {}
    for row in _read(folder, "npcs"):
        npc_rows.setdefault(_int(row["npc"]), []).append(row)
    spells, used, missing = {}, set(), set()

    def placed(npc):
        rows = npc_rows.get(npc) or []
        if not any(r.get("uiMap") and r.get("x") not in (None, "") for r in rows):
            missing.add(npc)
            return False
        used.add(npc)
        return True

    for row in _read(folder, "trainer_spells"):
        npc, spell = _int(row["npc"]), _int(row["spell"])
        if spell <= 0 or not placed(npc):
            continue
        entry = spells.setdefault(spell, {"item": None, "trainers": [], "vendors": []})
        if _int(row.get("item")) > 0:
            entry["item"] = _int(row["item"])
        entry["trainers"].append([npc, _int(row.get("level")), _int(row.get("rank")), _int(row.get("cost"))])
    sold = {}
    for row in _read(folder, "vendor_items"):
        sold.setdefault(_int(row["item"]), []).append(row)
    for spell, entry in spells.items():
        for item in teaches.get(spell, []):
            for row in sold.get(item, []):
                npc = _int(row["npc"])
                if placed(npc):
                    price = _int(row.get("price"))
                    entry["vendors"].append([npc, item, price and (base_prices.get(item) or price)])
    for entry in spells.values():
        cost = max([t[3] for t in entry["trainers"]] or [0])
        for trainer in entry["trainers"]:
            trainer[3] = cost
        entry["trainers"].sort()
        entry["vendors"].sort()
    # a recipe's profession, a profession's rank, a class's spell (#666)
    for spell, entry in spells.items():
        ability = skills.get(spell)
        if not ability:
            continue
        if ability["tier"] and not entry["item"]:
            entry["skill"], entry["tier"] = ability["skill"], True
        elif any(t[2] > 0 for t in entry["trainers"]):
            entry["skill"] = ability["skill"]
        if ability["classes"]:
            entry["classes"] = ability["classes"]
    npcs = {}
    for npc in used:
        rows = npc_rows[npc]
        first = next(r for r in rows if r.get("uiMap") and r.get("x") not in (None, ""))
        faction = first.get("faction") or ""
        npcs[npc] = {"map": _int(first["uiMap"]), "x": to_int(float(first["x"])), "y": to_int(float(first["y"])),
                     "faction": faction if faction in FACTIONS else "",
                     "names": {r.get("locale") or "esES": r["name"] for r in rows if r.get("name")},
                     "titles": {r.get("locale") or "esES": r["title"] for r in rows if r.get("title")}}
    return spells, npcs, sorted(missing - used)


def _texts(by_locale):
    return "{ %s }" % ", ".join("%s = %s" % (locale, lua.string(text)) for locale, text in sorted(by_locale.items()))


def write_pack(path, version, date, spells, npcs):
    """Writes Spells.lua; returns how many spells."""
    out = [lua.header("spells", version, date, [
        "harvest/trainer_spells.csv (what trainers teach), harvest/vendor_items.csv (recipes sold) and "
        "harvest/npcs.csv (where those NPCs were talked to): recorded in the game with the harvest mode; "
        "ItemEffect and ItemXItemEffect (which item teaches which spell)",
    ])]
    out.append("local _, pack = ...\n")
    out.append("-- Built only when MapScout asks for it (see Pack.lua)")
    out.append("pack.categories.spells = function()")
    out.append("\treturn {")
    out.append("\t\tbuild = %s," % lua.string(version))
    out.append("\t\t-- [spellID] = { item = what a recipe makes, trainers = { { npc, level, rank, cost } },")
    out.append("\t\t-- vendors = { { npc, item that teaches it, price } } }: level and skill rank it needs (0: none),")
    out.append("\t\t-- cost and price in copper; skill = the profession's skill line (197 Tailoring) when a")
    out.append("\t\t-- rank is needed or it is one of the profession's ranks (tier = true: Apprentice,")
    out.append("\t\t-- Journeyman...); classes = the classes it is for (ClassMask: 1 Warrior, 16 Priest...)")
    out.append("\t\tspells = {")
    for spell in sorted(spells):
        entry = spells[spell]
        parts = []
        if entry["item"]:
            parts.append("item = %d" % entry["item"])
        if entry.get("skill"):
            parts.append("skill = %d" % entry["skill"])
        if entry.get("tier"):
            parts.append("tier = true")
        if entry.get("classes"):
            parts.append("classes = %d" % entry["classes"])
        parts.append("trainers = { %s }" % ", ".join(lua.row(t) for t in entry["trainers"]))
        if entry["vendors"]:
            parts.append("vendors = { %s }" % ", ".join(lua.row(v) for v in entry["vendors"]))
        out.append("\t\t\t[%d] = { %s }," % (spell, ", ".join(parts)))
    out.append("\t\t},")
    out.append("\t\t-- [npcID] = { uiMapID, x, y, faction, names = { [locale] = name }, titles = { ... } }:")
    out.append("\t\t-- x, y 0-10000 where it was talked to; faction \"Alliance\", \"Horde\" or \"\" (anyone)")
    out.append("\t\tnpcs = {")
    for npc in sorted(npcs):
        n = npcs[npc]
        row = "%s, names = %s" % (", ".join(lua.value(v) for v in (n["map"], n["x"], n["y"], n["faction"])),
                                  _texts(n["names"]))
        if n["titles"]:
            row += ", titles = %s" % _texts(n["titles"])
        out.append("\t\t\t[%d] = { %s }," % (npc, row))
    out.append("\t\t},")
    out.append("\t}")
    out.append("end")
    with open(path, "w", encoding="utf-8", newline="\n") as target:
        target.write("\n".join(out) + "\n")
    return len(spells)
