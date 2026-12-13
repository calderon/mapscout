"""Tests for fishing pools (no game, no network)."""

import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import pools  # noqa: E402
from geo import Maps  # noqa: E402

# A zone 1000 x 1000 yards: 0.01 of the map is 10 yards
UI_MAPS = [{"ID": "1432", "Type": "3", "System": "0", "Name_lang": "Loch Modan"}]
ASSIGNMENTS = [{"UiMapID": "1432", "MapID": "0", "Region_0": "0", "Region_1": "0", "Region_2": "0",
                "Region_3": "1000", "Region_4": "1000", "Region_5": "100",
                "UiMin_0": "0", "UiMin_1": "0", "UiMax_0": "1", "UiMax_1": "1", "AreaID": "12"}]


def pool(x, y, name="Banco de sabiolas"):
    return {"name": name, "locale": "esES", "map": 1432, "x": x, "y": y}


class Pools(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.mkdtemp()
        self.maps = Maps(UI_MAPS, ASSIGNMENTS)

    def save(self, *records):
        return pools.import_saved(self.folder, {"pool:%d" % i: r for i, r in enumerate(records)})

    def test_import_keeps_one_row_per_record_and_skips_incomplete_ones(self):
        self.assertEqual((2, 0), self.save(pool(0.4, 0.4), pool(0.5, 0.5), {"name": "x"}))
        self.assertEqual((0, 0), self.save(pool(0.4, 0.4), pool(0.5, 0.5)))
        self.assertEqual(2, len(pools.read(self.folder)))

    def test_points_of_one_pool_within_casting_range_are_one_spot(self):
        self.save(pool(0.40, 0.40), pool(0.41, 0.40),  # 10 yards apart: one spot
                  pool(0.60, 0.40),  # 200 yards away: another
                  pool(0.40, 0.40, "Restos flotantes"))  # another pool
        found = pools.spots(self.folder, self.maps)
        self.assertEqual([(0.405, 0.4), (0.6, 0.4)], [(round(x, 4), y) for x, y in found[("esES", "Banco de sabiolas")][1432]])
        self.assertEqual([(0.4, 0.4)], found[("esES", "Restos flotantes")][1432])

    def test_the_pack_gets_them_as_fishing_with_a_stable_id_from_the_name(self):
        self.save(pool(0.4, 0.4))
        data = {"names": {}, "maps": {}, "books": {}, "items": {}}
        self.assertEqual(1, pools.add_to_pack(data, pools.spots(self.folder, self.maps)))
        obj = pools.pool_id("esES", "Banco de sabiolas")
        self.assertLess(obj, 0)
        self.assertEqual(obj, pools.pool_id("esES", "Banco de sabiolas"))
        self.assertEqual({obj: {"esES": "Banco de sabiolas"}}, data["names"])
        self.assertEqual({1432: {"fishing": {obj: [4000, 4000]}}}, data["maps"])


if __name__ == "__main__":
    unittest.main()
