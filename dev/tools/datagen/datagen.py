"""MapScout static data generator for WoW Forever.

Reads the client data tables (DB2) of one exact Forever build and writes the
Lua files of the MapScout_Data_Forever pack. See README.md.

Usage (from the repository root):
    python3 dev/tools/datagen/datagen.py                # the build in BUILD
    python3 dev/tools/datagen/datagen.py --build 1.60.1.71139 --refresh
    python3 dev/tools/datagen/datagen.py harvest [SavedVariables/MapScout.lua]
        brings in what /ms harvest recorded in the game (see harvest.py)
"""

import argparse
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import creatures  # noqa: E402
import drops  # noqa: E402
import dungeons  # noqa: E402
import graveyards  # noqa: E402
import harvest  # noqa: E402
import items  # noqa: E402
import meetingstones  # noqa: E402
import nodeskills  # noqa: E402
import opened  # noqa: E402
import pools  # noqa: E402
import places  # noqa: E402
import quests  # noqa: E402
import questitems  # noqa: E402
import questsources  # noqa: E402
import savedvars  # noqa: E402
import roams  # noqa: E402
import services  # noqa: E402
import terrain  # noqa: E402
import trainers  # noqa: E402
import transport  # noqa: E402
import spells  # noqa: E402
import lootcounts  # noqa: E402
import questtimes  # noqa: E402
import deaths  # noqa: E402
import searches  # noqa: E402
import words  # noqa: E402
import subzones  # noqa: E402
import impact  # noqa: E402
import contributions  # noqa: E402
import trainerspells  # noqa: E402
import vendors  # noqa: E402
from geo import Maps  # noqa: E402
from wago import Files, Tables, build_date  # noqa: E402

PRODUCT = "wowf"  # WoW Forever on wago.tools
BUILD = "1.60.1.71139"  # the build the packs are made from (game version 1.60.1)
LOCALES = ["enUS", "esES", "esMX"]  # MapScout's languages (Locales/)
ROOT = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
OUT = os.path.join(ROOT, "MapScout_Data_Forever")
CACHE = os.path.join(HERE, ".cache")
MANUAL = os.path.join(HERE, "manual")
HARVEST = os.path.join(HERE, "harvest")
CONTRIBUTIONS = os.path.join(HERE, "contributions")


