"""Tests for the quests brought in from the harvest (no game, no network)."""

import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import quests  # noqa: E402

SAVED = {
    333: {
        "title": "Harlan", "locale": "esES", "level": 2, "repeatable": True, "money": 17,
        "text": "Hola, chico.\n\nVe a ver a Rema.", "objective": "Lleva el paño.",
        "choices": {1: {"id": 279897, "count": 1}, 2: {"id": 280095, "count": 1}},
        "objectives": {1: {"type": "item", "amount": 8, "text": " : 0/8"},
                       2: {"type": "item", "amount": 4, "text": "Trozo de carne de jabalí: 0/4"}},
        "givers": {"npc:1427": {"kind": "npc", "id": 1427, "name": "Harlan Bagley",
                                "seen": {1: {1: 1453, 2: 0.5, 3: 0.7, 4: "AA"}}}},
        "sexes": {"text": 2},
    },
}


class Quests(unittest.TestCase):
    def test_gaps_in_the_saved_table_are_skipped(self):
        # quests with small IDs make the reader see a list: missing ones come as None
        self.assertEqual({}, quests.from_saved({1: None, 2: None}))

    def test_objective_text_leaves_out_the_progress(self):
        self.assertEqual("Trozo de carne de jabalí", quests.objective_text("Trozo de carne de jabalí: 3/4"))
        self.assertEqual("Boar Meat", quests.objective_text("3/4 Boar Meat"))
        self.assertEqual("Explora la mina", quests.objective_text("Explora la mina: 50%"))
        self.assertIsNone(quests.objective_text(" : 0/8"))

    def test_from_saved(self):
        row = quests.from_saved(SAVED)[333]
        self.assertEqual("Harlan", row["title"])
        self.assertEqual([[279897, 1], [280095, 1]], row["choices"])
        self.assertEqual([["item", 8, None], ["item", 4, "Trozo de carne de jabalí"]], row["objectives"])
        self.assertEqual([{"kind": "npc", "id": 1427, "name": "Harlan Bagley", "seen": "1453:0.5:0.7:AA"}],
                         row["givers"])
        self.assertEqual({"text": 2}, row["sexes"])

    def test_import_twice_adds_only_what_was_missing(self):
        with tempfile.TemporaryDirectory() as folder:
            self.assertEqual((1, 0), quests.import_saved(folder, SAVED))
            self.assertEqual((0, 0), quests.import_saved(folder, SAVED))
            later = {333: {
                "title": "Otro título", "completion": "Gracias.",
                "objectives": {1: {"type": "item", "amount": 8, "text": "Escama: 0/8"}},
                "givers": {"npc:1427": {"kind": "npc", "id": 1427, "name": "Harlan Bagley",
                                        "seen": {1: {1: 1453, 2: 0.52, 3: 0.7, 4: "AA"}}}},
                "enders": {"npc:1428": {"kind": "npc", "id": 1428, "name": "Rema", "seen": {}}},
                "other": {"text": "Hola, chica.\n\nVe a ver a Rema."}, "sexes": {"text": 3},
            }}
            self.assertEqual((0, 1), quests.import_saved(folder, later))
            row = quests.read(folder)[333]
            self.assertEqual("Harlan", row["title"])
            self.assertEqual("Gracias.", row["completion"])
            self.assertEqual("Hola, chico.\n\nVe a ver a Rema.", row["text"])  # line breaks kept
            self.assertEqual("Escama", row["objectives"][0][2])
            self.assertEqual("1453:0.5:0.7:AA 1453:0.52:0.7:AA", row["givers"][0]["seen"])
            self.assertEqual("Rema", row["enders"][0]["name"])
            self.assertEqual({"text": 2}, row["sexes"])  # the first one stays
            self.assertEqual("Hola, chica.\n\nVe a ver a Rema.", row["other"]["text"])
            self.assertTrue(row["repeatable"])
            self.assertEqual(17, row["money"])

    def test_a_quest_of_the_log_without_giver_nor_place(self):
        # read from the player's log: no giver, ender nor place yet
        from_log = {96394: {"title": "Una de Forever", "locale": "esES", "level": 5, "group": 3,
                            "objectives": {1: {"type": "monster", "amount": 6, "text": "Lobo asesinado: 2/6"}}}}
        with tempfile.TemporaryDirectory() as folder:
            self.assertEqual((1, 0), quests.import_saved(folder, from_log))
            row = quests.read(folder)[96394]
            self.assertEqual(([], []), (row["givers"], row["enders"]))
            self.assertEqual("Lobo asesinado", row["objectives"][0][2])
            later = {96394: {"givers": {"npc:1427": {"kind": "npc", "id": 1427, "name": "Harlan Bagley",
                                                     "seen": {1: {1: 1453, 2: 0.5, 3: 0.7, 4: "AA"}}}}}}
            self.assertEqual((0, 1), quests.import_saved(folder, later))
            row = quests.read(folder)[96394]
            self.assertEqual("Harlan Bagley", row["givers"][0]["name"])
            self.assertEqual(5, row["level"])

    def test_gendered_marks_the_words_that_change(self):
        self.assertEqual("Hola, $gchico:chica;. ¿Listo, $gamigo:amiga;?",
                         quests.gendered("Hola, chico. ¿Listo, amigo?", "Hola, chica. ¿Listo, amiga?"))
        self.assertEqual("Igual.", quests.gendered("Igual.", "Igual."))
        self.assertEqual("Solo uno.", quests.gendered("Solo uno.", None))
        self.assertIsNone(quests.gendered("Un texto distinto del todo.", "Otro que no se parece nada aquí."))


if __name__ == "__main__":
    unittest.main()
