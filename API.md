# MapScout API

Other addons talk to MapScout through the global `MapScoutAPI`. Functions work with `:` or `.` (`MapScoutAPI:Foo(x)` is the same as `MapScoutAPI.Foo(x)`). The API is read-only and versioned: `MapScoutAPI.version` only goes up with incompatible changes. Check that `MapScoutAPI` exists before using it: MapScout is always optional.

This page covers following and driving the results list, searching and showing results, and adding actions and details to its results. The full reference (providers, result fields, actions) comes with MapScout 2.0.

## Events

| Function | Returns | What it does |
|---|---|---|
| `MapScoutAPI:RegisterCallback(owner, event, fn)` | `true`/`false` | Listen to an event. One function per owner and event: registering again replaces it. `false` for an unknown event, a missing owner or a missing function. |
| `MapScoutAPI:UnregisterCallback(owner [, event])` | — | Stop listening to one event, or to all of them. |

`fn(event, ...)` is called safely: an error in your function is reported and never breaks MapScout or other listeners. Tables you get are copies.

| Event | Arguments | When |
|---|---|---|
| `RESULT_HOVER` | `result` | The mouse, or the keyboard's selection, is on a result of the list. Told once per result. |
| `RESULT_LEAVE` | `result` | It left that result: it moved to another one, or the list closed. |
| `RESULT_CHOSEN` | `result` | The player picked a result (click, Enter, Alt+number or a recent search) and MapScout went there. Not told for a result without a place. |
| `RESULT_SHARED` | `result`, `place`, `channel`, `target` | The player shared a result with "Share with" in its menu and the chat message went out. `place` is the result's place, `{ name, mapID, x, y }` (for a result at many places, the one nearest to the player), also when the chat line carries no map pin (since 2.3 a quest goes as its quest link and a roaming creature as its zones); a result with no place isn't told; `channel` is `SendChatMessage`'s (`"PARTY"`, `"RAID"`, `"INSTANCE_CHAT"`, `"GUILD"`, `"WHISPER"`); `target` is the player whispered, else `nil`. Use it to send your own data along. New in MapScout 1.2: older versions return `false` when you register it. |
| `PROVIDER_TOGGLED` | `id`, `enabled` | A provider was turned on or off (by the player in the options, or off after failing). Only after `READY`: the ones turned on at login aren't told one by one. New in 1.2. |
| `READY` | — | MapScout is ready: saved data loaded and the calls made before login done. Told once per session, at login. If you register later, `MapScoutAPI:IsReady()` already says `true`. New in 1.2. |
| `MAP_SHOWN`, `MAP_HIDDEN` | — | The world map opened or closed. New in 2.1. |

`result` is the result's entry (`id`, `name`, `mapID`, `x`, `y` and the other fields its provider gave, such as `spots`) plus `provider` (the provider's id) and `key`.

### Places of areas and spots

A result's `areas` (a creature's outlines, the dots of its spawns) and `spots` (where a vein may be) are lists of places. New in MapScout 2.0, a place can be compact: `MapScoutAPI:Area(mapID, points)` turns a map and its points `{ x1, y1, x2, y2, ... }` (0–1) into one string, a seventh of the memory, precise to 1/65535 of the map. MapScout's own results keep their places this way, so a place you get in a result may be a string: don't read it, pass it back. The table form `{ mapID = 1429, points = { x1, y1, ... } }` is still accepted, as before, and is the only one that may carry an `icon` per place.

| Function | Returns | What it does |
|---|---|---|
| `MapScoutAPI:Area(mapID, points)` | string or `nil` | A compact place. `nil` without a map (1–65535) or with an odd or empty list of points. Points outside 0–1 are taken to the edge. |

## Searching and showing results

New in MapScout 1.2. Before `READY` they do nothing (`Search` gives an empty list).

