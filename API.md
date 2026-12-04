# MapScout API

Other addons talk to MapScout through the global `MapScoutAPI`. Functions work with `:` or `.` (`MapScoutAPI:Foo(x)` is the same as `MapScoutAPI.Foo(x)`). The API is read-only and versioned: `MapScoutAPI.version` only goes up with incompatible changes. Check that `MapScoutAPI` exists before using it: MapScout is always optional.

This page covers following and driving the results list. The full reference (providers, result fields, actions) comes with MapScout 2.0.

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

`result` is the result's entry (`id`, `name`, `mapID`, `x`, `y` and the other fields its provider gave, such as `spots`) plus `provider` (the provider's id) and `key`.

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
