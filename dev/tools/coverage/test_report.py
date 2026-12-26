"""Tests for report.py (#673): reading the game's coverage counts and judging each connector"""

import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import report  # noqa: E402

SAVED = '''MapScoutDB = {
["contribution"] = {
["note"] = "a } and a { in a string",
},
["coverage"] = {
["at"] = 1798077934,
["skipped"] = {
"att", -- [1]
},
["connectors"] = {
["gathermate2"] = {
["herb"] = {
["total"] = 100,
["only"] = {
[1412] = 60,
[1413] = 30,
},
["covered"] = 10,
},
},
["questiedb"] = {
["quests"] = {
["total"] = 200,
["only"] = {
[0] = 5,
},
["covered"] = 195,
},
["spirithealers"] = {
["total"] = 20,
["only"] = {
[1412] = 2,
},
["covered"] = 18,
},
},
},
["near"] = 10,
["used"] = {
["counts"] = {
["questiedb"] = {
["creatures"] = 3,
},
["pack"] = {
["items"] = 1,
},
},
["last"] = {
"questiedb creatures", -- [1]
"pack items", -- [2]
"questiedb creatures", -- [3]
"game places", -- [4]
},
},
},
}
MapScoutCharDB = nil
'''


class ReadTest(unittest.TestCase):
    def test_reads_the_coverage_counts_from_the_saved_variables(self):
        coverage = report.read_coverage(SAVED)
        self.assertEqual(["att"], coverage["skipped"])
        self.assertEqual({"total": 100, "covered": 10, "only": {1412: 60, 1413: 30}},
                         coverage["connectors"]["gathermate2"]["herb"])
        self.assertEqual({0: 5}, coverage["connectors"]["questiedb"]["quests"]["only"])

    def test_no_counts_yet(self):
        self.assertIsNone(report.read_coverage('MapScoutDB = {\n["options"] = {\n},\n}\n'))
        self.assertIsNone(report.read_coverage('MapScoutDB = {\n["coverage"] = {\n["connectors"] = {\n},\n},\n}\n'))

    def test_fails_with_a_clear_message_when_there_are_no_counts(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "MapScout.lua")
            with open(path, "w", encoding="utf-8") as saved:
                saved.write("MapScoutDB = {\n}\n")
            with self.assertRaises(SystemExit) as stop:
                report.main(["--saved", path, "--no-att"])
            self.assertIn("/ms debug coverage", str(stop.exception.code))
            with self.assertRaises(SystemExit) as stop:
                report.main(["--saved", os.path.join(folder, "missing.lua"), "--no-att"])
            self.assertIn("No coverage counts yet", str(stop.exception.code))


class JudgeTest(unittest.TestCase):
    def test_how_many_more_to_reach_the_threshold(self):
        self.assertEqual(85, report.still_needed({"total": 100, "covered": 10}))
        self.assertEqual(0, report.still_needed({"total": 200, "covered": 195}))
        self.assertEqual(19, report.still_needed({"total": 20, "covered": 0}))
        self.assertEqual(1, report.still_needed({"total": 20, "covered": 18}))
        self.assertEqual(0, report.still_needed({"total": 0, "covered": 0}))

    def test_a_connector_can_go_when_every_kind_reaches_the_threshold(self):
        kinds = report.read_coverage(SAVED)["connectors"]["questiedb"]
        self.assertEqual(("not yet", [("spirithealers", 0.9, 1)]), report.verdict(kinds))
        self.assertEqual(("can go", []), report.verdict(kinds, threshold=0.9))

    def test_the_maps_where_we_lack_most(self):
        kinds = {"ore": {"only": {1412: 5, 1413: 50}}, "herb": {"only": {1412: 60, 0: 7}}}
        maps, nowhere = report.top_maps(kinds)
        self.assertEqual([(1412, 65, {"ore": 5, "herb": 60}), (1413, 50, {"ore": 50})], maps)
        self.assertEqual(7, nowhere)
        self.assertEqual(1, len(report.top_maps(kinds, limit=1)[0]))


class DatabaseTest(unittest.TestCase):
    def test_reads_att_py_comparison_as_counts(self):
        import test_att
        ours = {"quests": {7: {}, 34: {}}, "npc_spots": {}, "npcs": {197}, "items": {117}}
        counts = report.att_counts(test_att.found(), ours)
        self.assertEqual({"total": 3, "covered": 2, "only": {1429: 1}}, counts["database quests"])
        self.assertEqual(3, counts["database npcs"]["total"])


class ReportTest(unittest.TestCase):
    def test_prints_shares_maps_and_verdicts(self):
        lines = []
        report.report(report.read_coverage(SAVED), {1412: "Elwynn Forest"}, out=lines.append)
        text = "\n".join(lines)
        self.assertIn("QUESTIEDB", text)
        self.assertLess(text.index("QUESTIEDB"), text.index("GATHERMATE2"))
        self.assertIn("herb                     10      100    10%         85", text)
        self.assertIn("60  Elwynn Forest", text)
        self.assertIn("map 1413", text)
        self.assertIn("5  with no map", text)
        self.assertIn("Verdict: not yet. spirithealers at 90%, 1 more", text)
        self.assertIn("Not loaded when counted: AllTheThings", text)

    def test_says_how_many_of_the_results_used_came_only_from_each_connector(self):
        lines = []
        report.report(report.read_coverage(SAVED), {}, out=lines.append)
        text = "\n".join(lines)
        self.assertIn("Your results: of your last 4 used, 50% came only from QuestieDB", text)
        self.assertIn("Your results: of your last 4 used, 0% came only from GatherMate2", text)
        self.assertIn("QuestieDB           3  creatures 3", text)
        self.assertEqual((0, {}), report.used_last({"last": {}}))
        self.assertIsNone(report.used_line("questiedb", None))

    def test_adds_the_database_counts_to_the_connector(self):
        lines = []
        extra = {"att": {"database quests": {"total": 10, "covered": 10, "only": {}}}}
        report.report(report.read_coverage(SAVED), {}, out=lines.append, extra=extra)
        text = "\n".join(lines)
        self.assertIn("ALLTHETHINGS", text)
        self.assertIn("Verdict: can go", text)


class SearchedTest(unittest.TestCase):
    def test_lists_the_words_searched_most_with_nothing_found(self):
        lines = []
        report.searched([{"words": "pano rojo"}, {"words": "pano azul"}], out=lines.append, limit=1)
        self.assertEqual("SEARCHED WITH NOTHING FOUND: the words in most searches (2 searches in all)", lines[0])
        self.assertIn("pano", lines[1])
        self.assertIn('e.g. "pano rojo"', lines[1])

    def test_says_nothing_without_searches(self):
        lines = []
        report.searched([], out=lines.append)
        self.assertEqual([], lines)


if __name__ == "__main__":
    unittest.main()
