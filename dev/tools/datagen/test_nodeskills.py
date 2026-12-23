"""Tests for the skill each vein and herb needs (#669; no game, no network)."""

import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import nodeskills  # noqa: E402
import opened  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
HEADER = "# a comment\nnode,profession,skill,sources\n"


def lock(skill, lock_type):
    row = {"ID": "1"}
    for i in range(8):
        row.update({"Type_%d" % i: "0", "_Index_%d" % i: "0", "Skill_%d" % i: "0"})
    row.update({"Type_1": "2", "_Index_1": lock_type, "Skill_1": str(skill)})
    return row


class NodeSkills(unittest.TestCase):
    def write(self, body):
        path = os.path.join(tempfile.mkdtemp(), "node_skills.csv")
        with open(path, "w", encoding="utf-8") as out:
            out.write(HEADER + body)
        return path

    def test_reads_each_node_by_its_kind(self):
        path = self.write('Tin Vein,mining,65,a ; b\n"Arthas\' Tears",herbalism,220,a ; b ; c\n')
        self.assertEqual({("ore", "Tin Vein"): 65, ("herb", "Arthas' Tears"): 220}, nodeskills.read(path))

    def test_a_row_needs_two_sources(self):
        with self.assertRaises(ValueError):
            nodeskills.read(self.write("Tin Vein,mining,65,https://example.org\n"))

    def test_a_row_needs_a_known_profession_once(self):
        with self.assertRaises(ValueError):
            nodeskills.read(self.write("Tin Vein,skinning,65,a ; b\n"))
        with self.assertRaises(ValueError):
            nodeskills.read(self.write("Tin Vein,mining,65,a ; b\nTin Vein,mining,70,a ; b\n"))

    def test_a_skill_must_be_a_lock_of_the_client(self):
        locks = nodeskills.lock_skills([lock(65, "3"), lock(50, "2"), lock(80, "1")])
        self.assertEqual({"ore": {65}, "herb": {50}}, locks)
        skills = {("ore", "Tin Vein"): 65, ("herb", "Mageroyal"): 50, ("herb", "Bruiseweed"): 100}
        self.assertEqual([("herb", "Bruiseweed")], nodeskills.without_lock(skills, locks))

    def test_the_pack_carries_them_and_tells_the_nodes_without_one(self):
        gathering = {"names": {1618: {"enUS": "Peacebloom"}, 2: {"esES": "Hierba"}, 3: {"enUS": "Copper Vein"}},
                     "maps": {1420: {"herb": {1618: [1, 2], 2: [3, 4]}, "ore": {3: [5, 6]}}}}
        missing = nodeskills.add_to_pack(gathering, {("herb", "Peacebloom"): 1})
        self.assertEqual({"herb": {"Peacebloom": 1}}, gathering["skills"])
        self.assertEqual([(2, None), (3, "Copper Vein")], missing)

    def test_written_in_the_gathering_pack(self):
        data = {"names": {}, "maps": {}, "skills": {"ore": {"Tin Vein": 65}, "herb": {"Arthas' Tears": 220}}}
        path = os.path.join(tempfile.mkdtemp(), "Gathering.lua")
        opened.write_pack(path, "1.60.1", "2026-12-23", data)
        with open(path, encoding="utf-8") as source:
            text = source.read()
        self.assertIn('\t\t\therb = {\n\t\t\t\t["Arthas\' Tears"] = 220,\n\t\t\t},', text)
        self.assertIn('\t\t\tore = {\n\t\t\t\t["Tin Vein"] = 65,\n\t\t\t},', text)

    def test_the_manual_file_is_valid(self):
        skills = nodeskills.read(os.path.join(HERE, "manual", "node_skills.csv"))
        self.assertEqual(19, sum(1 for kind, _ in skills if kind == "ore"))
        self.assertEqual(28, sum(1 for kind, _ in skills if kind == "herb"))
        self.assertEqual(1, skills[("herb", "Peacebloom")])


if __name__ == "__main__":
    unittest.main()
