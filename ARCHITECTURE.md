# MapScout architecture

How MapScout is built and why. Every issue that adds code should fit this document; when a decision changes, this document changes in the same pull request.

MapScout is a light search bar built into the world map (`WorldMapFrame`) of World of Warcraft. It targets **WoW Forever** first (`## Interface: 16001`); Retail and Classic come later (milestone 4.0).

## Principles

- **Map-only, zero bloat.** MapScout only searches things that have a place in the world map. No general launcher features.
- **Core without data: everything is a provider.** MapScout itself is the search engine, the bar and the options. Every result comes from a provider: built-in ones (geography, travel, services, quests, coordinates…) and any other addon's. Built-in providers use **only the public `MapScoutAPI`**: if the public API is enough for our own data, it is enough for anyone.
- **Integrations are built by the integrating addon.** MapScout never ships code for a specific addon. An addon that wants to add results or actions (e.g. Bridge: its stops, "Add to route") registers itself. Optional adapters for popular addons that don't integrate themselves are separate modules (milestone 3.0).
- **Nothing disabled is loaded.** A disabled provider or category is never loaded, indexed, queried or listening to events, and its static data pack is never loaded.
- **Taint-free.** Only MapScout's own frames; `hooksecurefunc`/`HookScript` only on scripts the frame already handles; never write fields or methods on Blizzard frames, never add to Blizzard tables (`UISpecialFrames`, map data providers, `AcquirePin`).
- **Detect capabilities, not versions.** `ns.Caps` says which APIs exist in the running client; Retail and Classic support is new data and providers, not branches in the code.
- **Lua 5.1 limits.** Small files, one module each; at most 200 `local` variables in a file's main chunk (internal sections in `do … end` blocks).

## Folder structure

```
MapScout/
  MapScout.toc                 # Interface 16001 (Forever). Later: one .toc per flavor
  Locales/
    enUS.lua                   # L["KEY"] base; missing keys fall back to English
    esES.lua                   # Spanish, also used for esMX
  Core/
    Init.lua                   # namespace ns, event dispatcher, /mapscout and /ms
    Caps.lua                   # which C_* APIs and features exist in this client
    DB.lua                     # SavedVariables, defaults, schema version + migrations
    Util.lua                   # text normalization, coordinates, map helpers
    RecorderQuests.lua         # the recorder's quest moments: offered, accepted, handed in, in the log (see Data sources)
    RecorderLoot.lua           # the recorder's loot moments: where quest items and any other item drop (see Data sources)
    RecorderKills.lua          # the recorder's kill moments: where creatures are killed (see Data sources)
    Recorder.lua               # the moments the game tells where something is (talking to a service NPC,
                               # a mailbox, entering a dungeon, dying, a guard's directions); stores nothing
    PackCheck.lua              # whether the data pack already has what the contribution mode recorded
    Contribute.lua             # contribution mode: the player turns it on or off (/ms contribute), it keeps
                               # what the recorder notices and the pack lacks, with an anonymous ID
    ContributeExport.lua       # what the contribution mode sends, as text in a fixed format
    ContributeAsk.lua          # asking the first time whether to help: when, and what each answer does
  Search/
    Query.lua                  # splits the text into @filters, handler matches and free text
    Index.lua                  # static entries, normalized once, per-provider buckets
    Engine.lua                 # matching (exact/prefix/substring/fuzzy), scoring, result cap
    Merge.lua                  # one row for the same place coming from several providers
    Ranking.lua                # favorites, aliases, frequency, recency
    Cache.lua                  # live results per provider and uiMapID, event invalidation
  API/
    Registry.lua               # providers, categories, query handlers, actions, enabled state, cost
    MapScoutAPI.lua            # the public global MapScoutAPI (thin, versioned layer over Registry)
    Discovery.lua              # providers declared in other addons' .toc (## X-MapScout-Provider)
  Providers/                   # built-in providers, registered through MapScoutAPI only
    Coordinates.lua            # query handler: "45.2, 67.8", "45 67", "Elwynn 42 65"
    Geography.lua Instances.lua Taxi.lua Transport.lua Services.lua Trainers.lua SpiritHealers.lua Gathering.lua Quests.lua
    AreaPOI.lua Vignettes.lua Portals.lua
  UI/
    Map.lua                    # MapScout's layer over the map area, map hooks, open/close/change events
    SearchBar.lua              # edit box + gear button anchored to WorldMapFrame
    Results.lua                # pooled rows, groups "In this zone" / "Elsewhere"
    Preview.lua                # hover marker on the map canvas (own frames)
    Menu.lua                   # right-click menu (MenuUtil) and row action buttons
    Waypoint.lua               # C_Map.SetUserWaypoint + super-track, optional TomTom
    CopyWindow.lua             # generic window: a text to copy and the address of a page to paste it in
    ContributeWindow.lua       # sending contributions: the copy window with the export, the chat link
    ContributeView.lua         # what was saved, readable, by group (sent or not), and its chat link
    ContributeAsk.lua          # the window that asks the first time: what is kept, what never, two buttons
  Adapters/                    # other addons read at runtime (QuestieDB...), inert when absent
    QuestieDB.lua              # available quests
    QuestieDBServices.lua      # services and trainers, handed to Services and Trainers (stopgap)
    QuestieDBSpiritHealers.lua # spirit healers, handed to SpiritHealers (stopgap)
    GatherMate2.lua            # mining veins and herbs, handed to Gathering (stopgap)
  Options/
    Panel.lua                  # Settings canvas category (fallback if missing)
    Contribute.lua             # the checkbox that turns contributing on or off, the buttons to send and to see it
MapScout_Data_Forever/         # LoadOnDemand static data packs (data-only providers), one file per category

dev/tools/                     # data generators (not packaged, not checked)
spec/                          # unit tests (busted), not packaged
```

