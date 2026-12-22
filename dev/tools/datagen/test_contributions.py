"""Tests for contributions.py and consensus.py (#177): players' texts read as
data, and only what enough of them agree on brought in"""

import base64
import csv
import os
import tempfile
import unittest
import zlib

import consensus
import contributions
import harvest


def flat(ui_map, x1, y1, x2, y2):
    """1000 yards across every map but 9999, whose size isn't known"""
    if ui_map == 9999:
        return None
    return ((x2 - x1) ** 2 + (y2 - y1) ** 2) ** 0.5 * 1000


def text(contributor, *lines):
    return "\n".join(["contribution\t1\t%s\tesES\t2.6\t1.60.1.71139" % contributor] + list(lines))


def plain(inner):
    return "-----BEGIN MAPSCOUT 1 PLAIN-----\n%s\n-----END MAPSCOUT-----\n" % inner


def deflate(inner):
    packer = zlib.compressobj(9, zlib.DEFLATED, -15)
    packed = packer.compress(inner.encode("utf-8")) + packer.flush()
    body = base64.b64encode(packed).decode("ascii")
    body = "\n".join(body[i:i + 76] for i in range(0, len(body), 76))
    return "-----BEGIN MAPSCOUT 1 DEFLATE-----\n%s\n-----END MAPSCOUT-----\n" % body


def npc(npc_id, x, y, ui_map=1453, name="Banquero", services="bank"):
    return "npc\t%d\tesES\t%s\t\t\t%s\t\t%d\t%s\t%s\t" % (npc_id, name, services, ui_map, x, y)


class Reading(unittest.TestCase):
    def test_reads_plain_and_compressed_texts_and_lists_what_it_cant(self):
        inner = text("a1", npc(2455, 0.5, 0.5))
        found, problems = contributions.blocks(plain(inner) + deflate(inner) + "-----BEGIN MAPSCOUT 1 PLAIN-----\nnpc")
        self.assertEqual([inner, inner], found)
        self.assertEqual(["1 text(s) cut: no end mark"], problems)
        found, problems = contributions.blocks("-----BEGIN MAPSCOUT 1 DEFLATE-----\n!!!\n-----END MAPSCOUT-----")
        self.assertEqual([], found)
        self.assertEqual(1, len(problems))

    def test_takes_the_places_with_their_contributor_and_skips_the_rest(self):
        inner = text("a1", npc(2455, 0.5012, 0.4988), "object\tmeetingstone\t\t1426\t0.3\t0.4",
                     "objectactivities\t799 800", "quest\t12\tesES\tLas Milicias", "newkind\t1\t2",
                     "direction\tesES\tEl banco\tBanco de Ventormenta\t0\t\t68\t1453\t0.6\t0.7")
        found, problems = contributions.reports([inner, "contribution\t2\tb2", "nothing"])
        self.assertEqual(["format 2 unknown", "no contribution header"], problems)
        banker = found["npcs"][0]
        self.assertEqual(("2455", "Banquero", "bank", 1453, 0.5012, "a1"),
                         (banker["npc"], banker["name"], banker["services"], banker["uiMap"], banker["x"],
                          banker["contributor"]))
        self.assertEqual("799 800", found["objects"][0]["activities"])
        self.assertEqual("El banco", found["directions"][0]["asked"])
        self.assertEqual([], found["entrances"])


