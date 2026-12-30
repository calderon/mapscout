"""Tests for contributions.py and consensus.py (#177): players' texts read as
data, and only what enough of them agree on brought in"""

import base64
import csv
import os
import shutil
import tempfile
import unittest
import zlib

import consensus
import contributions
import creatures
import harvest
import lootcounts
import quests
import roams
import vendors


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

    def dated(self, *reports):
        """rows of (contributor, x, y, day, name), weighed as contributions.reports does"""
        newest = max(r[3] for r in reports)
        return [{"npc": "2455", "name": name, "services": "bank", "uiMap": 1453, "x": x, "y": y, "contributor": c,
                 "day": day, "weight": consensus.weight(day, newest)} for c, x, y, day, name in reports]

    def test_a_report_weighs_half_every_half_life(self):
        self.assertEqual(1.0, consensus.weight("2026-12-28", "2026-12-28"))
        self.assertAlmostEqual(0.5, consensus.weight("2026-09-29", "2026-12-28"))
        self.assertAlmostEqual(0.25, consensus.weight("2026-07-01", "2026-12-28"), places=2)
        self.assertEqual(1.0, consensus.weight("", "2026-12-28"))  # no day: as before
        self.assertEqual(1.0, consensus.weight("2026-12-28", None))

    def test_a_moved_npc_takes_the_new_place_once_enough_new_reports_come_in(self):
        old = [("a", 0.2, 0.2, "2026-01-10", "Banquero"), ("b", 0.2, 0.201, "2026-01-12", "Banquero")]
        one_new = old + [("c", 0.8, 0.8, "2026-12-20", "Banquero")]
        agreed, _ = consensus.agree("npcs", self.dated(*one_new), [], flat)
        self.assertEqual([(0.2, 0.2005)], [(r["x"], r["y"]) for r in agreed])  # one player: the old place stays
        two_new = one_new + [("d", 0.8, 0.801, "2026-12-22", "Banquero")]
        agreed, review = consensus.agree("npcs", self.dated(*two_new), [], flat)
        self.assertEqual([(0.8, 0.8005)], [(r["x"], r["y"]) for r in agreed])
        self.assertIn("moved: newer reports agree on another place", [r["why"] for r in review])

    def test_two_places_reported_at_the_same_time_both_stay(self):
        rows = self.dated(("a", 0.2, 0.2, "2026-12-01", "Banquero"), ("b", 0.2, 0.2, "2026-12-20", "Banquero"),
                          ("c", 0.8, 0.8, "2026-12-02", "Banquero"), ("d", 0.8, 0.8, "2026-12-03", "Banquero"),
                          ("e", 0.8, 0.8, "2026-12-21", "Banquero"))
        agreed, _ = consensus.agree("npcs", rows, [], flat)
        self.assertEqual(2, len(agreed[0]["seen"].split()))  # another spawn, not a move

    def test_a_disagreement_goes_to_the_newer_side(self):
        rows = self.dated(("a", 0.5, 0.5, "2025-12-01", "Banquero viejo"), ("b", 0.5, 0.5, "2025-12-02", "Banquero viejo"),
                          ("c", 0.5, 0.5, "2026-12-20", "Banquero nuevo"))
        agreed, _ = consensus.agree("npcs", rows, [], flat)
        self.assertEqual("Banquero nuevo", agreed[0]["name"])  # two a year old weigh less than one now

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