**Load order** in the `.toc`: Locales → Core → Search → API → built-in providers → UI → Options. LoadOnDemand modules are loaded by MapScout when needed (see *Static data*).

## Providers

A provider is anything that adds results. All of them, ours and other addons', go through the same registry (`API/Registry.lua`) and get the same treatment: a toggle in the options (with sub-toggles per category), `@` filter words, ranking, merging, actions and cost measurement.

| Kind | How it gives results | Examples |
|---|---|---|
| **Pushed entries** | `provider:SetEntries(list)` whenever its data changes; MapScout indexes them lazily | Bridge's stops, static data packs |
| **Live** | `Collect(ctx, add)`, called only while enabled, with the map open and a search running; cached per uiMapID until `Invalidate` or an event | Quests, area POIs, vignettes, flight paths |
| **Query handler** | Recognises a format in the typed text and produces results or filters | Coordinates |
| **Data-only** | A declarative table, no code (`RegisterDataProvider`) | Community data addons |

- **Discovery.** Addons can declare `## X-MapScout-Provider: <id>` in their `.toc`. MapScout reads it with `C_AddOns.GetAddOnMetadata`, lists them in the options before they load and loads LoadOnDemand ones only when enabled.
- **Merging.** Results for the same place from several providers (same map, close position, same NPC/object or similar name) become one row with both sources and both providers' actions.
- **Cost.** Each provider's time per search and approximate memory are measured (`debugprofilestop`, `/ms diag`, options). A provider over its budget is skipped for that keystroke and retried after the debounce; one provider can never freeze the search.
- **On and off.** `OnEnable` runs when a provider is turned on, also at login: that is where pushed providers call `SetEntries` (entries set before login are applied first). A disabled provider keeps nothing: its entries are dropped and `SetEntries` is ignored until it is on again. Only choices that differ from `defaultEnabled` are saved.
- **Validation.** A bad spec (no name, bad id or field types) raises a clear error to the registering addon. Bad entries (no id or name, coordinates outside 0–1, unknown category) are skipped and reported once per provider through the game's error handler.
- **Errors.** Every call into a provider or action runs in `xpcall`; after 3 errors in a session the provider is disabled for the session (not saved) and reported once in chat.
- **Internal listeners.** The index, the cache and the options follow the registry with `ns.Registry.Listen` (`registered`, `toggled`, `entries`, `invalidate`, `removed`). `/ms debug providers` lists every provider with its state, entries, errors and `@` words.
- **Inside another provider.** A provider can declare `parent = "<provider id>"`: the options show it after that provider's categories, with its own categories under it, and the outer checkbox turns both on or off (as a group's does); that provider's `@` word selects it too. Each keeps its own toggle, data and loading. Trainers use it to be one more kind of service: inside Services, found with `@service`, while their pack still loads only when Trainers is on.
- **Settings.** A provider can have on/off settings that change what it gives (`Registry.AddSettings`, internal for now, not in the public API), shown in the options after its categories and greyed while it is off; only values that differ from the default are saved (`options.settings`), and the provider rebuilds when told (`setting`). The QuestieDB adapter uses them for which available quests to show: high-level (also the ones not takeable yet), gray, seasonal and repeatable, all off by default as in Questie. Seasonal quests show only while their holiday is on, read from the game's calendar (Forever's holiday IDs from its `Holidays` table mapped to QuestieDB's holiday sorts); quests of QuestieDB's generic "seasonal" sort never show. Book quests (started at an object and at an NPC who also finishes it, the rule that places them at the book) are the adapter's one category, "Books" (`@book`); the other available quests have no category, so they show whenever the provider is on.
- **Actions.** Any addon can add actions to **any** result (`RegisterResultAction`): menu entries, optional row buttons and submenus (e.g. Bridge: "Add to current route", "Add to a saved route").

