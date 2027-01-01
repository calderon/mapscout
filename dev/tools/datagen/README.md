# Data generator (WoW Forever)

Writes the Lua files of `MapScout_Data_Forever/`, the static data pack: what the
game cannot tell the addon while playing. Development tool only: it is not part
of the addon zip (`dev/` is in `.pkgmeta` `ignore`).

```sh
python3 dev/tools/datagen/datagen.py harvest     # bring in what /ms harvest recorded
python3 dev/tools/datagen/datagen.py             # the build in BUILD (datagen.py)
python3 dev/tools/datagen/datagen.py --refresh   # download the tables again
python3 -m unittest discover -s dev/tools/datagen
```

Python 3.9 or newer, standard library only. The generated files are committed;
run the generator again when Forever gets a new build (change `BUILD`) or when a
generator changes, and commit what changed.

## Inputs

| Input | Where it comes from | Used for |
|---|---|---|
| The Forever client's DB2 tables of one exact build (`BUILD`, now 1.60.1.71139) | CSV exports of [wago.tools](https://wago.tools) (`/db2/{table}/csv?version=…`), the build's own client data. Its `robots.txt` and `/llms.txt` allow these downloads. Kept in `.cache/<build>/` (not committed) | Instance entrances, map positions, names, levels |
| Hand-written entrances (`manual/entrances.csv`) | Single facts from public sources, at least two that agree, cited per row. Never another addon's list | Entrances the client data does not have |
| Hand-written gathering skills (`manual/node_skills.csv`) | The skill each mining vein and herb needs, by its English name, at least two public sources that agree cited per row; each skill must be one a lock of the client's `Lock` table asks for (`nodeskills.py`) | `Gathering.lua`'s `skills`; the generator warns about our veins and herbs without one |
| Harvest data (`harvest/*.csv`) | Recorded in the game with `/ms harvest on` (Debug/Harvest.lua, development only), brought in with `datagen.py harvest` | Dungeon entrances (they count as checked); city services: the places city guards mark when asked for them (`directions.csv`), service NPCs talked to (`npcs.csv`, trainers with the skill they teach) and mailboxes opened (`objects.csv`); meeting stones clicked, with the group finder activities they open (`objects.csv`, service `meetingstone`, see `meetingstones.py`); graveyards: where the game sends the ghost on dying, and spirit healers talked to as a ghost (`graveyards.csv`); quests: offered, accepted and handed in, with their texts, rewards, items given on accepting, givers and enders (`quests.csv`, see `quests.py`; which quests give the items others ask for: `quest_item_sources.csv`, see `questsources.py`); where quest items drop (`quest_item_drops.csv`, see `questitems.py`); where creatures are killed (`creature_kills.csv`, see `creatures.py`); where any item drops (`item_drop_points.csv`, see `drops.py`); what vendors sell (`vendor_items.csv`, see `vendors.py`); what trainers teach (`trainer_spells.csv`, see `trainerspells.py`); how often items drop: corpses looted and what each gave, added-up counts per harvest batch (`loot_counts.csv`, see `lootcounts.py`); what skinning gives, counted the same way (`skinning.csv`, see `lootcounts.py`); how long quests take: the minutes played from accepting to handing in, one row per hand-in (`quest_times.csv`, see `questtimes.py`); where players die: the creature that killed them, their level, the place and the quests in their log, one row per death (`player_deaths.csv`, see `deaths.py`); searches that found nothing: their words, the game's language and the player's map, one row per search and player (`empty_searches.csv`, see `searches.py`; the coverage report lists the words searched most) |
| Players' contributions (`contributions/**/*.txt`) | The texts players send with the contribution mode, as copied from the game (one or more per file): the contribution Worker keeps each on the `contributions` branch, and `datagen.py contributions` (run weekly by `.github/workflows/contributions.yml`, which then opens a PR) copies the ones not here yet, at the same place | Places (NPCs, objects, dungeon entrances, guards' directions, graveyards) used only where at least 2 players agree, within a few yards, at the median of their points (`consensus.py`); an NPC who walks a route, when 2 players reported it on that map; our harvest wins. Kills, drops, quest items, objects opened, fishing pools, loot and skinning counts are added up (every player's); rare sightings grouped like NPCs; vendors' items, trainers' spells and quest texts need 2 players who saw the same (see `contributions.py`). Recent reports weigh more (#682): half every 90 days before the newest one, by the day in the file's name; when players disagree the heavier side wins, and a place whose reports are all older than those of a heavier one is left out (it moved). Written to `contributions/agreed/` (read next to `harvest/`) and `contributions/review.csv` (what only one player reported, or on a map of unknown size), both made again on every run (see `contributions.py`). With `--impact` (the weekly workflow), `impact.py` also writes `docs/impact/data.json`: what players added, by week and per player (#681) |

Never data from other addons' databases, emulator databases or wiki scraping
(see ARCHITECTURE.md, "Data sources"). wow-completionist-data (CC BY-SA 4.0)
is not used either: it is not reliable enough for Forever (many of its points
come from the wiki's pages of the current game version).

Tables per output:

- `Places.lua`: `AreaPOI` (enUS, esES, esMX), `UiMap`, `UiMapAssignment`;
  for subzones without a label, `AreaTable` (enUS, esES, esMX) and the
  terrain: each continent's WDT (`Map.WdtFileDataID`) and the root ADT file
  of each of its tiles, loose client files from wago.tools
  (`/api/casc/<FileDataID>?version=…`), downloaded one by one at least 1.5 s
  apart (about 45 minutes the first time for both continents). Only the area
  of each chunk is kept, in `.cache/<build>/terrain/<continent>.json`; a run
  that stops goes on where it was.
- `Dungeons.lua`: `Map` and `AreaTable` (enUS, esES, esMX), `UiMap`, `UiMapAssignment`, `LFGDungeons`, `ContentTuning`, plus `manual/entrances.csv`.
- `Services.lua`: the harvest (the client has no service NPCs nor mailboxes),
  plus `manual/services.csv` for services not harvested yet on a map (at least
  two public sources that agree, cited in each row).
- `Trainers.lua`: only the harvest, like `Services.lua`.
- `SpiritHealers.lua`: only the harvest (the client has no graveyard table).
- `MeetingStones.lua`: only the harvest (the stones are game objects the server places; clicking one gives no GUID).
- `Creatures.lua`: only the harvest (the client's `Creature` table has only pets),
  plus `manual/creature_names.csv`: typos in the game's own names, fixed by
  hand with their sources (the game's spelling still finds the creature).
- `Quests.lua`: only the harvest (`quests.csv`, see `quests.py`); each quest
  handed in also gets `play` (#678) from `quest_times.csv` and
  `player_deaths.csv`: median minutes, hand-ins, deaths, different players
  and the top killer (`questtimes.stats`).
- `Words.lua` (#679): every word of the game's names, normalized and hashed
  as the addon does, so the recorder tells a search that found nothing only
  when each word is known: the names of `ItemSparse`, `AreaTable`, `Map`,
  `AreaPOI`, `GameObjects` and `GroupFinderActivity` (enUS, esES, esMX) and
  the names recorded in the harvest (`npcs.csv`, `creature_kills.csv`,
  `creature_sightings.csv`, `quests.csv`), see `words.py`. About 18,000
  words, 150 KB.
- `Items.lua`: only the harvest (`item_drops.csv`, with the creatures' names of
  `Creatures.lua`'s sources), see `items.py`; where each item drops most by
  subzone (#680, `subzones.py`): the loot counts of the creatures found in
  each subzone of the terrain, with `AreaTable`'s names, each with the level
  range of its creatures and, for the rows the card shows, their places there
  (#720), and what skinning gives in rows of its own (#719); what drops inside a
  dungeon or raid has the dungeon as its source (#733: kind `instance`, at its
  checked entrance, with the loot counts of the creatures seen inside).
- `Transport.lua`: `TaxiPathNode`, `AreaTrigger`, `AreaPOI` (enUS, esES, esMX), `UiMap`, `UiMapAssignment`, plus `manual/transport.csv`.

`manual/transport.csv` lists the transport lines players ride, one row each:
its kind (`boat`, `zeppelin`, `skyship`, `tram`, or `none` for a path left out
on purpose, like Naxxramas'), its faction (`Alliance`, `Horde`, `Anyone`, or
`pending` while nobody has checked it: shown to anyone until then, and the
generator lists it; required for every line but `none`), its `TaxiPath` ID, or
for the tram the `AreaTrigger` IDs of its entrances. The client knows each
route and where it stops, but not what runs on it, whether players ride it nor
which faction does. A dock shared by lines of both factions is for anyone. The generator
reports a path with stops that is not listed (a new build's new line), and a
kind that does not fit the route's height (zeppelins and skyships fly, boats
stay at sea level).

`manual/roams.csv` flags NPCs who walk a route by hand (`npc`, `name`,
`sources`: who saw it walking and when, or public sources; required). The
harvest finds them too: it keeps every place an NPC was talked to (`seen` in
`harvest/npcs.csv`, added up across imports, each with the NPC's spawn from
its GUID: NPCs that share an ID, like every Ironforge mountaineer, are told
apart by it), and one NPC seen on one map in two places more than `FAR_YARDS`
(25) apart walks a route (`roams.py`). Their
services and trainers carry `true` at the end of their row, and MapScout shows
their point as approximate.

`manual/verified.csv` lists the entrances checked in the game. Only those get
a place on the map; every other dungeon or raid the group finder knows is still
written, with no place (uiMapID 0), and MapScout shows it as "entrance to be
confirmed". A point that is not where players walk in (the client's corpse
point is often the portal deep inside a cave) is worse than none.

`manual/*.pending.csv` (not committed) holds points waiting for their author's
permission. `--pending` adds them, for tests in the game only: never commit a
file generated with it.

## Harvesting dungeon entrances

Every entry into a dungeon or raid is a record of its own in
`harvest/entrances.csv`: the point is where the player stood just before the
loading screen (up to a few seconds before), so it changes a little with the
side of the portal they walked in by. The generator uses the average of an
entrance's records: entering two or three times, from either side, gives a
better point. For an instance with several doors (Dire Maul), write each
record's `wing` by hand after importing (a new import keeps it); the
generator reports the records of such an instance that have none, and leaves
them out.

## Harvesting city services

The quickest way to record a city: `/ms harvest on`, then ask a city guard for
each of its options, submenus too. The guard marks the place on the map, and
the harvest keeps it with the guard's words ("Banco de Forjaz") and the
client's language. Repair vendors are not among a guard's options: they are
recorded by opening their window. `services.py` knows the guards' words in
English and Spanish (`GUARD_WORDS`); the generator reports an answer it does
not know, so a new city or language is not missed.

Trainers come from the same guards ("Instructor de clases > Mago",
"Instructor de profesiones > Alquimia", "Instructor de armas"): `trainers.py`
knows those words and the names of the classes and professions. Riding
trainers are not among a guard's options: talking to one records the skill its
window teaches ("Equitación"), which tells riding and profession trainers
apart (a class trainer's window teaches its schools, not its class, so those
come only from guards).

Guards do not know the other services either, so the harvest records them as
they are used: transmogrifiers and guild banks when their window opens (their
event, or the interaction manager's), quartermasters as vendors with the line
under their name (`title` in `npcs.csv`). Anvils and forges have no window:
stand next to one and type `/ms harvest here anvil` (or `forge`), which notes it in
`objects.csv` where the player stands.

## Harvesting quests

With `/ms harvest on`, every quest window is recorded (Core/RecorderQuests.lua):
offering a quest, accepting it, the turn-in windows, and the quests an NPC
lists when talked to. `datagen.py harvest` brings them into
`harvest/quests.csv`, one row per quest; importing again only adds what was
missing (a field, a giver or ender, a place, an objective's text), and an
objective's text loses the player's progress ("Boar Meat: 3/4"). Texts keep
`$N`, `$R` and `$C` for the player's name, race and class; a text seen by
characters of both sexes is kept twice (`other`, with `sexes`), and
`quests.gendered()` joins them with the game's `$g` marks. The pack's
`Quests.lua` is made from them (`quests.pack()`): per quest, what a quest
window shows (level, money, XP, rewards, choices, required items and money,
objectives, givers and enders) and, per language, its texts, with both sexes'
versions joined (the one seen when they can't be joined). Each giver and
ender talked to also gets one place (`npcSpots`, `objectSpots`, #784): on
the map it was seen on most, the middle of its x and its y (`quests.place()`),
so a quest is found where it is given without another source.

`npm run data` also counts the new pack for the site (`dev/tools/site/data_page.py` →
`docs/data/data.json`, #789): the home page's figures and the data page read it, and
GitHub fails when it isn't up to date.

A quest's `next` one is the quest its NPC offered right after the hand-in.
A quest started by an item can be done out of order, and that NPC then
offers the quest that should have come first, so `quests.fix_next()` checks
each `next` against the items (#714): when quest A starts with an item
(`ItemSparse.StartQuestID`) that drops from a creature quest B asks to kill,
B comes before A. A recorded `A → B` is left out; B, with no `next` yet, gets
A when B asks to kill just one of that creature (a named one: an item that
drops from any of many creatures, as Furlbrow's Deed, is no chain). The
generator prints each change.

The items received on accepting a quest (a delivery's letter) are its
`provided` items. The generator then joins, by item ID, every item a quest
asks for (its turn-in window's required items, the quests its loot was for,
or an item objective's name, matched with the names the item was looted
with) with the quests that give it, in `harvest/quest_item_sources.csv`:
`item`, `quest` that gives it, `how` (`accept`, `reward` or `choice`) and
`askedBy` (the quests that ask for it), see `questsources.py`.

## Harvesting where quest items drop

With `/ms harvest on`, looting an item that a quest of the log asks for is
recorded (Core/RecorderLoot.lua): the item, the quests, what it came from (a
creature, an object, or a container from the bags) and where. `datagen.py
harvest` brings them into `harvest/quest_item_drops.csv`, one row per item,
source and place (see `questitems.py`); importing again adds a known row's
missing quests and names. The generator then writes
`harvest/quest_item_areas.csv`: for each item and map, the points closer than
`AREA_YARDS` (50) to each other, from every source, make a group; a group of
at least 3 points is an area, its outline the convex hull of the points
widened by 5 yards, and a smaller group stays as points. They are for the
quest objective icons (#192); no pack category is made from them yet.

## Harvesting where creatures are killed

With `/ms harvest on`, each creature killed by the player, their pet or their
group is recorded (Core/RecorderKills.lua): its NPC ID, name, level, the kill
objectives of the log that name it (`quest:objective`) and where the player
stood; critters, totems, players and pets are left out. `datagen.py harvest`
brings them into `harvest/creature_kills.csv`, one row per creature and place
(see `creatures.py`); importing again adds a known row's missing quests,
names and level. The generator then writes `harvest/creature_areas.csv`, with
the same grouping as quest items (`AREA_YARDS`, outline widened by 5 yards,
fewer than 3 points stay as points), per creature and map, and the pack's
`Creatures.lua` from it: per creature, its names (per language, the spelling
most kills were recorded with), the quests that asked to kill it, its areas
(outlines) and its single points. A creature with no name is left out.

## Harvesting where items drop

With `/ms harvest on`, every item looted of common quality or better (and a
quest item of any quality: one that starts a quest, or one for a quest not
taken yet, as Forever's library books) is recorded (Core/RecorderLoot.lua):
the item, what it came from (a creature, an object, or a container from the
bags) and where; money is left out. The creature's name is not kept: its kill
(`creature_kills.csv`) has it, joined by the NPC ID and the place. `datagen.py
harvest` brings them into `harvest/item_drop_points.csv`, one row per item,
source and place (see `drops.py`); importing again adds a known row's missing
names. The generator then writes `harvest/item_drops.csv`, with the same
grouping as quest items, per item, source and map (a container from the bags
is one row without a map; a drop inside a dungeon or raid, #432, one row per
instance, without a map: the pack's source lists them as `instances`), taking in the quest items' points too (those
recorded before every drop was), and the pack's `Items.lua` from it (see
`items.py`): per item, its names (per language, the most common spelling),
the quests that asked for it, and its sources, each with its areas and single
points; next to them the names of the creatures (from their kills, typos
fixed, else the name a quest item's loot told) and of the objects (the name a
quest item's loot told). An item with no name is left out.

## Harvesting what vendors sell

With `/ms harvest on`, opening a vendor's window records what it shows
(Core/RecorderStock.lua): per item, its price in copper, how many one purchase
gives, whether the vendor has only some in stock (`limited`) and whether it is
paid with something else than money (`extended`: tokens, marks, without that
cost). What a vendor shows depends on faction, reputation and the window's
filter, so it is what was seen, never a full list. `datagen.py harvest` brings
it into `harvest/vendor_items.csv`, one row per NPC and item, adding up every
import and keeping the highest price seen (a reputation discount lowers it);
the vendor's name and place are in `npcs.csv`. The pack's `Items.lua` takes each
row as a vendor source of its item (see `items.py`), placed and named from
`npcs.csv`; an item only sold is named from the client's `ItemSparse` table.

## Outputs

Each file starts with "Generated … Do not edit", the build and its date, and
the sources. Same inputs, same text: rows are sorted and coordinates rounded the
same way, so a new build only changes the lines that really changed.

Positions are integers 0–10000 on a uiMapID. Zone maps are rectangles that
overlap their neighbours: a point is stored on its zone only when a single zone
map holds it, else on the continent map, and the addon finds its zone in the
game (`ns.PlaceOnMap`).

- `Places.lua`: towns and camps, and named places (the names the world map
  writes, where it writes them; a name is kept once per map). Not every subzone
  is there: some names are part of the map's art. Those come from the
  terrain (`areas`, by AreaTable ID, with their names in `areaNames`): the
  subzones of both continents whose name is not a place, a map or an
  instance already, at the chunk of their biggest piece of ground farthest
  from any other area (inside the subzone, near its middle), stored on
  their zone's map (the AreaTable parent: no guessing at a border). The open sea
  next to each coast is a subzone too, and is left out (`SEAS`).
- `Dungeons.lua`: dungeon and raid entrances (where the corpse of a player who
  dies inside goes), their kind, recommended level and names, and the other
  name players use where the instance's area (AreaTable) has another one
  ("The Temple of Atal'Hakkar" for "Sunken Temple"). Instances without
  that point (Forever's new ones, Naxxramas, Caverns of Time) come from
  `manual/entrances.csv` when there are public sources for them, and later from
  the harvest mode (#40).
  An instance with several doors (Scarlet Monastery's four wings, Stratholme's
  two gates, Dire Maul's three wings: a single instance map each in this
  client) has one row per door in `manual/entrances.csv` and in
  `manual/verified.csv`, with its `wing` (`WINGS` in `dungeons.py`). The doors
  go in `doors` and replace the single entrance; MapScout shows each one as
  its own result, "Scarlet Monastery (Library)".
  Raids with no door outside, entered from inside a dungeon (Molten Core,
  Blackwing Lair: `VIA` in `dungeons.py`), go in `via`: MapScout puts them on
  that dungeon's entrance and says they are entered from it.
  Instances inside a place with more than one way in (Blackrock Mountain, from
  Searing Gorge or the Burning Steppes: `HINTS` in `dungeons.py`) go in
  `hints`: MapScout tells the ways in in their note, and in the note of the
  raids entered through them. They keep a single point until the other way in
  is checked (in the game or from contributions); then each one becomes its own
  result.
- `Transport.lua`: the docks of boats, zeppelins and skyships (the stops of
  their routes in the client) and the two entrances of the Deeprun Tram, each
  with the docks it goes to, named after the town or capital next to it (none:
  the addon names it after its map), and the faction that rides it (MapScout
  leaves out the other faction's). Stops of one kind at the same pier are one
  dock with every destination.
- `Services.lua`: banks, auction houses, inns, mailboxes, stable masters,
  repair vendors, barbers, guild masters and battlemasters, per map, with the
  faction that can use them (none for mailboxes) and the name of the place as
  the game wrote it, in the language it was harvested in. Battlemasters also
  say their battleground (the guard's submenu, `BATTLEGROUNDS` in
  `services.py`), one point each. For one service on one map, the places a
  guard gave win over the NPCs talked to (they stand inside); every mailbox
  opened adds up. `npcs` keeps every service NPC talked to by name, in the
  language recorded (#400): MapScout names the places near them after them,
  with or without QuestieDB. A place found by talking to its NPC has no place
  name of its own: the NPC's names it.
- `Trainers.lua`: class, profession, riding and weapon trainers, per map, with
  what they teach (class token or profession), the faction and the place's
  name, as in `Services.lua`. The guard's place wins over the NPC talked to.
  `npcs` keeps every trainer talked to by name, title and faction: MapScout
  tells from the title what they teach (as with the player's own records),
  names the places near them after them, and adds a place of its own for one
  with none near.
- `Spells.lua`: each spell a trainer was seen teaching (`spells.py`, #542):
  the item a recipe makes, its trainers with the level, skill rank and cost
  they ask, and the vendors that sell an item teaching it (client tables
  `ItemEffect` and `ItemXItemEffect`), with those NPCs' points, factions,
  names and titles. No spell names: the client has them.
- `SpiritHealers.lua`: one spirit healer per graveyard, per map (`graveyards.py`).
- `MeetingStones.lua`: one point per meeting stone, per map, with the group finder activities it opens (`meetingstones.py`; clicks within 0.01 of each other are one stone, their average).
  Records on the same map within 0.02 of each other are one graveyard; its
  point is the average of its deaths (`GetDeathReleasePosition`, exact), or of
  the spirit healers talked to when it has none.
