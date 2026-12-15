"""Tests for what trainers teach (no game, no network)."""

import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import trainerspells  # noqa: E402

SAVED = {
    3175: {"npc": 3175, "name": "Krunn", "skill": "Minería", "services": {
        2575: {"level": 0, "rank": 0, "cost": 10, "state": "available"},
        2659: {"level": 0, "rank": 65, "cost": 200, "item": 2841, "state": "unavailable"},
    }},
    "bad": "not a trainer",
    5: {"npc": 5, "services": [{"level": 4, "rank": 0, "cost": 100}]},  # spell 1, written as a list
}


class TrainerSpells(unittest.TestCase):
    def test_from_saved(self):
        rows = trainerspells.from_saved(SAVED)
        self.assertEqual({"npc": 3175, "spell": 2659, "level": 0, "rank": 65, "cost": 200, "item": 2841},
                         rows[(3175, 2659)])
        self.assertEqual("", rows[(3175, 2575)]["item"])
        self.assertEqual(4, rows[(5, 1)]["level"])
        self.assertEqual(3, len(rows))

    def test_import_adds_up_and_keeps_the_newest(self):
        with tempfile.TemporaryDirectory() as folder:
            self.assertEqual((3, 0), trainerspells.import_saved(folder, SAVED))
            self.assertEqual((0, 0), trainerspells.import_saved(folder, SAVED))
            again = {3175: {"npc": 3175, "services": {
                2659: {"level": 0, "rank": 65, "cost": 250, "state": "used"},  # dearer now, no item this time
                3304: {"level": 0, "rank": 65, "cost": 50, "item": 3576},
            }}}
            self.assertEqual((1, 1), trainerspells.import_saved(folder, again))
            rows = trainerspells.read(folder)
        self.assertEqual(4, len(rows))
        self.assertEqual(("250", "2841"), (rows[(3175, 2659)]["cost"], rows[(3175, 2659)]["item"]))
        with tempfile.TemporaryDirectory() as folder:
            trainerspells.import_saved(folder, {1: {"npc": 1, "services": {7: {"level": 20, "rank": 0, "cost": 5}}}})
            trainerspells.import_saved(folder, {1: {"npc": 1, "services": {7: {"level": 0, "rank": 0, "cost": 5}}}})
            self.assertEqual("20", trainerspells.read(folder)[(1, 7)]["level"])  # a later 0: already met


if __name__ == "__main__":
    unittest.main()
