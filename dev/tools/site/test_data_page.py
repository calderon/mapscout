"""Tests for data_page.py: the figures of the site's data page (#789)."""

import os
import tempfile
import unittest

import data_page

PACK = {
    "Quests": 'return {\n\tbuild = "1.60.1.71139",\n\tquests = {\n\t\t[1] = { level = 3, next = 2, play = { minutes = 4 } },'
              '\n\t\t[2] = { level = 12 },\n\t},\n\tnpcSpots = {\n\t\t[5] = { 1440, 0.5, 0.5 },\n\t},\n}\nend\n',
}


class Reading(unittest.TestCase):
    def test_reads_a_pack_file(self):
        with tempfile.TemporaryDirectory() as folder:
            with open(os.path.join(folder, "Quests.lua"), "w", encoding="utf-8") as out:
                out.write("-- a comment\nlocal _, pack = ...\npack.categories.quests = function()\n\t" + PACK["Quests"])
            found = data_page.read("Quests", folder)
        self.assertEqual("1.60.1.71139", found.get("build"))
        quests = found.get("quests").fields
        self.assertEqual({1, 2}, set(quests))
        self.assertEqual(3, quests[1].get("level"))
        self.assertEqual([1440, 0.5, 0.5], list(found.get("npcSpots").fields[5].items))

    def test_levels_in_fives(self):
        self.assertEqual([2, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1], data_page.by_levels([1, 5, 6, 60, 0, 61]))

    def test_tally_most_first(self):
        self.assertEqual({"repair": 2, "bank": 1}, data_page.tally(["bank", "repair", "repair"]))


class UpToDate(unittest.TestCase):
    def test_the_published_figures_match_the_pack(self):
        path = os.path.join(data_page.OUT, "data.json")
        with open(path, encoding="utf-8") as source:
            self.assertEqual(data_page.made()["data.json"], source.read())


if __name__ == "__main__":
    unittest.main()
