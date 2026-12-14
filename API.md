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
| `RESULT_SHARED` | `result`, `place`, `channel`, `target` | The player shared a result with "Share with" in its menu and the chat message went out. `place` is what was sent, `{ name, mapID, x, y }` (for a result at many places, the one nearest to the player); `channel` is `SendChatMessage`'s (`"PARTY"`, `"RAID"`, `"INSTANCE_CHAT"`, `"GUILD"`, `"WHISPER"`); `target` is the player whispered, else `nil`. Use it to send your own data along. New in MapScout 1.2: older versions return `false` when you register it. |
| `PROVIDER_TOGGLED` | `id`, `enabled` | A provider was turned on or off (by the player in the options, or off after failing). Only after `READY`: the ones turned on at login aren't told one by one. New in 1.2. |
| `READY` | — | MapScout is ready: saved data loaded and the calls made before login done. Told once per session, at login. If you register later, `MapScoutAPI:IsReady()` already says `true`. New in 1.2. |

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
