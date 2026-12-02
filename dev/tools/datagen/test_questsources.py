import csv
import os
import tempfile
import unittest

import questsources


def quest(quest_id, locale="esES", **fields):
    row = {"quest": quest_id, "locale": locale, "required": [], "provided": [], "rewards": [], "choices": [],
           "objectives": []}
    row.update(fields)
    return row


class AskedTest(unittest.TestCase):
    def test_required_looted_and_objectives_by_name(self):
        rows = [
            quest(36, required=[[2832, 1]]),
            quest(64, objectives=[["item", 1, "Lúpulos"], ["monster", 2, "Lúpulos"]]),
            quest(65, locale="enUS", objectives=[["item", 1, "Lúpulos"]]),  # the name of another language
        ]
        found = questsources.asked(rows, [{"item": "1274", "quests": "116 64"}],
                                   {1274: {"esES": "Lúpulos", "enUS": "Hops"}})
        self.assertEqual({2832: {36}, 1274: {64, 116}}, found)


class SourcesTest(unittest.TestCase):
    def test_joins_what_quests_give_with_what_others_ask_for(self):
        rows = [
            quest(36, provided=[[2832, 1]], required=[[2832, 1]]),
            quest(10, rewards=[[1274, 2], [5057, 5]], choices=[[1274, 1]]),
            quest(11, provided=[[999, 1]]),  # nobody asks for it
        ]
        asked_by = questsources.asked(rows, [{"item": "1274", "quests": "64 116"}])
        self.assertEqual([
            {"item": 1274, "quest": 10, "how": "reward", "askedBy": "64 116"},
            {"item": 1274, "quest": 10, "how": "choice", "askedBy": "64 116"},
            {"item": 2832, "quest": 36, "how": "accept", "askedBy": "36"},
        ], questsources.sources(rows, asked_by))

    def test_writes_the_csv(self):
        with tempfile.TemporaryDirectory() as folder:
            questsources.write(folder, [{"item": 2832, "quest": 36, "how": "accept", "askedBy": "36"}])
            with open(os.path.join(folder, "quest_item_sources.csv"), encoding="utf-8") as source:
                self.assertEqual([{"item": "2832", "quest": "36", "how": "accept", "askedBy": "36"}],
                                 list(csv.DictReader(source)))


if __name__ == "__main__":
    unittest.main()
