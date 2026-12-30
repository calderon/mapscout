"""Tests for where to get an item (no game, no network)."""

import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import drops  # noqa: E402
import items  # noqa: E402
import questitems  # noqa: E402


def point(item, name="Paño de lino", locale="esES"):
    return {"item": str(item), "name": name, "locale": locale}


def quest_row(item, quests, source="npc", source_id=116, source_name="Bandido Defias"):
    return {"item": str(item), "quests": quests, "source": source, "sourceID": str(source_id),
            "sourceName": source_name, "locale": "esES"}


def area(item, source, source_id, kind, outline="", ui_map="1429"):
    return {"item": str(item), "source": source, "sourceID": str(source_id), "uiMap": ui_map if outline else "",
            "kind": kind, "points": "1", "outline": outline}


class Items(unittest.TestCase):
    def test_names_take_the_most_common_spelling_per_language(self):
        rows = [point(2589), point(2589), point(2589, "Paño de lino viejo"), point(2589, "Linen Cloth", "enUS")]
        self.assertEqual({2589: {"esES": "Paño de lino", "enUS": "Linen Cloth"}}, items.names(rows))

    def test_quests_join_every_row_of_an_item(self):
        rows = [quest_row(1019, "83"), quest_row(1019, "83 7"), quest_row(2589, "")]
        self.assertEqual({1019: [7, 83]}, items.quests(rows))

    def test_source_names_prefer_the_creatures_names(self):
        rows = [quest_row(1019, "83", source_id=116, source_name="Bandida Defias"),
                quest_row(1019, "83", source_id=117, source_name="Gnoll"),
                quest_row(1019, "83", source="object", source_id=55, source_name="Cofre"),
                quest_row(1019, "83", source="item", source_id=9, source_name="")]
        found = items.source_names(rows, {116: {"esES": "Bandido Defias", "enUS": "Defias Thug"}})
        self.assertEqual({116: {"esES": "Bandido Defias", "enUS": "Defias Thug"}, 117: {"esES": "Gnoll"}},
                         found["npc"])
        self.assertEqual({55: {"esES": "Cofre"}}, found["object"])

    def test_pack_joins_the_sources_of_each_item(self):
        rows = [area(2589, "object", 9, "point", "0.6:0.6"),
                area(2589, "npc", 40, "area", "0.5:0.5 0.52:0.5 0.52:0.53"),
                area(2589, "npc", 40, "point", "0.9:0.9"),
                area(247884, "item", 247883, "container"),
                area(3, "npc", 40, "point", "0.1:0.1")]
        found = items.pack(rows, {2589: {"esES": "Paño de lino"}, 247884: {"esES": "Residuo luminoso"}},
                           {2589: [1921]})
        self.assertEqual([2589, 247884], sorted(found))  # no name: left out
        self.assertEqual({"names": {"esES": "Paño de lino"}, "quests": [1921], "sources": [
            {"kind": "npc", "id": 40, "areas": [[1429, 5000, 5000, 5200, 5000, 5200, 5300]],
             "points": [[1429, 9000, 9000]]},
            {"kind": "object", "id": 9, "areas": [], "points": [[1429, 6000, 6000]]},
        ]}, found[2589])
        self.assertEqual([{"kind": "item", "id": 247883, "areas": [], "points": []}], found[247884]["sources"])

    def test_creature_sources_carry_how_often_they_drop_it(self):
        rows = [area(2589, "npc", 40, "point", "0.9:0.9"), area(2589, "npc", 41, "point", "0.8:0.8"),
                area(2589, "object", 9, "point", "0.6:0.6"), area(750, "npc", 118, "point", "0.1:0.1")]
        rates = {(40, 2589, None): (34, 15, 18), (41, 2589, 99): (5, 1, 1), (41, 2589, 98): (8, 2, 2),
                 (9, 2589, None): (3, 3, 3), (118, 750, 5545): (4, 2, 2), (118, 750, None): (20, 1, 1)}
        found = items.pack(rows, {2589: {"esES": "Paño de lino"}, 750: {"esES": "Pluma"}}, rates=rates)
        by_id = {s["id"]: s for s in found[2589]["sources"]}
        self.assertEqual((34, 15), (by_id[40]["loots"], by_id[40]["times"]))
        self.assertNotIn("onQuest", by_id[40])
        self.assertEqual((8, 2, True), (by_id[41]["loots"], by_id[41]["times"], by_id[41]["onQuest"]))
        self.assertNotIn("loots", by_id[9])  # only creatures
        self.assertEqual(20, found[750]["sources"][0]["loots"])  # without the quest wins
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "Items.lua")
            items.write_pack(path, "1", "2026-12-22", found, {"npc": {}, "object": {}})
            with open(path, encoding="utf-8") as source:
                text = source.read()
            self.assertIn('{ "npc", 41, points = { { 1429, 8000, 8000 } }, loots = 8, times = 2, onQuest = true },', text)
            self.assertIn('{ "npc", 40, points = { { 1429, 9000, 9000 } }, loots = 34, times = 15 },', text)

    def test_creatures_skinned_for_an_item_are_its_sources_at_their_places(self):
        # #719: skinning counts (lootcounts.totals of skinning.csv) and creature_areas.csv rows
        found = items.pack([area(2589, "npc", 40, "point", "0.9:0.9")], {2589: {"esES": "Paño de lino"}})
        creature_rows = [{"npc": "1131", "uiMap": "1426", "kind": "area", "outline": "0.1:0.1 0.2:0.1 0.2:0.2"},
                         {"npc": "1131", "uiMap": "1426", "kind": "point", "outline": "0.5:0.5"}]
        rates = {(1131, 2318, None): (20, 12, 15), (1131, 2589, None): (20, 1, 1), (99, 4304, None): (3, 3, 3)}
        added = items.add_skinned(found, rates, creature_rows, {2318: {"esES": "Cuero ligero"}})
        self.assertEqual(2, added)  # 4304 has no name: left out
        leather = found[2318]
        self.assertEqual({"esES": "Cuero ligero"}, leather["names"])
        self.assertEqual([{"kind": "skin", "id": 1131, "areas": [[1426, 1000, 1000, 2000, 1000, 2000, 2000]],
                           "points": [[1426, 5000, 5000]], "loots": 20, "times": 12}], leather["sources"])
        self.assertEqual(["npc", "skin"], [s["kind"] for s in found[2589]["sources"]])  # after the drops
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "Items.lua")
            items.write_pack(path, "1", "2026-12-30", found, {"npc": {1131: {"esES": "Lobo"}}, "object": {}})
            with open(path, encoding="utf-8") as source:
                text = source.read()
            self.assertIn('{ "skin", 1131, areas = { { 1426, 1000, 1000, 2000, 1000, 2000, 2000 } }, '
                          'points = { { 1426, 5000, 5000 } }, loots = 20, times = 12 },', text)
            self.assertIn('[1131] = { esES = "Lobo" },', text)  # named as a creature

    def test_write_pack_gives_subzones_their_levels_areas_and_skinning(self):
        # #680 rows, with #720's level range, areas of the shown rows and skinned rows
        found = items.pack([area(2589, "npc", 40, "point", "0.9:0.9")], {2589: {"esES": "Paño de lino"}})
        spots = {2589: [{"row": [88, 40, 30, 9, 11], "areas": [[1429, 5, 5]], "skinned": True},
                        {"row": [87, 40, 4], "areas": [], "skinned": False}, [86, 10, 1]]}
        names = {"esES": {86: "Uno", 87: "Finca", 88: "Bosque"}}
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "Items.lua")
            items.write_pack(path, "1", "2026-12-30", found, {"npc": {}, "object": {}}, None, spots, names)
            with open(path, encoding="utf-8") as source:
                text = source.read()
        self.assertIn("subzones = { { 88, 40, 30, 9, 11, areas = { { 1429, 5, 5 } }, skinned = true }, "
                      "{ 87, 40, 4 }, { 86, 10, 1 } },", text)
        self.assertIn('[88] = { esES = "Bosque" },', text)

    def test_pack_gives_what_dropped_inside_a_dungeon_that_dungeon_as_its_source(self):
        # inside a dungeon the game hides the creature's name and place (#432): the dungeon is the source (#733)
        rows = [dict(area(2589, "npc", 263389, "instance"), instance="3065"),
                dict(area(2589, "npc", 40, "instance"), instance="389"),
                area(2589, "npc", 40, "point", "0.9:0.9"),
                dict(area(8343, "npc", 263389, "instance"), instance="3065")]
        found = items.pack(rows, {2589: {"esES": "Paño de lino"}, 8343: {"esES": "Hilo grueso"}},
                           entrances={389: (1454, 5200, 5800)})
        self.assertEqual([
            {"kind": "npc", "id": 40, "areas": [], "points": [[1429, 9000, 9000]]},
            {"kind": "instance", "id": 389, "areas": [], "points": [[1454, 5200, 5800]], "npcs": [40]},
            {"kind": "instance", "id": 3065, "areas": [], "points": [], "npcs": [263389]},  # entrance not checked
        ], found[2589]["sources"])
        self.assertEqual(["instance"], [s["kind"] for s in found[8343]["sources"]])  # only inside: a result too

    def test_write_pack_names_only_the_sources_used(self):
        folder = tempfile.mkdtemp()
        path = os.path.join(folder, "Items.lua")
        found = {2589: {"names": {"esES": "Paño de lino"}, "quests": [], "sources": [
            {"kind": "npc", "id": 40, "areas": [], "points": [[1429, 9000, 9000]]},
            {"kind": "item", "id": 7, "areas": [], "points": []}]}}
        names = {"npc": {40: {"esES": "Minero kóbold"}, 41: {"esES": "Otro"}}, "object": {}}
        self.assertEqual(1, items.write_pack(path, "1.60.1.71139", "2026-11-25", found, names))
        with open(path, encoding="utf-8") as source:
            text = source.read()
        self.assertIn('names = { esES = "Paño de lino" },', text)
        self.assertIn('{ "npc", 40, points = { { 1429, 9000, 9000 } } },', text)
        self.assertIn('{ "item", 7 },', text)
        self.assertIn('[40] = { esES = "Minero kóbold" },', text)
        self.assertNotIn("Otro", text)
        self.assertNotIn("quests", text.split("items = {")[1].split("npcs")[0])

    def test_vendors_are_sources_and_name_items_only_sold(self):
        vendor = {"kind": "vendor", "id": 1214, "points": [[1453, 6489, 6608]], "price": 1012, "quantity": 1,
                  "limited": False, "extended": False, "faction": "Alliance"}
        found = items.pack([area(2589, "npc", 40, "point", "0.9:0.9")], {2589: {"esES": "Paño de lino"}}, None,
                           {2589: [vendor], 837: [vendor], 999: [vendor]}, {837: {"enUS": "Heavy Weave Armor"}})
        self.assertEqual([837, 2589], sorted(found))  # 999: no name anywhere
        self.assertEqual(["npc", "vendor"], [source["kind"] for source in found[2589]["sources"]])
        self.assertEqual({"enUS": "Heavy Weave Armor"}, found[837]["names"])
        path = os.path.join(tempfile.mkdtemp(), "Items.lua")
        items.write_pack(path, "1.60.1.71139", "2026-11-25", found,
                         {"npc": {1214: {"esES": "Aldren Córdono"}}, "object": {}})
        with open(path, encoding="utf-8") as source:
            text = source.read()
        self.assertIn('{ "vendor", 1214, points = { { 1453, 6489, 6608 } }, price = 1012, faction = "Alliance" },', text)
        self.assertIn('[1214] = { esES = "Aldren Córdono" },', text)

    def test_client_names_of_the_items_asked(self):
        rows = {"enUS": [{"ID": "837", "Display_lang": "Heavy Weave Armor"}, {"ID": "1", "Display_lang": "X"}],
                "esES": [{"ID": "837", "Display_lang": "Armadura de tejido pesado"}]}
        self.assertEqual({837: {"enUS": "Heavy Weave Armor", "esES": "Armadura de tejido pesado"}},
                         items.client_names(rows, [837]))

    def test_drops_take_in_the_quest_items_points(self):
        folder = tempfile.mkdtemp()
        drops.import_saved(folder, {"2589:npc:40:1429:500:500": {
            "item": 2589, "name": "Paño de lino", "locale": "esES", "source": "npc", "sourceID": 40,
            "map": 1429, "x": 0.5, "y": 0.5}})
        questitems.import_saved(folder, {
            "2589:npc:40:1429:500:500": {"item": 2589, "name": "Paño de lino", "locale": "esES", "source": "npc",
                                         "sourceID": 40, "quests": [1921], "map": 1429, "x": 0.5, "y": 0.5},
            "1019:npc:116:1429:700:780": {"item": 1019, "name": "Pañuelo", "locale": "esES", "source": "npc",
                                          "sourceID": 116, "quests": [83], "map": 1429, "x": 0.7, "y": 0.78}})
        self.assertEqual(["1019:npc:116:1429:700:780", "2589:npc:40:1429:500:500"],
                         sorted(r["key"] for r in drops.loot_points(folder)))


if __name__ == "__main__":
    unittest.main()