class Walking(unittest.TestCase):
    """#638: NPCs who walk a route"""

    def report(self, contributor, x, y, seen=""):
        return {"npc": "1423", "name": "Guardia", "uiMap": 1429, "x": x, "y": y, "seen": seen,
                "contributor": contributor}

    def test_one_players_places_of_one_spawn_far_apart_make_it_walk_and_two_players_agree(self):
        rows = [self.report("a", 0.4, 0.4, "1429:0.4:0.4:00A1 1429:0.5:0.4:00A1"),  # 100 yards
                self.report("b", 0.7, 0.7)]  # met elsewhere on the route
        agreed, review = consensus.agree("npcs", rows, [], flat)
        self.assertEqual([], review)
        self.assertEqual("1429:0.4:0.4:00A1 1429:0.5:0.4:00A1 1429:0.7:0.7", agreed[0]["seen"])

        class Maps:
            yards = staticmethod(flat)
        self.assertTrue(roams.far_apart(harvest.spots(agreed[0]["seen"]), Maps()))  # the generator: walking

    def test_one_player_alone_is_left_for_review(self):
        rows = [self.report("a", 0.4, 0.4, "1429:0.4:0.4:00A1 1429:0.5:0.4:00A1")]
        agreed, review = consensus.agree("npcs", rows, [], flat)
        self.assertEqual(([], ["walks a route: only 1 of 2 players"]), (agreed, [r["why"] for r in review]))

    def test_npcs_that_share_an_id_stand_still_each_on_its_spot(self):
        rows = [self.report("a", 0.2, 0.2, "1429:0.2:0.2:00A1"), self.report("b", 0.2, 0.2, "1429:0.2:0.2:00A1"),
                self.report("a", 0.8, 0.8, "1429:0.8:0.8:00B2"), self.report("b", 0.8, 0.8, "1429:0.8:0.8:00B2")]
        agreed, review = consensus.agree("npcs", rows, [], flat)
        self.assertEqual([], review)
        self.assertEqual("1429:0.2:0.2 1429:0.8:0.8", agreed[0]["seen"])  # no spawns: not a route

    def test_every_place_a_player_talked_to_it_counts(self):
        rows = [self.report("a", 0.1, 0.1, "1429:0.5:0.5"), self.report("b", 0.501, 0.5)]
        agreed, review = consensus.agree("npcs", rows, [], flat)
        self.assertEqual((0.5005, 0.5), (agreed[0]["x"], agreed[0]["y"]))  # a's other place meets b
        self.assertEqual(1, len(review))  # a's main point, alone

    def test_our_harvest_wins_on_that_map(self):
        rows = [self.report("a", 0.4, 0.4, "1429:0.4:0.4:00A1 1429:0.5:0.4:00A1"), self.report("b", 0.7, 0.7)]
        ours = [{"npc": "1423", "uiMap": "1429", "x": "0.9", "y": "0.9", "seen": ""}]
        self.assertEqual(([], []), consensus.agree("npcs", rows, ours, flat))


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


