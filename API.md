# MapScout API

[English](#english) · [Español](#español)

## English

Other addons talk to MapScout through the global `MapScoutAPI`. Functions work with `:` or `.` (`MapScoutAPI:Foo(x)` is the same as `MapScoutAPI.Foo(x)`). The API is read-only and versioned: `MapScoutAPI.version` only goes up with incompatible changes. Check that `MapScoutAPI` exists before using it: MapScout is always optional.

This page covers adding your own results (providers), the fields of a result, following and driving the results list, searching and showing results, and adding actions and details to results. Using the API from your own addon is free and needs no permission.

### Providers

Every source of results is a provider, MapScout's own included: they all register through the same function and get the same treatment (a checkbox in the options, `@` words, ranking, actions).

| Function | Returns | What it does |
|---|---|---|
| `MapScoutAPI:RegisterProvider(id, spec)` | provider | Registers a provider. Its `id` must be its own: an id already registered, or a bad `spec`, raises an error. Before login the call waits and runs at login; the provider is returned at once. |
| `MapScoutAPI:UnregisterProvider(id)` | — | Removes it, with its results. |

`spec`:

| Field | What it does |
|---|---|
| `name` | Shown in the options and as the results' source. Required. Already in the player's language. |
| `description` | Its tooltip in the options. |
| `icon` | Texture path or file ID: its results' icon when an entry has none. |
| `filter`, `filterAliases` | Its `@` words (`"bridge"` → `@bridge`): a search starting with one shows only this provider. English always works; add the player's language as aliases. Words may be shared with other providers (`/ms debug providers` lists those shared). |
| `categories` | Sub-checkboxes: `{ { id, name [, filter] [, filterAliases] }, ... }`. An entry says its `category`. |
| `defaultEnabled` | `false` to start turned off. On by default. |
| `group`, `groupName` | Several providers under one checkbox (`group = "quests"`). |
| `parent` | Shown inside that provider in the options, and found by its `@` word too (`parent = "services"`). |
| `OnEnable` | `function()`: turned on, at login too. Push your entries here. |
| `OnDisable` | `function()`: turned off. Stop your events and drop your data. |

The provider it returns:

| Method | What it does |
|---|---|
| `provider:SetEntries(list [, opts])` | Its results, replacing the ones it had. MapScout keeps a copy of each entry, so you may change your tables afterwards. `opts.frozen = true`: no copy (half the memory, no pause with thousands of entries); then you never change that list or its entries again, and give a new list to change anything. Each entry is checked: a bad one is skipped with one warning. A list of more than 300 entries is checked in steps, and replaces the old one a few frames later. Ignored while the provider is off. |
| `provider:Invalidate([mapID])` | Tells whoever listens (`ListenProviders`, `"invalidate"`) that its data changed, on that map or anywhere. |
| `provider:IsEnabled()` | Whether the player has it on. |

A provider turned off keeps nothing: its entries are dropped and `SetEntries` is ignored until it is on again (then `OnEnable` is called). Its code runs safely: after 3 errors in a session it is turned off until the next `/reload`, with one chat line, and its row in the options says why (its last error). There are no live results asked per search: push your entries with `SetEntries` whenever they change.

### Result fields

What an entry of `SetEntries` can have. Events and actions give these back, plus `provider` and `key`.

| Field | What it is |
|---|---|
| `id` | String or number, unique in your provider. Required. |
| `name` | What the row says and what is searched. Required. |
| `subtitle` | The gray text after the name. |
| `keywords` | `{ "word", ... }`: more words that find it (other names, other languages). |
| `icon` | Texture path or file ID. |
| `mapID`, `x`, `y` | Its point: a uiMapID and coordinates from 0 to 1. Clicking the result goes there. Without them it is found but leads nowhere. |
| `category` | One of your `categories` ids. |
| `weight` | From 0 to 1, 0.5 by default: breaks close scores (higher first). |
| `details` | `{ "line", ... }`: shown in its tooltip and on its card. |
| `moreTooltip` | `function(tooltip, entry)`: lines of your own added when its tooltip or card is shown. |
| `route` | `{ { mapID, points = { x1, y1, x2, y2, ... } }, ... }`: paths drawn on the map when it is shown. |
| `spots` | Places where it may be (a vein, an herb): drawn as points, any of them. See "Places of areas and spots". |
| `areas` | Outlines where it is found (a creature): filled areas, or dots for a single point. |
| `points` | `{ { id, name, subtitle, icon, mapID, x, y }, ... }`: named places of the result (a route's stops), listed folded under it, or unfolded with `unfolded = true`. |
| `sources` | `{ { name, subtitle, icon, mapID, x, y, areas }, ... }`: where to get it (an item), listed under it; each source's place is optional. |
| `roams` | `true` for an NPC who walks around: drawn as a wide circle, not a pin. |
| `questID` | A quest's ID: "Show details" opens MapScout's quest window for it. |
| `origin` | Where its data comes from, shown last in its tooltip (your addon's name). `MapScoutAPI:WithOrigin` sets it for a whole list. |

### Events

| Function | Returns | What it does |
|---|---|---|
| `MapScoutAPI:RegisterCallback(owner, event, fn)` | `true`/`false` | Listen to an event. One function per owner and event: registering again replaces it. `false` for an unknown event, a missing owner or a missing function. |
| `MapScoutAPI:UnregisterCallback(owner [, event])` | — | Stop listening to one event, or to all of them. |

`fn(event, ...)` is called safely: an error in your function is reported and never breaks MapScout or other listeners. Tables you get are copies.

| Event | Arguments | When |
|---|---|---|
| `RESULT_HOVER` | `result` | The mouse, or the keyboard's selection, is on a result of the list. Told once per result. |
| `RESULT_LEAVE` | `result` | It left that result: it moved to another one, or the list closed. |
| `RESULT_CHOSEN` | `result` | The player picked a result (click, Enter or a recent search) and MapScout went there. Not told for a result without a place. |
| `RESULT_SHARED` | `result`, `place`, `channel`, `target` | The player shared a result with "Share with" in its menu and the chat message went out. `place` is the result's place, `{ name, mapID, x, y }` (for a result at many places, the one nearest to the player), also when the chat line carries no map pin (since 2.3 a quest goes as its quest link and a roaming creature as its zones); a result with no place isn't told; `channel` is `SendChatMessage`'s (`"PARTY"`, `"RAID"`, `"INSTANCE_CHAT"`, `"GUILD"`, `"WHISPER"`); `target` is the player whispered, else `nil`. Use it to send your own data along. New in MapScout 1.2: older versions return `false` when you register it. |
| `PROVIDER_TOGGLED` | `id`, `enabled` | A provider was turned on or off (by the player in the options, or off after failing). Only after `READY`: the ones turned on at login aren't told one by one. New in 1.2. |
| `READY` | — | MapScout is ready: saved data loaded and the calls made before login done. Told once per session, at login. If you register later, `MapScoutAPI:IsReady()` already says `true`. New in 1.2. |
| `MAP_SHOWN`, `MAP_HIDDEN` | — | The world map opened or closed. New in 2.1. |

`result` is the result's entry (`id`, `name`, `mapID`, `x`, `y` and the other fields its provider gave, such as `spots`) plus `provider` (the provider's id) and `key`.

#### Places of areas and spots

A result's `areas` (a creature's outlines, the dots of its spawns) and `spots` (where a vein may be) are lists of places. New in MapScout 2.0, a place can be compact: `MapScoutAPI:Area(mapID, points)` turns a map and its points `{ x1, y1, x2, y2, ... }` (0–1) into one string, a seventh of the memory, precise to 1/65535 of the map. MapScout's own results keep their places this way, so a place you get in a result may be a string: don't read it, pass it back. The table form `{ mapID = 1429, points = { x1, y1, ... } }` is still accepted, as before, and is the only one that may carry an `icon` per place.

| Function | Returns | What it does |
|---|---|---|
| `MapScoutAPI:Area(mapID, points)` | string or `nil` | A compact place. `nil` without a map (1–65535) or with an odd or empty list of points. Points outside 0–1 are taken to the edge. |

### Searching and showing results

New in MapScout 1.2. Before `READY` they do nothing (`Search` gives an empty list).

| Function | Returns | What it does |
|---|---|---|
| `MapScoutAPI:Search(text [, opts])` | list of results | The same search as the bar: the player's kinds turned on or off, `@` words, typos and typed coordinates. From two letters on, as the bar (MapScout 2.0): one letter with no `@` word nor coordinates gives an empty list. Each result is a copy, like the events' (`provider`, `key` and the entry's fields). `opts.mapID`: results in that map (or inside it) come first and have `inZone = true`, as the bar does with the open map. `opts.max`: how many (by default, the player's option). |
| `MapScoutAPI:ShowResult(result)` | `true`/`false` | Goes to a result as a click does: opens the world map on its map and shows the place (and the pins the player turned on). It isn't the player's choice: it isn't remembered and `RESULT_CHOSEN` isn't told. `result` is one from `Search` or an event (found again by its `key`), or any table with `mapID`, `x`, `y` (and `name`). `false` without a place, or in combat with the map closed (the game doesn't let addons open it then). |
| `MapScoutAPI:Open([text])` | `true`/`false` | Opens the world map with the search box focused; with `text`, it is put in the box and searched. `false` in combat with the map closed. |
| `MapScoutAPI:ShowQuestDetails(questID)` | `true`/`false` | Opens the world map on MapScout's card for a quest, as "Show details" does: live data for a quest of the player's log, else what is known. It also goes to the quest's place, highlighted as a click on its result does, when MapScout knows it. When the map was closed, this comes a moment later. `false` for a bad ID, or in combat with the map closed. New in 2.11. |
| `MapScoutAPI:QuestPlace(questID)` | `{ mapID, x, y, name }` or `nil` | Where to go now for a quest: the place its result stands at, the same one "Set route" on its card uses. For a quest of the player's log, where the game puts its objectives, or its turn-in once complete; for one with many places, the nearest to the player. `nil` for a bad ID, before `READY`, or when MapScout knows no place. Use it to send the player there with your own guide (or Bridge's `RouteTo`). New in 2.11. |
| `MapScoutAPI:DungeonQuests(instanceID, name)` | `{ { questID, title, level, faction, hint, repeatable } }` or `nil` | A dungeon's quests, all of them (also those the player hasn't got or has done), by the name the quest log puts them under: `GetInstanceInfo`'s name is the same. From our data pack and the player's own records, then other sources' (QuestieDB's) for what ours lack. `faction`: `"Alliance"` or `"Horde"` when only one has it, `nil` for both or not known; `hint`, its objective's text, and `repeatable`, to tell apart quests with the same title. `nil` when MapScout knows none, or before `READY`. `instanceID` is kept for later. Needs the quests turned on. New in 2.11. |
| `MapScoutAPI:QuestHowToGet(questID)` | table or `nil` | How a quest is got: `{ after = { { questID, title }, ... } }` (the quests before it, as its card's chain: our pack, then another source's) or `{ item = { itemID, name, from = { { name, id }, ... } } }` (started from an item, and a few creatures that drop it); `nil` when nothing is known. Kept once asked. New in 2.11. |

