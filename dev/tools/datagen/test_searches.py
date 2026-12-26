"""Tests for words.py and searches.py (#679): the known words the pack ships
and the searches that found nothing"""

import os
import shutil
import tempfile
import unittest

import searches
import words


class Words(unittest.TestCase):
    def test_normalizes_as_the_addon(self):
        # the same cases as spec/core/recorder_searches_spec.lua
        self.assertEqual(b"gromgol", words.normalize("Grom'gol"))
        self.assertEqual(b"pano de lino", words.normalize("Paño de lino"))
        self.assertEqual(b"hola que", words.normalize("«Hola» ¿qué?"))
        self.assertEqual(b"oeuvre x", words.normalize("Œuvre–x"))
        self.assertEqual(b"tioverde", words.normalize("Tío|cff00ff00Verde|r"))
        self.assertEqual([b"senor", b"de", b"la", b"guerra"], words.split("  Señor de la-Guerra  "))

    def test_hashes_as_the_addon(self):
        # the same values as spec/core/recorder_searches_spec.lua
        self.assertEqual({"lino": "0e9474ce", "pano": "0f1b92f2", "gromgol": "5ff7ead3", "zzzz": "10792d10"},
                         {w: words.hash_word(w) for w in ("lino", "pano", "gromgol", "zzzz")})

    def test_collects_the_words_of_the_tables_and_the_harvest_names(self):
        folder = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, folder)
        with open(os.path.join(folder, "npcs.csv"), "w", encoding="utf-8") as out:
            out.write("npc,locale,name,title\n1,esES,Aldren Córdono,Sastre\n")

        class Tables:
            def rows(self, name, locale):
                if name == "ItemSparse":
                    return [{"Display_lang": "Paño de lino" if locale != "enUS" else "Linen Cloth"}]
                return []

        found = words.collect(Tables(), ["enUS", "esES"], folder)
        self.assertEqual({b"pano", b"de", b"lino", b"linen", b"cloth", b"aldren", b"cordono", b"sastre"}, found)

    def test_writes_the_sorted_hashes_in_lines(self):
        folder = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, folder)
        path = os.path.join(folder, "Words.lua")
        found = {("w%d" % i).encode() for i in range(40)}
        count, hashed, size = words.write_pack(path, "1.0", "2026-12-26", found)
        self.assertEqual((40, 40), (count, hashed))
        with open(path, encoding="utf-8") as source:
            text = source.read()
        self.assertIn("pack.categories.words = function()", text)
        self.assertIn("count = 40,", text)
        joined = "".join(line.strip().strip('",') for line in text.splitlines() if line.startswith('\t\t\t"'))
        self.assertEqual("".join(sorted(words.hash_word(w) for w in found)), joined)
        self.assertEqual(size, len(text.encode("utf-8")))


class Searches(unittest.TestCase):
    def test_reads_each_search_and_leaves_out_bad_ones(self):
        rows = searches.from_saved({
            "nothing:esES:1429:pano rojo": {"words": "pano  rojo", "locale": "esES", "map": 1429, "at": 7},
            "nothing:esES::lino": {"words": "lino", "locale": "esES"},
            "nothing:x": {"words": "", "locale": "esES"},
            "nothing:y": {"words": "lino"},
            "nothing:z": "nonsense",
        })
        self.assertEqual({
            "nothing:esES:1429:pano rojo": {"key": "nothing:esES:1429:pano rojo", "words": "pano rojo",
                                            "locale": "esES", "uiMap": 1429},
            "nothing:esES::lino": {"key": "nothing:esES::lino", "words": "lino", "locale": "esES", "uiMap": ""},
        }, rows)

    def test_importing_twice_adds_nothing(self):
        folder = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, folder)
        saved = {"nothing:esES:1429:lino": {"words": "lino", "locale": "esES", "map": 1429}}
        self.assertEqual((1, 0), searches.import_saved(folder, saved))
        self.assertEqual((0, 0), searches.import_saved(folder, saved))
        self.assertEqual(["lino"], [r["words"] for r in searches.read(folder).values()])

    def test_the_words_searched_most(self):
        rows = [{"words": "pano rojo"}, {"words": "pano azul"}, {"words": "lino lino"}]
        self.assertEqual([("pano", 2, "pano rojo"), ("azul", 1, "pano azul")],
                         searches.most_searched(rows, limit=2))


if __name__ == "__main__":
    unittest.main()
