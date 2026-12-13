-- MapScout: going to a result (click on it, or Enter for the first one).
--   1. opens its map, if it isn't the open one (for a whole map, isMap, that's all)
--   2. keeps the place drawn on the map (Preview.Pin), until another result
--      is clicked or the search is cleared
--   3. closes the list and leaves the box, so the map is free to use
--   4. remembers the choice: how often (ranking) and recent (the history the
--      empty box shows, UI/Suggestions.lua)
-- It sets no pin of its own: guiding the player is Bridge's job (its compass,
-- "Set route" in the result's menu); the game's Ctrl+click on the map's mark
-- sets the game's pin (#54, #339).

local _, ns = ...

local Waypoint = {}
ns.Waypoint = Waypoint

Waypoint.HISTORY_SIZE = 10

-- The map where the game allows a pin for this point: the point's own map or
-- the nearest map above it, with the point's position on that map ("Share
-- with" reads a pin link there, UI/Share.lua).
function Waypoint.PinMap(mapID, x, y)
	if not (C_Map and C_Map.CanSetUserWaypointOnMap) then
		return nil
	end
	local id, px, py = mapID, x, y
	for _ = 1, 10 do
		if C_Map.CanSetUserWaypointOnMap(id) then
			return id, px, py
		end
		local info = C_Map.GetMapInfo(id)
		local parent = info and info.parentMapID
		if not parent or parent == 0 then
			return nil
		end
		px, py = ns.PositionOnMap(mapID, x, y, parent)
		if not px then
			return nil
		end
		id = parent
	end
	return nil
end

-- The point to pin for a result with spots (a mining vein may be at any of
-- them): the one nearest to the player, or its own point when that can't be
-- known. A copy of the entry with that point. Also for a result with areas
-- (a creature): the nearest point of their outlines.
function Waypoint.SpotFor(entry)
	local mapID, x, y = ns.PlayerMapPosition()
	local spotMap, sx, sy
	if mapID then
		spotMap, sx, sy = ns.NearestSpot(ns.PlacesOf(entry), mapID, x, y)
	end
	return { name = entry.name, mapID = spotMap or entry.mapID, x = sx or entry.x, y = sy or entry.y }
end

-- Remembers that the player chose this result (account: how often and when;
-- character: recent choices, newest first, without repeats).
function Waypoint.Remember(result, text)
	if result.noRemember then
		return
	end
	local key = result.item.key
	if ns.db then
		local frequency = ns.db.frequency[key] or { count = 0 }
		frequency.count = frequency.count + 1
		frequency.last = time()
		ns.db.frequency[key] = frequency
	end
	if ns.charDB then
		local history = ns.charDB.history
		for i = #history, 1, -1 do
			if history[i].key == key then
				table.remove(history, i)
			end
		end
		table.insert(history, 1, { key = key, text = text, name = result.item.entry.name, time = time() })
		for i = #history, Waypoint.HISTORY_SIZE + 1, -1 do
			history[i] = nil
		end
	end
end

-- The character's recent choices, newest first ({ key, text, name, time })
function Waypoint.History()
	return ns.charDB and ns.charDB.history or {}
end

function Waypoint.ClearHistory()
	if ns.charDB then
		ns.charDB.history = {}
	end
end

-- Goes to a choice of the history. When it can't be found any more (its
-- kind of search turned off, gone from the data) or has no place, what was
-- typed then is searched again instead. Returns true when it went there.
function Waypoint.GoBack(choice)
	local box = ns.SearchBar.box
	local text = choice.text ~= "" and choice.text or choice.name or ""
	if box then
		box:SetText(text) -- as if it had been typed: back in the box, its results
	end
	if ns.SearchBar.placement == "panel" then
		ns.SearchBar.Search() -- the side panel shows them, with this one chosen
	end
	local item = ns.Index.Find(choice.key)
	if item and Waypoint.Go({ item = item }, text) then
		return true
	end
	if box then
		box:SetFocus()
		box:SetCursorPosition(#text)
	end
	ns.SearchBar.Search()
	return false
end

-- The map to open for a result. One at many places (spots, areas: an item's
-- vendors, a creature) stays on the open map when some of them are on it (on
-- that map or one inside it: a city in its zone, a zone in its continent;
-- not a neighbour whose rectangle overlaps it at the edge, #479), else opens
-- the map of the one nearest to the player (its first place when that can't
-- be known), never just the first of the list.
function Waypoint.MapFor(entry, openMapID)
	-- an item in one zone (#384: "Linen · Elsewhere › Ironforge"): that zone's
	-- map, unless it is open or inside the open map's zone
	local zoneID = entry.zonePart and entry.zoneID
	if zoneID then
		local open = ns.MapPlace(openMapID)
		return (open and (open.mapID == zoneID or open.zoneID == zoneID)) and openMapID or zoneID
	end
	local spots = ns.PlacesOf(entry) -- an item's: also where its other sources are (#384)
	if not spots then
		return entry.mapID
	end
	if openMapID then
		for _, spot in ipairs(spots) do
			local spotMap = ns.AreaMap(spot)
			if spotMap and ns.IsMapInside(spotMap, openMapID) then
				return openMapID
			end
		end
	end
	return Waypoint.SpotFor(entry).mapID
end

-- Tells other addons which result was picked (API/Callbacks.lua)
local function tellChosen(result)
	if ns.Callbacks and ns.Callbacks.Has("RESULT_CHOSEN") then
		ns.Callbacks.Fire("RESULT_CHOSEN", ns.PublicResult(result))
	end
end

-- Goes to a result. text: what the player had typed (for the history).
-- opts.quiet: another addon asked (MapScoutAPI:ShowResult), not the player:
-- not remembered (history, frequency) and RESULT_CHOSEN isn't told.
function Waypoint.Go(result, text, opts)
	local quiet = opts and opts.quiet
	local entry = result.item.entry
	if not (entry.mapID and entry.x and entry.y) then
		return false
	end
	GameTooltip:Hide()
	local goTo = WorldMapFrame and Waypoint.MapFor(entry, WorldMapFrame:GetMapID())
	if goTo and WorldMapFrame:GetMapID() ~= goTo then
		WorldMapFrame:SetMapID(goTo) -- the list searches again for the new map...
	end
	ns.Results.Used(result) -- ...and is closed after that (the side panel keeps it)
	if ns.SearchBar.box then
		ns.SearchBar.box:ClearFocus()
	end
	if entry.isMap then -- a whole map (a zone, a continent): opening it is all
		ns.Preview.Unpin()
		if not quiet then
			Waypoint.Remember(result.parent or result, text)
			tellChosen(result)
		end
		return true
	end
	ns.Preview.Pin(entry) -- stays until another result is clicked
	if not quiet then
		Waypoint.Remember(result.parent or result, text) -- a source row: its item
		tellChosen(result)
	end
	return true
end
