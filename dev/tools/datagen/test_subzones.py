"""Tests for subzones.py (#680): where an item drops most, by subzone"""

import unittest

import geo
import subzones


def maps():
    # one zone map, 1000 x 1000 yards: world x 0..1000 is map y 1..0, world y 0..1000 is map x 1..0
    ui = [{"ID": "1429", "Type": "3", "System": "0", "Name_lang": "Elwynn"}]
    assigned = [{"UiMapID": "1429", "MapID": "0", "AreaID": "12", "Region_0": "0", "Region_1": "0", "Region_2": "0",
                 "Region_3": "1000", "Region_4": "1000", "Region_5": "0", "UiMin_0": "0", "UiMin_1": "0",
                 "UiMax_0": "1", "UiMax_1": "1"}]
    return geo.Maps(ui, assigned)


class Subzones(unittest.TestCase):
    def test_a_map_point_back_to_the_world(self):
        continent, x, y = maps().world(1429, 0.25, 0.75)
        self.assertEqual((0, 250.0, 750.0), (continent, round(x, 3), round(y, 3)))
        self.assertIsNone(maps().world(9999, 0.5, 0.5))

    def test_the_subzone_of_a_point_from_the_terrain(self):
        cells = subzones.grid({0: [[87, 260, 760], [12, 510, 510]]})  # chunks' centres
        parent_of = subzones.parents([{"ID": "87", "ParentAreaID": "12"}, {"ID": "12", "ParentAreaID": "0"}])
        self.assertEqual(87, subzones.subzone_of(maps(), cells, parent_of, 1429, 0.25, 0.75))
        self.assertIsNone(subzones.subzone_of(maps(), cells, parent_of, 1429, 0.49, 0.49))  # the zone itself
        self.assertIsNone(subzones.subzone_of(maps(), cells, parent_of, 1429, 0.9, 0.9))  # no terrain

    def test_rates_by_subzone_from_the_creatures_found_there(self):
        spots = {(1, 1): 87, (2, 2): 88}
        rows = [{"npc": "40", "uiMap": "1", "x": "1", "y": "1"},
                {"source": "npc", "sourceID": "41", "uiMap": "1", "x": "1", "y": "1"},
                {"npc": "41", "uiMap": "1", "x": "2", "y": "2"},
                {"source": "object", "sourceID": "7", "uiMap": "1", "x": "2", "y": "2"}]  # not a creature
        found = subzones.creature_subzones(rows, lambda m, x, y: spots.get((int(x), int(y))))
        self.assertEqual({40: {87}, 41: {87, 88}}, found)
        looted = subzones.corpses([{"npc": "40", "item": "", "quest": "", "loots": "30"},
                                   {"npc": "41", "item": "", "quest": "", "loots": "10"},
                                   {"npc": "41", "item": "", "quest": "9", "loots": "5"}])  # on a quest: apart
        self.assertEqual({40: 30, 41: 10}, looted)
        totals = {(40, 2589, None): (30, 3, 3), (41, 2589, None): (10, 5, 5), (41, 2589, 9): (5, 5, 5)}
        # 88 has only 41: 5 of 10; 87 has both: 8 of 40
        self.assertEqual({2589: [[88, 10, 5], [87, 40, 8]]}, subzones.rates(found, looted, totals))


    def test_the_creatures_seen_inside_each_dungeon(self):
        rows = [{"kind": "instance", "source": "npc", "sourceID": "4819", "instance": "48"},
                {"kind": "instance", "source": "object", "sourceID": "7", "instance": "48"},  # not a creature
                {"kind": "area", "source": "npc", "sourceID": "40", "instance": ""}]  # outside
        self.assertEqual({4819: {48}}, subzones.creature_instances(rows))


class InsideDungeons(unittest.TestCase):
    def test_what_drops_inside_has_the_dungeon_as_its_source_with_its_rate(self):
        import items
        rows = [{"item": "5504", "source": "npc", "sourceID": "4819", "kind": "instance", "instance": "48"},
                {"item": "5504", "source": "npc", "sourceID": "4820", "kind": "instance", "instance": "48"},
                {"item": "5504", "source": "npc", "sourceID": "40", "kind": "point", "uiMap": "1440",
                 "outline": "0.5:0.5", "instance": ""},
                {"item": "730", "source": "npc", "sourceID": "4819", "kind": "instance", "instance": "33"}]
        names = {5504: {"esES": "Carne de almeja ácida"}, 730: {"esES": "Ojo de murloc"}}
        found = items.pack(rows, names, entrances={48: (1414, 4434, 3485)}, inside_rates={5504: [[48, 75, 3]]})
        inside = [s for s in found[5504]["sources"] if s["kind"] == "instance"]
        self.assertEqual([{"kind": "instance", "id": 48, "areas": [], "points": [[1414, 4434, 3485]],
                           "npcs": [4819, 4820], "loots": 75, "times": 3}], inside)
        self.assertEqual("npc", found[5504]["sources"][0]["kind"])  # the creature outside first
        only_inside = found[730]["sources"]  # an item that only drops inside is a result too
        self.assertEqual([("instance", 33, [])], [(s["kind"], s["id"], s["points"]) for s in only_inside])
        used = items.used_names(found, {"npc": {4819: {"esES": "Oráculo"}}})
        self.assertEqual({"esES": "Oráculo"}, used["npc"][4819])


if __name__ == "__main__":
    unittest.main()
