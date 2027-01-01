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


    def test_pack_keeps_what_a_quest_window_shows(self):
        rows = list(quests.from_saved(SAVED).values())
        rows[0]["rewards"], rows[0]["xp"] = [[2589, 2]], 40
        found, names = quests.pack(rows)
        entry = found[333]
        self.assertEqual((2, 17, 40), (entry["level"], entry["money"], entry["xp"]))
        self.assertEqual([[2589, 2]], entry["rewards"])
        self.assertEqual([[279897, 1], [280095, 1]], entry["choices"])
        self.assertEqual([["item", 8], ["item", 4]], entry["objectives"])
        self.assertEqual([["npc", 1427]], entry["givers"])
        texts = entry["texts"]["esES"]
        self.assertEqual("Harlan", texts["title"])
        self.assertEqual("Hola, chico.\n\nVe a ver a Rema.", texts["text"])
        self.assertEqual(["", "Trozo de carne de jabalí"], texts["objectives"])  # "" where the name didn't load
        self.assertNotIn("completion", texts)
        self.assertEqual({1427: {"esES": "Harlan Bagley"}}, names["npc"])

    def test_the_log_heading_and_the_factions_reach_the_pack(self):
        saved = {333: dict(SAVED[333], header="Gnomeregan", factions={"Alliance": True})}
        row = quests.from_saved(saved)[333]
        self.assertEqual(("Gnomeregan", ["Alliance"]), (row["header"], row["factions"]))
        merged = quests.merge(row, dict(row, header="Otra", factions=["Horde"]))
        self.assertEqual(("Gnomeregan", ["Alliance", "Horde"]), (merged["header"], merged["factions"]))
        found, _ = quests.pack([merged])
        self.assertEqual("Gnomeregan", found[333]["texts"]["esES"]["zone"])
        self.assertEqual(["Alliance", "Horde"], found[333]["factions"])

    def test_agreed_rows_only_add_a_missing_heading_and_the_factions_to_ours(self):
        root = tempfile.mkdtemp()
        ours = os.path.join(root, "harvest")
        agreed = os.path.join(root, "agreed")
        quests.write(ours, {333: {"quest": 333, "locale": "esES", "title": "Harlan", "factions": ["Horde"]}})
        quests.write(agreed, {333: {"quest": 333, "locale": "esES", "title": "Otro", "header": "Elwynn",
                                    "factions": ["Alliance"]}})
        import harvest
        harvest.EXTRA[:] = [agreed]
        try:
            row = quests.read(ours)[333]
        finally:
            harvest.EXTRA[:] = []
        self.assertEqual(("Harlan", "Elwynn", ["Alliance", "Horde"]), (row["title"], row["header"], row["factions"]))

    def test_pack_joins_both_sexes_texts(self):
        row = dict(quests.from_saved(SAVED)[333], sexes={"text": 3},
                   other={"text": "Hola, chico.\n\nVe a ver a Rema."})
        row["text"] = "Hola, chica.\n\nVe a ver a Rema."
        found, _ = quests.pack([row])
        self.assertEqual("Hola, $gchico:chica;.\n\nVe a ver a Rema.", found[333]["texts"]["esES"]["text"])
        row["other"] = {"text": "Un texto que no tiene nada que ver con el otro, nada."}
        found, _ = quests.pack([row])
        self.assertEqual("Hola, chica.\n\nVe a ver a Rema.", found[333]["texts"]["esES"]["text"])  # the one seen

    def test_pack_leaves_out_quests_without_a_title(self):
        found, _ = quests.pack([{"quest": 5, "locale": "esES", "level": 3}])
        self.assertEqual({}, found)

    def test_pack_keeps_the_next_quest_of_a_chain(self):
        rows = list(quests.from_saved(SAVED).values())
        rows[0]["next"] = 334  # the quest its giver offered right after (#605)
        found, names = quests.pack(rows)
        self.assertEqual(334, found[333]["next"])
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "Quests.lua")
            quests.write_pack(path, "1.60.1.71139", "2026-11-25", found, names)
            with open(path, encoding="utf-8") as source:
                self.assertIn("\t\t\t\tnext = 334,\n", source.read())
        rows[0]["next"] = None
        self.assertNotIn("next", quests.pack(rows)[0][333])

    def test_write_pack(self):
        found, names = quests.pack(list(quests.from_saved(SAVED).values()))
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "Quests.lua")
            self.assertEqual(1, quests.write_pack(path, "1.60.1.71139", "2026-11-25", found, names))
            with open(path, encoding="utf-8") as source:
                text = source.read()
        self.assertIn("pack.categories.quests = function()", text)
        self.assertIn("[333] = {", text)
        self.assertIn('choices = { { 279897, 1 }, { 280095, 1 } },', text)
        self.assertIn('text = "Hola, chico.\\n\\nVe a ver a Rema.",', text)
        self.assertIn('objectives = { "", "Trozo de carne de jabalí" },', text)
        self.assertIn('[1427] = { esES = "Harlan Bagley" },', text)

    def test_a_giver_stands_in_the_middle_of_where_it_was_talked_to(self):  # #784
        self.assertIsNone(quests.place([]))
        seen = [(1440, 0.6832, 0.7535, "a"), (1440, 0.6829, 0.7523, "b"), (1440, 0.6832, 0.7533, "c"),
                (1439, 0.1, 0.1, "")]  # once on another map: the one seen most wins
        self.assertEqual((1440, 0.6832, 0.7533), quests.place(seen))

    def test_the_givers_places_reach_the_pack(self):  # #784
        row = {"quest": 6544, "locale": "esES", "title": "El asalto de Torek", "level": 24,
               "givers": [{"kind": "npc", "id": 12858, "name": "Torek", "seen": "1440:0.6832:0.7535:A 1440:0.6829:0.7523:B"}],
               "enders": [{"kind": "npc", "id": 12877, "name": "Ertog"}]}
        found, names = quests.pack([row])
        self.assertEqual({12858: (1440, 0.6832, 0.7535)}, names["spots"]["npc"])  # never seen: no place
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "Quests.lua")
            quests.write_pack(path, "1.60.1.71139", "2026-11-25", found, names)
            with open(path, encoding="utf-8") as source:
                text = source.read()
        self.assertIn("npcSpots = {\n\t\t\t[12858] = { 1440, 0.6832, 0.7535 },", text)
        self.assertIn("objectSpots = {\n\t\t},", text)