def import_harvest(path):
    path = path or harvest.find_saved()
    if not path or not os.path.exists(path):
        sys.exit("Where is MapScout.lua? Pass the path of SavedVariables/MapScout.lua")
    with open(path, encoding="utf-8") as source:
        text = source.read()
    counts = harvest.merge(HARVEST, harvest.rows_from_saved(text))
    saved = (savedvars.load(text).get("MapScoutDB") or {}).get("harvest") or {}
    counts["quests"] = quests.import_saved(HARVEST, saved.get("quests"))
    counts["quest_item_drops"] = questitems.import_saved(HARVEST, saved.get("questitems"))
    counts["creature_kills"] = creatures.import_saved(HARVEST, saved.get("kills"))
    counts["creature_sightings"] = creatures.import_sightings(HARVEST, saved.get("sightings"))
    counts["opened_objects"] = opened.import_saved(HARVEST, saved.get("opened"))
    counts["fishing_pools"] = pools.import_saved(HARVEST, saved.get("pools"))
    counts["item_drop_points"] = drops.import_saved(HARVEST, saved.get("drops"))
    counts["vendor_items"] = vendors.import_saved(HARVEST, saved.get("stock"))
    counts["trainer_spells"] = trainerspells.import_saved(HARVEST, saved.get("training"))
    counts["loot_counts"] = lootcounts.import_saved(HARVEST, saved.get("loot"), saved.get("lootBatch"))
    counts["skinning"] = lootcounts.import_saved(HARVEST, saved.get("skinning"), saved.get("skinBatch"),
                                                 lootcounts.SKIN_FILE)
    counts["quest_times"] = questtimes.import_saved(HARVEST, saved.get("questtimes"))
    counts["player_deaths"] = deaths.import_saved(HARVEST, saved.get("deaths"))
    counts["empty_searches"] = searches.import_saved(HARVEST, saved.get("nothing"))
    for name, (added, updated) in counts.items():
        print("harvest/%s.csv: %d new, %d updated" % (name, added, updated))
    print("Now run the generator again.")


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    if argv[:1] == ["harvest"]:
        return import_harvest(argv[1] if len(argv) > 1 else None)
    if argv[:1] == ["contributions"]:  # what the Worker kept, from its branch (#176)
        new = contributions.import_branch(CONTRIBUTIONS, argv[1] if len(argv) > 1 else "origin/contributions")
        print("contributions: %d new file(s)" % len(new))
        for path in new:
            print("  " + path)
        return None
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--build", default=BUILD, help="full Forever version, e.g. 1.60.1.71139")
    parser.add_argument("--refresh", action="store_true", help="download the tables again")
    parser.add_argument("--impact", action="store_true",
                        help="also write docs/impact/data.json, what contributions added (#681: the weekly import)")
    parser.add_argument("--pending", action="store_true",
                        help="also use manual/*.pending.csv (local tests only: never commit that output)")
    parser.add_argument("--date", help="the build's date (YYYY-MM-DD), when wago.tools can't be reached: "
                                       "the one in the packs' first line")
    args = parser.parse_args(argv)

    tables = Tables(args.build, CACHE, refresh=args.refresh)
    date = args.date or build_date(PRODUCT, args.build)
    if date is None:
        sys.exit("Build %s is not a %s build on wago.tools" % (args.build, PRODUCT))
    maps = Maps(tables.rows("UiMap"), tables.rows("UiMapAssignment"))
    os.makedirs(OUT, exist_ok=True)

    # players' contributions: only what enough of them agree on, read next to
    # the harvest (ours wins) by everything below (#177)
    agreed, review, problems = contributions.build(CONTRIBUTIONS, HARVEST, maps.yards)
    harvest.EXTRA[:] = [os.path.join(CONTRIBUTIONS, contributions.AGREED)]
    if args.impact:
        impact_path = os.path.join(ROOT, "docs", "impact", "data.json")
        found = impact.write(impact_path, impact_path, agreed, CONTRIBUTIONS)
        print("docs/impact/data.json: %d players, %d texts" % (found["totals"]["players"], found["totals"]["texts"]))
    for name, problem in problems:
        print("contributions: %s%s" % (name + ": " if name else "", problem))
    print("contributions: %d rows agreed (%s), %d left for review in contributions/%s" % (
        sum(len(rows) for rows in agreed.values()),
        ", ".join("%s %d" % (name, len(rows)) for name, rows in sorted(agreed.items()) if rows) or "none",
        len(review), contributions.REVIEW))

    level_by_name = dungeons.levels(tables.rows("LFGDungeons"), tables.rows("ContentTuning"))
    instances = tables.rows("Map")
    files = [os.path.join(MANUAL, "entrances.csv")]
    if args.pending:
        files.append(os.path.join(MANUAL, "entrances.pending.csv"))
    manual = dungeons.manual([f for f in files if os.path.exists(f)])
    harvested = harvest.entrances(HARVEST)  # measured in the game: they win, and count as checked
    with_doors = {row[0] for row in manual if row[5]}
    for row in [r for r in harvested if r[0] in with_doors and not r[5]]:
        print("harvest: instance %d has several doors: write the wing of its entries in harvest/entrances.csv" % row[0])
        harvested.remove(row)
    manual = sorted({(row[0], row[5]): row for row in manual + harvested}.values())
    found = dungeons.merge(dungeons.entrances(maps, instances, level_by_name), instances, level_by_name, manual)
    checked = dungeons.verified(os.path.join(MANUAL, "verified.csv")) | {(row[0], row[5]) for row in harvested}
    if not args.pending:  # local tests with --pending keep every point
        found = dungeons.checked_only(found, instances, level_by_name, checked)
    doors = dungeons.doors(manual, checked if not args.pending else {(row[0], row[5]) for row in manual})
    names = dungeons.names({locale: tables.rows("Map", locale) for locale in LOCALES}, [e[0] for e in found])
    other_names = dungeons.other_names({locale: tables.rows("Map", locale) for locale in LOCALES},
                                       {locale: tables.rows("AreaTable", locale) for locale in LOCALES},
                                       [e[0] for e in found])
    dungeons.write(os.path.join(OUT, "Dungeons.lua"), args.build, date, found, names, manual, doors, dungeons.via(found),
                   other_names, dungeons.hints(found))
    pois = tables.rows("AreaPOI")
    found_places = places.places(maps, pois)
    place_names = places.names({locale: tables.rows("AreaPOI", locale) for locale in LOCALES}, [p[0] for p in found_places])
    files = Files(args.build)
    wdt = {int(row["ID"]): int(row["WdtFileDataID"]) for row in instances}
    chunks = {continent: terrain.continent(files, wdt[continent], os.path.join(
        CACHE, args.build, "terrain", "%d.json" % continent)) for continent in places.OUTDOOR}
    # Names already found (places, maps, instances), in every language
    taken = [name for names_of in place_names.values() for name in names_of.values()]
    taken += [row["Name_lang"] for row in tables.rows("UiMap")]
    taken += [row["MapName_lang"] for locale in LOCALES for row in tables.rows("Map", locale)]
    translated = {}
    for locale in LOCALES[1:]:
        for row in tables.rows("AreaTable", locale):
            translated.setdefault(int(row["ID"]), []).append(row["AreaName_lang"])
    found_areas = places.subzones(maps, tables.rows("AreaTable"), chunks, taken, translated)
    area_names = places.area_names({locale: tables.rows("AreaTable", locale) for locale in LOCALES},
                                   [a[0] for a in found_areas])
    places.write(os.path.join(OUT, "Places.lua"), args.build, date, found_places, place_names, found_areas, area_names)
    print("Places.lua: %d towns, %d named places, %d subzones from the terrain" % (
        sum(1 for p in found_places if p[1] == "town"), sum(1 for p in found_places if p[1] == "place"),
        len(found_areas)))

    listed = transport.lines(os.path.join(MANUAL, "transport.csv"))
    stops, heights = transport.path_stops(tables.rows("TaxiPathNode"))
    for problem in transport.check(listed, stops, heights):
        print("transport: " + problem)
    for line in transport.pending(listed):
        print("transport: line %d: faction pending (shown to anyone until checked)" % line)
    found_docks = transport.docks(maps, listed, stops, tables.rows("AreaTrigger"), pois)
    dock_names = transport.names({locale: tables.rows("AreaPOI", locale) for locale in LOCALES},
                                 [d[5] for d in found_docks])
    found_lifts = transport.lifts(maps, tables.rows("GameObjects"))
    lift_names = transport.lift_names({locale: tables.rows("GameObjects", locale) for locale in LOCALES}, found_lifts)
    transport.write(os.path.join(OUT, "Transport.lua"), args.build, date, found_docks, dock_names, found_lifts,
                    lift_names)
    print("Transport.lua: %d docks of %d lines, %d lifts" % (
        len(found_docks), sum(1 for e in listed if e["kind"] in transport.KINDS), len(found_lifts)))

    roaming = roams.npcs(HARVEST, maps, os.path.join(MANUAL, "roams.csv"))
    print("NPCs who walk a route: %d" % len(roaming))
    found_services, unknown = services.points(HARVEST, roaming)
    for asked in unknown:
        print("services: unknown guard answer %r (add its words to services.py)" % asked)
    found_services = services.with_manual(found_services, services.manual(os.path.join(MANUAL, "services.csv")))
    count = services.write(os.path.join(OUT, "Services.lua"), args.build, date, services.merge(found_services),
                           services.npcs(HARVEST), services.vendors(HARVEST, roaming))
    print("Services.lua: %d places, %d vendors" % (count, len(services.vendors(HARVEST, roaming))))

    found_trainers, unknown = trainers.points(HARVEST, roaming)
    for asked in unknown:
        print("trainers: unknown guard answer %r (add its words to trainers.py)" % asked)
    count = trainers.write(os.path.join(OUT, "Trainers.lua"), args.build, date, trainers.merge(found_trainers),
                           trainers.npcs(HARVEST))
    print("Trainers.lua: %d trainers" % count)

    count = graveyards.write(os.path.join(OUT, "SpiritHealers.lua"), args.build, date, graveyards.points(HARVEST))
    print("SpiritHealers.lua: %d graveyards" % count)

    found_stones = meetingstones.points(HARVEST)
    count = meetingstones.write(os.path.join(OUT, "MeetingStones.lua"), args.build, date, found_stones,
                                meetingstones.activity_names(
                                    {locale: tables.rows("GroupFinderActivity", locale) for locale in LOCALES},
                                    found_stones))
    print("MeetingStones.lua: %d meeting stones" % count)

    found_areas, unknown = questitems.areas(HARVEST, maps)
    for ui_map in unknown:
        print("quest items: map %d has no known size: its points are left out" % ui_map)
    questitems.write_areas(HARVEST, found_areas)
    print("harvest/quest_item_areas.csv: %d areas, %d single points" % (
        sum(1 for a in found_areas if a["kind"] == "area"), sum(1 for a in found_areas if a["kind"] == "point")))

    found_areas, unknown = creatures.areas(HARVEST, maps)
    for ui_map in unknown:
        print("creatures: map %d has no known size: its points are left out" % ui_map)
    creatures.write_areas(HARVEST, found_areas)
    creature_area_rows = found_areas  # where each creature stands: a skinned one's places (#719)
    print("harvest/creature_areas.csv: %d areas, %d single points" % (
        sum(1 for a in found_areas if a["kind"] == "area"), sum(1 for a in found_areas if a["kind"] == "point")))
    creature_names, also = creatures.fixed_names(
        creatures.names(HARVEST), creatures.fixes(os.path.join(MANUAL, "creature_names.csv")))
    creature_levels = creatures.levels(HARVEST)
    count = creatures.write_pack(os.path.join(OUT, "Creatures.lua"), args.build, date,
                                 creatures.pack(found_areas, creature_names, also, creatures.reactions(HARVEST),
                                                 creatures.ranks(HARVEST), creature_levels))
    print("Creatures.lua: %d creatures" % count)

    found_opened = opened.points(HARVEST)
    object_loot = opened.contents(HARVEST)
    object_kinds = opened.classify(found_opened, object_loot,
                                   opened.item_info(tables.rows("Item"), tables.rows("ItemSparse")),
                                   opened.manual(os.path.join(MANUAL, "objects.csv")))
    object_names = opened.names(HARVEST)
    gathering = opened.pack(found_opened, object_kinds, object_names, object_loot, opened.quests_started(HARVEST))
    pool_count = pools.add_to_pack(gathering, pools.spots(HARVEST, maps))
    node_skills = nodeskills.read(os.path.join(MANUAL, "node_skills.csv"))
    wrong = nodeskills.without_lock(node_skills, nodeskills.lock_skills(tables.rows("Lock")))
    if wrong:
        raise SystemExit("manual/node_skills.csv: no lock of the client asks for the skill of %s" % (
            ", ".join(name for _, name in wrong)))
    no_skill = nodeskills.add_to_pack(gathering, node_skills)
    if no_skill:
        print("WARNING: %d veins and herbs without a skill (add them to manual/node_skills.csv): %s" % (
            len(no_skill), ", ".join("%d %s" % (obj, name or "?") for obj, name in no_skill)))
    count = opened.write_pack(os.path.join(OUT, "Gathering.lua"), args.build, date, gathering)
    print("Gathering.lua: %d chests, books, veins, herbs and pools (%d fishing pools)" % (count, pool_count))
    left = opened.undecided(found_opened, object_kinds, object_names)
    if left:
        print("objects: %d of %d looted not classified by their loot (left out; manual/objects.csv decides): %s" % (
            len(left), len(found_opened), ", ".join("%d %s" % (obj, name or "?") for obj, _, name in left)))
    nameless = opened.unnamed(object_kinds, object_names)
    if nameless:
        print("objects: %d classified with no name recorded (left out until one is): %s" % (
            len(nameless), ", ".join(str(obj) for obj in nameless)))

    found_areas, unknown = drops.areas(HARVEST, maps)
    for ui_map in unknown:
        print("drops: map %d has no known size: its points are left out" % ui_map)
    drops.write_areas(HARVEST, found_areas)
    print("harvest/item_drops.csv: %d areas, %d single points" % (
        sum(1 for a in found_areas if a["kind"] == "area"), sum(1 for a in found_areas if a["kind"] == "point")))
    quest_rows = list(questitems.read(HARVEST).values())
    item_names = items.names(drops.loot_points(HARVEST))
    base_prices = vendors.base_prices(tables.rows("ItemSparse"))  # without reputation discounts (#618)
    vendor_sources, vendor_names, unplaced = vendors.sources(
        HARVEST, holiday_vendors=vendors.holiday_vendors(os.path.join(MANUAL, "holiday_vendors.csv")),
        prices=base_prices)
    for npc in unplaced:
        print("vendors: NPC %d has no place in harvest/npcs.csv: what it sells is left out" % npc)
    skin_rates = lootcounts.totals(lootcounts.read(HARVEST, file=lootcounts.SKIN_FILE))  # #719
    sold_only = [item for item in vendor_sources if item not in item_names]
    sold_only += sorted({item for (_, item, _) in skin_rates if item not in item_names} - set(sold_only))
    sold_names = items.client_names({locale: tables.rows("ItemSparse", locale) for locale in LOCALES},
                                    sold_only) if sold_only else {}
    found_names = items.source_names(quest_rows, creature_names)
    for npc, by_locale in vendor_names.items():
        found_names["npc"][npc] = dict(by_locale, **found_names["npc"].get(npc, {}))
    # an object an item comes from is named as it was opened (#577: "Barril
    # vacío de Chen", not a chest nor a plant), unless a quest item named it
    for obj, by_locale in object_names.items():
        found_names.setdefault("object", {})[obj] = dict(by_locale, **found_names.get("object", {}).get(obj, {}))
    # where each item drops most, by subzone (#680)
    loot_rows = lootcounts.read(HARVEST)
    cells, parent_of = subzones.grid(chunks), subzones.parents(tables.rows("AreaTable"))
    in_subzones = subzones.creature_subzones(
        list(creatures.read(HARVEST).values()) + list(drops.loot_points(HARVEST)),
        lambda ui_map, x, y: subzones.subzone_of(maps, cells, parent_of, ui_map, x, y))
    loot_totals = lootcounts.totals(loot_rows)
    skin_rows = lootcounts.read(HARVEST, file=lootcounts.SKIN_FILE)
    # farming spots (#720): each subzone's levels and, for those the card shows, its creatures' places;
    # skinning in rows of its own (#719)
    item_subzones = subzones.joined(
        subzones.creature_places(creature_area_rows,
                                 lambda ui_map, x, y: subzones.subzone_of(maps, cells, parent_of, ui_map, x, y)),
        subzones.spots(subzones.rates(in_subzones, subzones.corpses(loot_rows), loot_totals), in_subzones,
                       loot_totals, creature_levels),
        subzones.spots(subzones.rates(in_subzones, subzones.corpses(skin_rows), skin_rates), in_subzones,
                       skin_rates, creature_levels, skinned=True))
    subzone_names = places.area_names({locale: tables.rows("AreaTable", locale) for locale in LOCALES},
                                      {r["row"][0] for found in item_subzones.values() for r in found})
    # what drops inside dungeons and raids (#733): the dungeon is the source,
    # at its checked entrance, with the loot counts of the creatures seen inside
    inside = subzones.creature_instances(found_areas)
    item_inside = subzones.rates(inside, subzones.corpses(loot_rows), lootcounts.totals(loot_rows))
    entrances = {e[0]: (e[2], e[3], e[4]) for e in found if e[2]}
    item_entries = items.pack(found_areas, item_names, items.quests(quest_rows), vendor_sources, sold_names,
                              lootcounts.totals(loot_rows), entrances, item_inside)
    skinned = items.add_skinned(item_entries, skin_rates, creature_area_rows, dict(sold_names, **item_names))
    print("Items.lua: %d creatures skinned for an item" % skinned)
    count = items.write_pack(os.path.join(OUT, "Items.lua"), args.build, date, item_entries, found_names,
                             vendors.holiday_names(HARVEST), item_subzones, subzone_names, names)
    print("Items.lua: %d subzone rates of %d items" % (sum(len(v) for v in item_subzones.values()),
                                                     len(item_subzones)))
    print("Items.lua: %d items (%d sold by %d vendors)" % (
        count, len(vendor_sources), len({s["id"] for found in vendor_sources.values() for s in found})))

    found_spells, spell_npcs, unplaced = spells.pack(HARVEST, spells.taught_by(tables.rows("ItemEffect"),
                                                                            tables.rows("ItemXItemEffect")),
                                                     base_prices, spells.abilities(tables.rows("SkillLineAbility")))
    for npc in unplaced:
        print("spells: NPC %d has no place in harvest/npcs.csv: what it teaches or sells is left out" % npc)
    count = spells.write_pack(os.path.join(OUT, "Spells.lua"), args.build, date, found_spells, spell_npcs)
    print("Spells.lua: %d spells (%d recipes)" % (count, sum(1 for s in found_spells.values() if s["item"])))

    known_quests = list(quests.read(HARVEST).values())
    # a quest started by an item can be done out of order: its next quest is
    # checked against the item's creature and the quest that asks to kill it (#714)
    dropped = quests.creature_drops(drops.loot_points(HARVEST))
    for line in quests.fix_next(known_quests, quests.item_chains(
            quests.item_starts(tables.rows("ItemSparse"), set(dropped)), dropped,
            quests.creature_kills(creatures.read(HARVEST).values()))):
        print(line)
    quest_play = questtimes.stats(questtimes.read(HARVEST).values(), deaths.read(HARVEST).values())
    quest_entries, quest_names = quests.pack(known_quests, quest_play, creature_names)
    count = quests.write_pack(os.path.join(OUT, "Quests.lua"), args.build, date, quest_entries, quest_names)
    print("Quests.lua: %d quests (%d with play times)" % (count, sum(1 for e in quest_entries.values() if e.get("play"))))
    found_sources = questsources.sources(known_quests, questsources.asked(
        known_quests, questitems.read(HARVEST).values(), items.names(drops.loot_points(HARVEST))))
    questsources.write(HARVEST, found_sources)
    print("harvest/quest_item_sources.csv: %d items given by quests" % len({row["item"] for row in found_sources}))

    count, hashed, size = words.write_pack(os.path.join(OUT, "Words.lua"), args.build, date,
                                           words.collect(tables, LOCALES, HARVEST))
    print("Words.lua: %d known words, %d hashes, %d KB" % (count, hashed, size // 1024))

    placed = sum(1 for e in found if e[2])
    print("Dungeons.lua: %d instances, %d with a checked entrance, %d by hand (build %s, %s)%s" % (
        len(found), placed, len(manual), args.build, date, "  WITH PENDING ROWS: do not commit" if args.pending else ""))


if __name__ == "__main__":
    main()
