"""Tests for att.py (#604): reading ATT-style Lua as data and comparing it with ours"""

import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import att  # noqa: E402

SAMPLE = '''---@diagnostic disable: deprecated
local appName, _ = ...
_.AddEventHandler("OnBuildDataCache", function(categories)
local h,i,m,n,q=_.CreateCustomHeader,_.CreateItem,_.CreateMap,_.CreateNPC,_.CreateQuest;
local a={{1},{50,40},{1429,1453}}
categories.Zones=h(-732,{g={m(1429,{maps=a[3],g={
  n(197,{coords={[1429]={{48.2,42.0},a[2]}},r=2}),
  q(7,{qgs={197},lvl=1,coords={[1429]={{48.2,42}}}}),
  q(33,{qgs={197},sourceQuests={7},lvl=2,r=2,awp=16001}),
  q(99,{u=1,qgs={197}}),
  q(98,{rwp=16001}),
  q(97,{awp=99999}),
  (function(t) if t.x < 2 then return t end end)(q(34,{qgs={198},crs={299}})),
  (_.OnInitDB.Something)(i(2488,{description="it's \\"quoted\\""})),
  h(-48,{OnTooltip=function(t, info) local x = t.y if x then for k in pairs(t) do end end end,
    g={i(117,{cost={{"i",5,1}}})}}),
}})}})
end);
'''

HIDDEN = '''local appName, _ = ...
_.AddEventHandler("OnBuildHiddenDataCache", function(categories)
local q=_.CreateQuest;
categories.NeverImplemented={q(555)}
end);
'''


def found():
    return att.collect([tree for _, tree in att.read_category(SAMPLE)])


def flat(ui_map, x1, y1, x2, y2):
    """1000 yards across every map"""
    return ((x2 - x1) ** 2 + (y2 - y1) ** 2) ** 0.5 * 1000


class ReadingLua(unittest.TestCase):
    def test_reads_records_shared_values_and_wrapped_ones(self):
        data = found()
        self.assertEqual({7, 33, 34, 97, 98, 99}, set(data["quests"]))
        self.assertEqual({2488, 117}, set(data["items"]))
        self.assertEqual({197, 198, 299}, set(data["npcs"]))  # givers and droppers named too
        npc = data["npcs"][197]
        self.assertEqual([(0.482, 0.42), (0.5, 0.4)],
                         [(round(x, 4), round(y, 4)) for x, y in npc["coords"][1429]])  # a[2] read
        self.assertEqual(2, npc["side"])
        self.assertEqual({1429}, npc["zones"])

    def test_keeps_quest_fields(self):
        quest = found()["quests"][33]
        self.assertEqual(({197}, {7}, 2, 2, True), (quest["qgs"], quest["before"], quest["lvl"], quest["side"],
                                                     quest["forever"]))
        self.assertFalse(found()["quests"][7]["forever"])

    def test_marks_what_isnt_in_the_game_now(self):
        quests = found()["quests"]
        self.assertTrue(quests[99]["unavailable"])  # never implemented (u 1)
        self.assertTrue(quests[98]["unavailable"])  # removed by a patch
        self.assertTrue(quests[97]["unavailable"])  # added by a later one
        self.assertFalse(quests[7]["unavailable"])

    def test_skips_hidden_categories(self):
        self.assertEqual([], att.read_category(HIDDEN))

    def test_reads_strings_with_escapes(self):
        tree = att.Parser(att.tokens('{a="x \\"y\\"", [5]=-2.5, \'z\'}')).expression()
        self.assertEqual(('x "y"', -2.5, ["z"]), (tree.get("a"), tree.get(5), tree.list))


class Comparing(unittest.TestCase):
    def setUp(self):
        self.att = found()
        self.ours = {
            "quests": {
                7: {"level": 1, "givers": {197}, "next": 33},
                34: {"level": 5, "givers": {200}, "next": None},
                500: {"level": 10, "givers": set(), "next": None},
            },
            "npc_spots": {197: [(1429, 0.483, 0.42)], 300: [(1429, 0.1, 0.1)]},
            "npcs": {197, 300},
            "items": {117, 9999},
        }

    def test_totals_count_only_what_is_in_the_game(self):
        totals = att.totals(self.att, self.ours)
        self.assertEqual((3, 3, 2, 1, 1), totals["quests"])  # ATT: 7, 33, 34
        self.assertEqual((2, 3, 1, 2, 1), totals["npcs"])
        self.assertEqual((2, 2, 1, 1, 1), totals["items"])

    def test_gaps_by_zone_and_side(self):
        self.assertEqual([(("zone", 1429), [33])], att.gaps_by_zone(self.att, self.ours, "quests"))
        self.assertEqual([], att.gaps_by_zone(self.att, self.ours, "quests", side=att.HORDE))  # 33 is Alliance
        self.assertEqual([33], att.forever_gaps(self.att, self.ours))

    def test_positions_givers_chains_and_levels(self):
        spots = att.positions(self.att, self.ours, flat)
        self.assertEqual(197, spots[0][0])
        self.assertAlmostEqual(1.0, spots[0][1])  # 0.001 of the map
        givers = att.givers(self.att, self.ours)
        self.assertEqual(([7], [34]), ([g[0] for g in givers["same"]], [g[0] for g in givers["different"]]))
        self.assertEqual([(7, 33, [7])], att.chains(self.att, self.ours)["agree"])
        self.assertEqual([(7, 1, 1)], att.levels(self.att, self.ours))

    def test_report_prints_every_part(self):
        lines = []
        att.report(self.att, self.ours, flat, {1429: "Elwynn Forest"}, out=lines.append)
        text = "\n".join(lines)
        for part in ("TOTALS", "WHAT WE LACK: quests", "Elwynn Forest", "FOREVER-ONLY QUESTS", "NPC positions",
                     "Quest givers", "Quests before", "Quest level"):
            self.assertIn(part, text)


