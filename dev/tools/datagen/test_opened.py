"""Tests for the objects opened in the world (no game, no network)."""

import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import opened  # noqa: E402


def chest(obj, x, y, name="Cofre maltrecho", ui_map=1436):
    return {"object": obj, "name": name, "locale": "esES", "map": ui_map, "x": x, "y": y}


def key(obj, x, y, ui_map=1436):
    return "%d:%d:%d:%d" % (obj, ui_map, int(x * 1000), int(y * 1000))


class Opened(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.mkdtemp()

    def save(self, *records):
        return opened.import_saved(self.folder, {key(r["object"], r["x"], r["y"]): r for r in records})

    def drops(self, *rows):
        with open(os.path.join(self.folder, "item_drop_points.csv"), "w", encoding="utf-8") as out:
            out.write("key,item,locale,name,source,sourceID,uiMap,x,y\n")
            for i, (source, source_id, x, y) in enumerate(rows):
                out.write("k%d,2589,esES,Paño de lino,%s,%d,1436,%s,%s\n" % (i, source, source_id, x, y))

    def test_import_keeps_one_row_per_record_and_fills_a_missing_name(self):
        self.assertEqual((1, 0), self.save(dict(chest(106319, 0.484, 0.6084), name="")))
        self.assertEqual((0, 1), self.save(chest(106319, 0.484, 0.6084)))
        row = opened.read(self.folder)[key(106319, 0.484, 0.6084)]
        self.assertEqual(("106319", "Cofre maltrecho", "1436"), (row["object"], row["name"], row["uiMap"]))

    def test_points_join_the_recorder_and_the_old_object_drops(self):
        self.save(chest(106319, 0.484, 0.6084))
        self.drops(("object", 106319, 0.4841, 0.6085), ("object", 106319, 0.30, 0.30), ("npc", 116, 0.1, 0.1))
        found = opened.points(self.folder)
        self.assertEqual([106319], list(found))  # the creature's loot is left out
        self.assertEqual(2, len(found[106319][1436]))  # two looted close together are one

    def test_only_classified_objects_go_in_the_pack_and_the_rest_are_listed(self):
        self.save(chest(106319, 0.484, 0.6084), chest(409562, 0.45, 0.70, name="Libro de hechizos"))
        self.drops(("object", 2724, 0.2, 0.2))
        path = os.path.join(self.folder, "objects.csv")
        with open(path, "w", encoding="utf-8") as out:
            out.write("# comment\nobject,kind,name,checked\n106319,chest,Battered Chest,Daniel\n"
                      "409562,book,Spell Book,Daniel\n")
        kinds = opened.manual(path)
        found, names = opened.points(self.folder), opened.names(self.folder)
        data = opened.pack(found, kinds, names)
        self.assertEqual({106319: {"esES": "Cofre maltrecho", "enUS": "Battered Chest"},
                          409562: {"esES": "Libro de hechizos", "enUS": "Spell Book"}}, data["names"])
        self.assertEqual({1436: {"treasure": {106319: [4840, 6084]}, "book": {409562: [4500, 7000]}}}, data["maps"])
        self.assertEqual([(2724, 1, "")], opened.undecided(found, kinds, names))
        # a manual name in the recorded language corrects it (the tooltip of something else next to it)
        kinds[106319] = ("chest", "Cofre viejo", "esES")
        self.assertEqual({"esES": "Cofre viejo"}, opened.pack(found, kinds, names)["names"][106319])

    def test_what_an_object_is_by_its_loot(self):
        info = {
            1: (12, 0, 4),  # a quest item
            2: (12, 0, 1),  # a quest item bound on pickup
            3: (5, 0, 1),  # a bound book
            4: (7, 9, 0),  # an herb
            5: (7, 7, 0),  # ore
            6: (3, 0, 0),  # a gem
            7: (0, 5, 0),  # food
            8: (0, 1, 0),  # a potion
            9: (7, 5, 0),  # cloth
        }
        self.assertEqual("skip", opened.kind_of({1: {}, 2: {}}, info))
        self.assertEqual("book", opened.kind_of({3: {}}, info))
        self.assertEqual("herb", opened.kind_of({4: {}}, info))
        self.assertEqual("ore", opened.kind_of({5: {}, 6: {}}, info))
        self.assertEqual("chest", opened.kind_of({5: {}, 7: {}, 8: {}, 9: {}}, info))
        self.assertIsNone(opened.kind_of({7: {}}, info))  # one ordinary item: a food crate? undecided
        self.assertIsNone(opened.kind_of({7: {}, 8: {}}, info))  # two: too few for a chest
        self.assertIsNone(opened.kind_of({1: {}, 7: {}, 8: {}, 9: {}}, info))  # quest and not: undecided
        self.assertIsNone(opened.kind_of({}, info))  # nothing recorded
        self.assertIsNone(opened.kind_of({99: {}}, info))  # an item the client doesn't know

    def test_manual_rows_win_over_the_loot(self):
        found = {10: {}, 11: {}, 12: {}, 13: {}}
        loot = {10: {1: {}}, 11: {3: {}}, 12: {7: {}}}
        info = {1: (12, 0, 4), 3: (5, 0, 1), 7: (0, 5, 0)}
        kinds = opened.classify(found, loot, info, {11: ("skip", "Not a book", "enUS"), 12: ("chest", "Crate", "enUS")})
        self.assertEqual({10: ("skip", "", "enUS"), 11: ("skip", "Not a book", "enUS"),
                          12: ("chest", "Crate", "enUS")}, kinds)
        self.assertEqual([(13, 0, "")], opened.undecided(found, kinds, {}))
        self.assertEqual([], opened.unnamed(kinds, {}))
        self.assertEqual([14], opened.unnamed({14: ("book", "", "enUS")}, {}))
        self.assertEqual({1: (12, 0, 4)}, opened.item_info([{"ID": "1", "ClassID": "12", "SubclassID": "0"}],
                                                           [{"ID": "1", "Bonding": "4"}]))

    def test_veins_herbs_and_pools_go_to_their_own_kinds(self):
        self.save(chest(1618, 0.661, 0.506, name="Flor de paz", ui_map=1420),
                  chest(1731, 0.3, 0.3, name="Filón de cobre", ui_map=1420),
                  chest(180582, 0.5, 0.9, name="Banco de pargos", ui_map=1420))
        kinds = {1618: ("herb", "Peacebloom"), 1731: ("ore", "Copper Vein"), 180582: ("fishing", "Snapper School")}
        data = opened.pack(opened.points(self.folder), kinds, opened.names(self.folder))
        self.assertEqual({1420: {"herb": {1618: [6610, 5060]}, "ore": {1731: [3000, 3000]},
                                 "fishing": {180582: [5000, 9000]}}}, data["maps"])

    def test_the_manual_name_when_none_was_recorded(self):
        self.drops(("object", 106318, 0.2, 0.2))
        data = opened.pack(opened.points(self.folder), {106318: ("chest", "Battered Chest")}, {})
        self.assertEqual({106318: {"enUS": "Battered Chest"}}, data["names"])
        data = opened.pack(opened.points(self.folder), {106318: ("chest", "Cofre maltrecho", "esES")}, {})
        self.assertEqual({106318: {"esES": "Cofre maltrecho"}}, data["names"])  # the row's locale

    def test_a_book_has_what_its_loot_gave_and_the_quests_that_start_at_it(self):
        self.save(chest(409562, 0.4541, 0.7025, name="Libro de hechizos"))
        self.drops(("object", 409562, 0.4541, 0.7025))
        with open(os.path.join(self.folder, "quests.csv"), "w", encoding="utf-8") as out:
            out.write('quest,givers\n79001,"[{""kind"":""object"",""id"":409562}]"\n12,"[{""kind"":""npc"",""id"":1}]"\n')
        loot, started = opened.contents(self.folder), opened.quests_started(self.folder)
        self.assertEqual({409562: {2589: {"esES": "Paño de lino"}}}, loot)
        self.assertEqual({409562: [79001]}, started)
        data = opened.pack(opened.points(self.folder), {409562: ("book", "Spell Book", "enUS")},
                           opened.names(self.folder), loot, started)
        self.assertEqual({409562: {"items": [2589], "quests": [79001]}}, data["books"])
        self.assertEqual({2589: {"esES": "Paño de lino"}}, data["items"])

    def test_every_manual_row_needs_who_checked_it(self):
        path = os.path.join(self.folder, "objects.csv")
        with open(path, "w", encoding="utf-8") as out:
            out.write("object,kind,name,checked\n106319,chest,Battered Chest,\n")
        with self.assertRaises(ValueError):
            opened.manual(path)

    def test_write_pack(self):
        path = os.path.join(self.folder, "Gathering.lua")
        data = {"names": {106319: {"esES": "Cofre maltrecho"}}, "maps": {1436: {"treasure": {106319: [4840, 6084]}}}}
        self.assertEqual(1, opened.write_pack(path, "1.60.1.71139", "2026-11-25", data))
        with open(path, encoding="utf-8") as source:
            text = source.read()
        self.assertIn("pack.categories.gathering = function()", text)
        self.assertIn('[106319] = { esES = "Cofre maltrecho" },', text)
        self.assertIn("[106319] = { 4840, 6084 },", text)


if __name__ == "__main__":
    unittest.main()
