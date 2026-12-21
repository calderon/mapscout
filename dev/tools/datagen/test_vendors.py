"""Tests for what vendors sell (no game, no network)."""

import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import vendors  # noqa: E402


def stock(npc, items):
    return {npc: {"npc": npc, "name": "Tabernero Farley", "locale": "esES", "items": items}}


class Vendors(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.mkdtemp()

    def test_one_row_per_vendor_and_item(self):
        added = vendors.import_saved(self.folder, stock(295, {
            4540: {"price": 25, "quantity": 1},
            159: {"price": 20, "quantity": 1, "limited": True},
            29434: {"price": 0, "quantity": 1, "extended": True}}))
        self.assertEqual((3, 0), added)
        rows = vendors.read(self.folder)
        self.assertEqual({"npc": "295", "item": "159", "price": "20", "quantity": "1", "limited": "1",
                          "extended": "", "holidays": "", "anytime": ""}, rows[(295, 159)])
        self.assertEqual("1", rows[(295, 29434)]["extended"])

    def test_adds_up_looks_keeping_the_highest_price(self):
        vendors.import_saved(self.folder, stock(295, {4540: {"price": 24, "quantity": 1}}))
        self.assertEqual((1, 1), vendors.import_saved(self.folder, stock(295, {
            4540: {"price": 25, "quantity": 1}, 159: {"price": 20, "quantity": 1}})))
        self.assertEqual((0, 0), vendors.import_saved(self.folder, stock(295, {4540: {"price": 23, "quantity": 1}})))
        self.assertEqual("25", vendors.read(self.folder)[(295, 4540)]["price"])

    def test_marks_items_seen_only_during_holidays(self):
        """#595, #609: holidays seen, added up; marked only with proof."""
        vendors.import_saved(self.folder, stock(295, {
            20557: {"price": 25, "quantity": 1, "holidays": {324: "Halloween", 1841: "Llamamiento a las armas"}},
            4540: {"price": 25, "quantity": 1, "holidays": {324: "Halloween"}}}))
        npc_rows = {295: {"uiMap": "1429", "x": "0.4", "y": "0.6", "name": "Tabernero Farley", "locale": "esES"},
                    13420: {"uiMap": "1454", "x": "0.53", "y": "0.65", "name": "Penney", "locale": "esES"}}
        found, _, _ = vendors.sources(self.folder, npc_rows)
        self.assertIsNone(found[20557][0]["holiday"])  # all seen during Hallow's End: no proof yet
        vendors.import_saved(self.folder, stock(295, {4540: {"price": 25, "quantity": 1, "anytime": True},
                                                      159: {"price": 20, "quantity": 1}}))
        rows = vendors.read(self.folder)
        self.assertEqual(("324", ""), (rows[(295, 20557)]["holidays"], rows[(295, 20557)]["anytime"]))
        self.assertEqual(("324", "1"), (rows[(295, 4540)]["holidays"], rows[(295, 4540)]["anytime"]))
        self.assertEqual({324: {"esES": "Halloween"}}, vendors.holiday_names(self.folder))
        found, _, _ = vendors.sources(self.folder, npc_rows)
        self.assertEqual(324, found[20557][0]["holiday"])  # its vendor seen out of it, without it: proof
        self.assertIsNone(found[4540][0]["holiday"])  # seen out of it too
        self.assertIsNone(found[159][0]["holiday"])  # before #595 nothing is known: any time

    def test_holiday_only_vendors_by_hand(self):
        """#609: a vendor who only comes during a holiday, listed by hand: all it sells."""
        vendors.import_saved(self.folder, {13420: {"npc": 13420, "name": "Penney", "locale": "esES", "items": {
            17201: {"price": 240, "quantity": 1, "holidays": {141: "Festival de Invierno"}}}}})
        path = os.path.join(self.folder, "holiday_vendors.csv")
        with open(path, "w", encoding="utf-8") as out:
            out.write("# a comment\nnpc,holiday,name,checked\n13420,141,Penney,Daniel 2026-12-17\n")
        npc_rows = {13420: {"uiMap": "1454", "x": "0.53", "y": "0.65", "name": "Penney", "locale": "esES"}}
        found, _, _ = vendors.sources(self.folder, npc_rows, vendors.holiday_vendors(path))
        self.assertEqual(141, found[17201][0]["holiday"])
        with open(path, "w", encoding="utf-8") as out:
            out.write("npc,holiday,name,checked\n13420,141,Penney,\n")
        with self.assertRaises(ValueError):
            vendors.holiday_vendors(path)  # who checked it is required

    def test_skips_broken_records(self):
        self.assertEqual((0, 0), vendors.import_saved(self.folder, {
            1: "junk", 2: {"npc": 2}, 3: {"npc": 3, "items": {"x": {"price": 1}, 7: "junk"}}}))

    def test_sources_place_each_vendor_where_it_stands(self):
        vendors.import_saved(self.folder, stock(295, {159: {"price": 20, "quantity": 5, "limited": True}}))
        vendors.import_saved(self.folder, stock(7, {159: {"price": 25, "quantity": 1}}))
        npc_rows = {295: {"uiMap": "1429", "x": "0.4362", "y": "0.6599", "faction": "Neutral", "name": "Farley",
                          "locale": "esES"}}
        found, names, missing = vendors.sources(self.folder, npc_rows)
        self.assertEqual([{"kind": "vendor", "id": 295, "points": [[1429, 4362, 6599]], "price": 20, "quantity": 5,
                           "limited": True, "extended": False, "faction": None, "holiday": None}], found[159])
        self.assertEqual({295: {"esES": "Farley"}}, names)
        self.assertEqual([7], missing)  # no place in npcs.csv

    def test_sources_take_the_clients_base_price(self):
        vendors.import_saved(self.folder, stock(295, {159: {"price": 18, "quantity": 1},
                                                      160: {"price": 0, "extended": True}}))
        npc_rows = {295: {"uiMap": "1429", "x": "0.4", "y": "0.6", "faction": "Neutral", "name": "Farley"}}
        prices = vendors.base_prices([{"ID": "159", "BuyPrice": "20"}, {"ID": "160", "BuyPrice": "500"},
                                      {"ID": "161", "BuyPrice": "0"}])
        self.assertEqual({159: 20, 160: 500}, prices)
        found, _, _ = vendors.sources(self.folder, npc_rows, prices=prices)
        self.assertEqual(20, found[159][0]["price"])  # 18: an honored discount (#618)
        self.assertEqual(0, found[160][0]["price"])  # paid in tokens: no gold price


if __name__ == "__main__":
    unittest.main()
