-- MapScout: small helpers shared by the whole addon.
-- ns.Normalize: the form every text takes before searching, so that
-- "Grom'gol", "GROMGOL" and "gromgol" are the same, and "Ventormenta"
-- starts with "ventor". The search index normalizes each entry once, when it
-- is indexed, and the query once per search: never per entry and keystroke.

local _, ns = ...
local L = ns.L

-- Latin letters with accents (UTF-8, two bytes) -> plain letters.
-- Covers English, Spanish and the other Latin-alphabet game languages.
local ACCENTS = {}
do
	local LATIN1 = { -- U+00C0 .. U+00FF in order, both cases
		"a", "a", "a", "a", "a", "a", "ae", "c", "e", "e", "e", "e", "i", "i", "i", "i", -- À..Ï
		"d", "n", "o", "o", "o", "o", "o", " ", "o", "u", "u", "u", "u", "y", "th", "ss", -- Ð..ß (× is a sign)
		"a", "a", "a", "a", "a", "a", "ae", "c", "e", "e", "e", "e", "i", "i", "i", "i", -- à..ï
		"d", "n", "o", "o", "o", "o", "o", " ", "o", "u", "u", "u", "u", "y", "th", "y", -- ð..ÿ (÷ is a sign)
	}
	for i, plain in ipairs(LATIN1) do
		ACCENTS["\195" .. string.char(127 + i)] = plain
	end
	ACCENTS["\197\146"] = "oe" -- Œ
	ACCENTS["\197\147"] = "oe" -- œ
end

-- Apostrophes join the word: ' ’ ‘ ´ `
local APOSTROPHES = { "'", "`", "\226\128\153", "\226\128\152", "\194\180" }

local function replaceAccent(char)
	return ACCENTS[char] or char
end

