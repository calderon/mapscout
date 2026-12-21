"""Tests for where to learn a spell or a recipe (no game, no network)."""

import csv
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import spells  # noqa: E402


def write_csv(folder, name, rows):
    with open(os.path.join(folder, name + ".csv"), "w", newline="", encoding="utf-8") as out:
        writer = csv.DictWriter(out, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)


NPCS = [
    {"npc": "5943", "locale": "esES", "name": "Rawrk", "faction": "Horde", "title": "Instructor de primeros auxilios",
     "uiMap": "1411", "x": "0.5414", "y": "0.4198"},
    {"npc": "3706", "locale": "esES", "name": "Tai'jin", "faction": "Horde", "title": "Instructor de sacerdotes",
     "uiMap": "1411", "x": "0.5424", "y": "0.4287"},
    {"npc": "2805", "locale": "esES", "name": "Deneb", "faction": "Neutral", "title": "Suministros comerciales",
     "uiMap": "1417", "x": "0.459", "y": "0.476"},
]
TRAINING = [
    {"npc": "5943", "spell": "3273", "level": "0", "rank": "0", "cost": "100", "item": ""},
    {"npc": "5943", "spell": "7929", "level": "0", "rank": "180", "cost": "5000", "item": "6451"},
    {"npc": "3706", "spell": "139", "level": "8", "rank": "0", "cost": "200", "item": ""},
    {"npc": "5943", "spell": "139", "level": "8", "rank": "0", "cost": "180", "item": ""},  # an honored discount
    {"npc": "999", "spell": "1", "level": "0", "rank": "0", "cost": "1", "item": ""},  # not placed: left out
]
SOLD = [
    {"npc": "2805", "item": "16112", "price": "2000", "quantity": "1", "limited": "1", "extended": ""},
    {"npc": "2805", "item": "4540", "price": "25", "quantity": "1", "limited": "", "extended": ""},  # no recipe
]


class Spells(unittest.TestCase):
    def test_which_item_teaches_which_spell(self):
        effects = [{"ID": "1", "SpellID": "402265", "TriggerType": "0"}, {"ID": "2", "SpellID": "7929", "TriggerType": "6"}]
        links = [{"ID": "a", "ItemEffectID": "1", "ItemID": "16112"}, {"ID": "b", "ItemEffectID": "2", "ItemID": "16112"}]
        self.assertEqual({7929: [16112]}, spells.taught_by(effects, links))

    def test_pack_joins_trainers_vendors_and_their_npcs(self):
        with tempfile.TemporaryDirectory() as folder:
            write_csv(folder, "npcs", NPCS)
            write_csv(folder, "trainer_spells", TRAINING)
            write_csv(folder, "vendor_items", SOLD)
            found, npcs, missing = spells.pack(folder, {7929: [16112]})
            path = os.path.join(folder, "Spells.lua")
            self.assertEqual(3, spells.write_pack(path, "1.2.3.4", "2026-01-01", found, npcs))
            with open(path, encoding="utf-8") as source:
                text = source.read()
        self.assertEqual({"item": 6451, "trainers": [[5943, 0, 180, 5000]], "vendors": [[2805, 16112, 2000]]},
                         found[7929])
        # the same cost everywhere: the highest seen (#618)
        self.assertEqual({"item": None, "trainers": [[3706, 8, 0, 200], [5943, 8, 0, 200]], "vendors": []}, found[139])
        self.assertEqual([999], missing)
        self.assertEqual("", npcs[2805]["faction"])  # neutral: anyone
        self.assertEqual(["2805", "3706", "5943"], sorted(str(n) for n in npcs))
        self.assertIn("[7929] = { item = 6451, trainers = { { 5943, 0, 180, 5000 } }, "
                      "vendors = { { 2805, 16112, 2000 } } },", text)
        self.assertIn('[5943] = { 1411, 5414, 4198, "Horde", names = { esES = "Rawrk" }, '
                      'titles = { esES = "Instructor de primeros auxilios" } },', text)


if __name__ == "__main__":
    unittest.main()