class ItemChains(unittest.TestCase):
    """A quest started by an item, done out of order (#714): The Broodmother
    (96261) asks to kill Valraxx (264082), who drops the letter (273658) that
    starts A Darker Truth (96294)."""

    def before(self):
        starts = quests.item_starts([{"ID": "273658", "StartQuestID": "96294"}, {"ID": "2589", "StartQuestID": "0"},
                                     {"ID": "5000", "StartQuestID": "7"}], {273658, 2589})
        self.assertEqual({273658: 96294}, starts)  # 5000 never dropped: left out
        drops = quests.creature_drops([{"item": "273658", "source": "npc", "sourceID": "264082"},
                                       {"item": "273658", "source": "object", "sourceID": "1"}])
        self.assertEqual({273658: {264082}}, drops)
        kills = quests.creature_kills([{"npc": "264082", "quests": "96261:1"}, {"npc": "285", "quests": "279:1 99128:1"},
                                       {"npc": "6", "quests": ""}])
        self.assertEqual({264082: {(96261, 1)}, 285: {(279, 1), (99128, 1)}}, kills)
        return quests.item_chains(starts, drops, kills)

    def test_a_next_quest_that_comes_before_is_left_out_and_the_right_one_added(self):
        before = self.before()
        self.assertEqual({96294: {(96261, 1)}}, before)
        rows = [{"quest": 96261, "next": None, "objectives": [["monster", 1, "Madre de linaje Valraxx"]]},
                {"quest": 96294, "next": 96261}]
        said = quests.fix_next(rows, before)
        self.assertIsNone(rows[1]["next"])
        self.assertEqual(96294, rows[0]["next"])
        self.assertEqual(2, len(said))

    def test_a_known_next_quest_is_kept(self):
        rows = [{"quest": 96261, "next": 500}, {"quest": 96294, "next": 600}]
        self.assertEqual([], quests.fix_next(rows, self.before()))
        self.assertEqual([500, 600], [rows[0]["next"], rows[1]["next"]])

    def test_no_next_quest_when_the_creature_starts_several(self):
        rows = [{"quest": 1, "next": None, "objectives": [["monster", 1, "Jefe"]]}]
        quests.fix_next(rows, {10: {(1, 1)}, 11: {(1, 1)}})
        self.assertIsNone(rows[0]["next"])

    def test_no_next_quest_from_an_item_any_of_many_creatures_drops(self):
        # Furlbrow's Deed (184) drops from Defias: killing 8 of them (91724) is no chain
        rows = [{"quest": 91724, "next": None, "objectives": [["monster", 8, "Zahorí bribón Defias"]]}]
        self.assertEqual([], quests.fix_next(rows, {184: {(91724, 1)}}))
        self.assertIsNone(rows[0]["next"])


if __name__ == "__main__":
    unittest.main()