The full public contract (functions, result fields, events, versioning) is in `API.md` (#70); the agreed design is in epics #95 and #7.

### Result fields (summary)

`id` and `name` are required; `mapID`, `x`, `y` (uiMapID and 0–1 coordinates) for anything that has a place. Optional: `category`, `subtitle`, `keywords`, `icon`, `weight`, `data` (opaque, for the provider's own actions). An NPC who walks a route sets `roams = true` (its point is one spot of the route: the row says the position is approximate) and, when known, `route`: a list of paths, each on a map, with its points as `x1, y1, x2, y2…` (`{ { mapID = 1455, points = { 0.2, 0.3, 0.25, 0.3 } } }`). The map draws the part of the route on the open map instead of the pin, or, with no route there, a big soft circle without the pin. Something that may be at any of several points (a mining vein, an herb: it appears at one of them and moves) sets `spots`, the same shape as a route but with at least one point per map (`{ { mapID = 1429, points = { x1, y1, x2, y2… } } }`), and its own point at one of them: the map draws every spot on the open map as a small pulsing dot instead of the pin (with `spotIcon`, the entry's own icon for them; else a golden star), the row says how many there are, the tooltip says it may not be there now, the distance is to the nearest spot, and the game's pin (when the player wants it) goes on the nearest spot. MapScout adds `provider`, `zoneName`, `continentID` and a stable `key` used by favorites, aliases, blacklist and frequency. Results handed to other addons are copies.

## Search pipeline

```
OnTextChanged
  → debounce (~150 ms, restarted on each key)
  → Query: @filters, query handlers (coordinates…), free text tokens
  → enabled providers only
  → Index (pushed/static entries) + Cache[provider][uiMapID] (live entries)
  → Engine: score (exact > prefix > word prefix > substring > fuzzy)
  → Merge duplicates
  → Ranking: favorites > aliases > frequency/recency > text score
  → cap (default 50)
  → Results: "In this zone" first, then "Elsewhere" by continent → zone
```

- **Normalization once.** Each entry's text is normalized when indexed (lowercase, accents removed, punctuation and apostrophes ignored), never per keystroke.
- **Narrowing.** If the new query extends the previous one, only the previous candidates are filtered.
- **No `OnUpdate`.** Live providers are refreshed by events (throttled when bursty) and only while the map is open.
- **No new frames while typing.** Result rows come from a pool.

## Data sources

In this order of preference (research and links: #104):

1. **Live game APIs** — nothing stored. `C_Map` (map tree, subzone names), `C_EncounterJournal.GetDungeonEntrancesForMap`, `C_TaxiMap`, `C_QuestLog`, `C_AreaPoiInfo`, `C_VignetteInfo`, later `C_TaskQuest` (Retail). Every live provider checks `ns.Caps` first and is hidden from the options when its API is missing.
2. **The Forever client's own data files** — DB2 tables of one exact Forever build, downloaded as **wago.tools' CSV exports** (`/db2/{table}/csv?version=…`; its `robots.txt` and `/llms.txt` allow them, not the browsing pages) by the generator in `dev/tools/datagen` (#38). Maps, areas, flight nodes, instances. `QuestV2` only has quest IDs, no titles.
3. **Our in-game harvest mode** — NPCs and objects recorded when interacting with them (#40): services, quests, Forever-only content.

   The moments are noticed by `Core/Recorder.lua`, shared by the development harvest mode (`Debug/Harvest.lua`, not in the released zip), the released contribution mode (#172) and learning places while playing (#212). It stores nothing and listens to no event until one of them starts it (`Recorder.Start(owner, fn)`, `fn(kind, record, why)`); each keeps what it gets in its own way, with the shared helpers to join NPCs (`AddNPC`, `AddSighting`) and guards' directions (`AddDirection`).

   **Quests** (`Core/RecorderQuests.lua`, #231): Forever's client has almost no quest data (`QuestV2` lists 6,626 IDs without titles; `QuestPOIBlob` 57 rows, `QuestLine` 3), so quests are recorded in the game, by the harvest and the contribution mode. The recorder tells a `quest` moment when a quest is offered (`QUEST_DETAIL`: texts, rewards, the giver: an NPC with its spawn, an object, or the bag item that starts it, without a place), accepted (`QUEST_ACCEPTED`, from the quest log: level, suggested group, frequency, repeatable, tag, elite, dungeon, raid, timed, each objective's type and amount), asked for at the turn-in (`QUEST_PROGRESS`: progress text, required items and money, the ender) and handed in (`QUEST_COMPLETE`: completion text, rewards, the ender); also the quests an NPC lists in its gossip window or its quest greeting (`GOSSIP_SHOW`, `QUEST_GREETING`: givers, and enders of the quests in the player's log), an exchange the NPC asks for straight away without the quest in the log (it gives the quest too), the next quest (offered by the same NPC within `NEXT_WINDOW` seconds of a hand-in) and a repeatable quest (offered or asked for again after a hand-in in the same session: the game does not flag repeatables as done). Rewards and required items are IDs and counts (names, quality and icons come from the game by ID), spells their IDs (`C_QuestInfoSystem.GetQuestRewardSpells`). Checked in the game: Forever lacks `GetRewardSpell`, `GetNumRewardSpells`, `GetSuggestedGroupNum` (the log's `suggestedGroup` instead), the global `GetQuestTagInfo` (`C_QuestLog.GetQuestTagInfo` instead) and reward currencies; while the window asks for items it still holds the last quest's rewards, so rewards are read only where the window shows them; the quest log's level is the quest's own even when it is marked as scaling. Nothing about the player is kept: the player's name, race and class in the texts become `$N`, `$R`, `$C`, and an objective's text loses the player's progress ("Boar Meat: 3/4" is "Boar Meat"; read again a moment later when the item's name had not loaded). Some words change with the character's sex and the game gives them already chosen ("chico"/"chica"), so each text keeps the sex of the character who saw it, and the same text seen by the other sex is kept apart: the generator joins both with the game's `$g` marks (`quests.gendered`). `Recorder.AddQuest` keeps one record per quest: seeing it again adds only what was missing (a field, a giver or ender, a place of one); being offered the same quest by the same NPC adds nothing. When the recorder starts (logging in, or contributing or the harvest turned on), the quests already in the player's log are told as accepted too (`Recorder.RecordLog`, `scan = true`), so quests taken before MapScout or before contributing are not lost until they are handed in: at the first `QUEST_LOG_UPDATE` or `SCAN_DELAY` seconds later (an empty log waits for the next update), never in combat, with the rewards the log gives (`GetQuestLogReward*`, where the client has them; checked in the game: Forever has them, and `GetNumQuestLogChoices` needs the quest ID; the log is already loaded at `PLAYER_LOGIN`). They have no giver nor place (a later offer, progress or turn-in adds them), a quest already kept adds nothing, and they show no chat line. The generator brings them into `harvest/quests.csv`, ready for a quests category (showing them is another issue).

   **Quest items** (`Core/RecorderLoot.lua`, #239): when a loot window opens (`LOOT_OPENED`), each item that a quest of the player's log asks for is told as a `questitem` moment: the item's ID (from its link) and name, the quests that ask for it, what it came from (`npc`, `object` or `item`, with its ID, from the GUIDs `GetLootSourceInfo` gives; without it, the dead target) and where the player stood (none for a container from the bags). A quest asks for an item when an objective of type item has its name (the objective's text without the progress: Forever's objectives give no item ID) or when the quest's progress window asked for that item ID earlier in the session. Checked in the game: `GetLootSourceInfo` gives a creature's or an object's GUID, also in combat; the game flags quest items in `GetLootSlotInfo`; `GetItemInfo` does not exist; a container opened from the bags (or an item disenchanted) has an `Item` GUID that does not say which item it is, so it is kept only where `C_Item.GetItemIDByGUID` tells it. `Recorder.AddQuestItem` keeps one record per item, source and place: a loot within `PackCheck.YARDS.questitems` of a kept one adds only the quests it lacked, a farther one is a new point, so an item looted many times leaves a spread of points for the generator to turn into areas. No counts, drop rates, times nor anything about the player. The generator brings them into `harvest/quest_item_drops.csv` and groups each item's points on a map into areas (`questitems.py`: points closer than `AREA_YARDS` to each other, from every source; 3 or more make an area, the convex hull widened by `MARGIN_YARDS`, fewer stay as points) in `harvest/quest_item_areas.csv`, for the quest objective icons (#192).

   **Kills** (`Core/RecorderKills.lua`, #241): addons have no combat log in Forever (`CombatLogGetCurrentEventInfo` is missing, and registering `COMBAT_LOG_EVENT_UNFILTERED` is blocked: the game offers to disable the addon). Forever has events of its own: `PARTY_KILL` (attacker's GUID, victim's GUID) for each kill by the player, their pet or their group, also in combat, and `UNIT_DIED` (victim's GUID) for any death nearby, also other players' kills (not used). At `PARTY_KILL`, the creature (a `Creature` GUID) is read from a unit that shows it, its nameplate (also when it is not the target) or the target: name, level and type; it is left out when no unit shows it (critters have no nameplate), when it is a critter, totem, non-combat pet or gas cloud (`Recorder.SKIP_TYPES`), a player, someone's pet, or can't be attacked, or when the game hides a value (`issecretvalue`). Who dealt the blow is not kept. In combat only that and the player's place are noted; at `PLAYER_REGEN_ENABLED` the kill objectives of the log are read and each kill told as a `kill` moment. A kill objective gives no NPC ID, only its text, so a quest is linked by name (`Recorder.ObjectiveNames`: the name alone, "Gromug", or the name and one word, "Defias Thug slain"), as `quest:objective`. `Recorder.AddKill` keeps one record per creature and place (within `PackCheck.YARDS.kills`), so a creature killed in many spots leaves a spread of points. No counts, times nor anything about the player. The generator brings them into `harvest/creature_kills.csv` and groups each creature's points on a map into areas as for quest items (`creatures.py`) in `harvest/creature_areas.csv`.

   **Item drops** (`Core/RecorderLoot.lua`, #242): the same loot window also tells, as a `drop` moment, every item worth noting, whatever quests ask for: of at least `Recorder.DROP_QUALITY` (1, common: poor items are left out), or a quest item of any quality (`GetLootSlotInfo`'s `isQuestItem`, or the quest it starts: Forever's library books); money and currencies have no item link and are left out. The quality is `GetLootSlotInfo`'s fifth value, or the link's `|cnIQ<n>:` colour. Each record has the item's ID and name, its source (as for quest items) and where the player stood, but not the creature's name: a `kill` record has it, joined by the NPC ID and the place. An item a quest asks for is told both as a `questitem` and as a `drop`. `Recorder.AddDrop` keeps one record per item, source and place (within `PackCheck.YARDS.drops`). No counts, drop rates, times nor anything about the player. The generator brings them into `harvest/item_drop_points.csv` and groups each item's points per source and map into areas as for quest items (`drops.py`) in `harvest/item_drops.csv`.

   **Inside instances** (dungeons, raids, battlegrounds, arenas) the recorder tells nothing but entrances (`Recorder.INSIDE_TOO`): the game most likely gives no position there; what can be recorded inside is #249.

   **Contribution mode** (`Core/Contribute.lua`, #172): off by default; the player turns it on or off from the options or with `/ms contribute on|off` (account-wide, in `MapScoutDB.contribution`). Once on, it starts the recorder by itself every session until turned off; turned off, it stops the recorder at once (no event is listened to unless the harvest mode is on too). What it keeps is as the harvest mode keeps it, one record per place and without times, with a random anonymous ID made the first time something is kept. `/ms contribute clear` forgets the records and the ID; on or off stays as it was. At login, one chat line says MapScout is loaded: while contributing is on it says how many records are not sent yet, ready to share (or thanks the player when none is); while off, it says how to turn it on. While on, the chat also says once each new location saved (a dungeon entered again by another spot, or one more service of a known NPC, is not new); `/ms contribute messages off` or a second checkbox silences those without turning it off (`quiet`, kept by `clear`), never the login line. Now and then the chat reminds the player to send what is new, with the same link as the login line (#219): after each hour of play (`Contribute.REMIND.every`, added up across sessions by a one-minute ticker that runs only while contributing: `played`; it starts again after a reminder and after «I sent it»), when at least one record is not sent (with none, nothing is said and the hour starts again); in combat it waits for the fight to end, and it never shows at login; `/ms contribute reminder off` or a third checkbox turns it off (`noremind`, kept by `clear`), and silencing the location lines does not. It keeps **only what the data pack lacks** (`Core/PackCheck.lua`): a service, trainer, mailbox, guard answer (matched by its name in the record's language), entrance or graveyard the pack has of the same kind within a few yards (`PackCheck.YARDS`: 10 for NPCs, objects and guard answers, 20 for entrances and graveyards, measured in world yards with `ns.Yards`) is not kept, nor what the pack never needs (flight masters, which the game gives while playing, and gossip). Vendors, with their title (it tells quartermasters apart), are always kept: the pack has none yet, and its own data should one day need no other addon. Without a pack, everything useful is kept. The pack's categories are built only for the check and released again unless a provider had built them. Each kind holds at most `Contribute.MAX` records (vendors apart from the other NPCs); when full, a sent one makes room. When the pack's version (its `.toc`) changes, a while after logging in, what it has gained is dropped, sent or not. In combat nothing is checked or kept: the moments wait for `PLAYER_REGEN_ENABLED`. **What is sent** (`Core/ContributeExport.lua`) has a fixed format, read by 2.0's generator: a header line (`contribution`, format version, anonymous ID, client language, pack version, client build) and one tab-separated line per record not sent yet (`npc`, `object`, `entrance`, `direction`, `graveyard`, `quest`, columns as the harvest's CSV files without times; a quest's line is followed by its texts, objectives, givers and enders, `questtext`, `questobjective`, `questwho`); a change is a new format number. **Sending** (#173): addons can't reach the internet, so the player copies a text and pastes it in our contribution page (a Google Form for 1.0, #220; its address, in English or Spanish, is `L.CONTRIBUTE_FORM_URL`). `UI/CopyWindow.lua` is a generic window with a text to copy, the address of a page and an optional confirm button (the problem report, #184, reuses it); `UI/ContributeWindow.lua` fills it with how many new records of each kind there are and the export wrapped by `Export.Wrap`: between `-----BEGIN MAPSCOUT 1 PLAIN|DEFLATE-----` and `-----END MAPSCOUT-----` (so a cut copy is noticed), compressed with raw Deflate (no zlib header: Python reads it with `zlib.decompress(base64.b64decode(text), -15)`) and in Base64 lines of 76 letters when the client has `C_EncodingUtil` and it is shorter. «I sent it» marks the records that were in the text as sent (`Export.MarkSent`; one recorded meanwhile stays new); closing does not. It opens with `/ms contribute`, the options' button and a link at the end of the login line (an `addon:MapScout:contribute` chat link, received through EventRegistry's `SetItemRef` callback, or a `hooksecurefunc` of `SetItemRef` where there is no EventRegistry: no Blizzard frame is touched). **Seeing what was saved** (#218): `UI/ContributeView.lua` opens the copy window without an address nor a button, with every record kept, sent or not, as one readable line (name, what it is, zone and coordinates; a sent one says so), grouped as the player thinks of them (services, trainers, mailboxes/anvils/forges, guards' directions, entrances, graveyards, quests) and with how many each group has and how many are not sent. It opens from the options and from a link (`addon:MapScout:saved`) at the end of `/ms contribute status`, followed by the link to share when something is not sent yet; the status also lists those counts. **Asking the first time** (#215): `Core/ContributeAsk.lua` asks the player, once per account, whether they want to help, in its own window (`UI/ContributeAsk.lua`): what is kept (where service NPCs, trainers, mailboxes, anvils and forges, dungeon entrances and graveyards are, guards' answers, quests, the client's language and the anonymous ID), what is never kept (player, realm or guild names, chat, times) and that nothing leaves the computer until the player sends it. It shows `Ask.DELAY` seconds after `PLAYER_ENTERING_WORLD`, never in combat (it waits for `PLAYER_REGEN_ENABLED`, then the delay again) nor across a loading screen (`PLAYER_LEAVING_WORLD` calls it off until the next arrival), at most once per session; with nothing to ask it listens to no event. «Yes, help» turns contributing on, «Not now» (or closing the window) asks again with the next version of MapScout, only once (`Ask.LATER`); there is no «No» button. The answer is in `MapScoutDB.contribution.ask` (`consent`, `answer`, `later`, `version`; `clear` keeps it). Turning contributing on or off by hand (the command, the options: `Contribute.Choose`) is an answer too (off is never asked again), and someone contributing before the question existed counts as «Yes». **When what is kept changes, `Ask.CONSENT` goes up** and everyone is asked again («Not now» to the new question turns contributing off: what is kept now was not accepted).
4. **Single facts from public sources, by hand** — a point the client lacks (e.g. the entrance of a Forever dungeon) written in `dev/tools/datagen/manual/`, only when at least two public sources agree, each row citing them. Never another addon's list: data from an addon needs its author's written permission, and is credited.
5. **Other addons, only read at runtime** — never copied. **QuestieDB** (by the Questie team, GPLv3, a separate addon, supports Forever) for available quests (#83); its NPCs' waypoints are the route of a quest giver or service NPC who walks one (#179). **GatherMate2** (#251), for mining veins and herbs until our harvest has them (#252): only what it holds (imported from its own data addon, which has a Forever data set, or gathered by the player), read with its `GetNodesForZone` and `GetNameForNode`; we never load its data addon.

Not used: **[wow-completionist-data](https://github.com/danielalanbates/wow-completionist-data)** (CC BY-SA 4.0; Daniel, 29/11/2026: not reliable enough, many of its points come from the wiki's pages of the current game version, not Forever's), **Warcraft Wiki directly** (its text is CC BY-SA 4.0, but wiki.gg's terms forbid crawling, scraping and automated access; we'd need their permission), **Wowhead** (no public API, scraping is against its terms), **emulator databases** (licences incompatible with ours, and no Forever-only content), **other addons' databases** (their own licences).

**Licences.** The data packs use no CC BY-SA data now: they come from the client's tables, our harvest and single public facts. They are still a **separate module** (`MapScout_Data_Forever`), so a source with a licence of its own could be added later with its LICENSE and attribution, credited in the README (#88). MapScout's code keeps its own licence.

### Static data packs

What the client cannot tell us at runtime (NPC services, mailboxes and other objects, transport docks and destinations, portals and destinations, world bosses, subzone centres) lives in `MapScout_Data_Forever`, a LoadOnDemand addon with one file per category. The packs are data-only providers.

- Loaded with `C_AddOns.LoadAddOn` only when the first enabled category needs it; disabled categories are never built (`Core/Packs.lua`: `Packs.Get(name)` loads and builds once, `Packs.Release(name)` forgets it when its provider is turned off).
- The pack sets one global, `MapScoutDataForever`, whose `categories` are functions that return each category's table: a loaded pack costs only those functions until a category is asked for. `/ms diag` shows the memory of MapScout and of the pack, and the categories built.
- Shipped in the same zip as its own addon folder (`.pkgmeta` `move-folders`); its version follows MapScout's (release-please).
- Compact format per uiMapID, coordinates as integers 0–10000: `[1453] = { "bank", 6270, 7310, npcID, … }`.
- A position is stored on its zone map only when a single zone map holds it (zone maps are overlapping rectangles); else on the continent map, and the provider finds the zone in the game with `ns.PlaceOnMap`.
- Generated by `dev/tools/datagen` (see its README: inputs, build, how to run it again). The generated files are committed.
- Names: types from `L`; NPC and area names from the client when possible, with the English name stored as fallback.
- Files start with a "Generated, do not edit" header with the source build.

**Towns and named places** (`Places.lua`) are the names the world map writes (the client's `AreaPOI`), where it writes them. Subzones whose name is part of the map's art (Saldean's Farm, Jangolode Mine) have no such label: they come from the terrain. Every chunk of ground (about 33 yards) in the client's map tiles (ADT files, listed by each continent's WDT) says which subzone it belongs to; the generator downloads the tiles from wago.tools slowly, caches only that, and places each subzone not found yet at the chunk of its biggest piece of ground farthest from any other area (`areas` in the pack, by AreaTable ID, with the subzone's names from `AreaTable`). They are shown as named places too.

**City services** (`Services.lua`) come only from our harvest mode: the client has neither the service NPCs nor the mailboxes. The quickest source is a city guard: asked for a service, it marks the place on the map (a gossip POI), and the harvest keeps it with the guard's words and the client's language. Repair vendors and mailboxes are recorded by opening them. Barbers, transmogrifiers, guild masters and battlemasters come from the same guards (#47); a battlemaster is one point per battleground, named after it. Anvils and forges have no window: the harvest notes them where the player stands (`/ms harvest here anvil|forge`). Services not harvested yet on a map may come from `manual/services.csv`, single facts from at least two public sources that agree (the Orgrimmar transmogrifier); a harvested one on that map replaces them. Place names are shown only to players of the language they were harvested in; everyone else sees the service and its city. Until our data covers the world, the QuestieDB services adapter fills the gaps. It is not a provider of its own (where a service comes from is MapScout's business, not the player's): it hands its entries to Services (`Services.SetExtra`) and its trainers to Trainers, so one Services option and its categories turn both sources on and off; the kinds only it gives (quartermaster, vendor) are added to Services' categories when QuestieDB is installed (`Registry.AddCategories`, internal). It is built while Services or Trainers is on, and leaves out a service on a map where our pack has that service, so each city harvested moves to our data by itself, and the adapter can be removed once it adds nothing.

**NPCs who walk a route** (#179): the harvest keeps every place an NPC was talked to, with its spawn (the last part of its GUID: NPCs that share an ID, like every Ironforge mountaineer, are told apart by it); one NPC seen on a map in two places more than 25 yards apart (or flagged in `manual/roams.csv`) walks a route, and its service or trainer row in the pack ends with `true`. The provider sets `roams` on its entry, so the row says the position is approximate and the map shows a big soft circle instead of the pin (no route is known from the harvest).

**Trainers** (`Trainers.lua`) come the same way, and are shown inside Services in the options (`parent`); `@service` finds them too: guards mark class, profession and weapon trainers (the building, not the NPC); riding trainers are recorded by talking to them, with the skill their window teaches. Each result is named after what it teaches ("Mage trainer"), found by trainer, class and profession words in English and the player's language. The player's own class has its toggle and comes first (higher weight); other classes have a toggle of their own. Where our pack has any trainer on a map, the QuestieDB adapter leaves its trainers out there; elsewhere its trainers are in Trainers, in the category their title names ("Mage Trainer", "Instructora de herrería": class, other class, profession, riding, weapon), or in none when it doesn't say.

**Spirit healers** (`SpiritHealers.lua`, #208, #209) are a provider of their own, not a kind of service: a player who just died looks for the nearest graveyard, and `@service` should not list them all. Forever's client has no graveyard table (`WorldSafeLocs` is not in its DB2) and `C_DeathInfo.GetGraveyardsForMap` returns none, so they come from our harvest mode: on dying, `C_DeathInfo.GetDeathReleasePosition` names the graveyard the ghost will appear at (exactly; only while dead, and only asked on the continent's map, since a city's map leaves the graveyard outside it), and a spirit healer talked to as a ghost is noted where it stands. The generator joins the records of one graveyard into the `spirithealers` pack category. Until our data covers the world, the QuestieDB adapter (`Adapters/QuestieDBSpiritHealers.lua`) fills the gaps through `SpiritHealers.SetExtra`, as with services: its spirit healers (NPCs with the `SPIRIT_HEALER` flag, one result per spawn) are left out where our pack has a graveyard within `NEAR` on the same map, so each graveyard harvested moves to our data by itself. One result per graveyard, named "Spirit Healer" in the player's language, with its zone as subtitle and search word. Found with `@spirithealer`/`@graveyard` (`@angel`/`@cementerio`).

**Gathering** (`Gathering.lua`, #251): mining veins and herbs, also for players without Mining or Herbalism, in two categories, "Ore veins" (`@ore`, `@mena`) and "Herbs" (`@herb`, `@hierba`), inside the provider `@gathering` (`@recoleccion`). One result per kind of node and map ("Copper Vein", subtitle "Elwynn Forest"), with every point where it may appear as `spots`: a node appears at one of them and moves, so the map shows all of them, never a single pin. Neither the client nor QuestieDB has their places (QuestieDB knows the nodes' names, with no spawns), so our own data will come from the harvest (`gathering` pack category, `{ maps = { [mapID] = { ore = …, herb = … } } }`, #252). Until then, `Adapters/GatherMate2.lua` reads GatherMate2's nodes at runtime and hands them over through `Gathering.SetExtra`; the maps are the keys of its own saved tables (and its storage addons'), and a kind of node is left out on a map where our pack has that kind. Names are GatherMate2's, in the client's language, plus their English names from its translations as search words. It is built in small steps while Gathering is on, listens to GatherMate2's messages (node added, deleted, cleanup, import) only while on, and builds again a few seconds after one. Without GatherMate2 it does nothing; while there are no nodes, the provider's tooltip in the options says how to import them.

## Persistence

| SavedVariable | Scope | Contents |
|---|---|---|
| `MapScoutDB` | Account | `schema`, `options` (providers and categories, waypoint preferences, bar position and scale, result cap), `aliases`, `blacklist`, `favorites`, `frequency` |
| `MapScoutCharDB` | Character | `schema`, `history` (recent searches), per-character caches (e.g. known flight paths) |

`Core/DB.lua` merges defaults without overwriting user values and runs ordered migrations `migrations[n](db)` up to the current `SCHEMA` on `ADDON_LOADED`. Data from a newer, unknown schema is left untouched (read-only) with one warning.

## Integration with the world map

- MapScout's frames are parented to `WorldMapFrame` (or its border frame) and anchored; they adapt to the maximized and minimized map.
- Hooks: `OnShow`/`OnHide` of the map and `hooksecurefunc` on map changes. No `SetScript` on Blizzard frames (it would also wipe other addons' hooks).
- The hover marker and highlights are MapScout's own frames over the map canvas, not map pins. A route is MapScout's own frame of lines (`CreateLine`) on the canvas, scaled like the marker so the lines keep their thickness on screen.
- The search box never closes the map by accident (Esc clears, then loses focus) and keys typed in it never move the character.
- Destination: `C_Map.SetUserWaypoint` + `C_SuperTrack`, falling back to the parent zone when the map does not allow user waypoints; optional TomTom waypoint.
- Must work in combat and inside instances with no taint warnings (checked with `/console taintLog 1`).

## Localization

`Locales/enUS.lua` defines every text in `ns.L` (English base); `Locales/esES.lua` overrides what it translates for esES and esMX. A key missing everywhere shows the key itself. Both files load first in the `.toc`. Unit tests check that every `L.KEY` used in the code exists in English and that translations keep the same placeholders (`%s`, `%d`).

- `ns.KeyName("ALT")` / `("CTRL")`: modifier names as on the player's keyboard (Option and Cmd on Mac).
- `ns.Words(key)`: search words for a filter or category: the English list (`ns.W_EN`) plus the player's language (`ns.W`), lowercase, without repeats. English words always work in every language.
- Slash subcommands stay in English.

## Quality checks

- `npm run check:lua` — compiles every `.lua` with LuaJIT (syntax, 200-locals limit) and runs full luacheck (`.luacheckrc` lists the WoW globals in use).
- `npm test` — unit tests with busted (`spec/`). Every piece of pure logic (normalization, query parsing, matching and scoring, merging, migrations) has tests; `spec/helpers/wow.lua` loads addon files the way the game does and stubs the few WoW functions they need. What is visual is tested in the game.
- Both run in GitHub on every pull request; `main` requires them to pass.

## Forever client API

Audited in game (#20) on **WoW Forever 1.60.1 (build 71139)**, `toc=16001`, `WOW_PROJECT_ID=18`, esES client, from Ironforge, plus every zone of Kalimdor and the Eastern Kingdoms asked by mapID. The audit commands are kept in `dev/audit/` to repeat it on other clients (Retail, Classic: milestone 4.0).

**Summary:** the client is modern (Settings, MenuUtil, ScrollBox, user waypoints and super-track, `C_XMLUtil`, `C_AddOns`); only pre-Dragonflight globals are missing. But several live APIs exist and **return nothing** in Forever: dungeon entrances, area POI events, map links and world quests. That content needs static data.

`ns.Caps` (`Core/Caps.lua`) also has `flavor` (`forever`, `retail`, `classic`, from `WOW_PROJECT_ID`: only to pick data packs) and `build`; `/ms diag` prints them all.

| API / feature | Forever | `ns.Caps` flag | Notes |
|---|---|---|---|
| `Settings.RegisterCanvasLayoutCategory`, `RegisterAddOnCategory`, `OpenToCategory` | ✅ | `settings` | Options panel (#49). `InterfaceOptions_AddCategory` is **missing**: no fallback needed |
| `MenuUtil.CreateContextMenu` | ✅ | `menuUtil` | `EasyMenu` is **missing**; `UIDropDownMenu_Initialize` exists |
| Templates: `SearchBoxTemplate`, `InputBoxTemplate`, `UIPanelButtonTemplate`, `UICheckButtonTemplate`, `SettingsCheckboxControlTemplate`, `WowScrollBoxList`, `MinimalScrollBar`, `BackdropTemplate`, `TooltipBackdropTemplate` | ✅ | `searchBox` (only `SearchBoxTemplate`) | Checked with `C_XMLUtil.GetTemplateInfo` |
| `CreateFramePool`, `CreateObjectPool`, `CreateScrollBoxListLinearView`, `EventRegistry` | ✅ | — | |
| `C_Map` (`GetMapInfo`, `GetMapChildrenInfo`, `GetAreaInfo`, `GetMapGroupMembersInfo`, `GetMapInfoAtPosition`, world/map position conversion) | ✅ | — | Map tree: Azeroth (947) → Kalimdor, Eastern Kingdoms, Zephras Isle. Includes Forever-only zones (Mount Hyjal 2482, Shen'dralas 2652, Riverglen 2548, Blackspear Islands 2524) |
| `C_Map.SetUserWaypoint`, `CanSetUserWaypointOnMap`, `GetUserWaypointHyperlink`, `C_SuperTrack.SetSuperTrackedUserWaypoint` | ✅ | `userWaypoint`, `superTrack` | Waypoints allowed on zone, continent and world maps; chat link `\|Hworldmap:1455:5000:5000\|h` works |
| `C_Navigation.GetDistance` | ✅ | — | |
| `C_TaxiMap.GetTaxiNodesForMap` | ⚠️ partial | `taxi` | Works outside the flight window, but returns **all nodes of the continent** for a zone map (Kalimdor 38, Eastern Kingdoms 36), with positions relative to the asked map, and `state = nil` (known/unknown not available). Nodes must be assigned to their zone by position (cities overlap their zone, so a bounds check is not enough). Known nodes: cache on `TAXIMAP_OPENED` (#43) |
| `C_TaxiMap.GetAllTaxiNodes` | ⚠️ | — | Returns 0 outside the flight window |
| `C_EncounterJournal.GetDungeonEntrancesForMap` | ❌ empty | `dungeonEntrances` | Exists but returns **0 entrances in all 53 zones**: dungeons and raids need static data (#42). `EJ_GetInstanceInfo` exists |
| `C_AreaPoiInfo.GetAreaPOIForMap` / `GetAreaPOIInfo` | ⚠️ almost empty | `areaPOI` | Only capital city labels on continent/world maps and 4 POIs in the Blackspear Islands (no atlas). Little value in Forever (#77) |
| `C_AreaPoiInfo.GetEventsForMap` | ❌ empty | `areaPOIEvents` | 0 events in every zone |
| `C_Map.GetMapLinksForMap` | ❌ empty | `mapLinks` | 0 links: portals need static data (#80) |
| `C_VignetteInfo` (`GetVignettes`, `GetVignetteInfo`, `GetVignettePosition`) | ✅ (untested in the field) | `vignettes` | 0 vignettes in Ironforge, as expected in a city; to check near rares/treasures (#78) |
| `C_QuestLog` (`GetNumQuestLogEntries`, `GetInfo`, `GetQuestsOnMap`, `GetNextWaypoint`, `GetQuestObjectives`, `GetTitleForQuestID`, `IsComplete`) | ✅ | `questLog` | `GetQuestsOnMap` returns quest IDs (1 in Ironforge, 12 on the Eastern Kingdoms map). Old `GetNumQuestLogEntries`/`GetQuestLogTitle` globals are **missing** |
| `C_TaskQuest.GetQuestsOnMap` | ❌ empty | `taskQuest` | Exists, returns 0 (no world quests in Forever). `GetQuestsForPlayerByMapID` is missing |
| `C_Calendar` (`OpenCalendar`, `GetMonthInfo`, `GetNumDayEvents`, `GetDayEvent`, `GetHolidayInfo`) | ✅ | — | Checked for #147 (27/11/2026): holidays come as `calendarType = "HOLIDAY"` with the `Holidays` table ID as `eventID` (Hallow's End 324, Darkmoon Faire 263/264, Call to Arms 1840–1842...). Loaded in the background after `OpenCalendar` (`CALENDAR_UPDATE_EVENT_LIST`); only the current and next month have events |
| `C_AddOns` (`LoadAddOn`, `GetAddOnMetadata`, `IsAddOnLoaded`, `IsAddOnLoadOnDemand`, `GetAddOnInfo`) | ✅ | `loadOnDemand` | LoadOnDemand data packs and `## X-MapScout-Provider` discovery are possible |
| `C_Timer.NewTimer`, `debugprofilestop`, `GetAddOnMemoryUsage`, `UpdateAddOnMemoryUsage` | ✅ | — | Debounce and cost measurement |
| `WorldMapFrame` (`ScrollContainer`, `BorderFrame`, `BorderFrame.MaximizeMinimizeFrame`, `SidePanelToggle`, `SetMapID`, `GetMapID`, `pinPools`) | ✅ | — | |
| `TomTom` | ⚠️ | — | Present as a table when **Bridge** is loaded: Bridge defines a fake `TomTom` (`TomTom.isBridge`) when the real one is missing. Treat both the same (its `AddWaypoint` turns into a Bridge stop) |

### Services in Forever

According to Daniel (from playing it; not yet checked against data), Forever has all the services in the plan (confirmed again by Daniel for #47), so the static data packs cover them all: banks, auction houses, mailboxes, innkeepers, repair vendors, stable masters, class/profession/riding/weapon trainers, **barbers**, **transmogrifiers**, **crafting stations** (anvils, forges and others), **faction/reputation quartermasters** and **guild banks**. Barbers, transmogrifiers (only three: Stormwind, Orgrimmar and Dalaran), guild masters, battlemasters, anvils and forges are in `Services.lua` (#47). Forever has **no training dummies** in its cities (they came with Wrath of the Lich King; none found in Ironforge or Stormwind, 27/11/2026), so they are not offered. Guild banks are recorded by the harvest mode when met, with no trips on purpose; quartermasters come from QuestieDB's NPC titles at runtime. Retail-only services (Catalyst, crafting orders) are still left to 4.0. Forever-only services, if any, are added when found (harvest mode, #40).
