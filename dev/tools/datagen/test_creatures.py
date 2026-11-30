"""Tests for where creatures are killed (no game, no network)."""

import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import creatures  # noqa: E402
from geo import Maps  # noqa: E402

# A zone 1000 x 1000 yards: 0.01 of the map is 10 yards
UI_MAPS = [{"ID": "1429", "Type": "3", "System": "0", "Name_lang": "Bosque de Elwynn"}]
ASSIGNMENTS = [{"UiMapID": "1429", "MapID": "0", "Region_0": "0", "Region_1": "0", "Region_2": "0",
                "Region_3": "1000", "Region_4": "1000", "Region_5": "100",
                "UiMin_0": "0", "UiMin_1": "0", "UiMax_0": "1", "UiMax_1": "1", "AreaID": "12"}]


def kill(npc, x, y, quests=(), name="Bandido Defias", level=8):
    record = {"npc": npc, "name": name, "locale": "esES", "map": 1429, "x": x, "y": y,
              "quests": {i + 1: q for i, q in enumerate(quests)}}
    if level:
        record["level"] = level
    return record


def key(npc, x, y):
    return "%d:1429:%d:%d" % (npc, round(x * 1000), round(y * 1000))


class Creatures(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.mkdtemp()
        self.maps = Maps(UI_MAPS, ASSIGNMENTS)

    def save(self, *records):
        return creatures.import_saved(self.folder, {key(r["npc"], r["x"], r["y"]): r for r in records})

    def test_import_keeps_one_row_per_record(self):
        self.assertEqual((2, 0), self.save(kill(116, 0.6971, 0.7753, quests=("7:1",)),
                                           kill(46, 0.78, 0.58, name="Batidor múrloc", level=None)))
        rows = creatures.read(self.folder)
        row = rows[key(116, 0.6971, 0.7753)]
        self.assertEqual(("116", "Bandido Defias", "8", "1429", "0.6971", "0.7753", "7:1"),
                         (row["npc"], row["name"], row["level"], row["uiMap"], row["x"], row["y"], row["quests"]))
        self.assertEqual("", rows[key(46, 0.78, 0.58)]["level"])

    def test_import_again_adds_quests_and_what_was_missing(self):
        self.save(kill(116, 0.5, 0.5, level=None))
        self.assertEqual((0, 0), self.save(kill(116, 0.5, 0.5, level=None)))
        self.assertEqual((0, 1), self.save(kill(116, 0.5, 0.5, quests=("83:2", "7:1"))))
        row = creatures.read(self.folder)[key(116, 0.5, 0.5)]
        self.assertEqual(("7:1 83:2", "8"), (row["quests"], row["level"]))

    def test_close_points_make_an_area_and_far_ones_stay_points(self):
        self.save(kill(116, 0.50, 0.50), kill(116, 0.52, 0.50), kill(116, 0.52, 0.53, quests=("7:1",)),
                  kill(116, 0.90, 0.90), kill(118, 0.50, 0.50, name="Merodeador"))
        found, unknown = creatures.areas(self.folder, self.maps)
        self.assertEqual([], unknown)
        self.assertEqual([(116, "area", 3, "7:1"), (116, "point", 1, ""), (118, "point", 1, "")],
                         [(a["npc"], a["kind"], a["points"], a["quests"]) for a in found])
        outline = [tuple(float(v) for v in p.split(":")) for p in found[0]["outline"].split()]
        # widened by 5 yards (0.005) around the points
        self.assertAlmostEqual(0.495, min(p[0] for p in outline), places=4)
        self.assertAlmostEqual(0.535, max(p[1] for p in outline), places=4)

    def test_a_map_of_unknown_size_is_listed(self):
        self.save(kill(116, 0.5, 0.5))
        self.assertEqual(([], [1429]), creatures.areas(self.folder, Maps([], [])))


if __name__ == "__main__":
    unittest.main()
