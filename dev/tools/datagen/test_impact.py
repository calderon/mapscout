"""Tests for impact.py (#681): what contributions added, for docs/impact/data.json"""

import datetime
import json
import os
import shutil
import tempfile
import unittest

import impact

AGREED = {
    "creature_kills": [{"key": "contrib:t1:0", "npc": 40}, {"key": "contrib:t1:1", "npc": 40},
                       {"key": "contrib:t2:0", "npc": 41}],
    "quests": {12: {"quest": 12, "_contributors": ["a", "b"]}},
    "item_drop_points": [{"key": "contrib:t2:1", "item": 2589}],
    "vendor_items": {(1214, 2589): {"item": 2589, "_contributors": ["a", "b"]}},
    "npcs": [{"npc": 2455, "_contributors": ["a", "b"]}],
    "loot_counts": [{"batch": "contrib:t1", "npc": 40, "item": ""}, {"batch": "contrib:t1", "npc": 40, "item": 2589}],
}
SENT = [("t1", "a", "2026-12-22", 10), ("t2", "b", "2026-12-23", 5)]


class Impact(unittest.TestCase):
    def test_lists_an_id_by_its_hash_never_the_id(self):
        self.assertEqual("9d4e1c879f73ceb7", impact.id_hash("3f9a0c1d7e2b4a65"))  # as the page hashes it
        data = impact.build(None, AGREED, SENT, datetime.date(2026, 12, 28))
        self.assertNotIn('"a"', json.dumps(data))
        self.assertEqual({impact.id_hash("a"), impact.id_hash("b")}, set(data["ids"]))

    def test_counts_creatures_quests_items_by_id_and_places_by_row(self):
        self.assertEqual({"creatures": 2, "quests": 1, "items": 1, "places": 1}, impact.counts(AGREED))

    def test_each_players_records_and_how_many_are_agreed(self):
        data = impact.build(None, AGREED, SENT, datetime.date(2026, 12, 28))
        a, b = data["ids"][impact.id_hash("a")], data["ids"][impact.id_hash("b")]
        # a: 2 kills, a creature's loot counts (once), the quest, the vendor item, the NPC
        self.assertEqual({"texts": 1, "records": 10, "agreed": 6, "first": "2026-12-22", "last": "2026-12-22"}, a)
        self.assertEqual(5, b["agreed"])  # 1 kill, 1 drop, the quest, the vendor item, the NPC
        self.assertEqual({"players": 2, "texts": 2, "agreed": impact.counts(AGREED)}, data["totals"])

    def test_each_week_says_what_grew_and_keeps_the_weeks_before(self):
        first = impact.build(None, {"creature_kills": [{"npc": 40}]}, SENT[:1], datetime.date(2026, 12, 22))
        self.assertEqual([("2026-12-21", 1, 1, 1)],
                         [(w["week"], w["players"], w["texts"], w["added"]["creatures"]) for w in first["weeks"]])
        second = impact.build(first, AGREED, SENT, datetime.date(2026, 12, 29))
        self.assertEqual(["2026-12-21", "2026-12-28"], [w["week"] for w in second["weeks"]])
        week = second["weeks"][-1]
        self.assertEqual((1, 1, 1), (week["players"], week["texts"], week["added"]["creatures"]))  # only t2 is new
        again = impact.build(second, AGREED, SENT, datetime.date(2026, 12, 30))  # the same week, run again
        self.assertEqual(2, len(again["weeks"]))
        self.assertEqual(1, again["weeks"][-1]["added"]["creatures"])

    def test_writes_data_json_from_the_contribution_files(self):
        root = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, root)
        folder = os.path.join(root, "contributions", "2026", "12")
        os.makedirs(folder)
        inner = "contribution\t1\tab12cd34ab12cd34\tesES\t2.9\t1.60.1.71139\nkill\t40\tesES\tMinero\t3\t\t1429\t0.4\t0.5\t"
        with open(os.path.join(folder, "2026-12-22-x.txt"), "w", encoding="utf-8") as out:
            out.write("-----BEGIN MAPSCOUT 1 PLAIN-----\n%s\n-----END MAPSCOUT-----\n" % inner)
        path = os.path.join(root, "impact", "data.json")
        impact.write(path, path, {}, os.path.join(root, "contributions"), datetime.date(2026, 12, 28))
        with open(path, encoding="utf-8") as source:
            data = json.load(source)
        self.assertEqual({"texts": 1, "records": 1, "agreed": 0, "first": "2026-12-22", "last": "2026-12-22"},
                         data["ids"][impact.id_hash("ab12cd34ab12cd34")])


if __name__ == "__main__":
    unittest.main()