class OtherKinds(unittest.TestCase):
    """#486: each kind of line with its rule"""

    def quest(self, title="Las Milicias", text="Hola, chico", sex="2", other="Hola, chica", locale="esES"):
        lines = ["quest\t12\t%s\t%s\t5\t\t\t\t\t\t\t\t\t50\t250\t\t1:1\t\t\t\t13\t" % (locale, title)]
        if text:
            lines.append("questtext\t12\ttext\t%s\t%s" % (sex, text))
        if other:
            lines.append("questtext\t12\ttext\t\t%s" % other)
        lines.append("questobjective\t12\t1\tmonster\t5\tTrampero Defias")
        lines.append("questwho\t12\tgiver\tnpc\t823\tAlguacil Dughan\t1429:0.42:0.65:0000A1")
        return lines

    def build(self, *texts, ours=None):
        root = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, root)
        folder, harvest_folder = os.path.join(root, "contributions"), os.path.join(root, "harvest")
        os.makedirs(folder)
        harvest.merge(harvest_folder, {name: {} for name in harvest.FILES})
        for name, rows in (ours or {}).items():
            {"vendor_items": vendors_write, "quests": quests_write}[name](harvest_folder, rows)
        with open(os.path.join(folder, "texts.txt"), "w", encoding="utf-8") as out:
            for t in texts:
                out.write(plain(t))
        return contributions.build(folder, harvest_folder, flat) + (folder, harvest_folder)

    def test_kills_drops_opened_pools_and_loot_are_added_up_every_players(self):
        a = text("a", "kill\t40\tesES\tMinero kobold\t3\t60:1\t1429\t0.4\t0.5\thostile",
                 "drop\t2589\tesES\tPano de lino\tnpc\t40\t1429\t0.4\t0.5\t",
                 "drop\t2589\tesES\tPano de lino\tnpc\t263389\t\t\t\t3065:1",
                 "questitem\t884\tesES\tPanuelo\t12\tnpc\t116\tBandido\t1429\t0.5\t0.5\t",
                 "opened\t2843\tesES\tCofre maltrecho\t1429\t0.3\t0.3",
                 "pool\tesES\tBanco de peces\t1432\t0.4\t0.4",
                 "loot\t40\t12\t60:4\t2589::9:11 884:60:2:2")
        agreed, review, problems, folder, ours = self.build(a, a)  # sent twice: counts once
        self.assertEqual([], problems)
        self.assertEqual(1, len(agreed["creature_kills"]))  # one player is enough: added up
        self.assertEqual("60:1", list(agreed["creature_kills"].values())[0]["quests"])
        self.assertEqual(2, len(agreed["item_drop_points"]))
        inside = [r for r in agreed["item_drop_points"].values() if r["instance"]]
        self.assertEqual((3065, 1, ""), (inside[0]["instance"], inside[0]["difficulty"], inside[0]["uiMap"]))
        self.assertEqual(1, len(agreed["quest_item_drops"]))
        self.assertEqual(1, len(agreed["opened_objects"]))
        self.assertEqual(1, len(agreed["fishing_pools"]))
        try:
            harvest.EXTRA[:] = [os.path.join(folder, contributions.AGREED)]
            totals = lootcounts.totals(lootcounts.read(ours))
            self.assertEqual((12, 9, 11), totals[(40, 2589, None)])
            self.assertEqual((4, 2, 2), totals[(40, 884, 60)])
            self.assertEqual(1, len(creatures.read(ours)))  # the generator reads them next to ours
            self.assertEqual({}, creatures.read(ours, extra=False))
        finally:
            harvest.EXTRA[:] = []

    def test_quest_times_and_deaths_are_added_up_each_a_sample(self):
        a = text("a", "questtime\t12\t14\t5", "death\t40\t5\t1429\t0.4\t0.5\t12 60")
        b = text("b", "questtime\t12\t20\t", "questtime\tx\t3\t5")
        agreed, _, problems, _, _ = self.build(a, a, b)  # a sent twice: counts once; a bad quest left out
        self.assertEqual([], problems)
        self.assertEqual([(12, 14, 5), (12, 20, "")],
                         sorted((r["quest"], r["minutes"], r["level"]) for r in agreed["quest_times"].values()))
        death = list(agreed["player_deaths"].values())
        self.assertEqual([(40, 5, 1429, 0.4, 0.5, "12 60")],
                         [(r["npc"], r["level"], r["uiMap"], r["x"], r["y"], r["quests"]) for r in death])
        self.assertEqual({"a", "b"}, {r["player"] for r in agreed["quest_times"].values()})  # who sent each (#678)
        self.assertEqual(["a"], [r["player"] for r in death])

    def test_searches_that_found_nothing_are_added_up_one_per_player(self):
        a = text("a", "nothing\tpano rojo\tesES\t1429")
        b = text("b", "nothing\tpano rojo\tesES\t", "nothing\t\tesES\t1429")
        agreed, _, problems, _, _ = self.build(a, a, b)  # a sent twice: counts once; no words: left out
        self.assertEqual([], problems)
        self.assertEqual([("pano rojo", "esES", 1429), ("pano rojo", "esES", "")],
                         sorted(((r["words"], r["locale"], r["uiMap"]) for r in agreed["empty_searches"].values()),
                                key=lambda r: str(r[2]), reverse=True))

    def test_loot_of_two_texts_adds_up(self):
        a1 = text("a", "loot\t40\t12\t\t2589::9:11")
        a2 = text("a", "loot\t40\t8\t\t2589::1:1")
        agreed, _, _, folder, ours = self.build(a1, a2)
        self.assertEqual((20, 10, 12), lootcounts.totals(agreed["loot_counts"])[(40, 2589, None)])

    def test_skinning_of_two_texts_adds_up_apart_from_loot(self):
        a1 = text("a", "skin\t40\t6\t2318:5:7 783:1:1")
        a2 = text("b", "skin\t40\t4\t2318:3:3")
        agreed, _, problems, folder, ours = self.build(a1, a2)
        self.assertEqual([], problems)
        self.assertEqual((10, 8, 10), lootcounts.totals(agreed["skinning"])[(40, 2318, None)])
        self.assertNotIn("loot_counts", agreed)
        rows = lootcounts.read(folder + "/agreed", extra=False, file=lootcounts.SKIN_FILE)
        self.assertEqual(5, len(rows))  # a counter per text, and its items

    def test_sightings_are_grouped_like_npcs(self):
        def seen(c, x):
            return text(c, "sighting\t61\tesES\tThuros\t11\trare\thostile\t1429\t%s\t0.5\t" % x)
        agreed, review, _, _, _ = self.build(seen("a", 0.5), seen("b", 0.502), seen("c", 0.9))
        self.assertEqual([("61", 0.501)], [(r["npc"], r["x"]) for r in agreed["creature_sightings"].values()])
        self.assertEqual(["sightings"], [r["kind"] for r in review])

    def test_the_newer_price_wins_with_the_days_of_the_files(self):
        root = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, root)
        folder, harvest_folder = os.path.join(root, "contributions"), os.path.join(root, "harvest")
        harvest.merge(harvest_folder, {name: {} for name in harvest.FILES})
        for day, contributor, price in (("2025-11-01", "a", 10), ("2025-11-02", "b", 10), ("2026-12-20", "c", 12)):
            path = os.path.join(folder, day[:4], day[5:7], "%s-%s.txt" % (day, contributor))
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "w", encoding="utf-8") as out:
                out.write(plain(text(contributor, "stock\t1214\tesES\tAldren\t2320:%d:1::" % price)))
        agreed, _, _ = contributions.build(folder, harvest_folder, flat)
        self.assertEqual(12, agreed["vendor_items"][(1214, 2320)]["price"])

    def test_a_vendors_item_needs_enough_players_and_keeps_the_most_reported_price(self):
        def stock(c, price):
            return text(c, "stock\t1214\tesES\tAldren\t2320:%d:1:: 2321:10:1:1:" % price)
        agreed, review, _, _, _ = self.build(stock("a", 10), stock("b", 10), stock("c", 12))
        self.assertEqual({(1214, 2320), (1214, 2321)}, set(agreed["vendor_items"]))
        self.assertEqual(10, agreed["vendor_items"][(1214, 2320)]["price"])
        self.assertEqual(1, agreed["vendor_items"][(1214, 2321)]["limited"])
        agreed, review, _, _, _ = self.build(stock("a", 10))
        self.assertEqual({}, agreed["vendor_items"])
        self.assertEqual(2, len(review))
        ours = {"vendor_items": {(1214, 2320): {"npc": 1214, "item": 2320, "price": 9, "quantity": 1}}}
        agreed, _, _, _, _ = self.build(stock("a", 10), stock("b", 10), ours=ours)
        self.assertEqual({(1214, 2321)}, set(agreed["vendor_items"]))  # ours wins

    def test_a_trainers_spell_needs_enough_players_and_never_their_state(self):
        def training(c, state):
            return text(c, "training\t5499\tesES\tLilyssia\t171\t2259:1:0:10::%s 3170:5:50:50:2454:used" % state)
        agreed, review, _, _, _ = self.build(training("a", "available"), training("b", "unavailable"))
        self.assertEqual({(5499, 2259), (5499, 3170)}, set(agreed["trainer_spells"]))
        self.assertEqual(2454, agreed["trainer_spells"][(5499, 3170)]["item"])
        self.assertNotIn("state", agreed["trainer_spells"][(5499, 2259)])

    def test_a_quest_text_enters_when_enough_players_sent_the_same(self):
        agreed, review, _, _, _ = self.build(text("a", *self.quest()), text("b", *self.quest(text="Hola,  chico ")),
                                             text("c", *self.quest(sex="3", text="Hola, chica", other="Hola, chico")))
        row = agreed["quests"][12]
        self.assertEqual(("Las Milicias", "esES", 5, 250), (row["title"], row["locale"], row["level"], row["xp"]))
        self.assertEqual(("Hola, chico", {"text": 2}, {"text": "Hola, chica"}), (row["text"], row["sexes"], row["other"]))
        self.assertEqual([[1, 1]], row["rewards"])
        self.assertEqual(13, row["next"])
        self.assertEqual([["monster", 5, "Trampero Defias"]], row["objectives"])
        self.assertEqual([(823, "Alguacil Dughan")], [(g["id"], g["name"]) for g in row["givers"]])
        self.assertEqual([], review)

    def test_differing_quest_texts_are_left_for_review(self):
        agreed, review, _, _, _ = self.build(text("a", *self.quest(other="")), text("b", *self.quest(text="Otro", other="")))
        self.assertIsNone(agreed["quests"][12]["text"])  # the title agreed, the text not
        self.assertEqual(["12:esES:text"], [r["key"] for r in review])
        agreed, review, _, _, _ = self.build(text("a", *self.quest()), text("b", *self.quest(title="Otra")))
        self.assertEqual({}, agreed["quests"])  # no agreed title: left out

    def test_one_player_or_a_quest_we_have_adds_nothing(self):
        agreed, review, _, _, _ = self.build(text("a", *self.quest()))
        self.assertEqual(({}, ["12:esES"]), (agreed["quests"], [r["key"] for r in review]))
        ours = {"quests": {12: {"quest": 12, "locale": "esES", "title": "Las Milicias del Pueblo"}}}
        agreed, review, _, _, _ = self.build(text("a", *self.quest()), text("b", *self.quest()), ours=ours)
        self.assertEqual(({}, []), (agreed["quests"], review))

    def test_a_quest_we_have_takes_its_log_heading_and_factions(self):
        line = "quest\t12\tesES\tLas Milicias" + "\t" * 18 + "\tElwynn\t%s"
        ours = {"quests": {12: {"quest": 12, "locale": "esES", "title": "Las Milicias del Pueblo"}}}
        agreed, _, _, _, _ = self.build(text("a", line % "Alliance"), text("b", line % "Horde"), ours=ours)
        row = agreed["quests"][12]
        self.assertEqual(("Elwynn", ["Alliance", "Horde"]), (row["header"], row["factions"]))
        self.assertIsNone(row.get("title"))  # nothing else about a quest we have

    def test_a_kind_with_no_rule_is_reported(self):
        _, _, problems, _, _ = self.build(text("a", "rocket\t1\t2", "rocket\t3"))
        self.assertEqual([("", "2 line(s) of kind 'rocket' with no rule (newer than this generator?)")], problems)