class Consensus(unittest.TestCase):
    def reports(self, *points, name="npcs"):
        rows = []
        for contributor, x, y in points:
            rows.append({"npc": "2455", "name": "Banquero", "services": "bank", "uiMap": 1453, "x": x, "y": y,
                         "contributor": contributor})
        return rows

    def test_two_players_close_together_agree_on_the_median(self):
        rows = self.reports(("a", 0.500, 0.500), ("b", 0.504, 0.502), ("c", 0.502, 0.506))
        agreed, review = consensus.agree("npcs", rows, [], flat)
        self.assertEqual([], review)
        self.assertEqual(1, len(agreed))
        self.assertEqual(("2455", 0.502, 0.502, "Banquero"), (agreed[0]["npc"], agreed[0]["x"], agreed[0]["y"],
                                                              agreed[0]["name"]))

    def test_one_player_alone_is_left_for_review_however_many_times(self):
        rows = self.reports(("a", 0.5, 0.5), ("a", 0.501, 0.5), ("a", 0.5, 0.501))
        agreed, review = consensus.agree("npcs", rows, [], flat)
        self.assertEqual([], agreed)
        self.assertEqual([("npcs", "2455:1453", 1, 3, "only 1 of 2 players")],
                         [(r["kind"], r["key"], r["contributors"], r["reports"], r["why"]) for r in review])

    def test_each_player_weighs_as_one(self):
        rows = self.reports(("a", 0.500, 0.5), ("a", 0.500, 0.5), ("a", 0.500, 0.5), ("b", 0.506, 0.5))
        agreed, _ = consensus.agree("npcs", rows, [], flat)
        self.assertEqual(0.503, agreed[0]["x"])  # not pulled to a's point

    def test_far_apart_is_not_the_same_place_and_every_agreed_place_is_kept(self):
        rows = self.reports(("a", 0.2, 0.2), ("b", 0.201, 0.2), ("a", 0.8, 0.8), ("b", 0.8, 0.801), ("c", 0.8, 0.8),
                            ("d", 0.5, 0.5))
        agreed, review = consensus.agree("npcs", rows, [], flat)
        self.assertEqual(1, len(agreed))  # one row per NPC...
        self.assertEqual((0.8, 0.8), (agreed[0]["x"], agreed[0]["y"]))  # ...on the place most agree on
        self.assertEqual("1453:0.8:0.8 1453:0.2005:0.2", agreed[0]["seen"])  # ...with every place
        self.assertEqual(1, len(review))  # d alone

    def test_a_chain_of_close_reports_is_one_group(self):
        rows = self.reports(("a", 0.500, 0.5), ("b", 0.508, 0.5), ("c", 0.516, 0.5))  # a and c 16 yards apart
        agreed, _ = consensus.agree("npcs", rows, [], flat)
        self.assertEqual(0.508, agreed[0]["x"])

    def test_our_harvest_wins(self):
        rows = self.reports(("a", 0.5, 0.5), ("b", 0.5, 0.501))
        ours = [{"npc": "2455", "uiMap": "1453", "x": "0.4", "y": "0.4", "seen": "1453:0.503:0.5"}]
        self.assertEqual(([], []), consensus.agree("npcs", rows, ours, flat))  # near a place it was seen
        ours = [{"npc": "2455", "uiMap": "1453", "x": "0.1", "y": "0.1", "seen": ""}]
        self.assertEqual(1, len(consensus.agree("npcs", rows, ours, flat)[0]))  # elsewhere: another spawn
        entrance = [{"instance": "36", "uiMap": "1436", "x": "0.1", "y": "0.1", "contributor": c} for c in "ab"]
        self.assertEqual(([], []), consensus.agree("entrances", entrance, [{"instance": "36", "uiMap": "1436",
                                                                            "x": "0.9", "y": "0.9"}], flat))

    def test_a_map_of_unknown_size_is_left_for_review(self):
        rows = [dict(r, uiMap=9999) for r in self.reports(("a", 0.5, 0.5), ("b", 0.5, 0.5))]
        agreed, review = consensus.agree("npcs", rows, [], flat)
        self.assertEqual([], agreed)
        self.assertEqual(["map size unknown"] * 2, [r["why"] for r in review])

    def test_guards_agree_by_map_words_and_place(self):
        def guard(c, name):
            return {"locale": "esES", "asked": "El banco", "name": name, "uiMap": 1453, "x": 0.6, "y": 0.7,
                    "contributor": c}
        agreed, review = consensus.agree("directions", [guard("a", "Banco"), guard("b", "Banco"),
                                                        guard("c", "Otro")], [], flat)
        self.assertEqual([("Banco", "contrib:1453:esES:El banco:Banco:0.6000:0.7000", 0)],
                         [(r["name"], r["key"], r["at"]) for r in agreed])
        self.assertEqual(1, len(review))


class Building(unittest.TestCase):
    def test_writes_what_players_agree_on_and_the_harvest_reads_it_after_its_own(self):
        with tempfile.TemporaryDirectory() as root:
            folder, ours = os.path.join(root, "contributions"), os.path.join(root, "harvest")
            os.makedirs(folder)
            with open(os.path.join(folder, "week1.txt"), "w", encoding="utf-8") as out:
                out.write(plain(text("a", npc(2455, 0.5, 0.5), npc(1, 0.1, 0.1))))
                out.write(deflate(text("b", npc(2455, 0.502, 0.5))))
            harvest.merge(ours, {name: {} for name in harvest.FILES})
            agreed, review, problems = contributions.build(folder, ours, flat)
            self.assertEqual(([], 1, 1), (problems, len(agreed["npcs"]), len(review)))
            with open(os.path.join(folder, "review.csv"), encoding="utf-8") as source:
                self.assertEqual("1:1453", list(csv.DictReader(source))[0]["key"])
            try:
                harvest.EXTRA[:] = [os.path.join(folder, contributions.AGREED)]
                self.assertEqual(["2455"], list(harvest.read(ours, "npcs")))
                self.assertEqual({}, harvest.read(ours, "npcs", extra=False))
                harvest.merge(ours, {name: {} for name in harvest.FILES})  # never into ours
                self.assertEqual({}, harvest.read(ours, "npcs", extra=False))
            finally:
                harvest.EXTRA[:] = []
            os.remove(os.path.join(folder, "week1.txt"))
            contributions.build(folder, ours, flat)  # made again: nothing left
            self.assertFalse(os.path.exists(os.path.join(folder, "agreed", "npcs.csv")))
            self.assertFalse(os.path.exists(os.path.join(folder, "review.csv")))

    def test_an_agreed_entrance_says_where_it_comes_from(self):
        with tempfile.TemporaryDirectory() as root:
            ours, extra = os.path.join(root, "harvest"), os.path.join(root, "agreed")
            harvest.merge(ours, {name: {} for name in harvest.FILES})
            contributions.write(root, {"entrances": [{"key": "contrib:36:1436:0.5:0.5", "instance": "36",
                                                      "uiMap": 1436, "x": 0.5, "y": 0.5, "at": 0}]}, [])
            try:
                harvest.EXTRA[:] = [extra]
                self.assertEqual([(36, 1436, 0.5, 0.5, "players' contributions (agreed)", "")], harvest.entrances(ours))
            finally:
                harvest.EXTRA[:] = []


if __name__ == "__main__":
    unittest.main()