### Lighting up a result

| Function | Returns | What it does |
|---|---|---|
| `MapScoutAPI:HighlightPlace(mapID, x, y [, opts])` | `true`/`false` | Lights up the matching result of the open list, as a hover does: its row lit and its place shown on the map. `false` when the list is closed or nothing matches. One at a time: a new call replaces the last one. |
| `MapScoutAPI:ClearHighlight()` | — | Turns it off. |

`mapID`, `x` and `y` are a uiMapID and coordinates from 0 to 1. `opts` (optional):

| Field | What it does |
|---|---|
| `provider`, `id` | Your own result, by its provider and id. If it is not in the list, the place is used. |
| `yards` | How far a result may be from the point (10 by default, 50 at most). It is measured to the result's point or to the nearest of its spots. |

Lighting up a result does not fire `RESULT_HOVER`: only the player's own hover does, so two addons following each other never loop.

### Actions on results

| Function | Returns | What it does |
|---|---|---|
| `MapScoutAPI:RegisterResultAction(id, spec)` | `true` | Adds an entry to the right-click menu of every result it applies to. Registering the same `id` again replaces it. A bad `spec` raises an error. |
| `MapScoutAPI:UnregisterResultAction(id)` | — | Removes it. |

`spec`:

| Field | What it does |
|---|---|
| `text` | The entry's text: a string, or `function(result)` returning one (nil or `""` hides it for that result). Required. |
| `Run` | `function(result)`: what choosing it does. |
| `Submenu` | `function(result)` returning `{ { text = "...", Run = function(result) end }, ... }`: a submenu instead of `Run`. Hidden when it returns no entry. |
| `IsAvailable` | `function(result)`: return `true` to show it. Shown for every result when missing. |
| `order` | Lower first; 100 by default. |
| `provider` | A provider's id: the action is hidden while that provider is turned off. |
| `icon` | A texture path, file ID or atlas name (MapScout 2.3). On a result's card, an action with `order` 10 or less is shown as this icon at the right of the top bar, its text in the tooltip; without it, the game's waypoint pin. |

Each function gets its own copy of the result, as in the events, and runs safely. A row of an item's source (a vendor, a drop) gives `source = true` and `parent`, the item's result.

### Details of a result

New in MapScout 1.8. "Show details" in a result's menu opens its card in MapScout's side panel beside the map: what it is and where, an item's sources, the quests of the log that ask to kill a creature, and where its data comes from. Your addon can add sections to it.

| Function | Returns | What it does |
|---|---|---|
| `MapScoutAPI:RegisterResultDetails(id, spec)` | `true` | Adds a section to the card of every result it applies to. Registering the same `id` again replaces it. A bad `spec` raises an error. |
| `MapScoutAPI:UnregisterResultDetails(id)` | — | Removes it. |

`spec`:

| Field | What it does |
|---|---|
| `title` | The section's heading. Required. |
| `Lines` | `function(result)` returning `{ "line", ... }`: the section's lines. With no line, the section is left out for that result. Required. |
| `IsAvailable` | `function(result)`: return `true` to add it. Added for every result when missing. |
| `order` | Lower first; 100 by default. |

Each function gets its own copy of the result, as in the events, and runs safely: a function that errors is reported and its section left out, never the card.

### Helpers for providers

New in MapScout 2.1. What MapScout's own connectors use from inside it, so that one living in another addon needs only `MapScoutAPI`. Each one is the very function MapScout uses.

**Work in steps.** Long work (building thousands of entries) shares one budget per frame with MapScout's own, so several builds at once never freeze a frame.

| Function | Returns | What it does |
|---|---|---|
| `MapScoutAPI:FrameBudget()` | ms | How many ms of this frame's budget are left (0 or less: wait for the next frame). |
| `MapScoutAPI:SpendFrameBudget(ms[, who])` | — | Tells what a step used. `who`: the connector's name ("QuestieDB"); while its steps run, the results list says "Loading data from other addons…" on top, and about 2 s after its last step it is taken as finished. |
| `MapScoutAPI:RunInSteps(fn)` | job | Runs `fn` as work in steps: the first slice now, the rest in the next frames. |
| `MapScoutAPI:StepPause()` | — | Inside `fn`, in its long loops: lets the frame go when the slice's budget is spent. Never inside a `pcall` or a sort's comparator. Outside a job it does nothing. |
| `MapScoutAPI:StopSteps(job)` | — | Drops a job still running. |