-- The providers whose results have a level, kept by "level:20-25" in a
-- search (#671: Search/Engine.lua, and offered by Search/Suggest.lua)
ns.LEVELED = { creatures = true, quests = true, knownquests = true, questiedb = true }

-- Returns the searchable form of a text: no game escape codes, no accents,
-- no apostrophes, lowercase, other signs turned into single spaces.
function ns.Normalize(text)
	if text == nil then
		return ""
	end
	text = tostring(text)
	-- Most texts are plain: skip the steps they don't need
	if text:find("|", 1, true) then
		text = text
			:gsub("|c%x%x%x%x%x%x%x%x", "") -- colours
			:gsub("|r", "")
			:gsub("|T.-|t", " ") -- textures
			:gsub("|A.-|a", " ") -- atlases
			:gsub("|H.-|h(.-)|h", "%1") -- links: keep their text
			:gsub("||", " ")
	end
	text = text:gsub("['`]", "")
	if text:find("[\128-\255]") then
		for i = 3, #APOSTROPHES do
			text = text:gsub(APOSTROPHES[i], "")
		end
		text = text
			:gsub("[\195\197][\128-\191]", replaceAccent)
			:gsub("\226\128[\128-\191]", " ") -- general punctuation: “ ” – — … etc.
			:gsub("\194[\128-\191]", " ") -- Latin-1 signs: « » · ¡ ¿ etc.
	end
	text = text
		:lower()
		:gsub("[%p%c]", " ") -- ASCII punctuation and control characters
		:gsub("%s+", " ")
	return (text:match("^ ?(.-) ?$"))
end

-- Selects a quest of the log for MapScout's own reading (its text, sharing
-- it, abandoning it): the game's selection changes, so ns.ownSelection
-- says it is ours while it does, for whoever hooks it (UI/QuestOpen.lua,
-- #550: a quest selected by another addon opens the map on its details).
-- Returns what the game's call returns.
function ns.SelectQuest(questID)
	local log = C_QuestLog
	if not (log and log.SetSelectedQuest) then
		return nil
	end
	ns.ownSelection = true
	local ok, result = pcall(log.SetSelectedQuest, questID)
	ns.ownSelection = nil
	return ok and result or nil
end

-- Deep copy of a table (other values are returned as they are). Used for the
-- defaults of the saved data and for every table handed to other addons.
function ns.CopyTable(value)
	if type(value) ~= "table" then
		return value
	end
	local result = {}
	for k, v in pairs(value) do
		result[k] = ns.CopyTable(v)
	end
	return result
end

-- Fields many entries hold alike, kept once (#574): those of `fields` go to
-- a table the entry's metatable reads, one per set of values (thousands of
-- creatures and items share a handful). A field read still gives its
-- value; ns.CopyEntry copies them too. Returns a new table with the other
-- fields: Lua never shrinks a table whose fields are set to nil, so taking
-- them out of the given one would save nothing (measured, 16/12/2026).
local sharedEntries = {}
function ns.ShareFields(entry, fields)
	local parts, isShared = {}, {}
	for i, field in ipairs(fields) do
		parts[i] = field .. "=" .. tostring(entry[field])
		isShared[field] = true
	end
	local key = table.concat(parts, "\0")
	local meta = sharedEntries[key]
	if not meta then
		local shared = {}
		for _, field in ipairs(fields) do
			shared[field] = entry[field]
		end
		meta = { __index = shared }
		sharedEntries[key] = meta
	end
	local own = {}
	for field, value in pairs(entry) do
		if not isShared[field] then
			own[field] = value
		end
	end
	return setmetatable(own, meta)
end

-- A shallow copy of an entry, its shared fields (ns.ShareFields, a
-- metatable's) included: a copy that changes some of them doesn't change
-- the others
function ns.CopyEntry(entry)
	local copy = {}
	local meta = getmetatable(entry)
	if meta and type(meta.__index) == "table" then
		for key, value in pairs(meta.__index) do
			copy[key] = value
		end
	end
	for key, value in pairs(entry) do
		copy[key] = value
	end
	return copy
end

-- Splits a normalized text into its words.
function ns.SplitWords(normalized)
	local words = {}
	for word in normalized:gmatch("%S+") do
		words[#words + 1] = word
	end
	return words
end

-- Maps by name -------------------------------------------------------------------
-- Continents and zones of the world map tree, with their normalized names,
-- built the first time they are needed.

local MAP_ROOTS = { 946, 947 } -- Cosmic (Retail), Azeroth (Forever, Classic)
local MAP_TYPES = { [2] = true, [3] = true } -- continent, zone (cities are zones)
local mapNames -- list of { mapID, name, normalized, mapType }

local function buildMapNames()
	mapNames = {}
	if not (C_Map and C_Map.GetMapChildrenInfo) then
		return
	end
	local seen = {}
	for _, root in ipairs(MAP_ROOTS) do
		for _, info in ipairs(C_Map.GetMapChildrenInfo(root, nil, true) or {}) do
			if MAP_TYPES[info.mapType] and not seen[info.mapID] then
				seen[info.mapID] = true
				mapNames[#mapNames + 1] = {
					mapID = info.mapID, name = info.name, normalized = ns.Normalize(info.name), mapType = info.mapType,
				}
			end
		end
	end
end

-- Finds a continent or zone by (part of) its name: the exact name first, then
-- a name that starts with it, then a name with a word that starts with it
-- ("elwynn" finds "Bosque de Elwynn"). Zones win over continents, then the
-- shortest name. Returns mapID and name, or nil.
function ns.FindMapByName(text)
	local wanted = ns.Normalize(text)
	if wanted == "" then
		return nil
	end
	if not mapNames then
		buildMapNames()
	end
	local best, bestRank
	for _, map in ipairs(mapNames) do
		local rank
		if map.normalized == wanted then
			rank = 1
		elseif map.normalized:sub(1, #wanted) == wanted then
			rank = 2
		elseif (" " .. map.normalized):find(" " .. wanted, 1, true) then
			rank = 3
		end
		if rank then
			rank = rank * 10 + (map.mapType == 3 and 0 or 1)
			if not best or rank < bestRank or (rank == bestRank and #map.normalized < #best.normalized) then
				best, bestRank = map, rank
			end
		end
	end
	if best then
		return best.mapID, best.name
	end
end

-- Where a map is -----------------------------------------------------------------
-- For a uiMapID: its name, its zone (the nearest map of type zone, itself
-- included) and its continent. Cached: map data doesn't change in a session.

local MAP_TYPE_CONTINENT, MAP_TYPE_ZONE = 2, 3
local places = {}

function ns.MapPlace(mapID)
	if not mapID then
		return nil
	end
	local place = places[mapID]
	if place ~= nil then
		return place or nil
	end
	local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
	if not info then
		places[mapID] = false
		return nil
	end
	place = { mapID = mapID, name = info.name, mapType = info.mapType, parent = info.parentMapID, ancestors = {} }
	local current, guard = info, 0
	while current and guard < 20 do -- guard: never loop on a broken map tree
		guard = guard + 1
		local id = current.mapID or mapID
		place.ancestors[id] = true
		if not place.zoneID and current.mapType == MAP_TYPE_ZONE then
			place.zoneID, place.zoneName = id, current.name
		end
		if current.mapType == MAP_TYPE_CONTINENT then
			place.continentID, place.continentName = id, current.name
			break
		end
		if not current.parentMapID or current.parentMapID == 0 then
			break
		end
		current = C_Map.GetMapInfo(current.parentMapID)
	end
	place.zoneID = place.zoneID or mapID
	place.zoneName = place.zoneName or info.name
	places[mapID] = place
	return place
end

-- The names of the zones of some places ({ mapID, ... } each: areas, spots),
-- once each, in their order
function ns.ZonesOf(list)
	local zones, seen = {}, {}
	for _, each in ipairs(list or {}) do
		local place = ns.MapPlace(ns.AreaMap(each))
		local zone = place and place.name
		if zone and not seen[zone] then
			seen[zone] = true
			zones[#zones + 1] = zone
		end
	end
	return zones
end

-- Zones for a subtitle: the first max, then "... and N more"; nil for none
function ns.ZonesText(zones, max)
	if #zones == 0 then
		return nil
	end
	local shown = {}
	for i = 1, math.min(#zones, max) do
		shown[i] = zones[i]
	end
	local text = table.concat(shown, ", ")
	if #zones > max then
		text = text .. " " .. ns.L.RESULTS_MORE_SOURCES:format(#zones - max)
	end
	return text
end

-- A provider's results from its own entries and other sources' ({ [source]
-- = entries }): its own first, then the player's own records ("learned",
-- #212), then the rest by name. An entry of another source with the same
-- name and category within near (0-1 map units) of one already kept, on the
-- same map, is left out, also of its own source (ns.DropNear): the player's
-- record and a connector's of the same banker are one, and so are the two
-- records of one graveyard (where the player died and where they talked to
-- its spirit healer). Two bankers at one bank are two.
ns.SOURCE_ORDER = { mapscout = 0, pending = 1, learned = 2 }

-- Where a result's data comes from (#412): entry.origin, one source id
-- ("mapscout": our data pack; "pending": the player's own records not sent
-- yet; "learned": theirs already sent, until a pack has them;
-- "questiedb", "gathermate2": other addons' data read in the game; another
-- provider's own name) or a list of them. Live game data has none.

-- An entry's origins as a list, each once: ours first, then the player's,
-- then the rest by name; {} with none
function ns.Origins(entry)
	local origin = entry and entry.origin
	local list, seen = {}, {}
	for _, each in ipairs(type(origin) == "table" and origin or { origin }) do
		if type(each) == "string" and each ~= "" and not seen[each] then
			seen[each] = true
			list[#list + 1] = each
		end
	end
	table.sort(list, function(a, b)
		local pa, pb = ns.SOURCE_ORDER[a] or 9, ns.SOURCE_ORDER[b] or 9
		if pa ~= pb then
			return pa < pb
		end
		return a < b
	end)
	return list
end

-- Two origins (a string, a list or nil) joined: a string when they are one,
-- else a list of each once, in order (ns.Origins); nil with none
function ns.JoinOrigins(a, b)
	local list = {}
	for _, each in ipairs(type(a) == "table" and a or { a }) do
		list[#list + 1] = each
	end
	for _, each in ipairs(type(b) == "table" and b or { b }) do
		list[#list + 1] = each
	end
	list = ns.Origins({ origin = list })
	if #list <= 1 then
		return list[1]
	end
	return list
end

-- The entries of a list with no origin of their own get this one (the same
-- tables, changed); returns the list
function ns.WithOrigin(entries, origin)
	for _, entry in ipairs(entries or {}) do
		if entry.origin == nil then
			entry.origin = origin
		end
	end
	return entries
end

-- The player's own records: MapScout's data on its way to the pack, said as
-- part of MapScout's name ("MapScout (discovered by you)")
local OWN = { pending = true, learned = true }

-- What the tooltip says of an entry's origins ("MapScout, <a connector>",
-- "MapScout (pending contribution)", "MapScout (also discovered by you)"),
-- or nil
function ns.OriginText(entry)
	local names, own, ours = {}, {}, false
	for _, origin in ipairs(ns.Origins(entry)) do
		if origin == "mapscout" then
			ours = true
		elseif OWN[origin] then
			own[#own + 1] = L["ORIGIN_" .. origin:upper()]
		else
			local key = "ORIGIN_" .. origin:upper()
			names[#names + 1] = rawget(ns.L_EN, key) and L[key] or origin -- another provider's: its own name
		end
	end
	if #own > 0 then
		local said = table.concat(own, ", ")
		table.insert(names, 1, L.ORIGIN_OWN:format(L.ORIGIN_MAPSCOUT, ours and L.ORIGIN_ALSO:format(said) or said))
	elseif ours then
		table.insert(names, 1, L.ORIGIN_MAPSCOUT)
	end
	return #names > 0 and table.concat(names, ", ") or nil
end

function ns.JoinSources(own, extra, near)
	local list = {}
	for _, entry in ipairs(own or {}) do
		list[#list + 1] = entry
	end
	ns.WithOrigin(own, "mapscout")
	local sources = {}
	for source in pairs(extra or {}) do
		sources[#sources + 1] = source
	end
	table.sort(sources, function(a, b)
		local pa, pb = ns.SOURCE_ORDER[a] or 9, ns.SOURCE_ORDER[b] or 9
		if pa ~= pb then
			return pa < pb
		end
		return a < b
	end)
	local own_ = #list
	for _, source in ipairs(sources) do
		ns.WithOrigin(extra[source], source)
		for _, entry in ipairs(extra[source]) do
			list[#list + 1] = entry
		end
	end
	return ns.DropNear(list, near, own_)
end

-- The list without an entry that has the same name and category as an
-- earlier one within near (0-1 map units) on the same map; the first keep
-- entries are never dropped (a provider's own)
-- (#492: each entry is compared only with those kept of the same map,
-- category and name, not with every one kept)
function ns.DropNear(list, near, keep)
	local limit = (near or 0) * (near or 0)
	local out, same = {}, {}
	for i, entry in ipairs(list) do
		local key = tostring(entry.mapID) .. "\0" .. tostring(entry.category) .. "\0" .. tostring(entry.name)
		local taken = false
		if i > (keep or 0) and entry.x then
			for _, other in ipairs(same[key] or {}) do
				if other.x then
					local dx, dy = other.x - entry.x, other.y - entry.y
					if dx * dx + dy * dy <= limit then
						taken = true
						break
					end
				end
			end
		end
		if not taken then
			out[#out + 1] = entry
			same[key] = same[key] or {}
			table.insert(same[key], entry)
		end
	end
	return out
end

-- Results named after a service ("Bank", "Mage trainer") turned into one per
-- NPC of other sources' lists ({ { mapID, x, y, name, ... }, ... }) who gives
-- that service near them (same(entry, npc)), named after the NPC, the service
-- and place in the subtitle (#392); an NPC near several, only at the nearest.
-- An entry with none, or not byService, as it is. Pure.
function ns.ExpandByNPC(entries, lists, near, same)
	local limit = near * near
	-- the NPCs by map, in the lists' order (#510: every NPC against every
	-- entry took 17 ms; only those on the entry's map can give its service)
	local byMap = {}
	for _, list in ipairs(lists) do
		for _, npc in ipairs(list) do
			if npc.mapID then
				local onMap = byMap[npc.mapID]
				if not onMap then
					onMap = {}
					byMap[npc.mapID] = onMap
				end
				onMap[#onMap + 1] = npc
			end
		end
	end
	-- each NPC names only the nearest of the places they are near (#400: a
	-- banker by our bank and by the player's record of it is one result)
	local nearest = {} -- map, category and name -> { index of the entry, distance }
	for i, entry in ipairs(entries) do
		if entry.byService then
			for _, npc in ipairs(byMap[entry.mapID] or {}) do
				if npc.name and same(entry, npc) then
					local dx, dy = npc.x - entry.x, npc.y - entry.y
					local d = dx * dx + dy * dy
					local key = tostring(entry.mapID) .. "\0" .. tostring(entry.category) .. "\0" .. npc.name
					if d <= limit and (not nearest[key] or d < nearest[key][2]) then
						nearest[key] = { i, d }
					end
				end
			end
		end
	end
	local out = {}
	for i, entry in ipairs(entries) do
		local named, seen, ids = {}, {}, {}
		if entry.byService then
			for _, npc in ipairs(byMap[entry.mapID] or {}) do
				local key = npc.name and tostring(entry.mapID) .. "\0" .. tostring(entry.category) .. "\0" .. npc.name
				if key and not seen[npc.name] and nearest[key] and nearest[key][1] == i and same(entry, npc) then
					seen[npc.name] = true
					named[#named + 1] = npc.name
					ids[npc.name] = npc.npcID -- when known: its card shows the NPC (#594)
				end
			end
		end
		if #named == 0 then
			out[#out + 1] = entry
		else
			table.sort(named)
			for _, name in ipairs(named) do
				local copy = ns.CopyEntry(entry)
				copy.id = tostring(entry.id) .. ":" .. name
				copy.name = name
				copy.npcID = ids[name]
				local own = ns.Subtitle(entry)
				if own == name then
					own = nil -- the guard's place was named after this NPC (a battlemaster): once is enough
				end
				copy.subtitle = own and (entry.name .. " · " .. own) or entry.name
				copy.byService = nil
				local keywords = {}
				for k, word in ipairs(entry.keywords or {}) do
					keywords[k] = word
				end
				keywords[#keywords + 1] = entry.name:lower() -- "banco" still finds it by its service
				copy.keywords = keywords
				out[#out + 1] = copy
			end
		end
	end
	return out
end

-- Is this map the other one, or inside it (a city in its zone, a zone in its continent)?
function ns.IsMapInside(mapID, outerID)
	if not (mapID and outerID) then
		return false
	end
	local place = ns.MapPlace(mapID)
	return place ~= nil and place.ancestors[outerID] == true
end

-- Zones the game keeps apart that are one place to a player (#691): each
-- capital city and the zone around it (a map of its own, on the continent),
-- and Darkspear Islands off Durotar's coast (Forever's map 2524). Both ways.
ns.NEAR_MAPS = {}
for _, pair in ipairs({
	{ 1454, 1411 }, -- Orgrimmar, Durotar
	{ 2524, 1411 }, -- Darkspear Islands, Durotar
	{ 1456, 1412 }, -- Thunder Bluff, Mulgore
	{ 1458, 1420 }, -- Undercity, Tirisfal Glades
	{ 1453, 1429 }, -- Stormwind City, Elwynn Forest
	{ 1455, 1426 }, -- Ironforge, Dun Morogh
	{ 1457, 1438 }, -- Darnassus, Teldrassil
}) do
	for i = 1, 2 do
		local list = ns.NEAR_MAPS[pair[i]] or {}
		list[#list + 1] = pair[3 - i]
		ns.NEAR_MAPS[pair[i]] = list
	end
end

-- Whether a map counts as in the open zone for the list (#691): inside it,
-- or inside a zone near it (ns.NEAR_MAPS). Only for grouping results: a
-- point of a near zone is not on the open map.
function ns.IsMapNear(mapID, zoneID)
	if ns.IsMapInside(mapID, zoneID) then
		return true
	end
	for _, near in ipairs(zoneID and ns.NEAR_MAPS[zoneID] or {}) do
		if ns.IsMapInside(mapID, near) then
			return true
		end
	end
	return false
end

-- Where a point of one map is on another map (0-1), through world coordinates,
-- or nil if it isn't on it.
function ns.PositionOnMap(mapID, x, y, openMapID)
	if not (mapID and x and y and openMapID) then
		return nil
	end
	if mapID == openMapID then
		return x, y
	end
	if not (CreateVector2D and C_Map and C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos) then
		return nil
	end
	local continent, world = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(x, y))
	if not world then
		return nil
	end
	local _, position = C_Map.GetMapPosFromWorldPos(continent, world, openMapID)
	if not position then
		return nil
	end
	local px, py = position:GetXY()
	if px < 0 or px > 1 or py < 0 or py > 1 then
		return nil
	end
	return px, py
end

-- The continents of the world map (uiMapIDs)
function ns.Continents()
	local list = {}
	if not (C_Map and C_Map.GetMapChildrenInfo) then
		return list
	end
	for _, root in ipairs({ 946, 947 }) do -- Cosmic (Retail), Azeroth (Forever, Classic)
		for _, info in ipairs(C_Map.GetMapChildrenInfo(root, nil, true) or {}) do
			if info.mapType == 2 then
				list[#list + 1] = info.mapID
			end
		end
	end
	return list
end

-- Where a point of a big map (a continent) really is: the most precise map at
-- that point (a city rather than the zone around it) and the position on it.
function ns.PlaceOnMap(mapID, x, y)
	local info = C_Map.GetMapInfoAtPosition and C_Map.GetMapInfoAtPosition(mapID, x, y)
	if info and info.mapID and info.mapID ~= mapID then
		local zx, zy = ns.PositionOnMap(mapID, x, y, info.mapID)
		if zx then
			return info.mapID, zx, zy
		end
	end
	return mapID, x, y
end

-- The same, but always on an outdoor zone (or city): the game may answer with
-- the map of a building or of an instance (Blackrock Mountain), which is not
-- where players walk in. Dungeon entrances, the tram's entrances...
function ns.PlaceOutdoors(mapID, x, y)
	local placedID, px, py = ns.PlaceOnMap(mapID, x, y)
	local place = ns.MapPlace(placedID)
	if not place or place.mapType == MAP_TYPE_ZONE or place.zoneID == placedID then
		return placedID, px, py
	end
	local zx, zy = ns.PositionOnMap(mapID, x, y, place.zoneID)
	if zx then
		return place.zoneID, zx, zy
	end
	return mapID, x, y
end

-- Distance --------------------------------------------------------------------

-- Yards from the player to a point of a map, or nil when it can't be known
-- (another continent, an instance, no position).
function ns.DistanceToPlayer(mapID, x, y)
	if not (mapID and x and y and UnitPosition and CreateVector2D and C_Map and C_Map.GetWorldPosFromMapPos) then
		return nil
	end
	local px, py, _, instance = UnitPosition("player")
	if not px then
		return nil
	end
	local continent, world = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(x, y))
	if not world or continent ~= instance then
		return nil
	end
	local wx, wy = world:GetXY()
	local dx, dy = px - wx, py - wy
	return math.sqrt(dx * dx + dy * dy)
end

-- Where a map lies in the world: its continent and the world position of its
-- corner and of one map unit along x and y (a map is a flat rectangle of the
-- world, so any point of it is these three added up). Asked once per map.
local worldOf = {}
local function mapInWorld(mapID)
	local known = worldOf[mapID]
	if known ~= nil then
		return known or nil
	end
	local get = C_Map.GetWorldPosFromMapPos
	local continent, corner = get(mapID, CreateVector2D(0, 0))
	local _, alongX = get(mapID, CreateVector2D(1, 0))
	local _, alongY = get(mapID, CreateVector2D(0, 1))
	if not (corner and alongX and alongY) then
		worldOf[mapID] = false
		return nil
	end
	local cx, cy = corner:GetXY()
	local xx, xy = alongX:GetXY()
	local yx, yy = alongY:GetXY()
	known = { continent = continent, cx, cy, xx - cx, xy - cy, yx - cx, yy - cy }
	worldOf[mapID] = known
	return known
end

-- Yards between two points of two maps (or of the same one), or nil when it
-- can't be known (another continent, an instance, a client without the API)
function ns.Yards(mapA, xa, ya, mapB, xb, yb)
	if not (mapA and mapB and CreateVector2D and C_Map and C_Map.GetWorldPosFromMapPos) then
		return nil
	end
	local a, b = mapInWorld(mapA), mapInWorld(mapB)
	if not (a and b) or a.continent ~= b.continent then
		return nil
	end
	local dx = (a[1] + xa * a[3] + ya * a[5]) - (b[1] + xb * b[3] + yb * b[5])
	local dy = (a[2] + xa * a[4] + ya * a[6]) - (b[2] + xb * b[4] + yb * b[6])
	return math.sqrt(dx * dx + dy * dy)
end

-- The character's professions (#666, #670): { [skill line] = { name, rank,
-- maxRank } }, from the game (GetProfessions, checked in Forever on
-- 23/12/2026)
function ns.Professions()
	local found = {}
	-- prof1, prof2, archaeology, fishing, cooking: a hole for each one not learnt
	local function pack(...)
		return { n = select("#", ...), ... }
	end
	local list = pack(pcall(rawget(_G, "GetProfessions") or error))
	local info = rawget(_G, "GetProfessionInfo")
	if not (list[1] and info) then
		return found
	end
	for i = 2, list.n do
		if list[i] then
			local ok, name, _, rank, maxRank, _, _, skillLine = pcall(info, list[i])
			if ok and type(skillLine) == "number" then
				found[skillLine] = { name = name, rank = rank or 0, maxRank = maxRank or 0 }
			end
		end
	end
	return found
end

-- Subtitles (#419) ----------------------------------------------------------------
-- A result's subtitle: its own (entry.subtitle), or, for providers with
-- thousands of entries, worked out when a row or tooltip shows it:
-- entry.describe(entry) returns the subtitle and the part before its zones
-- (its prefix: "Rare elite · Level 7–10"). Nothing kept per entry.
function ns.Subtitle(entry)
	if entry.subtitle ~= nil then
		return entry.subtitle
	end
	local describe = entry.describe
	if describe then
		return (describe(entry))
	end
	return nil
end

function ns.SubtitlePrefix(entry)
	if entry.subtitlePrefix ~= nil then
		return entry.subtitlePrefix
	end
	local describe = entry.describe
	if describe then
		local _, prefix = describe(entry)
		return prefix
	end
	return nil
end

-- Areas (#418) -------------------------------------------------------------------
-- A place of a result's areas or spots ({ mapID, points = { x1, y1, ... } },
-- 0-1) can also be a string: its map in 2 bytes, then each coordinate in 2
-- (x * 65535: ~5 cm on the biggest map). Thousands of creature outlines and
-- drop places take a seventh of the memory so (14,531 areas: 7.9 -> 1.1 MB).
-- Everything that reads a place goes through these, which take both forms;
-- a table may carry more (icon), a string only its map and points.
local char, byte, floor = string.char, string.byte, math.floor

local function q16(value)
	value = floor((value < 0 and 0 or value > 1 and 1 or value) * 65535 + 0.5)
	return floor(value / 256), value % 256
end

-- A place as a string, from its map and its points (x1, y1, x2, y2, ...)
function ns.Area(mapID, points)
	local parts, bytes = {}, { floor(mapID / 256) % 256, mapID % 256 }
	for i = 1, #points do
		bytes[#bytes + 1], bytes[#bytes + 2] = q16(points[i])
		if #bytes >= 4000 then -- string.char takes a limited number of values
			parts[#parts + 1] = char(unpack(bytes))
			bytes = {}
		end
	end
	parts[#parts + 1] = char(unpack(bytes))
	return table.concat(parts)
end

function ns.AreaMap(area)
	if type(area) == "string" then
		local hi, lo = byte(area, 1, 2)
		return hi and hi * 256 + lo or nil
	end
	return type(area) == "table" and area.mapID or nil
end

-- How many points
function ns.AreaSize(area)
	if type(area) == "string" then
		return floor((#area - 2) / 4)
	end
	return type(area) == "table" and type(area.points) == "table" and floor(#area.points / 2) or 0
end

-- The i-th point: x, y
function ns.AreaPoint(area, i)
	if type(area) == "string" then
		local at = 3 + (i - 1) * 4
		local a, b, c, d = byte(area, at, at + 3)
		if not d then
			return nil
		end
		return (a * 256 + b) / 65535, (c * 256 + d) / 65535
	end
	local points = area.points
	return points[i * 2 - 1], points[i * 2]
end

-- Every point, as a list (x1, y1, ...): a table's own, a string's made now
function ns.AreaPoints(area)
	if type(area) ~= "string" then
		return type(area) == "table" and area.points or {}
	end
	local points = {}
	for at = 3, #area - 3, 4 do
		local a, b, c, d = byte(area, at, at + 3)
		points[#points + 1] = (a * 256 + b) / 65535
		points[#points + 1] = (c * 256 + d) / 65535
	end
	return points
end

-- What a table place carries besides its points (a vendor's coin)
function ns.AreaIcon(area)
	return type(area) == "table" and area.icon or nil
end

-- A result's named points (points = { { name, mapID, x, y }, ... }: the stops
-- of a route) as a list of spots, one per map in the order they first come, so
-- that what draws and measures spots works with them too. nil without points.
function ns.PointsAsSpots(points)
	if type(points) ~= "table" or #points == 0 then
		return nil
	end
	local spots, byMap = {}, {}
	for _, point in ipairs(points) do
		local list = byMap[point.mapID]
		if not list then
			list = { mapID = point.mapID, points = {} }
			byMap[point.mapID] = list
			spots[#spots + 1] = list
		end
		list.points[#list.points + 1] = point.x
		list.points[#list.points + 1] = point.y
	end
	return spots
end

-- The spot of a list of spots ({ { mapID, points = { x1, y1... } } }) nearest
-- to a point: its map, x, y and the yards to it. Spots whose distance can't be
-- known (another continent) are skipped; with none, nil.
-- (#496: the point and each list's map are put in the world once, and
-- squared yards compared; the same answer as ns.Yards on every point)
function ns.NearestSpot(spots, mapID, x, y)
	if not (mapID and CreateVector2D and C_Map and C_Map.GetWorldPosFromMapPos) then
		return nil
	end
	local from = mapInWorld(mapID)
	if not from then
		return nil
	end
	local px, py = from[1] + x * from[3] + y * from[5], from[2] + x * from[4] + y * from[6]
	local bestMap, bestX, bestY, best
	for _, list in ipairs(spots or {}) do
		local listMap = ns.AreaMap(list)
		local map = listMap and mapInWorld(listMap)
		if map and map.continent == from.continent then
			local ox, oy, ax, ay, bx, by = map[1] - px, map[2] - py, map[3], map[4], map[5], map[6]
			if type(list) == "string" then -- read in place (#418): no list of points made
				for at = 3, #list - 3, 4 do
					local a, b, c, d = byte(list, at, at + 3)
					local u, v = (a * 256 + b) / 65535, (c * 256 + d) / 65535
					local dx, dy = ox + u * ax + v * bx, oy + u * ay + v * by
					local squared = dx * dx + dy * dy
					if not best or squared < best then
						bestMap, bestX, bestY, best = listMap, u, v, squared
					end
				end
			else
				local points = list.points or {}
				for i = 1, #points - 1, 2 do
					local u, v = points[i], points[i + 1]
					local dx, dy = ox + u * ax + v * bx, oy + u * ay + v * by
					local squared = dx * dx + dy * dy
					if not best or squared < best then
						bestMap, bestX, bestY, best = listMap, u, v, squared
					end
				end
			end
		end
	end
	return bestMap, bestX, bestY, best and math.sqrt(best)
end

-- Where the player is on the map the game says they are in: mapID, x, y, or nil
function ns.PlayerMapPosition()
	local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
	local position = mapID and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(mapID, "player")
	if not position then
		return nil
	end
	local x, y = position:GetXY()
	return mapID, x, y
end

-- Locales that read each other's names when theirs is missing
local NEAR_LOCALES = { esES = "esMX", esMX = "esES" }

-- The name to show of { [locale] = name } (a creature, an item recorded in
-- the game): the player's language, a close one, English, or any (the first
-- language in alphabetical order). nil when there is none.
function ns.LocalName(names, locale)
	if not names then
		return nil
	end
	local name = names[locale] or names[NEAR_LOCALES[locale] or ""] or names.enUS
	if name then
		return name
	end
	local first
	for key, other in pairs(names) do
		if not first or key < first then
			first, name = key, other
		end
	end
	return name
end

-- An item's sources (#384): what it drops from and who sells it. Those of
-- another source (a connector: hundreds of creatures drop a cloth) are not kept
-- in the item: entry.loadSources(entry) works them out when a search needs
-- them, and they are kept while nothing searched changes (ns.KeepPlaces), so
-- the list's distances, clicks and map, and the next searches, don't build
-- them again and again. nil when it has none (not an item).
local sourcesCache, placesCache, ownersCache = {}, {}, {}
local keptVersion, kept = nil, 0
ns.PLACES_KEPT = 3000 -- most items whose sources are kept between searches (memory)

function ns.ClearPlaces()
	sourcesCache, placesCache, ownersCache, kept = {}, {}, {}, 0
	if ns.ClearSourceYards then
		ns.ClearSourceYards()
	end
end

-- At the start of a search: what was worked out is kept while the index is
-- the same (version: Index.version, up on any change of entries) and they are
-- not too many (#496: @objetos worked out the sources of 550 items again on
-- every search, 66 ms)
function ns.KeepPlaces(version)
	if version ~= keptVersion or kept > ns.PLACES_KEPT then
		ns.ClearPlaces()
		keptVersion = version
	end
end

-- An item's plants and veins (#467) join its sources here, once per search:
-- they replace its own source of the same node; not again on a part of the
-- item the list made (zonePart: its sources already have them).
local function withNodes(entry, sources)
	local gathering = ns.Gathering
	if not (sources and gathering and gathering.NodeSources) or entry.zonePart or entry.nodesJoined then
		return sources
	end
	local nodes, replaced = gathering.NodeSources(entry, sources)
	if not nodes then
		return sources
	end
	local list = {}
	for _, source in ipairs(sources) do
		if not replaced[source] then
			list[#list + 1] = source
		end
	end
	for _, node in ipairs(nodes) do
		list[#list + 1] = node
	end
	return list
end

function ns.SourcesOf(entry)
	local load = entry.loadSources
	local own = type(entry.sources) == "table" and entry.sources or nil
	if type(load) ~= "function" and not own then
		return nil
	end
	local cached = sourcesCache[entry]
	if cached == nil then
		if type(load) == "function" then
			cached = load(entry) or false
		else
			cached = own
		end
		cached = cached and withNodes(entry, cached) or false
		sourcesCache[entry] = cached
		kept = kept + 1
	end
	return cached or nil
end

-- The places of one source of an item: its areas (a creature, the spawns of
-- a chest), else its point (a vendor: with its coin); none for a container
-- from the bags
function ns.SourcePlaces(source)
	if source.areas then
		return source.areas
	end
	if source.spot then
		return { source.spot }
	end
	if source.mapID and source.x and source.y then
		return { { mapID = source.mapID, points = { source.x, source.y }, icon = source.icon } }
	end
	return {}
end

-- Every place of a result: its spots or areas, and for an item, the places of
-- all its sources (worked out when asked, kept until the next search). nil
-- when it has none.
function ns.PlacesOf(entry)
	local own = entry.spots or entry.areas
	local sources = ns.SourcesOf(entry)
	if not sources then
		return own
	end
	local cached = placesCache[entry]
	if cached ~= nil then
		return cached or nil
	end
	local list, owners = {}, {}
	for _, each in ipairs(own or {}) do
		list[#list + 1] = each
	end
	for _, source in ipairs(sources) do
		for _, each in ipairs(ns.SourcePlaces(source)) do
			list[#list + 1] = each
			owners[each] = source
		end
	end
	if #list == 0 then
		list = false
	end
	placesCache[entry], ownersCache[entry] = list, owners
	return list or nil
end

-- The source of an item one of its places (ns.PlacesOf) belongs to, or nil
-- (#404: the map's tooltip on that point)
function ns.SourceOfPlace(entry, place)
	ns.PlacesOf(entry)
	local owners = ownersCache[entry]
	return owners and owners[place] or nil
end

-- Yards from the player to a result: its point, or for a result with spots
-- (a mining vein: any of them) or areas (a creature: the points of their
-- outlines) the nearest one. nil when it can't be known.
-- Yards from a point to each source's places, kept for one point (#496: an
-- item's sources are shared by many items, the creature that drops them)
local sourceYards = { yards = {} }

-- Yards to each entry from one point (#502: typing "p", "po", "pos" measures
-- the same results again and again while the player stands still)
local entryYards = { yards = {} }

-- Lets go of the yards kept (they hold the sources and entries: #489)
function ns.ClearSourceYards()
	sourceYards = { yards = {} }
	entryYards = { yards = {} }
end

local function nearestSource(source, mapID, x, y)
	local known = sourceYards
	if known.mapID ~= mapID or known.x ~= x or known.y ~= y then
		known.mapID, known.x, known.y, known.yards = mapID, x, y, {}
	end
	local yards = known.yards[source]
	if yards == nil then
		local _, _, _, found = ns.NearestSpot(ns.SourcePlaces(source), mapID, x, y)
		yards = found or false
		known.yards[source] = yards
	end
	return yards or nil
end

-- The yards from the player (or from mapID, x, y when given: one search
-- measuring many asks the game once) to the nearest place of an entry
local measure -- below

function ns.EntryDistance(entry, mapID, x, y)
	if not mapID then
		return measure(entry)
	end
	local known = entryYards
	if known.mapID ~= mapID or known.x ~= x or known.y ~= y then
		known.mapID, known.x, known.y, known.yards = mapID, x, y, {}
	end
	local yards = known.yards[entry]
	if yards == nil then
		yards = measure(entry, mapID, x, y) or false
		known.yards[entry] = yards
	end
	return yards or nil
end

measure = function(entry, mapID, x, y)
	local sources = ns.SourcesOf(entry)
	if sources then -- an item: its own places and each source's, the nearest of all
		local fromMap, fromX, fromY = mapID, x, y
		if not fromMap then
			fromMap, fromX, fromY = ns.PlayerMapPosition()
		end
		if fromMap then
			local _, _, _, best = ns.NearestSpot(entry.spots or entry.areas, fromMap, fromX, fromY)
			for _, source in ipairs(sources) do
				local yards = nearestSource(source, fromMap, fromX, fromY)
				if yards and (not best or yards < best) then
					best = yards
				end
			end
			if best then
				return best
			end
		end
	end
	local spots = ns.PlacesOf(entry) or ns.PointsAsSpots(entry.points)
	if not spots then
		return ns.DistanceToPlayer(entry.mapID, entry.x, entry.y)
	end
	if not mapID then
		mapID, x, y = ns.PlayerMapPosition()
		if not mapID then
			return nil
		end
	end
	local _, _, _, yards = ns.NearestSpot(spots, mapID, x, y)
	return yards
end

-- The game measures in yards: meters for every client but enUS (as Bridge).
function ns.FormatDistance(yards)
	if GetLocale() == "enUS" then
		if yards >= 1000 then
			return ("%.1fk yd"):format(yards / 1000)
		end
		return ("%d yd"):format(math.floor(yards + 0.5))
	end
	local meters = yards * 0.9144
	if meters >= 1000 then
		return ("%.1f km"):format(meters / 1000)
	end
	return ("%d m"):format(math.floor(meters + 0.5))
end

ns.RegisterDebug("normalize", function(text)
	ns.Print(L.DEBUG_NORMALIZE_RESULT:format(text, ns.Normalize(text)))
end, L.DEBUG_NORMALIZE)

-- Background work (adapters building their entries in steps) shares one
-- budget per frame: several builds at once (as at login) must not add up to a
-- frozen frame. ns.FrameBudget() is how many ms a step may still use in this
-- frame (0 or less: wait for the next one); ns.SpendFrameBudget(ms) after the
-- step. A frame is told by GetTime(), which stays the same during a frame.
ns.FRAME_BUDGET_MS = 4
local budgetFrame, budgetUsed = nil, 0

function ns.FrameBudget()
	local now = GetTime and GetTime()
	if now == nil or now ~= budgetFrame then
		budgetFrame, budgetUsed = now, 0
	end
	return ns.FRAME_BUDGET_MS - budgetUsed
end

-- Who is loading (#569): a connector's steps say who they are when they
-- spend the budget (MapScoutAPI:SpendFrameBudget(ms, "QuestieDB")); one that
-- hasn't for LOADING_CHECKS checks in a row (every LOADING_CHECK seconds:
-- about 2 s) has finished. Nothing to start or stop: a build cut short
-- can't leave it "loading". Counted in checks, not clock time.
-- MapScout's own long builds at login (its creatures, the check of a long
-- list of entries) say they are MapScout (ns.LOADING_SELF, #628).
-- A load is over once nobody has loaded for LOADED_QUIET seconds more:
-- providers turn on one by one at login, with gaps, and work that starts
-- again within that time is the same load (#747). Then a line in the chat
-- says it, with who loaded and how long it took, only when that was
-- LOADED_NOTICE_AFTER seconds or more (a quick load needs no line).
ns.LOADING_CHECK, ns.LOADING_CHECKS = 0.5, 4
ns.LOADING_SELF = "MapScout"
ns.LOADED_NOTICE_AFTER = 5
ns.LOADED_QUIET = 6
local working, loadingListeners, loadingTicker = {}, {}, nil -- name -> checks since its last step
local run -- this load, while someone is loading: { started, last (its last step), names = { name = true } }

-- The chat line for a load that is over (seconds it took, the names of who
-- loaded), or nil when it was quick. Pure.
function ns.LoadedNotice(seconds, names)
	if type(seconds) ~= "number" or seconds < ns.LOADED_NOTICE_AFTER or #names == 0 then
		return nil
	end
	return L.LOADED_CHAT:format(table.concat(names, ", "), math.floor(seconds + 0.5))
end

local function loadOver()
	local names = {}
	for name in pairs(run.names) do
		names[#names + 1] = name
	end
	table.sort(names)
	local text = ns.LoadedNotice(run.last - run.started, names)
	run = nil
	if text then
		ns.Print(text)
	end
end

-- Nobody is loading: the load is over if nobody starts again for
-- LOADED_QUIET seconds (its last step is still the same then)
local function quietThen()
	if not (C_Timer and C_Timer.After) then
		loadOver()
		return
	end
	local last = run.last
	C_Timer.After(ns.LOADED_QUIET, function()
		if run and run.last == last and next(working) == nil then
			loadOver()
		end
	end)
end

function ns.Loading()
	local names = {}
	for name in pairs(working) do
		names[#names + 1] = name
	end
	table.sort(names)
	return names
end

function ns.ListenLoading(fn)
	loadingListeners[#loadingListeners + 1] = fn
end

local function tellLoading()
	local names = ns.Loading()
	for _, fn in ipairs(loadingListeners) do
		xpcall(fn, geterrorhandler(), names)
	end
end

-- One more check: those quiet for LOADING_CHECKS of them have finished
function ns.CheckLoading()
	local gone = false
	for name, checks in pairs(working) do
		if checks + 1 >= ns.LOADING_CHECKS then
			working[name], gone = nil, true
		else
			working[name] = checks + 1
		end
	end
	if next(working) == nil and loadingTicker then
		loadingTicker:Cancel()
		loadingTicker = nil
	end
	if gone then
		tellLoading()
	end
	if next(working) == nil and run then
		quietThen()
	end
end

function ns.SpendFrameBudget(ms, who)
	budgetUsed = budgetUsed + ms
	if type(who) ~= "string" or who == "" then
		return
	end
	local fresh = working[who] == nil
	working[who] = 0
	local now = GetTime and GetTime() or 0
	run = run or { started = now, names = {} }
	run.last, run.names[who] = now, true
	if fresh then
		if not loadingTicker and C_Timer and C_Timer.NewTicker then
			loadingTicker = C_Timer.NewTicker(ns.LOADING_CHECK, ns.CheckLoading)
		end
		tellLoading()
	end
end

-- Work done in steps through a coroutine (#488): ns.RunInSteps(fn) runs fn
-- within the frame budget, the first slice at once and the rest in the next
-- frames; inside it, long loops call ns.StepPause(), which lets the frame go
-- when the slice's budget is spent (and does nothing outside a stepped job,
-- so the same code runs at once there). fn must not pause inside a pcall or
-- a sort's comparator (Lua 5.1 can't yield across them).
local stepping -- the job whose slice is running

function ns.StepPause()
	local job = stepping
	if job and debugprofilestop() - job.started >= job.budget then
		coroutine.yield()
	end
end

-- Returns the job: ns.StopSteps(job) drops it; job.done once fn ended
function ns.RunInSteps(fn)
	local job = { co = coroutine.create(fn) }
	local function slice()
		if job.stopped then
			return
		end
		local budget = ns.FrameBudget()
		if budget > 0 then
			job.started, job.budget = debugprofilestop(), budget
			local previous = stepping
			stepping = job
			local ok, problem = coroutine.resume(job.co)
			stepping = previous
			ns.SpendFrameBudget(debugprofilestop() - job.started)
			if not ok then
				job.stopped = true
				geterrorhandler()(problem)
				return
			end
			if coroutine.status(job.co) == "dead" then
				job.done = true
				return
			end
		end
		C_Timer.After(0, slice)
	end
	slice()
	return job
end

function ns.StopSteps(job)
	if job then
		job.stopped = true
	end
end

-- Quest difficulty ----------------------------------------------------------------

-- The game's quest difficulty colors (its QuestDifficultyColors), for when
-- the game doesn't have them
ns.QUEST_DIFFICULTY_COLORS = {
	impossible = { r = 1, g = 0.1, b = 0.1 }, -- red: far above, or not takeable yet
	verydifficult = { r = 1, g = 0.5, b = 0.25 }, -- orange
	difficult = { r = 1, g = 1, b = 0 }, -- yellow
	standard = { r = 0.25, g = 0.75, b = 0.25 }, -- green
	trivial = { r = 0.5, g = 0.5, b = 0.5 }, -- gray
}
ns.QUEST_TRIVIAL_GAP = 8 -- gray quests, when the game doesn't say its own range

-- How many levels below the player a quest still gives experience
function ns.QuestTrivialGap()
	local gap = UnitQuestTrivialLevelRange and UnitQuestTrivialLevelRange("player")
	return gap or ns.QUEST_TRIVIAL_GAP
end

-- How hard a quest is for a player, as the quest log says it: a key of the
-- game's QuestDifficultyColors
function ns.QuestDifficulty(questLevel, requiredLevel, playerLevel, trivialGap)
	if (requiredLevel or 0) > playerLevel then
		return "impossible" -- not takeable yet
	end
	local above = questLevel - playerLevel
	if above >= 5 then
		return "impossible"
	elseif above >= 3 then
		return "verydifficult"
	elseif above >= -2 then
		return "difficult"
	elseif -above <= trivialGap then
		return "standard"
	end
	return "trivial"
end

-- The color of a difficulty: the game's own, if it has them
function ns.QuestDifficultyColor(difficulty)
	local colors = rawget(_G, "QuestDifficultyColors")
	local color = type(colors) == "table" and colors[difficulty]
	if type(color) == "table" and color.r then
		return color
	end
	return ns.QUEST_DIFFICULTY_COLORS[difficulty]
end