DUNGEONS = '''local appName, _ = ...
_.AddEventHandler("OnBuildDataCache", function(categories)
local h,i,inst,m,q=_.CreateCustomHeader,_.CreateItem,_.CreateInstance,_.CreateMap,_.CreateQuest;
categories.Instances=h(-1,{g={
  inst(227,{zoneTextAreaID=719,g={i(100)}}),
  inst(230,{lore="Dire Maul is a three-wing instance found in Feralas.",g={i(101)}}),
  inst(228,{lore="Once the capital city, Blackrock Depths now burns.",g={i(102),m(242,{g={i(103)}})}}),
  inst(9999,{g={i(104)}}),
  i(105),
}})
end);
'''


class Places(unittest.TestCase):
    def setUp(self):
        self.att = att.collect(att.read_category(DUNGEONS) + [("WorldDrops", att.read_category(SAMPLE)[0][1])])
        self.ours = {"quests": {}, "npc_spots": {}, "npcs": set(), "items": set()}

    def test_what_has_no_map_goes_under_its_dungeon_else_its_category(self):
        items = self.att["items"]
        self.assertEqual(("instance", 227), att.place_of(items[100]))
        self.assertEqual(("zone", 242), att.place_of(items[103]))  # a map inside the dungeon wins
        self.assertEqual(("category", "Instances"), att.place_of(items[105]))
        self.assertEqual(("zone", 1429), att.place_of(items[117]))
        self.assertEqual(("none", 0), att.place_of({"zones": set(), "instances": set(), "categories": set()}))

    def test_names_dungeons_by_area_lore_or_the_clients_names(self):
        def name(inst):
            return att.place_name(("instance", inst), {}, {719: "Blackfathom Deeps"}, self.att["instances"],
                                  ["Blackrock Depths", "Dire Maul"])
        self.assertEqual("Blackfathom Deeps (dungeon)", name(227))
        self.assertEqual("Dire Maul (dungeon)", name(230))  # the lore starts with it
        self.assertEqual("Blackrock Depths (dungeon)", name(228))  # the lore says it
        self.assertEqual("dungeon 9999 (ATT)", name(9999))
        self.assertEqual("World drops (no map)", att.place_name(("category", "WorldDrops"), {}))
        self.assertEqual("no zone", att.place_name(("none", 0), {}))

    def test_gaps_are_grouped_by_place(self):
        gaps = dict(att.gaps_by_zone(self.att, self.ours, "items"))
        self.assertEqual([100], gaps[("instance", 227)])
        self.assertEqual([105], gaps[("category", "Instances")])


class Running(unittest.TestCase):
    def test_fails_clearly_without_the_database(self):
        with tempfile.TemporaryDirectory() as empty, self.assertRaises(SystemExit) as stop:
            att.read_att(empty)
        self.assertIn("not at", str(stop.exception))

    def test_reads_a_folder_and_writes_nothing(self):
        with tempfile.TemporaryDirectory() as root:
            folder = os.path.join(root, att.CAMELOT)
            os.makedirs(folder)
            with open(os.path.join(folder, "Zones.lua"), "w", encoding="utf-8") as out:
                out.write(SAMPLE)
            with open(os.path.join(folder, "NeverImplemented.lua"), "w", encoding="utf-8") as out:
                out.write(HIDDEN)
            with mock.patch("builtins.open", wraps=open) as opened:
                data = att.read_att(root)
            self.assertNotIn(555, data["quests"])
            self.assertTrue(all(call.args[1:2] in ((), ("r",)) and call.kwargs.get("mode", "r") == "r"
                                for call in opened.call_args_list))


if __name__ == "__main__":
    unittest.main()