**Words and names.**

| Function | Returns | What it does |
|---|---|---|
| `MapScoutAPI:Normalize(text)` | string | Text as the search compares it: lowercase, without accents nor punctuation. |
| `MapScoutAPI:Words(key)` | list | The search words of one of MapScout's keys (as `"SERVICES_BANK"`): English, plus the player's language. |
| `MapScoutAPI:LocalName(names [, locale])` | string or `nil` | From `{ [locale] = name }`: the player's language, a close one, English, or any. |

**Maps and places.**

| Function | Returns | What it does |
|---|---|---|
| `MapScoutAPI:FindMapByName(text)` | mapID, name | A continent or zone by (part of) its name. |
| `MapScoutAPI:Yards(mapA, xa, ya, mapB, xb, yb)` | yards or `nil` | The distance between two points (0–1) of two maps; `nil` on another continent or in an instance. |
| `MapScoutAPI:HasNear(name, mapID, x, y, yards [, except])` | `true`/`false` | Whether a provider turned on (other than `except`, your own id) already has a result of that name (compared without case nor accents) within `yards` of the point: leave yours out to show the place once. New in 2.3. |
| `MapScoutAPI:ResultNear(mapID, x, y, yards [, except [, only]])` | `true`/`false` | Whether a provider turned on (other than `except`; only `only`, when given) has a place, whatever its name, within `yards` of the point: the same place named another way. Places only: results at one point (not a creature's or an item's areas, nodes' spots nor quests). Fast (a grid per map, made again when results change). New in 2.3. |
| `MapScoutAPI:AreaMap(area)`, `:AreaSize(area)`, `:AreaPoint(area, i)`, `:AreaPoints(area)` | — | Read a place of `areas` or `spots`, compact or a table: its map, how many points, the i-th point (x, y), every point as `{ x1, y1, ... }`. |

**Quests.**

| Function | Returns | What it does |
|---|---|---|
| `MapScoutAPI:QuestDifficulty(questLevel, requiredLevel, playerLevel [, gap])` | key | How hard a quest is, as the quest log says it (`"impossible"`, `"verydifficult"`, `"difficult"`, `"standard"`, `"trivial"`). |
| `MapScoutAPI:QuestDifficultyColor(key)` | `{ r, g, b }` | The game's color for it. |
| `MapScoutAPI:QuestTrivialGap()` | levels | How many levels below the player a quest still gives experience. |

**Where results come from** (their tooltip says it): `MapScoutAPI:WithOrigin(entries, origin)` gives every entry without an origin this one (the same tables); `MapScoutAPI:JoinOrigins(a, b)` joins two.

**The data pack** (read only: never change what it gives): `MapScoutAPI:PackCategory(name)` builds a category once and returns it (or `nil` and why); `:ReleasePackCategory(name)` lets it go; `:IsPackCategoryBuilt(name)`.

**What is on**: `MapScoutAPI:IsProviderEnabled(id)`, `:IsCategoryEnabled(id, categoryID)`, `:IsMapShown()`.

**Developer checks**: `MapScoutAPI:AddDebugTopic(name, fn [, help])` adds `/ms debug <name>` (`fn(args)`), listed by `/ms debug`. New in 2.1.

### Adding to MapScout's providers

New in MapScout 2.1. An addon can add entries to MapScout's own providers instead of registering one of its own: its services join «Services», its creatures «Creatures», with the same options and `@` words. Each addon adds under its own source name, so clearing it (`nil`) leaves the others. MapScout's data pack still wins: where it has the same thing, the other source's is left out.

| Function | Returns | What it does |
|---|---|---|
| `MapScoutAPI:SetExtra(providerID, source, data [, load])` | `true`/`false` | What `source` has for that provider, or `nil` to clear it. `providerID`: `services`, `trainers`, `spirithealers`, `meetingstones`, `gathering`, `creatures`, `items`, `books`, `dungeons`, `knownquests` or `knownquestzones`. `data` has the provider's own shape: a list of entries for most; `{ [npcID] = { names, shaped, rank, levels } }` for creatures; `{ [itemID] = { names, sources } }` for items, with `load(itemID)` to work out sources later; `{ { questID, title }, ... }` for knownquests (titles only: the rest is asked when shown); `{ { questID, title, level, zone, faction, hint, repeatable }, ... }` for knownquestzones (each quest's zone, by the name the game gives it, and its side, for `DungeonQuests`; new in 2.11). `false` for an unknown provider, a missing source (or `"mapscout"`) or data that isn't a table. |
| `MapScoutAPI:SetNames(providerID, source, list)` | `true`/`false` | `services` and `trainers`: who gives each service where (`{ { category, mapID, x, y, name }, ... }`), so the places are named after their NPCs. |
| `MapScoutAPI:Covers(providerID, ...)` | `true`/`false` | Whether MapScout's data pack already has that: `(services, mapID, kind)`, `(trainers, mapID)`, `(spirithealers, mapID, x, y)`, `(meetingstones, mapID, x, y)`, `(gathering, kind, mapID)`. Skip yours there. |
| `MapScoutAPI:ItemVendorSource(npcID, name, mapID, x, y [, title])` | source | A vendor as a source of items: build it once and share it among every item it sells. |
| `MapScoutAPI:ItemDropSource(kind, id, name [, areas [, levels]])` | source | Where items drop: `kind` `"npc"`, `"object"` or `"item"` (a container), shared among every item too. |
| `MapScoutAPI:TrainerCategory(title [, ownClass])`, `:TrainerKind(title)` | — | A trainer by its title: its category in «Trainers», and what it teaches. |
| `MapScoutAPI:TrainerStyle(category)` | icon, weight | How «Trainers» shows that category (`"class"`: the player's own, first). |
| `MapScoutAPI:ServiceName(id)` | text or `nil` | A service's name in the player's language (`"bank"`, `"inn"`, `"vendor"`...). |
| `MapScoutAPI:ExtraEntry(providerID, ...)` | entry or `nil` | One entry made as the provider makes its own, so yours look the same: `spirithealers` (`id, mapID, x, y [, keywords]`), `meetingstones` (`id, mapID, x, y [, dungeons [, keywords [, also]]]`), `gathering` (`id, kind, mapID, name, points [, english [, icon]]`; `english`, the node's English name, also finds it in English and gives it the skill it needs, shown since 2.7). |

### Settings and changes

New in MapScout 2.1. A provider can have on/off settings of its own, shown in MapScout's options under its categories and saved by provider id (`"questiedb.lowLevel"`): keep your provider id and players keep what they chose.

| Function | Returns | What it does |
|---|---|---|
| `MapScoutAPI:AddSettings(providerID, list)` | `true`, or `false` and why | The provider's settings, replacing those it had: `{ { id, name [, tooltip] [, default] }, ... }` (`default`: `true` or `false`, else `false`). Names already in the player's language. |
| `MapScoutAPI:GetSetting(providerID, settingID)` | `true`/`false` | What the player chose, else its default. |
| `MapScoutAPI:AddCategories(providerID, list)` | `true`, or `false` and why | More categories for a registered provider (`{ { id, name [, filter] [, filterAliases] }, ... }`), as a connector that brings kinds the provider didn't have. |
| `MapScoutAPI:ListenProviders(owner, fn)` | `true`/`false` | `fn(what, providerID, ...)` on every change in providers: `"registered"`, `"toggled"` (enabled, and `"login"` when turned on at login), `"entries"`, `"categories"`, `"setting"` (settingID), `"invalidate"` (mapID), `"removed"`, and `"started"` (no provider id) once every provider on at login is on (new in 2.11). Unlike the `PROVIDER_TOGGLED` event, providers turned on at login are told too. One function per owner. |
| `MapScoutAPI:UnlistenProviders(owner)` | — | Stops it. |

### Answering MapScout's questions

New in MapScout 2.1. Some things MapScout shows come from whoever knows them: an NPC's title under a vendor, a creature's levels, who gives and takes back a quest on its card, which quests start at a book. MapScout asks; any addon can answer with `MapScoutAPI:SetLookup(source, question, fn)` (`fn` nil: stops answering). Returns `true`, or `false` for an unknown question, an empty source or `"mapscout"`.

The first source to answer wins, in the order they were given; our data pack still goes first where it has the answer. A function that fails, or answers with the wrong type, counts as not knowing. `source` is also the result's origin in its tooltip.

`MapScoutAPI:AskLookup(question, ...)` returns the first answer and the source that gave it (nil when nobody knows), so an addon can fill in only what the others don't know (new in 2.6). Answer with nil for what you don't know: an answer, even an empty one, stops the asking.

| Question | `fn(...)` | Answer |
|---|---|---|
| `questInfo` | `questID` | `{ title, level, lines = { objective lines } }` |
| `questWho` | `questID` | `{ givers = { { name, kind, id } }, enders = { ... }, requiredLevel }`; `kind`: `"npc"`, `"object"` or `"item"` |
| `objectQuests` | `objectID` | `{ questID, ... }`: the quests that start at that object |
| `npcTitle` | `npcID` | Its title, `"Tailoring Supplies"` |
| `npcLevels` | `npcID` | `{ lowest, highest }` |
| `npcSpot` | `npcID` | `{ mapID, x, y }` (0–1): one place where it stands |
| `creatureDrops` | `npcID` | `{ itemID, ... }`: the items it drops (a creature's card; new in 2.3) |
| `questBlocked` | `questID` | `{ reason = "race" \| "class" \| "level" \| "prerequisite", level = N }`: why the character can't take it, or nil (other known quests; new in 2.3) |
| `npcSells` | `npcID` | `{ itemID, ... }`: what it sells (an NPC's card, as a fallback for our own recorded stock; new in 2.5) |
| `questChain` | `questID` | `{ before = { questID, ... }, after = questID }`: the quests that lead to it and the next one (the quest card's chain, where our own data has no link; new in 2.6) |
| `questReputation` | `questID` | `{ faction = factionID, points = N }`: the reputation it needs, in the game's points (3000 is Friendly; new in 2.7) |
| `itemCount` | `itemID` | `{ { name, current, bags, bank, equipped, mail }, ... }`: each character who has the item and how many where; `current = true` for the one playing (an item's tooltip: *You have 3 (bags 2, bank 1)* and the others together; its card: each character; new in 2.9) |
| `auctionPrice` | `itemID` | `{ price = copper, days = N }`: the item's last auction price and how many days ago it was seen; `days = nil` when that was over 3 weeks ago (an item's tooltip and card: *Auction: 1g 20s · seen 2 days ago*; new in 2.9) |
| `itemDroppedBy` | `itemID` | `{ { name, id }, ... }`: a few creatures that drop the item (for `QuestHowToGet`; new in 2.11) |

Answer `nil` when you don't know. Keep the functions quick: they are called while a tooltip or card is shown.

### Example: Bridge

```lua
if MapScoutAPI then
    -- The player hovers a result: light up our stop on that spot
    MapScoutAPI:RegisterCallback("Bridge", "RESULT_HOVER", function(event, result)
        LightStopNear(result.mapID, result.x, result.y)
    end)
    MapScoutAPI:RegisterCallback("Bridge", "RESULT_LEAVE", function(event, result)
        LightStopNear(nil)
    end)
end

-- "Add to route ▸" in every result's menu, one entry per saved route
MapScoutAPI:RegisterResultAction("bridge-add-to-route", {
    text = "Add to route",
    IsAvailable = function(result) return result.mapID ~= nil and result.provider ~= "bridge" end,
    Submenu = function(result)
        local entries = {}
        for _, route in ipairs(SavedRoutes()) do
            entries[#entries + 1] = { text = route.name, Run = function(r) AddStop(route, r.mapID, r.x, r.y, r.name) end }
        end
        return entries
    end,
})

-- The player hovers one of our stops: light up its result in MapScout
stopPin:HookScript("OnEnter", function(self)
    if MapScoutAPI then
        MapScoutAPI:HighlightPlace(self.stop.mapID, self.stop.x, self.stop.y,
            { provider = "bridge", id = self.stop.id })
    end
end)
stopPin:HookScript("OnLeave", function()
    if MapScoutAPI then MapScoutAPI:ClearHighlight() end
end)
```

## Español

Los demás addons hablan con MapScout mediante la variable global `MapScoutAPI`. Las funciones valen con `:` o con `.` (`MapScoutAPI:Foo(x)` es lo mismo que `MapScoutAPI.Foo(x)`). La API es de solo lectura y tiene versión: `MapScoutAPI.version` solo sube con cambios incompatibles. Comprueba que `MapScoutAPI` existe antes de usarla: MapScout siempre es opcional.

Esta página explica cómo añadir tus propios resultados (proveedores), los campos de un resultado, cómo seguir y manejar la lista de resultados, buscar y enseñar resultados, y añadir acciones y detalles a los resultados. Usar la API desde tu propio addon es libre y no necesita permiso.

### Proveedores

Cada fuente de resultados es un proveedor, también las de MapScout: todas se registran con la misma función y reciben el mismo trato (una casilla en las opciones, palabras `@`, orden, acciones).

| Función | Devuelve | Qué hace |
|---|---|---|
| `MapScoutAPI:RegisterProvider(id, spec)` | proveedor | Registra un proveedor. Su `id` tiene que ser propio: un id ya registrado, o un `spec` erróneo, da error. Antes de entrar en el juego la llamada espera y se hace al entrar; el proveedor se devuelve al momento. |
| `MapScoutAPI:UnregisterProvider(id)` | — | Lo quita, con sus resultados. |

`spec`:

| Campo | Qué hace |
|---|---|
| `name` | Sale en las opciones y como origen de sus resultados. Obligatorio. Ya en el idioma del jugador. |
| `description` | Su tooltip en las opciones. |
| `icon` | Ruta o ID de textura: el icono de sus resultados cuando una entrada no trae el suyo. |
| `filter`, `filterAliases` | Sus palabras `@` (`"bridge"` → `@bridge`): una búsqueda que empieza por una de ellas enseña solo este proveedor. El inglés siempre funciona; añade el idioma del jugador como alias. Se pueden compartir con otros proveedores (`/ms debug providers` lista las compartidas). |
| `categories` | Subcasillas: `{ { id, name [, filter] [, filterAliases] }, ... }`. Cada entrada dice su `category`. |
| `defaultEnabled` | `false` para empezar apagado. Encendido por defecto. |
| `group`, `groupName` | Varios proveedores bajo una casilla (`group = "quests"`). |
| `parent` | Sale dentro de ese proveedor en las opciones, y su palabra `@` también lo encuentra (`parent = "services"`). |
| `OnEnable` | `function()`: al encenderse, también al entrar. Entrega aquí tus entradas. |
| `OnDisable` | `function()`: al apagarse. Deja de escuchar tus eventos y suelta tus datos. |

El proveedor que devuelve:

| Método | Qué hace |
|---|---|
| `provider:SetEntries(lista [, opts])` | Sus resultados, en lugar de los que tenía. MapScout guarda una copia de cada entrada, así que puedes cambiar tus tablas después. `opts.frozen = true`: sin copia (la mitad de memoria, sin pausa con miles de entradas); entonces no vuelves a cambiar esa lista ni sus entradas, y das una lista nueva para cambiar algo. Cada entrada se comprueba: una errónea se salta con un aviso. Una lista de más de 300 entradas se comprueba por partes y sustituye a la anterior unos fotogramas después. Se ignora mientras el proveedor está apagado. |
| `provider:Invalidate([mapID])` | Avisa a quien escuche (`ListenProviders`, `"invalidate"`) de que sus datos han cambiado, en ese mapa o en cualquiera. |
| `provider:IsEnabled()` | Si el jugador lo tiene encendido. |

Un proveedor apagado no guarda nada: sus entradas se sueltan y `SetEntries` se ignora hasta que se encienda de nuevo (entonces se llama a `OnEnable`). Su código se ejecuta de forma segura: tras 3 errores en una sesión se apaga hasta el siguiente `/reload`, con una línea en el chat, y su fila en las opciones dice por qué (su último error). No hay resultados en vivo pedidos en cada búsqueda: entrega tus entradas con `SetEntries` cada vez que cambien.

### Campos de un resultado

Lo que puede tener una entrada de `SetEntries`. Los eventos y las acciones los devuelven, más `provider` y `key`.

| Campo | Qué es |
|---|---|
| `id` | Texto o número, único en tu proveedor. Obligatorio. |
| `name` | Lo que dice la fila y lo que se busca. Obligatorio. |
| `subtitle` | El texto gris tras el nombre. |
| `keywords` | `{ "palabra", ... }`: más palabras que lo encuentran (otros nombres, otros idiomas). |
| `icon` | Ruta o ID de textura. |
| `mapID`, `x`, `y` | Su punto: un uiMapID y coordenadas de 0 a 1. Al pulsar el resultado se va allí. Sin ellos se encuentra, pero no lleva a ningún sitio. |
| `category` | Uno de los id de tus `categories`. |
| `weight` | De 0 a 1, 0,5 por defecto: desempata puntuaciones parecidas (más alto, antes). |
| `details` | `{ "línea", ... }`: sale en su tooltip y en su ficha. |
| `moreTooltip` | `function(tooltip, entry)`: líneas propias que se añaden al enseñar su tooltip o su ficha. |
| `route` | `{ { mapID, points = { x1, y1, x2, y2, ... } }, ... }`: caminos que se dibujan en el mapa al enseñarlo. |
| `spots` | Sitios donde puede estar (una veta, una hierba): se dibujan como puntos, en cualquiera de ellos. Ver «Sitios de áreas y puntos». |
| `areas` | Contornos donde se encuentra (una criatura): áreas rellenas, o puntitos si es un punto suelto. |
| `points` | `{ { id, name, subtitle, icon, mapID, x, y }, ... }`: sitios con nombre del resultado (las paradas de una ruta), listados plegados bajo él, o desplegados con `unfolded = true`. |
| `sources` | `{ { name, subtitle, icon, mapID, x, y, areas }, ... }`: dónde conseguirlo (un objeto), listados bajo él; el sitio de cada fuente es opcional. |
| `roams` | `true` para un PNJ que se mueve: se dibuja con un círculo amplio, no con una chincheta. |
| `questID` | El ID de una misión: «Ver detalles» abre la ventana de misión de MapScout. |
| `origin` | De dónde vienen sus datos, al final de su tooltip (el nombre de tu addon). `MapScoutAPI:WithOrigin` lo pone a toda una lista. |

### Eventos

| Función | Devuelve | Qué hace |
|---|---|---|
| `MapScoutAPI:RegisterCallback(owner, event, fn)` | `true`/`false` | Escucha un evento. Una función por dueño y evento: registrar otra vez la sustituye. `false` con un evento desconocido, sin dueño o sin función. |
| `MapScoutAPI:UnregisterCallback(owner [, event])` | — | Deja de escuchar un evento, o todos. |

`fn(event, ...)` se llama de forma segura: un error en tu función se avisa y nunca rompe MapScout ni a otros que escuchen. Las tablas que recibes son copias.

| Evento | Argumentos | Cuándo |
|---|---|---|
| `RESULT_HOVER` | `result` | El ratón, o la selección del teclado, está sobre un resultado de la lista. Una vez por resultado. |
| `RESULT_LEAVE` | `result` | Ha salido de ese resultado: pasó a otro o se cerró la lista. |
| `RESULT_CHOSEN` | `result` | El jugador eligió un resultado (clic, Intro o una búsqueda reciente) y MapScout fue allí. No se avisa de un resultado sin sitio. |
| `RESULT_SHARED` | `result`, `place`, `channel`, `target` | El jugador compartió un resultado con «Compartir con» de su menú y el mensaje salió. `place` es el sitio del resultado, `{ name, mapID, x, y }` (en uno con muchos sitios, el más cercano al jugador), también cuando el mensaje no lleva chincheta (desde la 2.3 una misión va como su enlace y una criatura que se mueve como sus zonas); de un resultado sin sitio no se avisa; `channel` es el de `SendChatMessage` (`"PARTY"`, `"RAID"`, `"INSTANCE_CHAT"`, `"GUILD"`, `"WHISPER"`); `target` es el jugador al que se susurró, si no `nil`. Úsalo para mandar tus propios datos con él. Nuevo en MapScout 1.2: las versiones anteriores devuelven `false` al registrarlo. |
| `PROVIDER_TOGGLED` | `id`, `enabled` | Un proveedor se encendió o se apagó (el jugador en las opciones, o apagado tras fallar). Solo tras `READY`: de los que se encienden al entrar no se avisa uno a uno. Nuevo en 1.2. |
| `READY` | — | MapScout está listo: datos guardados cargados y hechas las llamadas de antes de entrar. Una vez por sesión, al entrar. Si registras después, `MapScoutAPI:IsReady()` ya dice `true`. Nuevo en 1.2. |
| `MAP_SHOWN`, `MAP_HIDDEN` | — | El mapa del mundo se abrió o se cerró. Nuevo en 2.1. |

`result` es la entrada del resultado (`id`, `name`, `mapID`, `x`, `y` y los demás campos que le dio su proveedor, como `spots`) más `provider` (el id del proveedor) y `key`.

#### Sitios de áreas y puntos

Las `areas` de un resultado (los contornos de una criatura, los puntitos de donde aparece) y sus `spots` (donde puede haber una veta) son listas de sitios. Desde MapScout 2.0 un sitio puede ser compacto: `MapScoutAPI:Area(mapID, points)` convierte un mapa y sus puntos `{ x1, y1, x2, y2, ... }` (0–1) en un solo texto, la séptima parte de memoria, con precisión de 1/65535 del mapa. Los resultados de MapScout guardan así sus sitios, así que un sitio que recibes en un resultado puede ser un texto: no lo leas, devuélvelo tal cual. La forma de tabla `{ mapID = 1429, points = { x1, y1, ... } }` se sigue aceptando, como antes, y es la única que puede llevar un `icon` por sitio.

| Función | Devuelve | Qué hace |
|---|---|---|
| `MapScoutAPI:Area(mapID, points)` | texto o `nil` | Un sitio compacto. `nil` sin mapa (1–65535) o con una lista de puntos impar o vacía. Los puntos fuera de 0–1 se llevan al borde. |

### Buscar y enseñar resultados

Nuevo en MapScout 1.2. Antes de `READY` no hacen nada (`Search` da una lista vacía).

| Función | Devuelve | Qué hace |
|---|---|---|
| `MapScoutAPI:Search(text [, opts])` | lista de resultados | La misma búsqueda que la barra: los tipos que el jugador tiene encendidos o apagados, palabras `@`, erratas y coordenadas escritas. Desde dos letras, como la barra (MapScout 2.0): una letra sin palabra `@` ni coordenadas da una lista vacía. Cada resultado es una copia, como las de los eventos (`provider`, `key` y los campos de la entrada). `opts.mapID`: los resultados de ese mapa (o dentro de él) van primero y llevan `inZone = true`, como hace la barra con el mapa abierto. `opts.max`: cuántos (por defecto, la opción del jugador). |
| `MapScoutAPI:ShowResult(result)` | `true`/`false` | Va a un resultado como lo hace un clic: abre el mapa del mundo en su mapa y enseña el sitio (y los pines que el jugador tenga encendidos). No es elección del jugador: no se recuerda ni se avisa con `RESULT_CHOSEN`. `result` es uno de `Search` o de un evento (se vuelve a encontrar por su `key`), o cualquier tabla con `mapID`, `x`, `y` (y `name`). `false` sin sitio, o en combate con el mapa cerrado (el juego no deja a los addons abrirlo entonces). |
| `MapScoutAPI:Open([text])` | `true`/`false` | Abre el mapa del mundo con la caja de búsqueda activa; con `text`, lo pone en la caja y lo busca. `false` en combate con el mapa cerrado. |
| `MapScoutAPI:ShowQuestDetails(questID)` | `true`/`false` | Abre el mapa del mundo en la ficha de MapScout de una misión, como «Ver detalles»: con los datos en vivo si está en el registro del jugador, si no lo que se sepa. Además va al sitio de la misión, resaltado como al pulsar su resultado, si MapScout lo sabe. Con el mapa cerrado, todo llega un momento después. `false` con un ID malo, o en combate con el mapa cerrado. Nuevo en la 2.11. |
| `MapScoutAPI:QuestPlace(questID)` | `{ mapID, x, y, name }` o `nil` | Adónde ir ahora por una misión: el sitio en que está su resultado, el mismo que usa «Establecer ruta» en su ficha. Para una misión del registro del jugador, donde el juego pone sus objetivos, o su entrega cuando está completa; para una con muchos sitios, el más cercano al jugador. `nil` con un ID malo, antes de `READY` o si MapScout no conoce ningún sitio. Úsalo para mandar allí al jugador con tu propia guía (o con `RouteTo` de Bridge). Nuevo en la 2.11. |
| `MapScoutAPI:DungeonQuests(instanceID, name)` | `{ { questID, title, level, faction, hint, repeatable } }` o `nil` | Las misiones de una mazmorra, todas (también las que el jugador no tiene o ya hizo), por el nombre bajo el que las pone el registro de misiones: el de `GetInstanceInfo` es el mismo. De nuestro paquete de datos y de lo que el propio jugador ha grabado, y después de otras fuentes (QuestieDB) para lo que nos falte. `faction`: `"Alliance"` u `"Horde"` si solo la tiene una, `nil` si las dos o no se sabe; `hint`, el texto de su objetivo, y `repeatable`, para distinguir misiones con el mismo título. `nil` si MapScout no conoce ninguna, o antes de `READY`. `instanceID` queda para más adelante. Necesita las misiones activadas. Nuevo en la 2.11. |
| `MapScoutAPI:QuestHowToGet(questID)` | tabla o `nil` | Cómo se consigue una misión: `{ after = { { questID, title }, ... } }` (las misiones de antes, como la cadena de su ficha: nuestro paquete, luego otra fuente) o `{ item = { itemID, name, from = { { name, id }, ... } } }` (empieza con un objeto, y algunas criaturas que lo sueltan); `nil` si no se sabe nada. Se guarda una vez preguntado. Nuevo en la 2.11. |

### Iluminar un resultado

| Función | Devuelve | Qué hace |
|---|---|---|
| `MapScoutAPI:HighlightPlace(mapID, x, y [, opts])` | `true`/`false` | Ilumina el resultado que coincide en la lista abierta, como al pasar el ratón: su fila iluminada y su sitio en el mapa. `false` con la lista cerrada o si nada coincide. Uno cada vez: una llamada nueva sustituye a la anterior. |
| `MapScoutAPI:ClearHighlight()` | — | Lo apaga. |

`mapID`, `x` e `y` son un uiMapID y coordenadas de 0 a 1. `opts` (opcional):

| Campo | Qué hace |
|---|---|
| `provider`, `id` | Tu propio resultado, por su proveedor e id. Si no está en la lista, se usa el sitio. |
| `yards` | A cuánto puede estar un resultado del punto (10 por defecto, 50 como mucho). Se mide hasta el punto del resultado o el más cercano de sus puntos. |

Iluminar un resultado no lanza `RESULT_HOVER`: solo lo lanza el ratón del jugador, así que dos addons que se siguen nunca entran en bucle.

### Acciones sobre resultados

| Función | Devuelve | Qué hace |
|---|---|---|
| `MapScoutAPI:RegisterResultAction(id, spec)` | `true` | Añade una entrada al menú del clic derecho de cada resultado al que se aplique. Registrar el mismo `id` otra vez la sustituye. Un `spec` erróneo da error. |
| `MapScoutAPI:UnregisterResultAction(id)` | — | La quita. |

`spec`:

| Campo | Qué hace |
|---|---|
| `text` | El texto de la entrada: un texto, o `function(result)` que lo devuelve (nil o `""` la oculta para ese resultado). Obligatorio. |
| `Run` | `function(result)`: lo que hace al elegirla. |
| `Submenu` | `function(result)` que devuelve `{ { text = "...", Run = function(result) end }, ... }`: un submenú en vez de `Run`. Oculta si no devuelve ninguna entrada. |
| `IsAvailable` | `function(result)`: devuelve `true` para enseñarla. Sin ella, sale en todos los resultados. |
| `order` | Menor, antes; 100 por defecto. |
| `provider` | El id de un proveedor: la acción se oculta mientras ese proveedor está apagado. |
| `icon` | Ruta o ID de textura, o nombre de atlas (MapScout 2.3). En la ficha de un resultado, una acción con `order` 10 o menos sale como este icono a la derecha de la barra superior, con su texto en el tooltip; sin él, la chincheta de destino del juego. |

Cada función recibe su propia copia del resultado, como en los eventos, y se ejecuta de forma segura. Una fila de una fuente de un objeto (un vendedor, un botín) da `source = true` y `parent`, el resultado del objeto.

### Detalles de un resultado

Nuevo en MapScout 1.8. «Ver detalles» en el menú de un resultado abre su ficha en el panel lateral de MapScout junto al mapa: qué es y dónde está, las fuentes de un objeto, las misiones del registro que piden matar una criatura y de dónde vienen sus datos. Tu addon puede añadirle secciones.

| Función | Devuelve | Qué hace |
|---|---|---|
| `MapScoutAPI:RegisterResultDetails(id, spec)` | `true` | Añade una sección a la ficha de cada resultado al que se aplique. Registrar el mismo `id` otra vez la sustituye. Un `spec` erróneo da error. |
| `MapScoutAPI:UnregisterResultDetails(id)` | — | La quita. |

`spec`:

| Campo | Qué hace |
|---|---|
| `title` | El encabezado de la sección. Obligatorio. |
| `Lines` | `function(result)` que devuelve `{ "línea", ... }`: las líneas de la sección. Sin ninguna línea, la sección no sale para ese resultado. Obligatorio. |
| `IsAvailable` | `function(result)`: devuelve `true` para añadirla. Sin ella, se añade a todos los resultados. |
| `order` | Menor, antes; 100 por defecto. |

Cada función recibe su propia copia del resultado, como en los eventos, y se ejecuta de forma segura: una función que falla se avisa y su sección no sale, nunca la ficha.

### Ayudas para proveedores

Nuevo en MapScout 2.1. Lo que usan desde dentro los conectores propios de MapScout, para que uno que viva en otro addon solo necesite `MapScoutAPI`. Cada una es la misma función que usa MapScout.

**Trabajo por partes.** Un trabajo largo (preparar miles de entradas) comparte un presupuesto por fotograma con el de MapScout, así que varias preparaciones a la vez nunca congelan un fotograma.

| Función | Devuelve | Qué hace |
|---|---|---|
| `MapScoutAPI:FrameBudget()` | ms | Cuántos ms quedan del presupuesto de este fotograma (0 o menos: espera al siguiente). |
| `MapScoutAPI:SpendFrameBudget(ms[, who])` | — | Dice lo que gastó un paso. `who`: el nombre del conector ("QuestieDB"); mientras sus pasos corren, la lista de resultados dice «Cargando datos de otros addons…» arriba, y unos 2 s tras su último paso se da por terminado. |
| `MapScoutAPI:RunInSteps(fn)` | trabajo | Ejecuta `fn` como trabajo por partes: el primer trozo ya, el resto en los fotogramas siguientes. |
| `MapScoutAPI:StepPause()` | — | Dentro de `fn`, en sus bucles largos: deja pasar el fotograma cuando se acaba el presupuesto del trozo. Nunca dentro de un `pcall` ni del comparador de un `sort`. Fuera de un trabajo no hace nada. |
| `MapScoutAPI:StopSteps(job)` | — | Suelta un trabajo que sigue corriendo. |

**Palabras y nombres.**

| Función | Devuelve | Qué hace |
|---|---|---|
| `MapScoutAPI:Normalize(text)` | texto | El texto como lo compara la búsqueda: en minúsculas, sin acentos ni signos. |
| `MapScoutAPI:Words(key)` | lista | Las palabras de búsqueda de una clave de MapScout (como `"SERVICES_BANK"`): las inglesas, más las del idioma del jugador. |
| `MapScoutAPI:LocalName(names [, locale])` | texto o `nil` | De `{ [idioma] = nombre }`: el idioma del jugador, uno cercano, el inglés o cualquiera. |

**Mapas y sitios.**

| Función | Devuelve | Qué hace |
|---|---|---|
| `MapScoutAPI:FindMapByName(text)` | mapID, nombre | Un continente o una zona por (parte de) su nombre. |
| `MapScoutAPI:Yards(mapA, xa, ya, mapB, xb, yb)` | yardas o `nil` | La distancia entre dos puntos (0–1) de dos mapas; `nil` en otro continente o dentro de una instancia. |
| `MapScoutAPI:HasNear(name, mapID, x, y, yards [, except])` | `true`/`false` | Si un proveedor encendido (que no sea `except`, tu propio id) ya tiene un resultado con ese nombre (sin distinguir mayúsculas ni acentos) a menos de `yards` del punto: deja fuera el tuyo para que el sitio salga una vez. Nuevo en 2.3. |
| `MapScoutAPI:ResultNear(mapID, x, y, yards [, except [, only]])` | `true`/`false` | Si un proveedor encendido (que no sea `except`; solo `only`, si se da) tiene un sitio, se llame como se llame, a menos de `yards` del punto: el mismo sitio con otro nombre. Solo sitios: resultados en un punto (no las áreas de una criatura o un objeto, ni los puntos de nodos, ni misiones). Rápido (una cuadrícula por mapa, rehecha cuando cambian los resultados). Nuevo en 2.3. |
| `MapScoutAPI:AreaMap(area)`, `:AreaSize(area)`, `:AreaPoint(area, i)`, `:AreaPoints(area)` | — | Leen un sitio de `areas` o `spots`, compacto o tabla: su mapa, cuántos puntos tiene, el punto i (x, y), todos los puntos como `{ x1, y1, ... }`. |

**Misiones.**

| Función | Devuelve | Qué hace |
|---|---|---|
| `MapScoutAPI:QuestDifficulty(questLevel, requiredLevel, playerLevel [, gap])` | clave | Lo difícil que es una misión, como lo dice el registro de misiones (`"impossible"`, `"verydifficult"`, `"difficult"`, `"standard"`, `"trivial"`). |
| `MapScoutAPI:QuestDifficultyColor(key)` | `{ r, g, b }` | El color del juego para ella. |
| `MapScoutAPI:QuestTrivialGap()` | niveles | Cuántos niveles por debajo del jugador una misión todavía da experiencia. |

**De dónde vienen los resultados** (lo dice su tooltip): `MapScoutAPI:WithOrigin(entries, origin)` da ese origen a cada entrada que no tenga uno (las mismas tablas); `MapScoutAPI:JoinOrigins(a, b)` junta dos.

**El paquete de datos** (solo lectura: nunca cambies lo que da): `MapScoutAPI:PackCategory(name)` prepara una categoría una vez y la devuelve (o `nil` y por qué); `:ReleasePackCategory(name)` la suelta; `:IsPackCategoryBuilt(name)`.

**Qué está encendido**: `MapScoutAPI:IsProviderEnabled(id)`, `:IsCategoryEnabled(id, categoryID)`, `:IsMapShown()`.

**Comprobaciones para desarrolladores**: `MapScoutAPI:AddDebugTopic(name, fn [, help])` añade `/ms debug <name>` (`fn(args)`), que lista `/ms debug`. Nuevo en 2.1.

### Añadir a los proveedores de MapScout

Nuevo en MapScout 2.1. Un addon puede añadir entradas a los proveedores de MapScout en vez de registrar uno propio: sus servicios entran en «Servicios», sus criaturas en «Criaturas», con las mismas opciones y palabras `@`. Cada addon añade con su propio nombre de fuente, así que borrarlo (`nil`) deja a los demás. El paquete de datos de MapScout sigue mandando: donde tiene lo mismo, lo de la otra fuente se deja fuera.

| Función | Devuelve | Qué hace |
|---|---|---|
| `MapScoutAPI:SetExtra(providerID, source, data [, load])` | `true`/`false` | Lo que `source` tiene para ese proveedor, o `nil` para borrarlo. `providerID`: `services`, `trainers`, `spirithealers`, `meetingstones`, `gathering`, `creatures`, `items`, `books`, `dungeons`, `knownquests` o `knownquestzones`. `data` tiene la forma propia del proveedor: una lista de entradas en la mayoría; `{ [npcID] = { names, shaped, rank, levels } }` en criaturas; `{ [itemID] = { names, sources } }` en objetos, con `load(itemID)` para sacar las fuentes después; `{ { questID, title }, ... }` en knownquests (solo títulos: lo demás se pregunta al enseñarlo); `{ { questID, title, level, zone, faction, hint, repeatable }, ... }` en knownquestzones (la zona de cada misión, con el nombre que le da el juego, y su bando, para `DungeonQuests`; nuevo en la 2.11). `false` con un proveedor desconocido, sin fuente (o con `"mapscout"`) o con datos que no son una tabla. |
| `MapScoutAPI:SetNames(providerID, source, list)` | `true`/`false` | `services` y `trainers`: quién da cada servicio y dónde (`{ { category, mapID, x, y, name }, ... }`), para que los sitios lleven el nombre de sus PNJ. |
| `MapScoutAPI:Covers(providerID, ...)` | `true`/`false` | Si el paquete de datos de MapScout ya lo tiene: `(services, mapID, kind)`, `(trainers, mapID)`, `(spirithealers, mapID, x, y)`, `(meetingstones, mapID, x, y)`, `(gathering, kind, mapID)`. Ahí, sáltate el tuyo. |
| `MapScoutAPI:ItemVendorSource(npcID, name, mapID, x, y [, title])` | fuente | Un vendedor como fuente de objetos: créala una vez y compártela entre todos los objetos que vende. |
| `MapScoutAPI:ItemDropSource(kind, id, name [, areas [, levels]])` | fuente | Dónde caen objetos: `kind` `"npc"`, `"object"` o `"item"` (un contenedor), también compartida entre todos los objetos. |
| `MapScoutAPI:TrainerCategory(title [, ownClass])`, `:TrainerKind(title)` | — | Un instructor por su título: su categoría en «Instructores» y lo que enseña. |
| `MapScoutAPI:TrainerStyle(category)` | icono, peso | Cómo enseña «Instructores» esa categoría (`"class"`: la del jugador, primero). |
| `MapScoutAPI:ServiceName(id)` | texto o `nil` | El nombre de un servicio en el idioma del jugador (`"bank"`, `"inn"`, `"vendor"`...). |
| `MapScoutAPI:ExtraEntry(providerID, ...)` | entrada o `nil` | Una entrada hecha como el proveedor hace las suyas, para que las tuyas se vean igual: `spirithealers` (`id, mapID, x, y [, keywords]`), `meetingstones` (`id, mapID, x, y [, dungeons [, keywords [, also]]]`), `gathering` (`id, kind, mapID, name, points [, english [, icon]]`; `english`, el nombre inglés del nodo, también lo encuentra en inglés y le da la habilidad que pide, que se enseña desde la 2.7). |

### Ajustes y cambios

Nuevo en MapScout 2.1. Un proveedor puede tener ajustes propios de encendido o apagado, que salen en las opciones de MapScout bajo sus categorías y se guardan por id de proveedor (`"questiedb.lowLevel"`): mantén el id de tu proveedor y los jugadores conservan lo que eligieron.

| Función | Devuelve | Qué hace |
|---|---|---|
| `MapScoutAPI:AddSettings(providerID, list)` | `true`, o `false` y por qué | Los ajustes del proveedor, en lugar de los que tenía: `{ { id, name [, tooltip] [, default] }, ... }` (`default`: `true` o `false`, si no `false`). Nombres ya en el idioma del jugador. |
| `MapScoutAPI:GetSetting(providerID, settingID)` | `true`/`false` | Lo que eligió el jugador, si no su valor por defecto. |
| `MapScoutAPI:AddCategories(providerID, list)` | `true`, o `false` y por qué | Más categorías para un proveedor registrado (`{ { id, name [, filter] [, filterAliases] }, ... }`), como un conector que trae tipos que el proveedor no tenía. |
| `MapScoutAPI:ListenProviders(owner, fn)` | `true`/`false` | `fn(what, providerID, ...)` con cada cambio en los proveedores: `"registered"`, `"toggled"` (encendido), `"entries"`, `"categories"`, `"setting"` (settingID), `"invalidate"` (mapID), `"removed"`. A diferencia del evento `PROVIDER_TOGGLED`, también se avisa de los que se encienden al entrar. Una función por dueño. |
| `MapScoutAPI:UnlistenProviders(owner)` | — | Deja de escuchar. |

### Responder a las preguntas de MapScout

Nuevo en MapScout 2.1. Algunas cosas que enseña MapScout vienen de quien las sabe: el título de un PNJ bajo un vendedor, los niveles de una criatura, quién da y quién recibe una misión en su ficha, qué misiones empiezan en un libro. MapScout pregunta; cualquier addon puede responder con `MapScoutAPI:SetLookup(source, question, fn)` (`fn` nil: deja de responder). Devuelve `true`, o `false` con una pregunta desconocida, una fuente vacía o `"mapscout"`.

Gana la primera fuente que responde, en el orden en que se dieron; nuestro paquete de datos sigue yendo primero donde tiene la respuesta. Una función que falla, o que responde con un tipo equivocado, cuenta como que no lo sabe. `source` también es el origen del resultado en su tooltip.

`MapScoutAPI:AskLookup(question, ...)` devuelve la primera respuesta y la fuente que la dio (nil si nadie lo sabe), para que un addon rellene solo lo que los demás no saben (nuevo en 2.6). Responde nil a lo que no sepas: una respuesta, aunque vaya vacía, corta la pregunta.

| Pregunta | `fn(...)` | Respuesta |
|---|---|---|
| `questInfo` | `questID` | `{ title, level, lines = { líneas de objetivos } }` |
| `questWho` | `questID` | `{ givers = { { name, kind, id } }, enders = { ... }, requiredLevel }`; `kind`: `"npc"`, `"object"` o `"item"` |
| `objectQuests` | `objectID` | `{ questID, ... }`: las misiones que empiezan en ese objeto |
| `npcTitle` | `npcID` | Su título, `"Suministros de sastrería"` |
| `npcLevels` | `npcID` | `{ menor, mayor }` |
| `npcSpot` | `npcID` | `{ mapID, x, y }` (0–1): un sitio donde está |
| `creatureDrops` | `npcID` | `{ itemID, ... }`: los objetos que suelta (la ficha de una criatura; nuevo en 2.3) |
| `questBlocked` | `questID` | `{ reason = "race" \| "class" \| "level" \| "prerequisite", level = N }`: por qué el personaje no puede cogerla, o nil (otras misiones conocidas; nuevo en 2.3) |
| `npcSells` | `npcID` | `{ itemID, ... }`: lo que vende (la ficha de un PNJ, como reserva de lo que hemos grabado; nuevo en 2.5) |
| `questChain` | `questID` | `{ before = { questID, ... }, after = questID }`: las misiones que llevan a ella y la siguiente (la cadena de la ficha de misión, donde nuestros datos no tienen enlace; nuevo en 2.6) |
| `questReputation` | `questID` | `{ faction = factionID, points = N }`: la reputación que pide, en los puntos del juego (3000 es Amistoso; nuevo en 2.7) |
| `itemCount` | `itemID` | `{ { name, current, bags, bank, equipped, mail }, ... }`: cada personaje que tiene el objeto y cuántos dónde; `current = true` en el que juega (el tooltip de un objeto: *Tienes 3 (bolsas 2, banco 1)* y los demás juntos; su ficha: cada personaje; nuevo en 2.9) |
| `auctionPrice` | `itemID` | `{ price = cobre, days = N }`: el último precio de subasta del objeto y hace cuántos días se vio; `days = nil` si fue hace más de 3 semanas (el tooltip y la ficha de un objeto: *Subasta: 1o 20p · visto hace 2 días*; nuevo en 2.9) |
| `itemDroppedBy` | `itemID` | `{ { name, id }, ... }`: algunas criaturas que sueltan el objeto (para `QuestHowToGet`; nuevo en la 2.11) |

Responde `nil` cuando no lo sepas. Que las funciones sean rápidas: se llaman mientras se enseña un tooltip o una ficha.

### Ejemplo: Bridge

El ejemplo de la sección en inglés vale tal cual: el código es el mismo en cualquier idioma.
