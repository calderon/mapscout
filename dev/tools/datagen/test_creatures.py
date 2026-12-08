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

    def test_names_take_the_most_common_spelling_per_language(self):
        self.save(kill(116, 0.1, 0.1), kill(116, 0.3, 0.3), kill(116, 0.5, 0.5, name="Bandido Defías"),
                  dict(kill(116, 0.7, 0.7, name="Defias Thug"), locale="enUS"))
        self.assertEqual({116: {"esES": "Bandido Defias", "enUS": "Defias Thug"}}, creatures.names(self.folder))

    def test_pack_joins_the_areas_and_points_of_each_creature(self):
        rows = [{"npc": "116", "uiMap": "1429", "kind": "area", "quests": "7:1 83:2", "points": "3",
                 "outline": "0.5:0.5 0.52:0.5 0.52:0.53"},
                {"npc": "116", "uiMap": "1429", "kind": "point", "quests": "7:2", "points": "1",
                 "outline": "0.9:0.9"},
                {"npc": "118", "uiMap": "1429", "kind": "point", "quests": "", "points": "1", "outline": "0.5:0.5"}]
        found = creatures.pack(rows, {116: {"esES": "Bandido Defias"}})
        self.assertEqual([116], list(found))  # no name: left out
        self.assertEqual({"names": {"esES": "Bandido Defias"}, "also": [], "reaction": None, "rank": None,
                          "levels": None, "quests": [7, 83],
                          "areas": [[1429, 5000, 5000, 5200, 5000, 5200, 5300]], "points": [[1429, 9000, 9000]]},
                         found[116])

    def test_typos_are_fixed_by_hand_and_the_game_spelling_still_finds_it(self):
        path = os.path.join(self.folder, "creature_names.csv")
        with open(path, "w", encoding="utf-8") as out:
            out.write("# comment\nnpc,locale,game,name,sources\n40,esES,Minero klbold,Minero kóbold,Daniel\n"
                      "41,esES,Old,New,Daniel\n")
        typos = creatures.fixes(path)
        names, also = creatures.fixed_names({40: {"esES": "Minero klbold", "enUS": "Kobold Miner"},
                                             41: {"esES": "Already right"}}, typos)
        self.assertEqual({40: {"esES": "Minero kóbold", "enUS": "Kobold Miner"}, 41: {"esES": "Already right"}}, names)
        self.assertEqual({40: ["Minero klbold"]}, also)
        with open(path, "w", encoding="utf-8") as out:
            out.write("npc,locale,game,name,sources\n40,esES,a,b,\n")
        with self.assertRaises(ValueError):
            creatures.fixes(path)

    def test_reaction_is_imported_and_filled_in_later(self):
        self.save(kill(116, 0.5, 0.5))
        self.assertEqual("", creatures.read(self.folder)[key(116, 0.5, 0.5)]["reaction"])
        self.assertEqual((0, 1), self.save(dict(kill(116, 0.5, 0.5), reaction="hostile")))
        self.assertEqual("hostile", creatures.read(self.folder)[key(116, 0.5, 0.5)]["reaction"])
        self.save(dict(kill(118, 0.1, 0.1), reaction="friendly"))  # not one we know: left empty
        self.assertEqual("", creatures.read(self.folder)[key(118, 0.1, 0.1)]["reaction"])

    def test_reaction_of_a_creature_is_what_most_kills_say(self):
        self.save(dict(kill(116, 0.1, 0.1), reaction="hostile"), dict(kill(116, 0.3, 0.3), reaction="hostile"),
                  dict(kill(116, 0.5, 0.5), reaction="neutral"), kill(116, 0.7, 0.7),
                  dict(kill(118, 0.1, 0.1), reaction="hostile"), dict(kill(118, 0.3, 0.3), reaction="neutral"),
                  kill(120, 0.1, 0.1))
        self.assertEqual({116: "hostile", 118: "neutral"}, creatures.reactions(self.folder))
        rows = [{"npc": "116", "uiMap": "1429", "kind": "point", "quests": "", "points": "1", "outline": "0.5:0.5"}]
        self.assertEqual("hostile", creatures.pack(rows, {116: {"esES": "X"}}, None, {116: "hostile"})[116]["reaction"])

    def sight(self, *records):
        return creatures.import_sightings(self.folder, {key(r["npc"], r["x"], r["y"]): r for r in records})

    def test_sightings_are_imported_and_give_points_names_and_rank(self):
        narg = dict(kill(79, 0.41, 0.79, name="Narg el Capataz", level=10), rank="rare", reaction="hostile")
        self.assertEqual((1, 0), self.sight(narg, dict(kill(80, 0.1, 0.1), rank="elite")))  # not a rare: left out
        self.assertEqual((0, 0), self.sight(narg))
        row = creatures.read_sightings(self.folder)[key(79, 0.41, 0.79)]
        self.assertEqual(("79", "Narg el Capataz", "rare", "hostile"), (row["npc"], row["name"], row["rank"], row["reaction"]))
        found, _ = creatures.areas(self.folder, self.maps)
        self.assertEqual([(79, "point", "0.41:0.79")], [(a["npc"], a["kind"], a["outline"]) for a in found])
        self.assertEqual({79: {"esES": "Narg el Capataz"}}, creatures.names(self.folder))
        self.assertEqual({79: "hostile"}, creatures.reactions(self.folder))
        self.assertEqual({79: "rare"}, creatures.ranks(self.folder))

    def test_a_creature_reached_as_the_focus_has_no_rank_and_keeps_the_smallest_radius(self):
        whelp = dict(kill(441, 0.24, 0.63, name="Cría de dragón negro", level=18), radius=10)
        self.assertEqual((1, 0), self.sight(whelp))
        row = creatures.read_sightings(self.folder)[key(441, 0.24, 0.63)]
        self.assertEqual(("", "10"), (row["rank"], row["radius"]))
        self.assertEqual({}, creatures.ranks(self.folder))
        found, _ = creatures.areas(self.folder, self.maps)
        self.assertEqual([441], [a["npc"] for a in found])
        rare = dict(kill(79, 0.5, 0.5), rank="rare")
        self.sight(rare)
        self.assertEqual((0, 1), self.sight(dict(rare, radius=10)))
        self.assertEqual("10", creatures.read_sightings(self.folder)[key(79, 0.5, 0.5)]["radius"])

    def test_rank_is_what_most_sightings_say_a_tie_the_highest(self):
        self.sight(dict(kill(79, 0.1, 0.1), rank="rare"), dict(kill(79, 0.5, 0.5), rank="rare"),
                   dict(kill(79, 0.9, 0.9), rank="rareelite"),
                   dict(kill(81, 0.1, 0.1), rank="rare"), dict(kill(81, 0.5, 0.5), rank="worldboss"))
        self.assertEqual({79: "rare", 81: "worldboss"}, creatures.ranks(self.folder))

    def test_levels_are_the_lowest_and_highest_recorded(self):
        self.save(kill(116, 0.1, 0.1, level=8), kill(116, 0.3, 0.3, level=10), kill(118, 0.1, 0.1, level=None))
        self.assertEqual({116: [8, 10]}, creatures.levels(self.folder))

    def test_write_pack(self):
        path = os.path.join(self.folder, "Creatures.lua")
        found = {116: {"names": {"esES": "Bandido Defias"}, "also": ["Bandido Defías"], "reaction": "hostile",
                       "rank": "rare",
                       "quests": [7], "areas": [],
                       "points": [[1429, 9000, 9000]]}}
        self.assertEqual(1, creatures.write_pack(path, "1.60.1.71139", "2026-11-25", found))
        with open(path, encoding="utf-8") as source:
            text = source.read()
        self.assertIn('names = { esES = "Bandido Defias" },', text)
        self.assertIn("quests = { 7 },", text)
        self.assertIn('reaction = "hostile",', text)
        self.assertIn('rank = "rare",', text)
        self.assertIn('also = { "Bandido Defías" },', text)
        self.assertIn("{ 1429, 9000, 9000 },", text)
        self.assertNotIn("areas", text.split("creatures = {")[1])


if __name__ == "__main__":
    unittest.main()
