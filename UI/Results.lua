-- MapScout: the list of results under the search bar.
--   In <open map>          results in the open map (or inside it), with distance,
--                          nearest first (Engine.NearestFirst); the nearest 10,
--                          then "Show N more" (#448)
--   Elsewhere
--     Continent            the rest as a tree (#445): continents, then their
--       Zone               zones, both by name; a continent starts folded (a
--                          click unfolds it; alone, with nothing here, it is
--                          unfolded); a row doesn't repeat its header's zone
-- Each row: icon, name (a star before it for a favorite, UI/Favorites.lua),
-- subtitle (category · place) and, in this zone, distance.
-- A result with sources (an item: what it drops from, who sells it) is shown
-- once per zone it can be got in (#384): in the open map's section if it is
-- that zone, else under that zone's group, each time with a row for every
-- source it has there, indented, the nearest first (10, then "Show N more");
-- hovering or clicking one
-- shows that source alone. Typed words that name sources, not the item
-- ("linen die", Engine.SourcePass), leave only the sources they name.
-- With text but no results, a short hint. The list has a limited height and
-- scrolls. Rows come from a small pool: only the lines in view have a row,
-- laid out again as the list scrolls, so no frames are created while typing.
-- Hovering a row previews the place on the map (UI/Preview.lua); clicking
-- it goes there (UI/Waypoint.lua). From the box, the keyboard selects a
-- row (Up/Down, Tab for the next group; also group rows, continents and
-- "Show N more", #465): the
-- selected row is lit, kept in view and previewed like a hovered one. A click anywhere else (the map, one of its
-- pins...) closes the list and leaves the box; clicking the box shows it again.
-- The list opens only when the box is used (typing, focus, Enter): searches
-- run by themselves (a provider finishing its build) never open it.
-- On the windowed map the list fills MapScout's side panel under the box
-- (UI/SidePanel.lua, #410): no row cap, no border of its own, and it stays
-- open while there is text (a click elsewhere only leaves the box); a
-- result's details take its place, and "Back" brings it back as it was.

local _, ns = ...
local L = ns.L

local Results = {}
ns.Results = Results

Results.LEVEL = 5 -- over the map's border; the side panel's body is at 2 (UI/SidePanel.lua)
Results.ROW_HEIGHT = 20
Results.HEADER_HEIGHT = 18
Results.MAX_VISIBLE_ROWS = 12
Results.WIDTH_EXTRA = 28 -- the gear and some air to the right of the box
Results.MIN_WIDTH = 300 -- never narrower, even when the box is
Results.DEFAULT_ICON = "Interface\\Icons\\INV_Misc_Map_01"
Results.MAX_SOURCES = 10 -- source rows under a result (or points under a group row), then "Show N more"
Results.SOURCE_INDENT = 16
Results.TREE_STEP = 12 -- "Elsewhere" as a tree (#445): a continent level with "Elsewhere" (#451), its zones one step in, their rows two
Results.ELSEWHERE_GAP = 10 -- room above "Elsewhere", apart from the open map's results
Results.CONTINENT_GAP = 0 -- room above a continent's header: none, they read as one list (#451)
Results.ZONE_GAP = 6 -- room above a zone's header...
Results.ZONE_BELOW = 3 -- ...and between a zone's name and its rows
Results.ZONE_SHOWN = 10 -- results shown in "In <zone>" before "Show N more" (#448)
-- A result of another zone this close to the player counts as here (#695):
-- standing by a border, what is a few steps away over it shows in "In <zone>"
-- with its zone named, not under "Elsewhere". About what the minimap shows.
Results.NEARBY_YARDS = 150
Results.WHEEL_STEP = 2 -- rows the mouse wheel scrolls per notch, gliding there
Results.FOLD_SIZE = 14 -- the + / - of a result with many points
Results.MAX_ZONES = 3 -- zones named in the subtitle of part of a split result (#376)
Results.MIN_SUBTITLE = 24 -- less room than this for the subtitle: hidden
local SHOW_MORE_KEY = "zone:more" -- in Results.unfolded: the open map's results all shown (#448)
Results.unfolded = {} -- unfold key -> true/false: its points are listed or not (until the text changes)

-- Whether a group row's points are listed: as the player left it with this
-- text, else folded, unless its entry asks to start unfolded (unfolded = true:
-- the stops of the route the player follows, #327)
-- A result split in two (#376: its places here and elsewhere) has an unfold
-- key for each part, so each one unfolds by itself.
local function unfoldKey(result)
	return result.unfoldKey or result.item.key
end

function Results.IsUnfolded(result)
	local state = Results.unfolded[unfoldKey(result)]
	if state == nil then
		return result.item.entry.unfolded == true
	end
	return state
end

local rows = {} -- the pool of row frames, as many as fit in view
local tops, heights = {}, {} -- where each line starts in the list, and how tall it is
Results.lines = {} -- what is shown: { kind = "places"|"zone"|"elsewhere"|"continent"|"group"|"result"|"empty"|"hint"|"didyoumean", ... }
local highlighted -- the line another addon lit (MapScoutAPI:HighlightPlace)
local hovered -- the result under the mouse (or selected), as told to other addons

-- Other addons follow the hovered result (API/Callbacks.lua): RESULT_LEAVE for
-- the one before, RESULT_HOVER for the new one, each told once (rows filled
-- again under a still mouse don't repeat it). They get its entry with the
-- provider and key, copied (ns.PublicResult).

local function tellHover(result)
	local entry = result and result.item.entry
	if entry == (hovered and hovered.item.entry) then
		return
	end
	local before = hovered
	hovered = result
	local Callbacks = ns.Callbacks
	if not Callbacks then
		return
	end
	if before and Callbacks.Has("RESULT_LEAVE") then
		Callbacks.Fire("RESULT_LEAVE", ns.PublicResult(before))
	end
	if result and Callbacks.Has("RESULT_HOVER") then
		Callbacks.Fire("RESULT_HOVER", ns.PublicResult(result))
	end
end

-- Building the lines ------------------------------------------------------------

local function categoryName(item)
	local record = ns.Registry.Get(item.provider)
	-- a line of a source or point (made below) says its item's category; an
	-- item of the index has it in its entry (#417)
	local id = item.category or (item.entry and item.entry.category)
	if record and id then
		for _, category in ipairs(record.spec.categories or {}) do
			if category.id == id then
				return category.name
			end
		end
	end
	return record and record.spec.name
end

-- header: the zone the header above it names; said there, not again (#445)
local function subtitle(result, header)
	local entry, parts = result.item.entry, {}
	-- a quest of the log asks for it: "For: <quest>", worked out now (#416)
	local quest = ns.Index.Wanted(result.item)
	local own = type(quest) == "string" and L.ITEMS_FOR_QUEST:format(quest) or ns.Subtitle(entry)
		or categoryName(result.item)
	if own and header then
		local kept = {}
		for piece in (own .. " · "):gmatch("(.-) · ") do
			if piece ~= header then
				kept[#kept + 1] = piece
			end
		end
		own = #kept > 0 and table.concat(kept, " · ") or nil
	end
	-- a vein or herb: the skill it needs, coloured by the character's (#670)
	parts[#parts + 1] = ns.Gathering and ns.Gathering.SkillText and ns.Gathering.SkillText(entry)
	parts[#parts + 1] = own
	if entry.roams or entry.route then
		parts[#parts + 1] = L.RESULTS_ROAMS -- one spot of its route, not where it is now
	end
	if entry.spots then
		local count = 0
		for _, list in ipairs(entry.spots) do
			count = count + ns.AreaSize(list)
		end
		parts[#parts + 1] = count == 1 and L.RESULTS_SPOT or L.RESULTS_SPOTS:format(count) -- may be at any of them
	elseif entry.areas and #entry.areas > 1 then
		parts[#parts + 1] = L.RESULTS_AREAS:format(#entry.areas)
	end
	local place = ns.MapPlace(entry.mapID)
	if result.nearZone then
		parts[#parts + 1] = result.nearZone -- just over a border (#695): its zone
	elseif place and result.inZone and place.mapID ~= ns.Map.GetMapID() then
		parts[#parts + 1] = place.name -- a city or place inside the open map
	end
	return table.concat(parts, " · ")
end

-- A result of another zone near the player (#695): { zone (its zone's name),
-- zoneID, yards }, or nil when it is farther than NEARBY_YARDS, has no
-- place or is a whole map. mapID, x, y: the player's position.
function Results.Nearby(result, mapID, x, y)
	local entry = result.item and result.item.entry
	if not entry or entry.isMap or not mapID then
		return nil
	end
	local yards = result.yards or ns.EntryDistance(entry, mapID, x, y)
	if not yards or yards > Results.NEARBY_YARDS then
		return nil
	end
	local place = ns.MapPlace(Results.GroupMap(entry, mapID, x, y))
	if not place then
		return nil
	end
	return { zone = place.zoneName or place.name, zoneID = place.zoneID or place.mapID, yards = yards }
end

-- Puts a result in a list sorted by distance: before the first farther or
-- with no distance
local function insertByDistance(list, result)
	for i, other in ipairs(list) do
		if other.yards == nil or other.yards > result.yards then
			table.insert(list, i, result)
			return
		end
	end
	list[#list + 1] = result
end

-- Within a zone, the veins and herbs the character can gather first (#670)
local function resultEntry(result)
	return result.item and result.item.entry
end

local function gatherableFirst(results)
	local gathering = ns.Gathering
	return gathering and gathering.GatherableFirst and gathering.GatherableFirst(results, resultEntry) or results
end

local function categoryLabel(providerID, categoryID)
	local record = ns.Registry.Get(providerID)
	if record then
		for _, category in ipairs(record.spec.categories or {}) do
			if category.id == categoryID then
				return category.name
			end
		end
		return record.spec.name
	end
	return categoryID
end

-- "Nothing in Zones; showing all of Places"
-- The map a result is grouped under: a result at many places (spots, areas:
-- an item's vendors, a creature) under its place nearest to the player, as
-- its distance and a click use (#361); any other under its own map
function Results.GroupMap(entry, hereMap, hereX, hereY)
	local places = ns.PlacesOf(entry)
	if places and hereMap then
		local nearest = ns.NearestSpot(places, hereMap, hereX, hereY)
		if nearest then
			return nearest
		end
	end
	return entry.mapID
end

local function widenedNote(widened)
	local narrowed, wide, seen = {}, {}, {}
	for _, filter in ipairs(widened) do
		narrowed[#narrowed + 1] = categoryLabel(filter.provider, filter.category)
		if not seen[filter.provider] then
			seen[filter.provider] = true
			local record = ns.Registry.Get(filter.provider)
			wide[#wide + 1] = record and record.spec.name or filter.provider
		end
	end
	return L.RESULTS_WIDENED:format(table.concat(narrowed, ", "), table.concat(wide, ", "))
end

-- Why the @ categories of a query have nothing (a category's empty text: no
-- fishing pools known yet), or an empty list
local function emptyNotes(filters)
	local notes, seen = {}, {}
	for _, filter in ipairs(filters or {}) do
		local record = ns.Registry.Get(filter.provider)
		for _, category in ipairs(record and record.spec.categories or {}) do
			if category.id == filter.category and type(category.empty) == "string" and not seen[category.empty] then
				seen[category.empty] = true
				notes[#notes + 1] = category.empty
			end
		end
	end
	return notes
end

-- The names of the @ filters of a query that are turned off in the options
local function disabledFilters(filters)
	local names = {}
	for _, filter in ipairs(filters or {}) do
		local record = ns.Registry.Get(filter.provider)
		if record and not record.enabled then
			names[#names + 1] = record.spec.name
		elseif record and filter.category and not ns.Registry.IsCategoryEnabled(filter.provider, filter.category) then
			names[#names + 1] = categoryLabel(filter.provider, filter.category)
		end
	end
	return names
end

-- The rows of a result's sources (an item's: what it drops from), the
-- nearest first (those whose distance can't be known last, in their order).
-- Each is a result of its own for the preview and the click, its parent the
-- result (what the history remembers).
function Results.AddSources(lines, result)
	local list = {}
	for i, source in ipairs(result.item.entry.sources) do
		list[i] = { source = source, order = i, yards = source.mapID and ns.EntryDistance(source) }
	end
	table.sort(list, function(a, b)
		if (a.yards ~= nil) ~= (b.yards ~= nil) then
			return a.yards ~= nil
		end
		if a.yards and a.yards ~= b.yards then
			return a.yards < b.yards
		end
		return a.order < b.order
	end)
	-- the nearest few; a "Show N more" row keeps the rest, until the text changes
	local moreKey = unfoldKey(result) .. ":sources"
	local more
	if #list > Results.MAX_SOURCES and Results.unfolded[moreKey] ~= true then
		more = { kind = "showmore", source = true, key = moreKey, hidden = {},
			text = L.RESULTS_SHOW_MORE:format(#list - Results.MAX_SOURCES) }
	end
	for i, each in ipairs(list) do
		local item = { provider = result.item.provider, category = ns.Index.Category(result.item), key = result.item.key,
			entry = each.source }
		local line = {
			kind = "result", source = true, text = each.source.name, subtitle = each.source.subtitle,
			distance = result.inZone and each.yards and ns.FormatDistance(each.yards) or nil,
			result = { item = item, inZone = result.inZone, parent = result },
		}
		if more and i > Results.MAX_SOURCES then
			more.hidden[#more.hidden + 1] = line
		else
			lines[#lines + 1] = line
		end
	end
	if more then
		lines[#lines + 1] = more
	end
end

-- An item's sources by zone (#384): { [zoneID] = { source, ... } }, the zones
-- in a list in the order their first source came, and the sources with no
-- place (a container from the bags). A source in several zones (a creature,
-- a chest) is in each, as a copy with only that zone's places. words: typed
-- words that must name each source kept (its name or its zone), or nil.
-- The quest of the log that asks for an item (#416), or nil
local function questFor(entry)
	return entry.forQuest or (ns.Items and ns.Items.QuestFor and ns.Items.QuestFor(entry)) or nil
end

function Results.SourcesByZone(entry, words)
	local zones, order, loose = {}, {}, {}
	local function keep(source)
		return not words or ns.Engine.SourceHas(source, words)
	end
	local function into(zoneID, source)
		if not keep(source) then
			return
		end
		local list = zones[zoneID]
		if not list then
			list = {}
			zones[zoneID] = list
			order[#order + 1] = zoneID
		end
		list[#list + 1] = source
	end
	for _, source in ipairs(ns.SourcesOf(entry) or {}) do
		local places = ns.SourcePlaces(source)
		if #places == 0 then
			if keep(source) then
				loose[#loose + 1] = source
			end
		else
			local byZone, inOrder = {}, {}
			for _, place in ipairs(places) do
				local placeMap = ns.AreaMap(place)
				local where = ns.MapPlace(placeMap)
				local zoneID = where and where.zoneID or placeMap
				if not byZone[zoneID] then
					byZone[zoneID] = {}
					inOrder[#inOrder + 1] = zoneID
				end
				table.insert(byZone[zoneID], place)
			end
			if #inOrder == 1 then
				into(inOrder[1], source)
			else
				for _, zoneID in ipairs(inOrder) do
					local copy = {}
					for key, value in pairs(source) do
						copy[key] = value
					end
					local first = byZone[zoneID][1]
					if source.areas then
						copy.areas = byZone[zoneID]
					end
					local point = Results.PointsOf({ areas = { first } })[1]
					copy.mapID, copy.x, copy.y = ns.AreaMap(first), point and point.x or source.x, point and point.y or source.y
					into(zoneID, copy)
				end
			end
		end
	end
	return zones, order, loose
end

-- An item as one result per zone (#384): { { entry, inZone, zoneID }, ... },
-- the open map's zone first, then the nearest. Each entry is a copy of the
-- item with that zone's sources (and those with no place, in the first one).
-- Empty when no source is left (words: Results.SourcesByZone).
function Results.ItemByZone(entry, openMapID, words)
	local zones, order, loose = Results.SourcesByZone(entry, words)
	local parts = {}
	local function part(sources, zoneID)
		local copy = ns.CopyEntry(entry)
		copy.loadSources, copy.ownSources, copy.load, copy.zones = nil, nil, nil, nil
		copy.sources, copy.zonePart, copy.zoneID = sources, true, zoneID
		copy.mapID, copy.x, copy.y = nil, nil, nil
		local origin -- only this zone's sources' (#412)
		for _, source in ipairs(sources) do
			origin = ns.JoinOrigins(origin, source.origin)
		end
		copy.origin = origin or entry.origin
		for _, source in ipairs(sources) do
			if source.mapID then
				copy.mapID, copy.x, copy.y = source.mapID, source.x, source.y
				break
			end
		end
		if not questFor(entry) then -- "For: <quest>" stays; else how many sources it has here
			copy.subtitle = #sources == 1 and L.ITEMS_ONE_SOURCE or L.ITEMS_SOURCES:format(#sources)
		end
		-- here: its zone is the open map or inside it, or the open map is inside
		-- that zone (a cave); never a whole continent the open zone is in (a
		-- a connector's spawn on no zone: "Eastern Kingdoms" while in Loch Modan)
		local open = ns.MapPlace(openMapID)
		local inZone = zoneID ~= nil and open ~= nil
			and (ns.IsMapNear(zoneID, openMapID) or open.zoneID == zoneID)
		local place = ns.MapPlace(zoneID)
		parts[#parts + 1] = { entry = copy, inZone = inZone, zoneID = zoneID,
			noZone = place ~= nil and place.zoneID == place.continentID, -- on a continent, on no zone: last
			yards = zoneID and ns.EntryDistance(copy) or nil }
	end
	for _, zoneID in ipairs(order) do
		part(zones[zoneID], zoneID)
	end
	table.sort(parts, function(a, b)
		if a.inZone ~= b.inZone then
			return a.inZone
		end
		if a.noZone ~= b.noZone then
			return b.noZone
		end
		if (a.yards ~= nil) ~= (b.yards ~= nil) then
			return a.yards ~= nil
		end
		if a.yards and a.yards ~= b.yards then
			return a.yards < b.yards
		end
		return a.zoneID < b.zoneID
	end)
	if #loose > 0 then
		if parts[1] then
			local first = parts[1].entry
			local sources = first.sources
			for _, source in ipairs(loose) do
				sources[#sources + 1] = source
				first.origin = ns.JoinOrigins(first.origin, source.origin) -- theirs too (#707)
			end
			if not questFor(entry) then
				parts[1].entry.subtitle = L.ITEMS_SOURCES:format(#sources)
			end
		else
			part(loose, nil)
		end
	end
	return parts
end

-- The places of a result found at many points (#323): each of its spots (a
-- vein, an herb), or the middle of each of its areas (a creature), or its
-- named points (the stops of a route: with their own name, subtitle and icon,
-- #327). Fewer than two: it is a single place, as any result.
function Results.PointsOf(entry)
	local list = {}
	if type(entry.points) == "table" then
		for _, point in ipairs(entry.points) do
			list[#list + 1] = { mapID = point.mapID, x = point.x, y = point.y,
				name = point.name, subtitle = point.subtitle, icon = point.icon, id = point.id }
		end
	elseif type(entry.spots) == "table" then
		for _, spot in ipairs(entry.spots) do
			local mapID = ns.AreaMap(spot)
			for i = 1, ns.AreaSize(spot) do
				local x, y = ns.AreaPoint(spot, i)
				list[#list + 1] = { mapID = mapID, x = x, y = y }
			end
		end
	elseif type(entry.areas) == "table" then
		for _, area in ipairs(entry.areas) do
			local sx, sy, n = 0, 0, ns.AreaSize(area)
			for i = 1, n do
				local x, y = ns.AreaPoint(area, i)
				sx, sy = sx + x, sy + y
			end
			if n > 0 then
				list[#list + 1] = { mapID = ns.AreaMap(area), x = sx / n, y = sy / n }
			end
		end
	end
	return list
end

-- A result at many places (spots, areas) split by the open map (#376): its
-- places inside that map and the others, each as an entry of its own (a
-- shallow copy, its own point the first of its places); nil when they are
-- not on both sides. Named points (a route's stops) are never split. An
-- item's sources (its vendors, what it drops from) are split the same way: a
-- source here when its point or one of its areas is (one with no place, a
-- container from the bags, goes with the others).
function Results.SplitByMap(entry, mapID)
	local field = entry.spots and "spots" or (entry.areas and "areas") or nil
	if not (field and mapID) or entry.points or entry.isMap then
		return nil
	end
	local here, others = {}, {}
	for _, list in ipairs(entry[field]) do
		local listMap = ns.AreaMap(list)
		table.insert(listMap and ns.IsMapNear(listMap, mapID) and here or others, list)
	end
	if #here == 0 or #others == 0 then
		return nil
	end
	local sourcesHere, sourcesOthers = {}, {}
	for _, source in ipairs(type(entry.sources) == "table" and entry.sources or {}) do
		local inside = source.mapID ~= nil and ns.IsMapNear(source.mapID, mapID)
		for _, area in ipairs(source.areas or {}) do
			local areaMap = ns.AreaMap(area)
			inside = inside or (areaMap ~= nil and ns.IsMapNear(areaMap, mapID))
		end
		table.insert(inside and sourcesHere or sourcesOthers, source)
	end
	local function part(lists, sources)
		local copy = ns.CopyEntry(entry)
		copy[field] = lists
		if entry.sources then
			copy.sources, copy.nodesJoined = sources, true
		end
		if entry.subtitleZones or entry.describe then -- its subtitle is the zones of its places: only this part's
			local zones = ns.ZonesText(ns.ZonesOf(lists), Results.MAX_ZONES)
			local prefix = ns.SubtitlePrefix(entry)
			copy.subtitle = prefix and zones and (prefix .. " · " .. zones) or prefix or zones
		end
		local first = Results.PointsOf({ [field] = { lists[1] } })[1]
		copy.mapID, copy.x, copy.y = ns.AreaMap(lists[1]), first and first.x or entry.x, first and first.y or entry.y
		return copy
	end
	return part(here, sourcesHere), part(others, sourcesOthers)
end

-- The rows of an unfolded result's points, the nearest first (those whose
-- distance can't be known last, in their order); named points keep the order
-- they came in (a route's stops). Each one is a place of its own (click,
-- preview, menu), its parent the result (what the history keeps).
-- zoneMapID: the map its header names; a point inside it says its
-- coordinates instead of repeating that name (#376).
function Results.AddPoints(lines, result, groupLine, zoneMapID)
	local entry, list = result.item.entry, {}
	for i, point in ipairs(Results.PointsOf(entry)) do
		list[i] = { point = point, order = i, yards = ns.DistanceToPlayer(point.mapID, point.x, point.y) }
	end
	table.sort(list, function(a, b)
		if entry.points then
			return a.order < b.order
		end
		if (a.yards ~= nil) ~= (b.yards ~= nil) then
			return a.yards ~= nil
		end
		if a.yards and a.yards ~= b.yards then
			return a.yards < b.yards
		end
		return a.order < b.order
	end)
	-- the nearest 10; a "Show N more" row keeps the rest, until the text changes (#465)
	local moreKey = unfoldKey(result) .. ":points"
	local more
	if #list > Results.MAX_SOURCES and Results.unfolded[moreKey] ~= true then
		more = { kind = "showmore", source = true, key = moreKey, hidden = {}, groupLine = groupLine,
			text = L.RESULTS_SHOW_MORE:format(#list - Results.MAX_SOURCES) }
	end
	for i, each in ipairs(list) do
		local point = each.point
		local place = ns.MapPlace(point.mapID)
		local where = place and place.name
		if zoneMapID and ns.IsMapInside(point.mapID, zoneMapID) and point.x and point.y then
			where = L.PREVIEW_COORDS:format(point.x * 100, point.y * 100) -- the header already names the map
		end
		local placeEntry = { id = point.id, name = point.name or entry.name, mapID = point.mapID, x = point.x, y = point.y,
			icon = point.icon or entry.spotIcon or entry.icon, subtitle = point.subtitle or where,
			origin = point.origin or entry.origin }
		local item = { provider = result.item.provider, category = ns.Index.Category(result.item), key = result.item.key,
			entry = placeEntry }
		local line = {
			kind = "result", source = true, groupLine = groupLine, text = placeEntry.name, subtitle = placeEntry.subtitle,
			distance = each.yards and ns.FormatDistance(each.yards) or nil,
			result = { item = item, inZone = result.inZone, parent = result },
		}
		if more and i > Results.MAX_SOURCES then
			more.hidden[#more.hidden + 1] = line
		else
			lines[#lines + 1] = line
		end
	end
	if more then
		lines[#lines + 1] = more
	end
end

-- Whether a result's own name has every typed word (as a word's start:
-- "montana crestagran" is in "Montañas Crestagrana"), not only its search
-- words (an item's zones)
function Results.InName(result, words)
	if not (words and #words > 0) then
		return false
	end
	-- an index item's name words are the first nameCount of its words (#417)
	local item = result.item
	local nameWords, count = item.words, item.nameCount
	if not (nameWords and count) then
		nameWords = ns.SplitWords(item.name or "")
		count = #nameWords
	end
	for _, word in ipairs(words) do
		local found = false
		for i = 1, count do
			local nameWord = nameWords[i]
			if nameWord:sub(1, #word) == word then
				found = true
				break
			end
		end
		if not found then
			return false
		end
	end
	return true
end

-- Whether the typed words name a place (#393): a result of Places with every
-- word in its own name. Things found there only because their zone is a
-- search word, or that share one word with it, don't.
function Results.NamesPlace(result, words)
	return result.item.provider == "geography" and Results.InName(result, words)
end

-- The results without what a result the text names in full drops (#762): a
-- creature searched by its whole name ("Crocolisco gigante de Los
-- Humedales"), not an item (an item lists its sources below it), finds the
-- items it drops too, only through it as their source (Engine.SourcePass:
-- sourceWords); those are left out: the creature is what was asked for, and
-- its card lists what it drops
function Results.WithoutDropsOfNamed(results, text, sourceWords)
	local wanted = type(text) == "string" and ns.Normalize(text) or ""
	if wanted == "" or not (sourceWords and next(sourceWords)) then
		return results
	end
	local named = false
	for _, result in ipairs(results) do
		local entry = result.item.entry
		if not (entry.sources or entry.loadSources) and ns.Normalize(entry.name or "") == wanted then
			named = true
			break
		end
	end
	if not named then
		return results
	end
	local kept = {}
	for _, result in ipairs(results) do
		local through = false
		if sourceWords[result.item] then
			for _, source in ipairs(ns.SourcesOf(result.item.entry) or {}) do
				if ns.Normalize(source.name or "") == wanted then
					through = true
					break
				end
			end
		end
		if not through then
			kept[#kept + 1] = result
		end
	end
	return kept
end

-- The results without the plants and veins that are already a source of an
-- item found too (#467: "Silverleaf" the herb inside "Silverleaf" the item),
-- unless the search asked for nodes (@herb, @ore, @gathering)
function Results.WithoutJoinedNodes(results, query)
	for _, filter in ipairs(query and query.filters or {}) do
		if filter.provider == "gathering" then
			return results
		end
	end
	local joined, any = {}, false
	for _, result in ipairs(results) do
		local entry = result.item.entry
		if entry.sources or entry.loadSources then
			for _, source in ipairs(ns.SourcesOf(entry) or {}) do
				if source.kind == "node" then
					joined[source.id] = true
					any = true
				end
			end
		end
	end
	if not any then
		return results
	end
	local kept = {}
	for _, result in ipairs(results) do
		local item = result.item
		local node = item.provider == "gathering" and ns.Gathering and ns.Gathering.SOURCE_KINDS[item.entry.category]
		if not (node and joined["node:" .. ns.Normalize(item.entry.name or "")]) then
			kept[#kept + 1] = result
		end
	end
	return kept
end

-- What tells one search from another for what stays unfolded: the text as
-- typed, lowercase, spaces trimmed and joined
function Results.FoldText(query)
	local raw = query and (query.raw or query.text) or ""
	return strtrim((raw:lower():gsub("%s+", " ")))
end

-- Turns the engine's results into the lines of the list.
function Results.Build(results, query, stats)
	local lines = {}
	results = Results.WithoutJoinedNodes(results, query)
	-- A new search: every result with many points starts folded again. The
	-- text as typed, @ words included (#476: @enemigo and @hierba have no
	-- other text, and were taken for the same search)
	local text = Results.FoldText(query)
	if text ~= Results.foldText then
		Results.unfolded, Results.foldText = {}, text
	end
	if #results == 0 then
		local off = disabledFilters(stats and stats.disabledByText or (query and query.filters))
		if #off > 0 then
			lines[1] = { kind = "empty", text = L.RESULTS_DISABLED:format(table.concat(off, ", ")) }
		elseif query and (query.text ~= "" or #query.filters > 0) and Results.LoadingText(stats and stats.partial) then
			-- part of the index still being built (#565) or a connector still
			-- loading (#569): not "No results" yet
			lines[1] = { kind = "hint", loading = true,
				text = Results.LoadingText(stats and stats.partial, L.RESULTS_LOADING) }
		elseif query and (query.text ~= "" or #query.filters > 0) then
			lines[1] = { kind = "empty", text = L.RESULTS_NONE }
			local suggestion = stats and stats.didYouMean
			if suggestion then -- "Did you mean «ventormenta»?": clicking it searches that
				lines[2] = { kind = "didyoumean", suggestion = suggestion,
					text = L.RESULTS_DID_YOU_MEAN:format(strtrim(suggestion.text)) }
			end
			-- an @ category with nothing yet says why, instead of the usual hint
			local notes = emptyNotes(query.filters)
			for _, note in ipairs(notes) do
				lines[#lines + 1] = { kind = "hint", text = note }
			end
			if #notes == 0 then
				lines[#lines + 1] = { kind = "hint", text = L.RESULTS_HINT }
			end
		end
		return lines
	end

	local loading = Results.LoadingText(stats and stats.partial) -- more still coming: on top (#565, #569)
	if loading then
		lines[#lines + 1] = { kind = "hint", loading = true, text = loading }
	end
	if stats and stats.widened then
		lines[#lines + 1] = { kind = "hint", text = widenedNote(stats.widened) }
	end

	-- A place the text names goes first, above everything (#393)
	local words = query and query.words
	local places, rest = {}, {}
	for _, result in ipairs(results) do
		table.insert(Results.NamesPlace(result, words) and places or rest, result)
	end
	if #places > 0 then
		-- the text is a place: what was found only by its zone (an item that
		-- drops there) is left out; what has the words in its name stays
		local named = {}
		for _, result in ipairs(rest) do
			if Results.InName(result, words) then
				named[#named + 1] = result
			end
		end
		rest = named
	end
	results = Results.WithoutDropsOfNamed(rest, query and query.text, stats and stats.sourceWords)

	local openMapID = ns.Map.GetMapID()
	local openPlace = ns.MapPlace(openMapID)
	local zone, groups, order, headerMaps, headerNames = {}, {}, {}, {}, {}
	local hereMap, hereX, hereY = ns.PlayerMapPosition()
	-- A result here at many places that are also in other zones (#376): its
	-- places here under this map, the rest elsewhere, as two results
	local list = {}
	local sourceWords = stats and stats.sourceWords
	for _, result in ipairs(results) do
		local function part(entry, inZone, suffix)
			local item = {}
			for key, value in pairs(result.item) do
				item[key] = value
			end
			item.entry = entry
			local copy = {}
			for key, value in pairs(result) do
				copy[key] = value
			end
			copy.item, copy.inZone, copy.unfoldKey = item, inZone, result.item.key .. suffix
			return copy
		end
		local here, others = nil, nil
		local entry = result.item.entry
		if ns.SourcesOf(entry) then
			-- an item: once per zone, with its sources there (#384)
			for _, each in ipairs(Results.ItemByZone(entry, openMapID, sourceWords and sourceWords[result.item])) do
				local copy = part(each.entry, each.inZone, "@" .. tostring(each.zoneID))
				copy.yards = each.yards
				list[#list + 1] = copy
			end
		elseif result.inZone then
			here, others = Results.SplitByMap(entry, openMapID)
		end
		if here then
			list[#list + 1] = part(here, true, "@here")
			list[#list + 1] = part(others, false, "@others")
		elseif not ns.SourcesOf(entry) then
			list[#list + 1] = result
		end
	end
	-- standing in the open zone, what is just over a border counts as here (#695)
	local standingHere = hereMap ~= nil and openMapID ~= nil and ns.IsMapNear(hereMap, openMapID)
	local nearby = {}
	for _, result in ipairs(list) do
		local near = standingHere and not result.inZone and Results.Nearby(result, hereMap, hereX, hereY)
		if near then
			local copy = {}
			for key, value in pairs(result) do
				copy[key] = value
			end
			copy.inZone, copy.nearZone, copy.yards = true, near.zone, near.yards
			nearby[#nearby + 1] = copy
			headerMaps[copy] = near.zoneID
			headerNames[copy] = near.zone
		elseif result.inZone then
			zone[#zone + 1] = result
			headerMaps[result] = openMapID
			headerNames[result] = openPlace and openPlace.name
		else
			local place = ns.MapPlace(Results.GroupMap(result.item.entry, hereMap, hereX, hereY))
			-- a tree (#445): continent, then zone; a result with no zone of its
			-- own goes right under its continent's header
			local top, zoneName
			if not place then
				top = L.RESULTS_NO_PLACE
			elseif result.item.entry.isMap then
				-- a whole map: under the map above it (continents under the world)
				local parent = ns.MapPlace(place.parent)
				top = parent and parent.name or place.name
			elseif not place.continentName then
				-- a map on no continent (Isla de Zephras, #474): a header of its own, at the top
				top = place.zoneName or place.name
				headerMaps[result] = place.zoneID
				headerNames[result] = top
			elseif place.zoneID == place.continentID then
				top = place.continentName -- on the continent itself, on no zone
			else
				top, zoneName = place.continentName, place.zoneName
				headerMaps[result] = place.zoneID
				headerNames[result] = place.zoneName
			end
			local group = groups[top]
			if not group then
				group = { name = top, results = {}, zones = {}, zoneOrder = {} }
				groups[top] = group
				order[#order + 1] = top
			end
			if zoneName then
				if not group.zones[zoneName] then
					group.zones[zoneName] = {}
					group.zoneOrder[#group.zoneOrder + 1] = zoneName
				end
				table.insert(group.zones[zoneName], result)
			else
				table.insert(group.results, result)
			end
		end
	end

	local function addResult(result)
		local entry = result.item.entry
		local line = { kind = "result", result = result, text = entry.name, subtitle = subtitle(result, headerNames[result]) }
		if #Results.PointsOf(entry) > 1 and not ns.SourcesOf(entry) then
			-- Many points: a group row, without distance, that unfolds them (an
			-- item lists its sources instead: who drops or sells it, #384)
			line.group = true
			lines[#lines + 1] = line
			line.zoneMapID = headerMaps[result] -- to unfold it later (Results.ToggleGroup)
			if Results.IsUnfolded(result) then
				Results.AddPoints(lines, result, line, line.zoneMapID)
			end
			return
		end
		if result.inZone and not entry.isMap then
			local yards = result.yards -- worked out by the engine, to sort them
			if yards == nil then
				yards = ns.EntryDistance(entry)
			end
			line.distance = yards and ns.FormatDistance(yards)
		end
		lines[#lines + 1] = line
		if type(entry.sources) == "table" then
			Results.AddSources(lines, result)
		end
	end

	if #places > 0 then
		lines[#lines + 1] = { kind = "zone", text = L.RESULTS_PLACES }
		for _, result in ipairs(places) do
			addResult(result)
		end
	end
	for _, result in ipairs(nearby) do
		insertByDistance(zone, result)
	end
	zone = gatherableFirst(zone)
	if #zone > 0 then
		lines[#lines + 1] = { kind = "zone", text = L.RESULTS_IN_ZONE:format(openPlace and openPlace.name or "?") }
		local first
		for i, result in ipairs(zone) do
			if i == Results.ZONE_SHOWN + 1 then
				first = #lines + 1
			end
			addResult(result)
		end
		-- the nearest few; a "Show N more" row keeps the rest (#448)
		if first and Results.unfolded[SHOW_MORE_KEY] ~= true then
			local more = { kind = "showmore", text = L.RESULTS_SHOW_MORE:format(#zone - Results.ZONE_SHOWN), hidden = {} }
			for i = first, #lines do
				more.hidden[#more.hidden + 1] = lines[i]
				lines[i] = nil
			end
			lines[#lines + 1] = more
		end
	end
	if #order > 0 then
		lines[#lines + 1] = { kind = "elsewhere", text = L.RESULTS_ELSEWHERE }
		-- each row inside its header (#445): its sources and points too
		local function addIndented(result, depth)
			local first = #lines + 1
			addResult(result)
			for i = first, #lines do
				lines[i].depth = depth
			end
		end
		-- continents and their zones by name (#445); "Unknown place" last
		local function byName(a, b)
			if (a == L.RESULTS_NO_PLACE) ~= (b == L.RESULTS_NO_PLACE) then
				return b == L.RESULTS_NO_PLACE
			end
			local na, nb = ns.Normalize(a), ns.Normalize(b)
			if na ~= nb then
				return na < nb
			end
			return a < b
		end
		table.sort(order, byName)
		-- the only continent of a list with nothing in the open map: unfolded,
		-- nothing to choose between (and Enter has a first result)
		local alone = #order == 1 and #zone == 0 and #places == 0
		for _, key in ipairs(order) do
			local group = groups[key]
			table.sort(group.zoneOrder, byName)
			group.results = gatherableFirst(group.results)
			for zoneName, inZone in pairs(group.zones) do
				group.zones[zoneName] = gatherableFirst(inZone)
			end
			-- a continent starts folded: its header unfolds it (Results.ToggleContinent)
			local header = { kind = "continent", text = key, depth = 0, foldKey = "continent:" .. key }
			lines[#lines + 1] = header
			local first = #lines + 1
			for _, result in ipairs(group.results) do
				addIndented(result, 1)
			end
			for _, zoneName in ipairs(group.zoneOrder) do
				-- right under its continent's name, no gap between them (#451)
				lines[#lines + 1] = { kind = "group", text = zoneName, depth = 1, first = lines[#lines] == header }
				for _, result in ipairs(group.zones[zoneName]) do
					addIndented(result, 2)
				end
			end
			local state = Results.unfolded[header.foldKey]
			if state == false or (state == nil and not alone) then
				header.hidden = {}
				for i = first, #lines do
					header.hidden[#header.hidden + 1] = lines[i]
					lines[i] = nil
				end
			end
		end
	end
	return lines
end

-- Frames -----------------------------------------------------------------------

local HEADER_COLOR = { 1, 0.82, 0 } -- the game's gold
local CONTINENT_COLOR = { 0.92, 0.92, 0.92 } -- "Elsewhere" tree (#445): a continent bright...
local ZONE_COLOR = { 0.85, 0.72, 0.45 } -- ...its zones a soft gold, apart from the grey subtitles
local SUGGESTION_COLOR = { 0.4, 0.78, 1 } -- a link: it can be clicked

local function iconOf(item)
	local record = ns.Registry.Get(item.provider)
	return item.entry.icon or (record and record.spec.icon) or Results.DEFAULT_ICON
end

local function setIcon(texture, icon)
	if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(icon) then
		texture:SetAtlas(icon)
	else
		texture:SetTexture(icon)
	end
end

Results.NOTICE_COLOR = { 0.35, 0.65, 1, 0.22 } -- a notice's band: light blue
Results.NOTICE_TEXT = { 0.75, 0.88, 1 }

local function createRow(parent, index)
	local row = CreateFrame("Button", nil, parent)
	row:SetHeight(Results.ROW_HEIGHT)
	row.index = index
	row.Icon = row:CreateTexture(nil, "ARTWORK")
	row.Icon:SetSize(16, 16)
	row.Icon:SetPoint("LEFT", 4, 0)
	row.Name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	row.Name:SetPoint("LEFT", row.Icon, "RIGHT", 4, 0)
	row.Name:SetJustifyH("LEFT")
	row.Name:SetWordWrap(false)
	row.Sub = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	row.Sub:SetPoint("LEFT", row.Name, "RIGHT", 6, 0)
	row.Sub:SetJustifyH("LEFT")
	row.Sub:SetWordWrap(false)
	row.Distance = row:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	row.Distance:SetPoint("RIGHT", -4, 0)
	row.Sub:SetPoint("RIGHT", row.Distance, "LEFT", -4, 0)
	row.Highlight = row:CreateTexture(nil, "HIGHLIGHT")
	row.Highlight:SetAllPoints()
	row.Highlight:SetColorTexture(1, 1, 1, 0.08)
	row.Selected = row:CreateTexture(nil, "BACKGROUND")
	row.Selected:SetAllPoints()
	row.Selected:SetColorTexture(1, 0.82, 0, 0.18) -- the game's gold, faint
	row.Selected:Hide()
	-- "Loading more results…" (#565): a light blue band behind it
	row.Notice = row:CreateTexture(nil, "BACKGROUND")
	row.Notice:SetPoint("TOPLEFT", 0, -1)
	row.Notice:SetPoint("BOTTOMRIGHT", 0, 1)
	row.Notice:SetColorTexture(Results.NOTICE_COLOR[1], Results.NOTICE_COLOR[2], Results.NOTICE_COLOR[3],
		Results.NOTICE_COLOR[4])
	row.Notice:Hide()
	row.Fold = row:CreateTexture(nil, "ARTWORK")
	row.Fold:SetSize(Results.FOLD_SIZE, Results.FOLD_SIZE)
	row.Fold:SetPoint("RIGHT", -4, 0)
	row.Fold:Hide()
	-- Hover: preview on the map and tooltip (MapScout's own rows)
	row:SetScript("OnEnter", function(self)
		local line = self.line
		if not (line and line.kind == "result") then
			return
		end
		ns.Preview.Show(line.result.item.entry)
		tellHover(line.result)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		ns.Preview.FillTooltip(GameTooltip, line.result, line.subtitle, line.distance)
		if line.group then
			GameTooltip:AddLine(Results.IsUnfolded(line.result) and L.RESULTS_FOLD or L.RESULTS_UNFOLD, 0.5, 0.5, 0.5)
		end
		if ns.Menu and #ns.Menu.For(line.result) > 0 then -- only when its menu has something
			GameTooltip:AddLine(L.RESULTS_RIGHT_CLICK, 0.5, 0.5, 0.5)
		end
		ns.Preview.AddOrigin(GameTooltip, line.result.item.entry) -- the very last line (#412)
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", function()
		ns.Preview.Hide()
		GameTooltip:Hide()
		tellHover(nil)
	end)
	-- Click: go there; right click: the result's menu (UI/Menu.lua)
	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row:SetScript("OnClick", function(self, button)
		local line = self.line
		if line and line.kind == "result" and button == "RightButton" then
			ns.Menu.Open(self, line.result)
		elseif line and line.kind == "continent" then
			Results.ToggleContinent(line)
		elseif line and line.kind == "showmore" then
			Results.ShowMore(line)
		elseif line and line.group then
			Results.ToggleGroup(line)
		elseif line and line.kind == "result" then
			ns.Waypoint.Go(line.result, ns.SearchBar.box:GetText())
		elseif line and line.kind == "didyoumean" then
			Results.UseSuggestion(line.suggestion)
		end
	end)
	return row
end

-- The text of a line's row: a favorite's name has a star before it (only on
-- the result's own row, not on its source or point rows)
function Results.RowText(line)
	if line.kind == "result" and not line.source and ns.Favorites and ns.Favorites.Is(line.result) then
		return ns.Favorites.STAR .. " " .. line.text
	end
	return line.text
end

-- The text's full width (also once it's been cut to fit)
local function textWidth(text)
	local measure = text.GetUnboundedStringWidth or text.GetStringWidth
	return measure and measure(text) or 0
end

-- How a result's name fits in its row: the width to give the name (nil: its
-- own, it fits) and whether the subtitle still has room after it. "room" is
-- the space between the icon and what is at the right (the distance, the + / -).
function Results.FitName(room, nameWidth)
	if nameWidth >= room then
		return math.max(1, room), false -- cut with "..."
	end
	return nil, room - nameWidth - 6 >= Results.MIN_SUBTITLE -- 6: the gap before the subtitle
end

-- The room above a header of the "Elsewhere" tree (#445)
local function headerGap(line)
	return (line.kind == "elsewhere" and Results.ELSEWHERE_GAP) or (line.kind == "continent" and Results.CONTINENT_GAP)
		or (line.kind == "group" and not line.first and Results.ZONE_GAP) or 0
end

-- The room under a header, before its rows
local function headerBelow(line)
	return line.kind == "group" and Results.ZONE_BELOW or 0
end

-- How far in a line is drawn for its place in the "Elsewhere" tree (#445)
local function treeIndent(line)
	return (line.depth or 0) * Results.TREE_STEP
end

-- Where a row's icon starts: inside its header, a source or point further in
local function iconLeft(line)
	return 4 + treeIndent(line) + (line.source and Results.SOURCE_INDENT or 0)
end

-- Cuts a result's name before the distance (or the + / -) when it doesn't fit
local function fitName(row, line)
	row.Name:SetWidth(0) -- its own width, to measure it
	local left = iconLeft(line) + 16 + 4 -- the icon and its gaps
	local right = 4
	if row.Distance:IsShown() then
		right = right + textWidth(row.Distance) + 4
	elseif row.Fold:IsShown() then
		right = right + Results.FOLD_SIZE + 4
	end
	local width, withSubtitle = Results.FitName((row:GetWidth() or 0) - left - right, textWidth(row.Name))
	if width then
		row.Name:SetWidth(width)
	end
	row.Sub:SetShown(withSubtitle)
end

-- Fills a row with a line; its height was worked out before (lineHeight)
local function fillRow(row, line, height)
	row.line = line
	local isResult = line.kind == "result"
	row.Selected:SetShown(Results.lines[Results.selected or 0] == line) -- any row the keyboard reaches (#465)
	row.Notice:SetShown(line.loading == true)
	row.Name:SetJustifyH(line.loading and "CENTER" or "LEFT") -- a row once the notice is left-aligned again
	if isResult and line == highlighted then -- lit by another addon, as a hover
		row:LockHighlight()
	else
		row:UnlockHighlight()
	end
	local isContinent = line.kind == "continent"
	row:EnableMouse(isResult or isContinent or line.kind == "didyoumean" or line.kind == "showmore")
	row.Icon:SetShown(isResult)
	row.Sub:SetShown(isResult)
	row.Distance:SetShown(isResult and line.distance ~= nil)
	row.Fold:SetShown((isResult and line.group == true) or isContinent)
	row.Fold:ClearAllPoints()
	row.Highlight:ClearAllPoints()
	row.Highlight:SetPoint("TOPLEFT", 0, -headerGap(line)) -- the hover lights the header, not the gap above
	row.Highlight:SetPoint("BOTTOMRIGHT")
	if isContinent then -- level with its name, under the gap above it
		row.Fold:SetPoint("BOTTOMRIGHT", -4, 2)
		row.Fold:SetTexture(line.hidden and "Interface\\Buttons\\UI-PlusButton-Up"
			or "Interface\\Buttons\\UI-MinusButton-Up")
	else
		row.Fold:SetPoint("RIGHT", -4, 0)
	end
	if line.group then
		row.Fold:SetTexture(Results.IsUnfolded(line.result) and "Interface\\Buttons\\UI-MinusButton-Up"
			or "Interface\\Buttons\\UI-PlusButton-Up")
	end
	row.Name:ClearAllPoints()
	row.Icon:ClearAllPoints()
	row.Icon:SetPoint("LEFT", iconLeft(line), 0)
	if isResult then
		setIcon(row.Icon, iconOf(line.result.item))
		local entry = line.result.item.entry
		local tint = entry.iconColor -- e.g. a quest's difficulty
		if type(tint) == "table" and tint.r then
			row.Icon:SetDesaturated(true)
			row.Icon:SetVertexColor(tint.r, tint.g, tint.b)
		else
			row.Icon:SetDesaturated(false)
			row.Icon:SetVertexColor(1, 1, 1)
		end
		row.Name:SetPoint("LEFT", row.Icon, "RIGHT", 4, 0)
		if entry.dimmed then -- e.g. a flight master not known yet
			row.Name:SetTextColor(0.6, 0.6, 0.6)
		else
			row.Name:SetTextColor(1, 1, 1)
		end
		row.Sub:SetText(line.subtitle or "")
		row.Distance:SetText(line.distance or "")
	elseif line.kind == "empty" or line.kind == "hint" then
		-- notes wrap onto more lines when they don't fit (the row grows)
		row.Name:SetPoint("TOPLEFT", 4, -3)
		row.Name:SetPoint("RIGHT", row, "RIGHT", -4, 0)
		if line.loading then -- on its light blue band, in the middle
			row.Name:SetTextColor(Results.NOTICE_TEXT[1], Results.NOTICE_TEXT[2], Results.NOTICE_TEXT[3])
		else
			row.Name:SetTextColor(HEADER_COLOR[1], HEADER_COLOR[2], HEADER_COLOR[3])
		end
	elseif line.kind == "showmore" then -- a link, over the results' (or sources') names
		row.Name:SetPoint("LEFT", 4 + 16 + 4 + (line.source and Results.SOURCE_INDENT or 0) + treeIndent(line), 0)
		row.Name:SetTextColor(SUGGESTION_COLOR[1], SUGGESTION_COLOR[2], SUGGESTION_COLOR[3])
	elseif line.kind == "didyoumean" then
		row.Name:SetPoint("LEFT", 4, 0)
		row.Name:SetPoint("RIGHT", row, "RIGHT", -4, 0)
		row.Name:SetTextColor(SUGGESTION_COLOR[1], SUGGESTION_COLOR[2], SUGGESTION_COLOR[3])
	else
		local indent = 4 + treeIndent(line)
		if headerGap(line) > 0 or headerBelow(line) > 0 then -- gaps above and below: the name over the one below
			row.Name:SetPoint("BOTTOMLEFT", indent, (Results.HEADER_HEIGHT - 12) / 2 + headerBelow(line))
		else
			row.Name:SetPoint("LEFT", indent, 0)
		end
		local color = (line.kind == "continent" and CONTINENT_COLOR) or (line.kind == "group" and ZONE_COLOR) or HEADER_COLOR
		row.Name:SetTextColor(color[1], color[2], color[3])
	end
	local wraps = line.kind == "empty" or line.kind == "hint"
	row.Name:SetWordWrap(wraps)
	row.Name:SetText(Results.RowText(line))
	if isResult then
		fitName(row, line)
	else
		row.Name:SetWidth(0)
	end
	row:SetHeight(height)
	row:Show()
end

-- How tall a line is in a list this wide: notes wrap onto more lines when
-- they don't fit (measured with a hidden text like the row's).
local function lineHeight(line, inner)
	if line.kind == "empty" or line.kind == "hint" then
		local measure = Results.measure
		measure:SetWidth(inner - 8)
		measure:SetText(line.text)
		return math.max(Results.HEADER_HEIGHT, (measure:GetStringHeight() or 0) + 6)
	end
	return line.kind == "result" and Results.ROW_HEIGHT
		or (Results.HEADER_HEIGHT + headerGap(line) + headerBelow(line))
end

-- Works out where each line goes; returns the height of the whole list
local function measureLines(lines, inner)
	local y = 0
	for i, line in ipairs(lines) do
		tops[i], heights[i] = y, lineHeight(line, inner)
		y = y + heights[i]
	end
	for i = #lines + 1, #tops do
		tops[i], heights[i] = nil, nil
	end
	return y
end

-- The tooltip of a row that now shows another line (the list scrolled
-- under the mouse) follows it
local function refreshHover(row)
	if not (GameTooltip.GetOwner and GameTooltip:GetOwner() == row) then
		return
	end
	if row.line and row.line.kind == "result" and row:IsShown() then
		row:GetScript("OnEnter")(row)
	else
		row:GetScript("OnLeave")(row)
	end
end

-- Gives a row to each line in view (scrolled down by offset) and hides the
-- rows left over. Rows are created only the first times, up to what fits.
function Results.Render(offset)
	local content = Results.content
	if not content then
		return
	end
	-- never past the end (the last lines stay in view)
	offset = math.max(0, math.min(offset or 0, (Results.total or 0) - (Results.viewHeight or 0)))
	Results.offset = offset
	local lines, bottom, used = Results.lines, offset + (Results.viewHeight or 0), 0
	for i = 1, #lines do
		local top = tops[i]
		if not top or top >= bottom then
			break
		end
		if top + heights[i] > offset then
			used = used + 1
			local row = rows[used] or createRow(content, used)
			rows[used] = row
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -top)
			row:SetWidth(Results.inner) -- before filling: wrapping depends on it
			fillRow(row, lines[i], heights[i])
			refreshHover(row)
		end
	end
	for i = used + 1, #rows do
		rows[i]:Hide()
		rows[i].line = nil
		refreshHover(rows[i])
	end
end

function Results.Create()
	if Results.frame then
		return
	end
	local frame = CreateFrame("Frame", "MapScoutResults", ns.Map.layer, "BackdropTemplate")
	ns.SearchBar.Raise(frame, Results.LEVEL)
	if frame.SetBackdrop then
		frame:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			edgeSize = 12,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		frame:SetBackdropColor(0.05, 0.05, 0.05, 0.92)
		frame:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
	end
	frame:EnableMouse(true) -- clicks on the list don't go through to the map
	frame:Hide()
	-- Clicks are only watched while the list is open (MapScout's own frame)
	frame:SetScript("OnShow", function()
		if Results.CanWatchClicks() then
			ns.RegisterEvent("GLOBAL_MOUSE_DOWN", "Results", Results.ClickedSomewhere)
		end
	end)
	frame:SetScript("OnHide", function()
		ns.UnregisterEvent("GLOBAL_MOUSE_DOWN", "Results")
	end)

	local scroll = CreateFrame("ScrollFrame", "MapScoutResultsScroll", frame, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 4, -4)
	scroll:SetPoint("BOTTOMRIGHT", -26, 4)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(1, 1)
	scroll:SetScrollChild(content)
	-- measures the notes that wrap (same font as a row's name)
	local measure = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	measure:SetWordWrap(true)
	measure:Hide()
	Results.measure = measure
	-- The mouse wheel glides a couple of rows per notch instead of jumping
	-- half the list (the template's step)
	local glide = CreateFrame("Frame", nil, scroll)
	glide:Hide()
	local function scrollTo(value)
		local bar = scroll.ScrollBar or _G[scroll:GetName() .. "ScrollBar"]
		if bar and bar.SetValue then
			bar:SetValue(value) -- the bar moves the list and stays in step
		else
			scroll:SetVerticalScroll(value)
		end
	end
	glide:SetScript("OnUpdate", function(self, elapsed)
		local now = scroll:GetVerticalScroll()
		local left = self.target - now
		if math.abs(left) < 0.5 then
			scrollTo(self.target)
			self:Hide()
			return
		end
		scrollTo(now + left * math.min(1, elapsed * 14))
	end)
	scroll:SetScript("OnMouseWheel", function(self, delta)
		local range = self:GetVerticalScrollRange() or 0
		local from = glide:IsShown() and glide.target or self:GetVerticalScroll()
		glide.target = math.max(0, math.min(range, from - delta * Results.WHEEL_STEP * Results.ROW_HEIGHT))
		glide:Show()
	end)
	-- scrolling lays out the lines that come into view
	scroll:HookScript("OnVerticalScroll", function(_, offset)
		Results.Render(offset)
	end)
	-- The template shows its scroll bar on its own when the range changes:
	-- put back what the list decided (shown only when it doesn't fit).
	scroll:HookScript("OnScrollRangeChanged", function()
		Results.UpdateScrollBar()
	end)

	Results.frame, Results.scroll, Results.content = frame, scroll, content
end

local SCROLL_BAR_SPACE = 22 -- room the scroll bar takes on the right

-- The template's scroll bar, if this client's template has one
local function scrollBar()
	local bar = Results.scroll and Results.scroll.ScrollBar
	return type(bar) == "table" and bar or nil
end

-- Shows the scroll bar only when the list doesn't fit, and gives its room
-- back to the rows when it is hidden.
function Results.UpdateScrollBar()
	local bar = scrollBar()
	if bar then
		bar:SetShown(Results.overflows == true)
	end
end

-- Live distances --------------------------------------------------------------
-- While the list is open, the distances of the rows in this zone follow the
-- player: checked every half second, worked out again only after moving.

Results.DISTANCE_EVERY = 0.5 -- seconds
Results.MOVED_YARDS = 1 -- less than this: not worth updating

local ticker, lastX, lastY

function Results.UpdateDistances()
	local px, py
	if UnitPosition then
		px, py = UnitPosition("player") -- not "UnitPosition and UnitPosition()": that keeps only px
	end
	if not px then
		return false
	end
	if lastX and math.abs(px - lastX) < Results.MOVED_YARDS and math.abs(py - lastY) < Results.MOVED_YARDS then
		return false -- hasn't moved
	end
	lastX, lastY = px, py
	-- every line, also those out of view (they get a row when scrolled to)
	for _, line in ipairs(Results.lines) do
		if line.kind == "result" and line.distance then
			local yards = ns.EntryDistance(line.result.item.entry)
			line.distance = yards and ns.FormatDistance(yards) or line.distance
		end
	end
	for _, row in ipairs(rows) do
		if row.line and row.line.distance then
			row.Distance:SetText(row.line.distance)
		end
	end
	return true
end

local function stopDistances()
	if ticker then
		ticker:Cancel()
		ticker = nil
	end
end

local function startDistances(lines)
	stopDistances()
	lastX, lastY = nil, nil
	for _, line in ipairs(lines) do
		if line.distance then
			ticker = C_Timer.NewTicker(Results.DISTANCE_EVERY, Results.UpdateDistances)
			if UnitPosition then
				lastX, lastY = UnitPosition("player") -- the distances were just worked out from here
			end
			return
		end
	end
end

function Results.IsFollowingDistances()
	return ticker ~= nil
end

-- Shows these lines (or hides the list when there are none).
-- keepScroll: the same list changed (a group folded or unfolded): it stays
-- where it was scrolled to
function Results.Show(lines, keepScroll)
	local offset = keepScroll and Results.offset or 0
	Results.lines = lines
	highlighted = nil -- that line is gone
	Results.selected = nil -- a new list: nothing selected (Enter: the first)
	local frame = Results.frame
	if not frame then
		return
	end
	local placement = ns.SearchBar.placement
	local inPanel = placement == "panel"
	if #lines == 0 or placement == "hidden" or (inPanel and ns.SidePanel.IsShowingDetails()) then
		-- nothing to show, or not now (the panel's tab isn't chosen, a result's
		-- details are shown): the lines are kept for when it is
		stopDistances()
		frame:Hide()
		Results.Changed()
		return
	end
	local box = ns.SearchBar.box
	local width = math.max(box:GetWidth() + Results.WIDTH_EXTRA, Results.MIN_WIDTH)
	local maxHeight = Results.MAX_VISIBLE_ROWS * Results.ROW_HEIGHT
	-- In the title strip the bar is at the map's right edge: the list lines up
	-- with the right edge of the box and grows to the left, so it stays over
	-- the map. Inside, it hangs from the box. In the side panel, it fills it.
	frame:ClearAllPoints()
	Results.Framed(not inPanel)
	if inPanel then
		local body = ns.SidePanel.Body()
		width = body:GetWidth() or width
		maxHeight = math.max(Results.ROW_HEIGHT, (body:GetHeight() or 0) - 8)
		frame:SetPoint("TOPLEFT", body, "TOPLEFT")
	elseif placement == "title" then
		frame:SetPoint("TOPRIGHT", box, "BOTTOMRIGHT", 0, -2)
	else
		frame:SetPoint("TOPLEFT", box, "BOTTOMLEFT", -6, -2)
	end
	local scroll, content = Results.scroll, Results.content

	-- Notes that wrap make their lines taller, so whether the list fits is
	-- known only after measuring them
	local y = measureLines(lines, width - 8)
	Results.overflows = y > maxHeight
	if Results.overflows then
		y = measureLines(lines, width - 8 - SCROLL_BAR_SPACE) -- narrower, room for the scroll bar
	end
	local inner = width - 8 - (Results.overflows and SCROLL_BAR_SPACE or 0)
	Results.inner, Results.viewHeight, Results.total = inner, math.min(y, maxHeight), y
	scroll:ClearAllPoints()
	scroll:SetPoint("TOPLEFT", 4, -4)
	scroll:SetPoint("BOTTOMRIGHT", -4 - (Results.overflows and SCROLL_BAR_SPACE or 0), 4)
	content:SetSize(inner, y)
	frame:SetSize(width, (inPanel and maxHeight or Results.viewHeight) + 8)
	scroll:SetVerticalScroll(offset)
	Results.Render(offset) -- also when the scroll was already there
	Results.UpdateScrollBar()
	frame:Show()
	startDistances(lines)
	Results.Changed()
end

-- The side panel hears when the list shows or hides (its note follows)
function Results.Changed()
	if ns.SidePanel then
		ns.SidePanel.ResultsChanged()
	end
end

-- With its own border and background (a list dropping down), or bare (in
-- the side panel, which has its own)
function Results.Framed(framed)
	local frame = Results.frame
	if not (frame and frame.SetBackdropColor) or frame.framed == framed then
		return
	end
	frame.framed = framed
	frame:SetBackdropColor(0.05, 0.05, 0.05, framed and 0.92 or 0)
	frame:SetBackdropBorderColor(0.5, 0.5, 0.5, framed and 1 or 0)
end

-- A result's details take the side panel: the list steps aside as it is
-- (lines, scroll, selection)
function Results.Suspend()
	stopDistances()
	if Results.frame then
		Results.frame:Hide()
	end
	ns.Preview.Hide()
	tellHover(nil)
end

-- Back from the details: the same list, scrolled and selected as it was
function Results.Resume()
	if #Results.lines == 0 then
		return
	end
	local selected = Results.selected
	Results.Show(Results.lines, true)
	if selected and Results.IsShown() then
		Results.selected = selected
		Results.Render(Results.offset)
	end
end

-- The bar moved (between the title strip and the side panel, or the panel
-- changed size): the list follows, as it is
function Results.Relayout()
	local frame = Results.frame
	if not frame then
		return
	end
	local placement = ns.SearchBar.placement
	if #Results.lines == 0 or not (frame:IsShown() or placement == "panel") then
		if placement == "hidden" then
			frame:Hide()
		end
		return
	end
	local box = ns.SearchBar.box
	if placement == "panel" and not (box and box:GetText() ~= "") then
		return
	end
	Results.Resume()
end

function Results.Hide()
	stopDistances()
	if ns.Menu then
		ns.Menu.Close() -- its result is gone with the list
	end
	Results.selected = nil
	highlighted = nil
	if Results.frame then
		Results.frame:Hide()
	end
	ns.Preview.Hide()
	tellHover(nil)
	Results.Changed()
end

-- A result was used (clicked, or an action from its menu): the list under
-- the box closes, the player did what they came for; the side panel keeps
-- its list, to pick the next one (a group's next point, another result),
-- with the used result's row chosen, as its place stays on the map.
-- Returns true when the list closed.
function Results.Used(result)
	if ns.SearchBar.placement == "panel" then
		-- that very row, else the first one of the same thing (a recent
		-- search comes back as a new result of the same item); inside a
		-- folded continent, that continent unfolds (#445)
		if result then -- or behind "Show N more" (#448)
			local found
			for _, line in ipairs(Results.lines) do
				for _, each in ipairs(line.hidden or {}) do
					if each.kind == "result" and (each.result == result or each.result.item == result.item) then
						found = line
						break
					end
				end
				if found then
					break
				end
			end
			if found and found.kind == "showmore" then
				Results.ShowMore(found)
			elseif found then
				Results.ToggleContinent(found)
			end
		end
		local chosen
		for i, line in ipairs(Results.lines) do
			if line.kind == "result" and line.result == result then
				chosen = i
				break
			elseif not chosen and line.kind == "result" and result and line.result.item == result.item then
				chosen = i
			end
		end
		if chosen then
			Results.selected = chosen
			Results.Render(Results.offset)
		end
		return false
	end
	Results.Hide()
	return true
end

function Results.IsShown()
	return Results.frame ~= nil and Results.frame:IsShown() == true
end

-- Does this client tell about every mouse click? (GLOBAL_MOUSE_DOWN)
function Results.CanWatchClicks()
	return C_EventUtils ~= nil and C_EventUtils.IsEventValid ~= nil
		and C_EventUtils.IsEventValid("GLOBAL_MOUSE_DOWN") == true
end

-- A click while the list is open: outside the list and the bar, close the list
-- and leave the box (the text stays; clicking the box shows the list again)
function Results.ClickedSomewhere()
	local box = ns.SearchBar.box
	local suggestions = ns.Suggestions and ns.Suggestions.frame
	if Results.frame:IsMouseOver() or (box and box:IsMouseOver()) or (ns.Menu and ns.Menu.IsOpen())
		or (suggestions and suggestions:IsShown() and suggestions:IsMouseOver()) then
		return
	end
	if ns.SearchBar.placement == "panel" then
		-- the side panel keeps its list: only the box is left
		if box then
			box:ClearFocus()
		end
		return
	end
	Results.Hide()
	if box then
		box:ClearFocus()
	end
end

-- The first result shown (what Enter goes to), or nil
function Results.FirstResult()
	for _, line in ipairs(Results.lines) do
		if line.kind == "result" and not line.group then
			return line.result
		end
	end
end

-- Keyboard (#56) ------------------------------------------------------------------
-- The box moves the selection; Results.selected is the index of a line the
-- keyboard reaches (#465): every row a click does something with.

local REACHABLE = { result = true, continent = true, showmore = true, didyoumean = true }

-- Whether the keyboard stops on a line: a result (also a group row), a
-- continent of "Elsewhere", "Show N more" or "Did you mean…?"
function Results.Reachable(line)
	return line ~= nil and REACHABLE[line.kind] == true
end

-- The next reachable line after i (step 1) or before it (step -1), going
-- round the list; from 0, the first (or, step -1, the last).
local function nextResult(lines, i, step)
	local n = #lines
	for _ = 1, n do
		i = i + step
		if i > n then
			i = 1
		elseif i < 1 then
			i = n
		end
		if Results.Reachable(lines[i]) then
			return i
		end
	end
end

-- Where each group starts: this zone, each continent and each zone elsewhere
local function groupStarts(lines)
	local starts = {}
	for i, line in ipairs(lines) do
		if line.kind == "zone" or line.kind == "group" or line.kind == "continent" then
			starts[#starts + 1] = i
		end
	end
	return starts
end

-- Where Tab lands for a group that starts at line start: a folded continent
-- itself (#465), else the first reachable line after the header
local function groupTarget(lines, start)
	local line = lines[start]
	if line.kind == "continent" and line.hidden then
		return start
	end
	local i = nextResult(lines, start, 1)
	return i and i > start and i or nil
end

-- Selects line i: lit, scrolled into view, and a result previewed (with its
-- tooltip)
function Results.Select(i)
	local line = Results.lines[i]
	if not Results.Reachable(line) then
		return false
	end
	Results.selected = i
	local offset, view = Results.offset or 0, Results.viewHeight or 0
	local bottom = (tops[i] or 0) + (heights[i] or 0)
	local first = i -- going up, the headers right above it come into view too
	while first > 1 and Results.lines[first - 1].kind ~= "result" do
		first = first - 1
	end
	local top = tops[first] or 0
	if top < offset then
		offset = top
	elseif bottom > offset + view then
		offset = bottom - view
	end
	if Results.scroll and offset ~= Results.offset then
		Results.scroll:SetVerticalScroll(offset)
	end
	Results.Render(offset)
	if line.kind ~= "result" then -- a header or a link: nothing to preview
		GameTooltip:Hide()
		return true
	end
	ns.Preview.Show(line.result.item.entry)
	for _, row in ipairs(rows) do
		if row.line == line and row:IsShown() then
			row:GetScript("OnEnter")(row)
			return true
		end
	end
	GameTooltip:Hide()
	return true
end

-- Up (-1) or Down (1)
function Results.Move(step)
	if not Results.IsShown() then
		return false
	end
	local i = nextResult(Results.lines, Results.selected or 0, step)
	return i ~= nil and Results.Select(i)
end

-- Tab: the first result of the next group (back: of this group, or of the
-- one before when already at its start), going round
function Results.MoveGroup(back)
	if not Results.IsShown() then
		return false
	end
	local lines, selected = Results.lines, Results.selected or 0
	local starts, target = groupStarts(lines), nil
	if #starts == 0 then
		return Results.Move(back and -1 or 1)
	end
	if back then
		for k = #starts, 1, -1 do
			local first = groupTarget(lines, starts[k])
			if first and first < selected then
				target = first
				break
			end
		end
		for k = #starts, 1, -1 do
			target = target or groupTarget(lines, starts[k])
		end
	else
		for _, start in ipairs(starts) do
			local first = start >= selected and groupTarget(lines, start)
			if first and first > selected then
				target = first
				break
			end
		end
		for _, start in ipairs(starts) do
			target = target or groupTarget(lines, start)
		end
	end
	return target ~= nil and Results.Select(target)
end

-- "Did you mean…?" (#157): the suggested text goes in the box and is searched
function Results.UseSuggestion(suggestion)
	local box = ns.SearchBar.box
	if not (box and suggestion) then
		return
	end
	box:SetText(suggestion.text)
	box:SetFocus()
	box:SetCursorPosition(#suggestion.text)
	ns.SearchBar.Search()
end

-- The "Did you mean…?" shown, or nil
function Results.Suggestion()
	for _, line in ipairs(Results.lines) do
		if line.kind == "didyoumean" then
			return line.suggestion
		end
	end
end

-- The selected result's row on screen and its result (Shift+Enter opens its
-- menu under it), or nil
function Results.SelectedRow()
	local line = Results.IsShown() and Results.lines[Results.selected or 0]
	if not (line and line.kind == "result") then
		return nil
	end
	for _, row in ipairs(rows) do
		if row.line == line and row:IsShown() then
			return row, line.result
		end
	end
end

-- What Enter goes to: the selected result, or the first one
function Results.Chosen()
	local line = Results.lines[Results.selected or 0]
	if line and line.kind == "result" and not line.group then
		return line.result
	end
	return Results.FirstResult()
end

-- Selects the line the list now has at, or that line itself (after folding
-- or unfolding, which builds the list again)
local function reselect(line, at)
	for i, each in ipairs(Results.lines) do
		if each == line then
			at = i
			break
		end
	end
	if at and Results.Reachable(Results.lines[at]) then
		Results.Select(at)
	end
end

-- Enter on a selected row that isn't a place to go (#465): what a click on
-- it does (fold or unfold a group or a continent, show more, search the
-- suggestion). Returns true when it did something.
function Results.Activate()
	local at = Results.selected
	local line = Results.IsShown() and Results.lines[at or 0]
	if not line then
		return false
	end
	if line.kind == "result" and line.group then
		Results.ToggleGroup(line)
	elseif line.kind == "continent" then
		Results.ToggleContinent(line)
	elseif line.kind == "showmore" then
		Results.ShowMore(line)
		reselect(nil, at) -- the first row it showed
		return true
	elseif line.kind == "didyoumean" then
		Results.UseSuggestion(line.suggestion)
		return true
	else
		return false
	end
	reselect(line)
	return true
end

-- Right (unfold) or Left (fold) on the selected group row or continent;
-- Left on a point of an unfolded group folds it and selects the group.
-- Returns true when it did something.
function Results.Fold(unfold)
	local line = Results.IsShown() and Results.lines[Results.selected or 0]
	if not line then
		return false
	end
	if not unfold and line.groupLine then
		line = line.groupLine
	end
	local folded
	if line.kind == "result" and line.group then
		folded = not Results.IsUnfolded(line.result)
	elseif line.kind == "continent" then
		folded = line.hidden ~= nil
	else
		return false
	end
	if folded == unfold then
		if line.group then
			Results.ToggleGroup(line)
		else
			Results.ToggleContinent(line)
		end
	end
	reselect(line)
	return true
end

-- Rows created so far (the pool: reused between searches and scrolling)
function Results.RowCount()
	return #rows
end

-- Wiring ------------------------------------------------------------------------

ns.Map.Listen(function(what)
	if what == "attached" then
		Results.Create() -- the bar, registered first, already exists
	elseif what == "hidden" then
		Results.Hide()
	end
end)

-- Whether the list on show has results, folded ones too (a continent's,
-- a group's), not only a message
local MESSAGES = { empty = true, hint = true, didyoumean = true }
function Results.HasResults()
	for _, line in ipairs(Results.lines or {}) do
		if not MESSAGES[line.kind] then
			return true
		end
	end
	return false
end

-- What the notice on top says while more is coming, or nil: a connector
-- still loading ("Loading data from other addons…", #569: which one doesn't
-- matter to the player), else, when a search went without a part of the
-- index, partialText (by default "Loading more results…", #565)
function Results.LoadingText(partial, partialText)
	for _, name in ipairs(ns.Loading and ns.Loading() or {}) do
		if name ~= ns.LOADING_SELF then -- MapScout's own: its search says "more results" (#565)
			return L.RESULTS_LOADING_ADDONS
		end
	end
	return partial and (partialText or L.RESULTS_LOADING_MORE) or nil
end

-- The list on show, kept while more is coming: the notice on top says so
-- (text), once; with no text, the notice goes
function Results.ShowLoading(text)
	local first = Results.lines[1]
	local has = first and first.loading
	if not (Results.IsShown() or ns.SearchBar.placement == "panel") then
		return -- the list is closed: a quiet search doesn't open it
	end
	if (has and first.text == text) or (not has and not text) then
		return
	end
	local lines = {}
	local shift = text and (has and 0 or 1) or -1 -- the selected row moves with it
	if text then
		lines[1] = { kind = "hint", loading = true, text = text }
	end
	for i, line in ipairs(Results.lines) do
		if not (i == 1 and has) then
			lines[#lines + 1] = line
		end
	end
	if #lines == 0 then
		return
	end
	local selected = Results.selected
	Results.Show(lines, true)
	Results.selected = selected and math.max(1, selected + shift) or nil -- the same row
end

-- A quiet search (nobody used the box: something changed in what can be
-- found) only refreshes a list already open or a box in use; it never opens it.
ns.SearchBar.Listen(function(results, query, stats)
	if stats and stats.waiting then
		Results.Hide() -- only an @ word being typed: its suggestions, no results
		return
	end
	local inPanel = ns.SearchBar.placement == "panel"
	if stats and stats.quiet and inPanel and ns.SidePanel.IsShowingDetails() then
		return -- the list behind a result's details stays as the player left it
	end
	-- a search that went without a part of the index still being built (a
	-- connector's new entries, #565) keeps the list on show when it has that
	-- same text's results: it runs again once that part is built. A quiet one
	-- (the same text, by what started it) always keeps it.
	local text = ns.SearchBar.last and ns.SearchBar.last.text
	if stats and stats.partial and Results.HasResults() and (stats.quiet or text == Results.shownText) then
		Results.ShowLoading(Results.LoadingText(true))
		return
	end
	if stats and stats.quiet and not Results.IsShown() and not inPanel then
		local box = ns.SearchBar.box
		if not (box and box:HasFocus()) then
			return
		end
	end
	Results.shownText = text -- what the list on show is the results of
	Results.Show(Results.Build(results, query, stats))
end)

-- A connector started or finished loading (#569): the notice on top of
-- the list on show follows (its results come with the search it starts)
if ns.ListenLoading then
	ns.ListenLoading(function()
		if not Results.HasResults() then
			return -- a message alone: the next search says what it must
		end
		local last = ns.SearchBar.last
		Results.ShowLoading(Results.LoadingText(last and last.stats and last.stats.partial))
	end)
end

-- Another addon lights line i (API/Highlight.lua): its row as if hovered,
-- its place on the map. Only one at a time.
function Results.Highlight(i)
	local line = Results.lines[i]
	if not (line and line.kind == "result") then
		return
	end
	highlighted = line
	Results.Render(Results.offset)
	ns.Preview.Show(line.result.item.entry)
end

-- The lit line goes dark; its place leaves the map unless the mouse is on
-- another result (that one's preview stays)
function Results.ClearHighlight()
	if not highlighted then
		return
	end
	local entry = highlighted.result.item.entry
	highlighted = nil
	Results.Render(Results.offset)
	local mouseOnIt = hovered and hovered.item.entry == entry
	if not mouseOnIt and ns.Preview.HoverPlace() == entry then
		ns.Preview.Hide()
	end
end

-- A click on a group row: its points listed under it, or taken away
-- "Show N more" (#448): the open map's other results (or a result's other
-- sources) take its place, until the text changes
function Results.ShowMore(line)
	local lines = Results.lines
	for at, each in ipairs(lines) do
		if each == line then
			Results.unfolded[line.key or SHOW_MORE_KEY] = true
			table.remove(lines, at)
			for i, hidden in ipairs(line.hidden) do
				hidden.depth = hidden.depth or line.depth -- inside the same header (#445)
				table.insert(lines, at + i - 1, hidden)
			end
			Results.Show(lines, true)
			return
		end
	end
end

-- Folds or unfolds a continent of "Elsewhere" (#445): its lines are kept on
-- its header while folded, as they were (rows unfolded inside stay so)
function Results.ToggleContinent(line)
	local lines, at = Results.lines, nil
	for i, each in ipairs(lines) do
		if each == line then
			at = i
			break
		end
	end
	if not at then
		return
	end
	if line.hidden then
		Results.unfolded[line.foldKey] = true
		for i, each in ipairs(line.hidden) do
			table.insert(lines, at + i, each)
		end
		line.hidden = nil
	else
		Results.unfolded[line.foldKey] = false
		line.hidden = {}
		while lines[at + 1] and lines[at + 1].kind ~= "continent" do
			line.hidden[#line.hidden + 1] = table.remove(lines, at + 1)
		end
	end
	Results.Show(lines, true)
end

function Results.ToggleGroup(line)
	local lines, at = Results.lines, nil
	for i, each in ipairs(lines) do
		if each == line then
			at = i
			break
		end
	end
	if not at then
		return
	end
	local key = unfoldKey(line.result)
	if Results.IsUnfolded(line.result) then
		Results.unfolded[key] = false
		while lines[at + 1] and lines[at + 1].groupLine == line do
			table.remove(lines, at + 1)
		end
	else
		Results.unfolded[key] = true
		local added = {}
		Results.AddPoints(added, line.result, line, line.zoneMapID)
		for i, each in ipairs(added) do
			each.depth = line.depth -- inside the same header as the row (#445)
			table.insert(lines, at + i, each)
		end
	end
	Results.Show(lines, true)
end