| Function | Returns | What it does |
|---|---|---|
| `MapScoutAPI:Search(text [, opts])` | list of results | The same search as the bar: the player's kinds turned on or off, `@` words, typos and typed coordinates. From two letters on, as the bar (MapScout 2.0): one letter with no `@` word nor coordinates gives an empty list. Each result is a copy, like the events' (`provider`, `key` and the entry's fields). `opts.mapID`: results in that map (or inside it) come first and have `inZone = true`, as the bar does with the open map. `opts.max`: how many (by default, the player's option). |
| `MapScoutAPI:ShowResult(result)` | `true`/`false` | Goes to a result as a click does: opens the world map on its map and shows the place (and the pins the player turned on). It isn't the player's choice: it isn't remembered and `RESULT_CHOSEN` isn't told. `result` is one from `Search` or an event (found again by its `key`), or any table with `mapID`, `x`, `y` (and `name`). `false` without a place, or in combat with the map closed (the game doesn't let addons open it then). |
| `MapScoutAPI:Open([text])` | `true`/`false` | Opens the world map with the search box focused; with `text`, it is put in the box and searched. `false` in combat with the map closed. |

## Lighting up a result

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

## Actions on results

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

## Details of a result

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

## Helpers for providers

New in MapScout 2.1. What MapScout's own connectors use from inside it, so that one living in another addon needs only `MapScoutAPI`. Each one is the very function MapScout uses.

**Work in steps.** Long work (building thousands of entries) shares one budget per frame with MapScout's own, so several builds at once never freeze a frame.

| Function | Returns | What it does |
|---|---|---|
| `MapScoutAPI:FrameBudget()` | ms | How many ms of this frame's budget are left (0 or less: wait for the next frame). |
| `MapScoutAPI:SpendFrameBudget(ms[, who])` | — | Tells what a step used. `who`: the connector's name ("QuestieDB"); while its steps run, the results list says "Loading data from other addons…" on top, and about 2 s after its last step it is taken as finished (#569). |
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

## Adding to MapScout's providers

New in MapScout 2.1. An addon can add entries to MapScout's own providers instead of registering one of its own: its services join «Services», its creatures «Creatures», with the same options and `@` words. Each addon adds under its own source name, so clearing it (`nil`) leaves the others. MapScout's data pack still wins: where it has the same thing, the other source's is left out.

| Function | Returns | What it does |
|---|---|---|
| `MapScoutAPI:SetExtra(providerID, source, data [, load])` | `true`/`false` | What `source` has for that provider, or `nil` to clear it. `providerID`: `services`, `trainers`, `spirithealers`, `meetingstones`, `gathering`, `creatures`, `items`, `books`, `dungeons` or `knownquests`. `data` has the provider's own shape: a list of entries for most; `{ [npcID] = { names, shaped, rank, levels } }` for creatures; `{ [itemID] = { names, sources } }` for items, with `load(itemID)` to work out sources later; `{ { questID, title }, ... }` for knownquests (titles only: the rest is asked when shown, #556). `false` for an unknown provider, a missing source (or `"mapscout"`) or data that isn't a table. |
| `MapScoutAPI:SetNames(providerID, source, list)` | `true`/`false` | `services` and `trainers`: who gives each service where (`{ { category, mapID, x, y, name }, ... }`), so the places are named after their NPCs. |
| `MapScoutAPI:Covers(providerID, ...)` | `true`/`false` | Whether MapScout's data pack already has that: `(services, mapID, kind)`, `(trainers, mapID)`, `(spirithealers, mapID, x, y)`, `(meetingstones, mapID, x, y)`, `(gathering, kind, mapID)`. Skip yours there. |
| `MapScoutAPI:ItemVendorSource(npcID, name, mapID, x, y [, title])` | source | A vendor as a source of items: build it once and share it among every item it sells. |
| `MapScoutAPI:ItemDropSource(kind, id, name [, areas [, levels]])` | source | Where items drop: `kind` `"npc"`, `"object"` or `"item"` (a container), shared among every item too. |
| `MapScoutAPI:TrainerCategory(title [, ownClass])`, `:TrainerKind(title)` | — | A trainer by its title: its category in «Trainers», and what it teaches. |
| `MapScoutAPI:TrainerStyle(category)` | icon, weight | How «Trainers» shows that category (`"class"`: the player's own, first). |
| `MapScoutAPI:ServiceName(id)` | text or `nil` | A service's name in the player's language (`"bank"`, `"inn"`, `"vendor"`...). |
| `MapScoutAPI:ExtraEntry(providerID, ...)` | entry or `nil` | One entry made as the provider makes its own, so yours look the same: `spirithealers` (`id, mapID, x, y [, keywords]`), `meetingstones` (`id, mapID, x, y [, dungeons [, keywords [, also]]]`), `gathering` (`id, kind, mapID, name, points [, english [, icon]]`). |

## Settings and changes

New in MapScout 2.1. A provider can have on/off settings of its own, shown in MapScout's options under its categories and saved by provider id (`"questiedb.lowLevel"`): keep your provider id and players keep what they chose.

| Function | Returns | What it does |
|---|---|---|
| `MapScoutAPI:AddSettings(providerID, list)` | `true`, or `false` and why | The provider's settings, replacing those it had: `{ { id, name [, tooltip] [, default] }, ... }` (`default`: `true` or `false`, else `false`). Names already in the player's language. |
| `MapScoutAPI:GetSetting(providerID, settingID)` | `true`/`false` | What the player chose, else its default. |
| `MapScoutAPI:AddCategories(providerID, list)` | `true`, or `false` and why | More categories for a registered provider (`{ { id, name [, filter] [, filterAliases] }, ... }`), as a connector that brings kinds the provider didn't have. |
| `MapScoutAPI:ListenProviders(owner, fn)` | `true`/`false` | `fn(what, providerID, ...)` on every change in providers: `"registered"`, `"toggled"` (enabled), `"entries"`, `"categories"`, `"setting"` (settingID), `"invalidate"` (mapID), `"removed"`. Unlike the `PROVIDER_TOGGLED` event, providers turned on at login are told too. One function per owner. |
| `MapScoutAPI:UnlistenProviders(owner)` | — | Stops it. |

## Answering MapScout's questions

New in MapScout 2.1. Some things MapScout shows come from whoever knows them: an NPC's title under a vendor, a creature's levels, who gives and takes back a quest on its card, which quests start at a book. MapScout asks; any addon can answer with `MapScoutAPI:SetLookup(source, question, fn)` (`fn` nil: stops answering). Returns `true`, or `false` for an unknown question, an empty source or `"mapscout"`.

The first source to answer wins, in the order they were given; our data pack still goes first where it has the answer. A function that fails, or answers with the wrong type, counts as not knowing. `source` is also the result's origin in its tooltip.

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

Answer `nil` when you don't know. Keep the functions quick: they are called while a tooltip or card is shown.

## Example: Bridge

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
