"""Tests for where quest items drop (no game, no network)."""

import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import questitems  # noqa: E402
from geo import Maps  # noqa: E402

# A zone 1000 x 1000 yards: 0.01 of the map is 10 yards
UI_MAPS = [{"ID": "1429", "Type": "3", "System": "0", "Name_lang": "Bosque de Elwynn"}]
ASSIGNMENTS = [{"UiMapID": "1429", "MapID": "0", "Region_0": "0", "Region_1": "0", "Region_2": "0",
                "Region_3": "1000", "Region_4": "1000", "Region_5": "100",
                "UiMin_0": "0", "UiMin_1": "0", "UiMax_0": "1", "UiMax_1": "1", "AreaID": "12"}]


def drop(item, source, source_id, x=None, y=None, quests=(1921,), name="Paño de lino", source_name=""):
    record = {"item": item, "name": name, "locale": "esES", "source": source, "sourceID": source_id,
              "sourceName": source_name, "quests": {i + 1: q for i, q in enumerate(quests)}}
    if x is not None:
        record.update(map=1429, x=x, y=y)
    return record


def key(item, source, source_id, x=None, y=None):
    out = "%d:%s:%d" % (item, source, source_id)
    return out + (":1429:%d:%d" % (round(x * 1000), round(y * 1000)) if x is not None else "")


class QuestItems(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.mkdtemp()
        self.maps = Maps(UI_MAPS, ASSIGNMENTS)

    def save(self, *records):
        return questitems.import_saved(self.folder, {key(r["item"], r["source"], r["sourceID"], r.get("x"),
                                                         r.get("y")): r for r in records})

    def test_import_keeps_one_row_per_record(self):
        self.assertEqual((2, 0), self.save(drop(2589, "npc", 40, 0.6449, 0.6212, source_name="Minero kóbold"),
                                           drop(2589, "item", 5523)))
        rows = questitems.read(self.folder)
        row = rows[key(2589, "npc", 40, 0.6449, 0.6212)]
        self.assertEqual(("2589", "npc", "40", "Minero kóbold", "1429", "0.6449", "0.6212", "1921"),
                         (row["item"], row["source"], row["sourceID"], row["sourceName"], row["uiMap"], row["x"],
                          row["y"], row["quests"]))
        container = rows[key(2589, "item", 5523)]
        self.assertEqual(("", "", ""), (container["uiMap"], container["x"], container["y"]))

    def test_import_again_adds_quests_and_missing_names(self):
        self.save(drop(2589, "npc", 40, 0.5, 0.5))
        self.assertEqual((0, 0), self.save(drop(2589, "npc", 40, 0.5, 0.5)))
        self.assertEqual((0, 1), self.save(drop(2589, "npc", 40, 0.5, 0.5, quests=(2000,), source_name="Minero")))
        row = questitems.read(self.folder)[key(2589, "npc", 40, 0.5, 0.5)]
        self.assertEqual(("1921 2000", "Minero"), (row["quests"], row["sourceName"]))

    def test_close_points_of_every_source_make_one_area(self):
        self.save(drop(2589, "npc", 40, 0.50, 0.50), drop(2589, "npc", 40, 0.52, 0.50),
                  drop(2589, "npc", 476, 0.52, 0.53, quests=(2000,)), drop(2589, "object", 99, 0.55, 0.53))
        found, unknown = questitems.areas(self.folder, self.maps)
        self.assertEqual([], unknown)
        self.assertEqual(1, len(found))
        area = found[0]
        self.assertEqual(("area", "npc:40 npc:476 object:99", "1921 2000", 4),
                         (area["kind"], area["sources"], area["quests"], area["points"]))
        outline = [tuple(float(v) for v in p.split(":")) for p in area["outline"].split()]
        xs, ys = [p[0] for p in outline], [p[1] for p in outline]
        # widened by 5 yards (0.005) around the points
        self.assertAlmostEqual(0.495, min(xs), places=4)
        self.assertAlmostEqual(0.555, max(xs), places=4)
        self.assertAlmostEqual(0.495, min(ys), places=4)
        self.assertAlmostEqual(0.535, max(ys), places=4)

    def test_far_camps_make_their_own_areas_and_small_groups_stay_points(self):
        self.save(drop(2589, "npc", 40, 0.10, 0.10), drop(2589, "npc", 40, 0.11, 0.10),
                  drop(2589, "npc", 40, 0.10, 0.11),
                  drop(2589, "npc", 40, 0.80, 0.80), drop(2589, "npc", 40, 0.81, 0.80),
                  drop(2589, "item", 5523))
        found, _ = questitems.areas(self.folder, self.maps)
        self.assertEqual(["area", "point", "point"], [a["kind"] for a in found])
        self.assertEqual(["0.81:0.8", "0.8:0.8"], sorted(a["outline"] for a in found if a["kind"] == "point"))

    def test_each_item_has_its_own_areas(self):
        self.save(drop(2589, "npc", 40, 0.5, 0.5), drop(750, "npc", 40, 0.5, 0.5, name="Vela"))
        found, _ = questitems.areas(self.folder, self.maps)
        self.assertEqual([750, 2589], [a["item"] for a in found])

    def test_a_map_of_unknown_size_is_listed(self):
        self.save(drop(2589, "npc", 40, 0.5, 0.5))
        found, unknown = questitems.areas(self.folder, Maps([], []))
        self.assertEqual(([], [1429]), (found, unknown))

    def test_hull(self):
        square = [(0, 0), (1, 0), (1, 1), (0, 1), (0.5, 0.5)]
        self.assertEqual([(0, 0), (1, 0), (1, 1), (0, 1)], questitems.hull(square))


if __name__ == "__main__":
    unittest.main()
