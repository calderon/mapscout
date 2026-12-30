"""Tests for lootcounts.py (#624): loot counts brought into harvest/loot_counts.csv"""

import os
import tempfile
import unittest

import lootcounts
import savedvars

SAVED = '''MapScoutDB = {
	["harvest"] = {
		["lootBatch"] = "3f9a0c1d7e2b4a65",
		["loot"] = {
			[118] = {
				["npc"] = 118,
				["loots"] = 12,
				["quests"] = {
					[5545] = 4,
				},
				["items"] = {
					["2672"] = { ["item"] = 2672, ["times"] = 9, ["units"] = 11, },
					["750:5545"] = { ["item"] = 750, ["quest"] = 5545, ["times"] = 2, ["units"] = 2, },
				},
			},
			[40] = {
				["npc"] = 40,
				["loots"] = 0,
			},
		},
	},
}
'''


def harvest():
    return savedvars.load(SAVED)["MapScoutDB"]["harvest"]


class LootCounts(unittest.TestCase):
    def test_reads_counters_and_items_from_the_saved_variables(self):
        rows = lootcounts.from_saved("b1", harvest()["loot"])
        plain = [(r["npc"], r["item"], r["quest"], r["loots"], r["times"], r["units"]) for r in rows]
        self.assertEqual([
            (118, "", "", 12, "", ""),
            (118, "", 5545, 4, "", ""),
            (118, 750, 5545, "", 2, 2),
            (118, 2672, "", "", 9, 11),
        ], plain)  # a creature with no corpse counted is left out

    def test_importing_the_same_batch_again_replaces_it(self):
        with tempfile.TemporaryDirectory() as folder:
            saved = harvest()
            self.assertEqual((4, 0), lootcounts.import_saved(folder, saved["loot"], saved["lootBatch"]))
            self.assertEqual((0, 4), lootcounts.import_saved(folder, saved["loot"], saved["lootBatch"]))
            self.assertEqual(4, len(lootcounts.read(folder)))
            lootcounts.import_saved(folder, saved["loot"], "another")
            self.assertEqual(8, len(lootcounts.read(folder)))
            self.assertTrue(os.path.exists(os.path.join(folder, "loot_counts.csv")))

    def test_skinning_goes_to_its_own_file(self):
        skinned = {118: {"npc": 118, "loots": 5, "quests": {}, "items": {"2318": {"item": 2318, "times": 4, "units": 6}}}}
        with tempfile.TemporaryDirectory() as folder:
            self.assertEqual((2, 0), lootcounts.import_saved(folder, skinned, "s1", lootcounts.SKIN_FILE))
            self.assertEqual([], lootcounts.read(folder))  # not the loot counts
            rows = lootcounts.read(folder, file=lootcounts.SKIN_FILE)
            self.assertEqual({(118, 2318, None): (5, 4, 6)}, lootcounts.totals(rows))
            self.assertTrue(os.path.exists(os.path.join(folder, "skinning.csv")))

    def test_without_counts_or_a_batch_nothing_is_written(self):
        with tempfile.TemporaryDirectory() as folder:
            self.assertEqual((0, 0), lootcounts.import_saved(folder, None, "b1"))
            self.assertEqual((0, 0), lootcounts.import_saved(folder, harvest()["loot"], None))
            self.assertFalse(os.path.exists(os.path.join(folder, "loot_counts.csv")))

    def test_totals_add_up_batches_against_the_right_counter(self):
        with tempfile.TemporaryDirectory() as folder:
            saved = harvest()
            lootcounts.import_saved(folder, saved["loot"], "b1")
            lootcounts.import_saved(folder, {118: {"npc": 118, "loots": 8}}, "b2")  # no drop this time
            totals = lootcounts.totals(lootcounts.read(folder))
            self.assertEqual((20, 9, 11), totals[(118, 2672, None)])  # 20 corpses in all
            self.assertEqual((4, 2, 2), totals[(118, 750, 5545)])  # only those looted on the quest


if __name__ == "__main__":
    unittest.main()
