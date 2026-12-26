"""Tests for questtimes.py and deaths.py (#677): quest times and deaths
brought from the harvest, each one a sample"""

import os
import shutil
import tempfile
import unittest

import deaths
import questtimes


class QuestTimes(unittest.TestCase):
    def folder(self):
        root = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, root)
        return root

    def test_reads_each_hand_in_and_leaves_out_bad_ones(self):
        rows = questtimes.from_saved({
            "questtime:a": {"quest": 12, "minutes": 14, "level": 5, "at": 1},
            "questtime:b": {"quest": 12, "minutes": 0},  # handed in at once: a real 0
            "questtime:c": {"quest": 0, "minutes": 3},
            "questtime:d": {"quest": 13},
            "questtime:e": "nonsense",
        })
        self.assertEqual({"questtime:a": {"key": "questtime:a", "quest": 12, "minutes": 14, "level": 5},
                          "questtime:b": {"key": "questtime:b", "quest": 12, "minutes": 0, "level": ""}}, rows)

    def test_importing_twice_adds_nothing(self):
        folder = self.folder()
        saved = {"questtime:a": {"quest": 12, "minutes": 14, "level": 5}}
        self.assertEqual((1, 0), questtimes.import_saved(folder, saved))
        self.assertEqual((0, 0), questtimes.import_saved(folder, saved))
        self.assertEqual(["14"], [r["minutes"] for r in questtimes.read(folder).values()])


class Stats(unittest.TestCase):
    def test_median_time_deaths_players_and_top_killer_per_quest(self):
        times = [{"quest": "12", "minutes": "10", "player": ""}, {"quest": "12", "minutes": "14", "player": "a"},
                 {"quest": "12", "minutes": "600", "player": "b"},  # someone went away: the median ignores it
                 {"quest": "13", "minutes": "3", "player": "a"}, {"quest": "13", "minutes": "4", "player": "a"}]
        died = [{"npc": "40", "quests": "12 13", "player": "c"}, {"npc": "40", "quests": "12", "player": ""},
                {"npc": "41", "quests": "12", "player": "a"},
                {"npc": "42", "quests": "99", "player": "a"}]  # never handed in: left out
        found = questtimes.stats(times, died)
        self.assertEqual({"minutes": 14, "handins": 3, "deaths": 3, "players": 4, "killer": 40, "killerDeaths": 2},
                         found[12])
        self.assertEqual({"minutes": 4, "handins": 2, "deaths": 1, "players": 2, "killer": 40, "killerDeaths": 1},
                         found[13])  # median of 3 and 4 is 3.5: rounded up
        self.assertNotIn(99, found)

    def test_the_pack_gets_each_quests_play_and_its_killers_name(self):
        import quests
        rows = [{"quest": 12, "locale": "esES", "title": "Las Milicias del Pueblo"},
                {"quest": 13, "locale": "esES", "title": "Otra"}]
        play = {12: {"minutes": 14, "handins": 3, "deaths": 3, "players": 4, "killer": 40, "killerDeaths": 2}}
        entries, names = quests.pack(rows, play, {40: {"esES": "Minero kobold"}})
        self.assertEqual(play[12], entries[12]["play"])
        self.assertNotIn("play", entries[13])
        self.assertEqual({"esES": "Minero kobold"}, names["npc"][40])
        folder = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, folder)
        path = os.path.join(folder, "Quests.lua")
        quests.write_pack(path, "1.0", "", entries, names)
        with open(path, encoding="utf-8") as source:
            self.assertIn("play = { minutes = 14, handins = 3, deaths = 3, players = 4, killer = 40, killerDeaths = 2 },",
                          source.read())


class Deaths(unittest.TestCase):
    def test_reads_each_death_with_its_quests(self):
        rows = deaths.from_saved({
            "slain:a": {"npc": 40, "level": 5, "map": 1429, "x": 0.41234, "y": 0.5, "quests": {1: 60, 2: 12}, "at": 1},
            "slain:b": {"npc": 40, "map": 1429, "x": 0.4, "y": 0.5},  # no level, no quests
            "slain:c": {"npc": 40, "level": 5},  # no place
        })
        self.assertEqual({"key": "slain:a", "npc": 40, "level": 5, "uiMap": 1429, "x": 0.4123, "y": 0.5,
                          "quests": "12 60"}, rows["slain:a"])
        self.assertEqual(("", ""), (rows["slain:b"]["level"], rows["slain:b"]["quests"]))
        self.assertNotIn("slain:c", rows)

    def test_importing_twice_adds_nothing(self):
        root = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, root)
        saved = {"slain:a": {"npc": 40, "map": 1429, "x": 0.4, "y": 0.5, "quests": [12]}}
        self.assertEqual((1, 0), deaths.import_saved(root, saved))
        self.assertEqual((0, 0), deaths.import_saved(root, saved))
        self.assertTrue(os.path.exists(os.path.join(root, deaths.FILE)))


if __name__ == "__main__":
    unittest.main()
