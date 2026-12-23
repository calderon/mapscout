"""The profession skill each mining vein and herb needs (#669).

Neither the game's tooltip nor what we record says it, so manual/node_skills.csv
has it by hand: one row per node, by its English name (as our nodes and
GatherMate2 have it), with at least two public sources that agree. Each row's
skill is checked against the client's Lock table: Forever has a lock of that
profession at exactly that skill, or the row is wrong.

The pack (Gathering.lua) carries it as skills = { ore = { [name] = skill },
herb = { ... } }, by the pack's kinds.
"""

import csv
import os

# manual profession -> the pack's kind, and the client's LockType (Lock.Type 2 = a skill)
PROFESSIONS = {"mining": ("ore", "3"), "herbalism": ("herb", "2")}


def read(path):
    """{(kind, name): skill} of manual/node_skills.csv; a row without two
    sources, with an unknown profession or seen twice is an error."""
    if not os.path.exists(path):
        return {}
    with open(path, newline="", encoding="utf-8") as source:
        lines = [line for line in source if line.strip() and not line.lstrip().startswith("#")]
    found = {}
    for row in csv.DictReader(lines):
        name = row["node"].strip()
        profession = row["profession"].strip()
        if profession not in PROFESSIONS:
            raise ValueError("%s: %s has an unknown profession %r" % (path, name, profession))
        sources = [s for s in (row.get("sources") or "").split(" ; ") if s.strip()]
        if len(sources) < 2:
            raise ValueError("%s: %s needs at least two sources" % (path, name))
        key = (PROFESSIONS[profession][0], name)
        if key in found:
            raise ValueError("%s: %s is there twice" % (path, name))
        found[key] = int(row["skill"])
    return found


def lock_skills(rows):
    """{kind: {skill, ...}} of the client's Lock table: the skills a lock of
    each profession asks for."""
    kinds = {lock_type: kind for kind, lock_type in PROFESSIONS.values()}
    out = {kind: set() for kind in kinds.values()}
    for row in rows:
        for i in range(8):
            if row.get("Type_%d" % i) == "2" and row.get("_Index_%d" % i) in kinds:
                out[kinds[row["_Index_%d" % i]]].add(int(row["Skill_%d" % i]))
    return out


def without_lock(skills, locks):
    """The (kind, name) whose skill no lock of the client asks for, sorted."""
    return sorted(key for key, skill in skills.items() if skill not in locks.get(key[0], ()))


def add_to_pack(gathering, skills):
    """Adds skills to the pack's data ({kind: {name: skill}}); returns the
    nodes of the pack (ore and herb) with no skill: (object, English name or
    None), sorted."""
    gathering["skills"] = {}
    for (kind, name), skill in skills.items():
        gathering["skills"].setdefault(kind, {})[name] = skill
    missing = set()
    for kinds in gathering.get("maps", {}).values():
        for kind in ("ore", "herb"):
            for obj in kinds.get(kind, {}):
                name = (gathering["names"].get(obj) or {}).get("enUS")
                if name not in gathering["skills"].get(kind, {}):
                    missing.add((obj, name))
    return sorted(missing, key=lambda pair: pair[0])