def vendors_write(folder, rows):
    vendors.write(folder, rows)


def quests_write(folder, rows):
    quests.write(folder, rows)


class Importing(unittest.TestCase):
    """#176: the Worker's files, brought into contributions/ once"""

    def test_copies_only_what_is_new_at_the_same_place(self):
        with tempfile.TemporaryDirectory() as folder:
            files = {"contributions/2026/12/2026-12-22-a.txt": plain(text("a", npc(1, 0.5, 0.5))),
                     "contributions/2026/12/2026-12-23-b.txt": "b", "README.md": "not a contribution"}
            read = []

            def reader(path):
                read.append(path)
                return files[path]
            self.assertEqual(["contributions/2026/12/2026-12-22-a.txt", "contributions/2026/12/2026-12-23-b.txt"],
                             contributions.import_new(folder, list(files), reader))
            self.assertTrue(os.path.exists(os.path.join(folder, "2026", "12", "2026-12-22-a.txt")))
            files["contributions/2027/01/2027-01-02-c.txt"] = "c"
            read.clear()
            self.assertEqual(["contributions/2027/01/2027-01-02-c.txt"],
                             contributions.import_new(folder, list(files), reader))
            self.assertEqual(["contributions/2027/01/2027-01-02-c.txt"], read)  # the others are not read again

    def test_texts_in_folders_are_read_but_not_what_was_agreed(self):
        with tempfile.TemporaryDirectory() as folder:
            os.makedirs(os.path.join(folder, "2026", "12"))
            with open(os.path.join(folder, "2026", "12", "x.txt"), "w", encoding="utf-8") as out:
                out.write(plain(text("a", npc(1, 0.5, 0.5))))
            os.makedirs(os.path.join(folder, "agreed"))
            with open(os.path.join(folder, "agreed", "y.txt"), "w", encoding="utf-8") as out:
                out.write(plain(text("b", npc(1, 0.5, 0.5))))
            texts, problems = contributions.read_folder(folder)
            self.assertEqual((1, []), (len(texts), problems))


if __name__ == "__main__":
    unittest.main()
