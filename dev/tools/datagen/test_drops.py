"""Tests for where items drop (no game, no network)."""

import csv
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import drops  # noqa: E402
from geo import Maps  # noqa: E402

# A zone 1000 x 1000 yards: 0.01 of the map is 10 yards
UI_MAPS = [{"ID": "1429", "Type": "3", "System": "0", "Name_lang": "Bosque de Elwynn"}]
ASSIGNMENTS = [{"UiMapID": "1429", "MapID": "0", "Region_0": "0", "Region_1": "0", "Region_2": "0",
                "Region_3": "1000", "Region_4": "1000", "Region_5": "100",
                "UiMin_0": "0", "UiMin_1": "0", "UiMax_0": "1", "UiMax_1": "1", "AreaID": "12"}]


def drop(item, source, source_id, x=None, y=None, name="Paño de lino"):
    record = {"item": item, "name": name, "locale": "esES", "source": source, "sourceID": source_id}
    if x is not None:
        record.update({"map": 1429, "x": x, "y": y})
    return record


def key(r):
    text = "%d:%s:%d" % (r["item"], r["source"], r["sourceID"])
    if "map" in r:
        text += ":1429:%d:%d" % (round(r["x"] * 1000), round(r["y"] * 1000))
    return text


class Drops(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.mkdtemp()
        self.maps = Maps(UI_MAPS, ASSIGNMENTS)

    def save(self, *records):
        return drops.import_saved(self.folder, {key(r): r for r in records})

    def test_import_keeps_one_row_per_record_and_adds_missing_names(self):
        self.assertEqual((2, 0), self.save(drop(2589, "npc", 40, 0.5, 0.5), drop(2589, "item", 6643)))
        nameless = drop(2589, "npc", 40, 0.5, 0.5, name="")
        self.assertEqual((0, 0), self.save(nameless))
        rows = drops.read(self.folder)
        self.assertEqual("Paño de lino", rows["2589:npc:40:1429:500:500"]["name"])
        self.assertEqual("", rows["2589:item:6643"]["uiMap"])

    def test_skips_records_without_item_or_source(self):
        self.assertEqual((0, 0), drops.import_saved(self.folder, {"x": {"item": 1}, "y": "junk"}))

    def test_areas_per_item_source_and_map(self):
        self.save(drop(2589, "npc", 40, 0.50, 0.50), drop(2589, "npc", 40, 0.53, 0.50),
                  drop(2589, "npc", 40, 0.50, 0.53),  # a camp: three points 30 yards apart
                  drop(2589, "npc", 40, 0.90, 0.90),  # far away: a point of its own
                  drop(2589, "npc", 116, 0.51, 0.51),  # another creature in the camp: its own row
                  drop(2589, "item", 6643))  # a container from the bags
        rows, unknown = drops.areas(self.folder, self.maps)
        self.assertEqual([], unknown)
        kinds = [(r["source"], r["sourceID"], r["kind"], r["points"]) for r in rows]
        self.assertEqual([("item", 6643, "container", 0), ("npc", 40, "area", 3), ("npc", 40, "point", 1),
                          ("npc", 116, "point", 1)], kinds)
        self.assertEqual("0.9:0.9", rows[2]["outline"])
        drops.write_areas(self.folder, rows)
        with open(os.path.join(self.folder, "item_drops.csv"), encoding="utf-8") as source:
            self.assertEqual(drops.AREAS, next(csv.reader(source)))

    def test_drops_inside_an_instance_are_rows_of_that_instance(self):
        inside = {"item": 2589, "name": "Paño de lino", "locale": "esES", "source": "npc", "sourceID": 263389,
                  "instance": 3065, "difficulty": 1, "instanceName": "El Salón de los Feudales"}
        heroic = dict(inside, difficulty=2)
        self.assertEqual((2, 0), drops.import_saved(self.folder, {"2589:npc:263389:i3065:1": inside,
                                                                  "2589:npc:263389:i3065:2": heroic}))
        row = drops.read(self.folder)["2589:npc:263389:i3065:1"]
        self.assertEqual(("", "3065", "1"), (row["uiMap"], row["instance"], row["difficulty"]))
        rows, _ = drops.areas(self.folder, self.maps)
        # one row per instance, whatever its difficulty; no place
        self.assertEqual([{"item": 2589, "source": "npc", "sourceID": 263389, "uiMap": "", "kind": "instance",
                           "points": 0, "outline": "", "instance": 3065}], rows)

    def test_unknown_maps_are_listed(self):
        record = drop(2589, "npc", 40, 0.5, 0.5)
        record["map"] = 9999
        drops.import_saved(self.folder, {"k": record})
        rows, unknown = drops.areas(self.folder, self.maps)
        self.assertEqual(([], [9999]), (rows, unknown))


if __name__ == "__main__":
    unittest.main()
