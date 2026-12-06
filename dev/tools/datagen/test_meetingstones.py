"""Tests for the meeting stones generator (no game, no network)."""

import csv
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import harvest  # noqa: E402
import meetingstones  # noqa: E402

ROWS = [
    # Westfall, The Deadmines' stone: clicked twice from two sides
    {"key": "meetingstone:1436:421:719", "service": "meetingstone", "uiMap": "1436", "x": "0.4215", "y": "0.7193",
     "at": "1", "activities": "1981"},
    {"key": "meetingstone:1436:423:721", "service": "meetingstone", "uiMap": "1436", "x": "0.4235", "y": "0.7213",
     "at": "2", "activities": "1982 1981"},
    # Wetlands, another stone; no activities told
    {"key": "meetingstone:1437:380:470", "service": "meetingstone", "uiMap": "1437", "x": "0.38", "y": "0.47",
     "at": "3", "activities": ""},
    # A mailbox in the same file: not a stone
    {"key": "mailbox:1436:500:500", "service": "mailbox", "uiMap": "1436", "x": "0.5", "y": "0.5", "at": "4"},
]


class MeetingStonesTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        columns = harvest.FILES["objects"]
        with open(os.path.join(self.dir.name, "objects.csv"), "w", newline="", encoding="utf-8") as out:
            writer = csv.DictWriter(out, fieldnames=columns)
            writer.writeheader()
            for row in ROWS:
                writer.writerow({c: row.get(c, "") for c in columns})

    def tearDown(self):
        self.dir.cleanup()

    def test_joins_the_clicks_of_one_stone(self):
        self.assertEqual(meetingstones.points(self.dir.name), [
            (1436, 0.4225, 0.7203, (1981, 1982), 2),  # the average, every activity once
            (1437, 0.38, 0.47, (), 1),
        ])

    def test_writes_the_pack(self):
        path = os.path.join(self.dir.name, "MeetingStones.lua")
        count = meetingstones.write(path, "1.60.1.71139", "2026-12-06", meetingstones.points(self.dir.name))
        self.assertEqual(count, 2)
        with open(path, encoding="utf-8") as source:
            text = source.read()
        self.assertIn("pack.categories.meetingstones = function()", text)
        self.assertIn('[1436] = {\n\t\t\t\t{ "meetingstone", 4225, 7203, { 1981, 1982 } },\n\t\t\t},', text)
        self.assertIn('{ "meetingstone", 3800, 4700, {} },', text)

    def test_names_the_activities_in_every_language(self):
        found = meetingstones.points(self.dir.name)
        names = meetingstones.activity_names({
            "enUS": [{"ID": "1981", "FullName_lang": "Deadmines"}, {"ID": "5", "FullName_lang": "Other"}],
            "esES": [{"ID": "1981", "FullName_lang": "Minas de la Muerte"}, {"ID": "1982", "FullName_lang": ""}],
        }, found)
        self.assertEqual(names, {1981: {"enUS": "Deadmines", "esES": "Minas de la Muerte"}})
        path = os.path.join(self.dir.name, "MeetingStones.lua")
        meetingstones.write(path, "1.60.1.71139", "2026-12-06", found, names)
        with open(path, encoding="utf-8") as source:
            text = source.read()
        self.assertIn('[1981] = { enUS = "Deadmines", esES = "Minas de la Muerte" },', text)

    def test_imports_them_from_the_saved_variables(self):
        text = """MapScoutDB = { ["harvest"] = { ["objects"] = {
            ["meetingstone:1436:421:719"] = { ["service"] = "meetingstone", ["map"] = 1436, ["x"] = 0.4215,
                ["y"] = 0.7193, ["at"] = 9, ["activities"] = { 1981, 1982 } },
            ["mailbox:1455:330:668"] = { ["service"] = "mailbox", ["map"] = 1455, ["x"] = 0.33, ["y"] = 0.668,
                ["at"] = 10 },
        } } }"""
        rows = harvest.rows_from_saved(text)["objects"]
        self.assertEqual(rows["meetingstone:1436:421:719"]["activities"], "1981 1982")
        self.assertEqual(rows["mailbox:1455:330:668"]["activities"], "")


if __name__ == "__main__":
    unittest.main()
