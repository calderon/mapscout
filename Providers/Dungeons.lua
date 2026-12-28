-- MapScout: dungeons and raids (built-in provider, through MapScoutAPI).
-- Each one by name (in the player's language, and in English too), pointing
-- to its entrance on the outdoor map; the subtitle says dungeon or raid and
-- its recommended level.
--   @instance (all)  @dungeon  @raid (plurals work too)
-- Where they are comes from the static data pack (Core/Packs.lua, category
-- "dungeons"): the game client of WoW Forever does not tell
-- (C_EncounterJournal.GetDungeonEntrancesForMap returns nothing there). The
-- pack is only loaded when this provider is on, and its table is let go when
-- it is turned off.
-- Only entrances checked in the game have a place (the pack says uiMapID 0
-- for the rest): those are still found by name, "entrance to be confirmed",
-- and lead nowhere, so MapScout never shows a wrong point.
-- An instance with several doors (the pack's doors: Scarlet Monastery's wings,
-- Stratholme's gates...) is one result per door, "Name (wing)"; searching the
-- instance's name finds them all.
-- Other names players use (the pack's otherNames, in the player's language
-- and in English: "Sunken Temple" is also "The Temple of Atal'Hakkar") are
-- search words: either name finds it, the result shows the main one.
-- A raid with no door outside (the pack's via: Molten Core, Blackwing Lair) is
-- on the entrance of the dungeon it is entered from, and says so.
-- An instance inside a place with more than one way in (the pack's hints:
-- Blackrock Mountain, from Searing Gorge or the Burning Steppes) tells it in
-- its note (DUNGEONS_HINT_<HINT>), and so do the ones entered through it. Each
-- way in becomes its own result only once its point is checked in the game.
-- An entrance the player walked through (#401: the contribution mode's
-- records, Dungeons.SetExtra) places an instance whose point the pack hasn't
-- checked yet; a checked one always wins.
-- A point on a continent map (the pack stores it there when zone maps overlap)
-- is placed in its zone by the game, always on the outdoor zone or city
-- (ns.PlaceOutdoors).

local _, ns = ...
local L = ns.L

local Dungeons = {}
ns.Dungeons = Dungeons

Dungeons.ICONS = {
	dungeon = "Interface\\Icons\\INV_Misc_Key_03",
	raid = "Interface\\Icons\\INV_Misc_Head_Dragon_Black",
}
local CATEGORY = { dungeon = "dungeons", raid = "raids" }

-- Where an entrance goes on the map: (mapID, x, y), always a zone or city.
-- Only a continent point is placed by the game: a point already on its zone
-- stays there (near a border, the game may answer with the zone next to it:
-- Uldaman, at the north edge of the Badlands).
local MAP_TYPE_CONTINENT = 2
function Dungeons.Place(mapID, x, y)
	local place = ns.MapPlace(mapID)
	if place and place.mapType == MAP_TYPE_CONTINENT then
		return ns.PlaceOutdoors(mapID, x, y)
	end
	return mapID, x, y
end

-- Each wing's name is the text DUNGEONS_WING_<WING>; the English one is a search word too
local function wingNames(wing)
	local key = "DUNGEONS_WING_" .. wing:upper()
	return L[key], ns.L_EN[key]
end

-- learned: { [instance] = { map, x, y } } (0-1), entrances other sources saw
function Dungeons.Entries(data, learned)
	local entries = {}
	if not (data and data.entrances and data.names) then
		return entries
	end
	local names, english = data.names[GetLocale()] or data.names.enUS or {}, data.names.enUS or {}
	local doors, via, hints = data.doors or {}, data.via or {}, data.hints or {}
	-- Other names players use ("The Temple of Atal'Hakkar"): found too, the result keeps the main name
	local others = data.otherNames or {}
	local otherNames, otherEnglish = others[GetLocale()] or {}, others.enUS or {}
	local order = {}
	local function add(instance, kind, uiMap, x, y, level, wing, index, note, hint, origin)
		local name = names[instance] or english[instance]
		if not (name and CATEGORY[kind]) then
			return
		end
		local mapID, px, py, details
		if uiMap and uiMap > 0 then
			mapID, px, py = Dungeons.Place(uiMap, x, y)
			details = note and { note }
		else
			details = { L.DUNGEONS_NO_ENTRANCE }
		end
		local hintText = hint and L["DUNGEONS_HINT_" .. hint:upper()]
		if hintText then
			details = details or {}
			details[#details + 1] = hintText
		end
		local what = kind == "raid" and L.DUNGEONS_RAID or L.DUNGEONS_DUNGEON
		if level and level > 0 then
			what = L.DUNGEONS_SUBTITLE:format(what, level)
		end
		if not mapID then
			what = L.DUNGEONS_PENDING:format(what)
		end
		local keywords = ns.Words(kind == "raid" and "RAID" or "DUNGEON")
		if english[instance] and english[instance] ~= name then
			keywords[#keywords + 1] = english[instance]:lower()
		end
		local other, otherEN = otherNames[instance], otherEnglish[instance]
		if other then
			keywords[#keywords + 1] = other:lower()
		end
		if otherEN and otherEN ~= other then
			keywords[#keywords + 1] = otherEN:lower()
		end
		local id = instance
		if wing then
			local wingName, wingEnglish = wingNames(wing)
			name = L.DUNGEONS_WITH_WING:format(name, wingName)
			if wingEnglish and wingEnglish ~= wingName then
				keywords[#keywords + 1] = wingEnglish:lower()
			end
			id = instance .. ":" .. wing
		end
		local entry = {
			id = id,
			instance = instance, -- what drops inside it, on its card (#733)
			name = name,
			subtitle = what,
			details = details,
			category = CATEGORY[kind],
			keywords = keywords,
			mapID = mapID,
			x = px,
			y = py,
			icon = Dungeons.ICONS[kind],
			weight = mapID and 0.6 or 0.5,
			origin = origin or "mapscout", -- where its point comes from (#412)
		}
		order[entry] = instance + (index or 0) / 100
		entries[#entries + 1] = entry
	end
	learned = learned or {}
	-- an entrance's point, the pack's when checked, else one a player saw: uiMap, x, y (0-1)
	-- and where it comes from (#412: the pack's, else the source's, seen.origin)
	local function pointOf(instance, row)
		if row[2] > 0 then
			return row[2], row[3] / 10000, row[4] / 10000, "mapscout"
		end
		local seen = learned[instance]
		if seen and seen.map and seen.x and seen.y then
			return seen.map, seen.x, seen.y, seen.origin or "learned"
		end
		return 0, 0, 0, "mapscout"
	end
	for instance, row in pairs(data.entrances) do
		local kind, level = row[1], row[5]
		local from = via[instance] and data.entrances[via[instance][1]]
		local fromMap, fromX, fromY, fromOrigin = 0, 0, 0, nil
		if from then
			fromMap, fromX, fromY, fromOrigin = pointOf(via[instance][1], from)
		end
		if from and fromMap > 0 then
			local source, part = via[instance][1], via[instance][2]
			local sourceName = names[source] or english[source] or ""
			if part then
				sourceName = L.DUNGEONS_WITH_WING:format(sourceName, (wingNames(part)))
			end
			add(instance, kind, fromMap, fromX, fromY, level, nil, nil, L.DUNGEONS_VIA:format(sourceName), hints[source],
				fromOrigin)
		elseif doors[instance] and #doors[instance] > 0 then
			for index, door in ipairs(doors[instance]) do
				add(instance, kind, door[2], door[3] / 10000, door[4] / 10000, level, door[1], index, nil, hints[instance])
			end
		else
			local uiMap, x, y, origin = pointOf(instance, row)
			add(instance, kind, uiMap, x, y, level, nil, nil, nil, hints[instance], origin)
		end
	end
	table.sort(entries, function(a, b) return order[a] < order[b] end)
	return entries
end

-- /ms debug dungeons: where each entrance ended up
ns.RegisterDebug("dungeons", function()
	local record = ns.Registry.Get("dungeons")
	local entries = record and record.entries or {}
	local _, reason = ns.Packs.Get("dungeons")
	ns.Print(L.DEBUG_DUNGEONS_RESULT:format(#entries, tostring(reason or "ok")))
	for _, entry in ipairs(entries) do
		local place = ns.MapPlace(entry.mapID)
		DEFAULT_CHAT_FRAME:AddMessage(("  %s: %s [%s, %s] %.1f, %.1f"):format(entry.name, place and place.name or "?",
			tostring(entry.mapID), tostring(place and place.mapType), (entry.x or 0) * 100, (entry.y or 0) * 100))
	end
end, L.DEBUG_DUNGEONS)

local provider
local extra = {} -- source -> { [instance] = { map, x, y } } (Dungeons.SetExtra)

local function push()
	if not (provider and provider:IsEnabled()) then
		return
	end
	local learned, sources = {}, {}
	for source in pairs(extra) do
		sources[#sources + 1] = source
	end
	table.sort(sources) -- the same result on every build
	for _, source in ipairs(sources) do
		for instance, point in pairs(extra[source]) do
			learned[instance] = learned[instance]
				or { map = point.map, x = point.x, y = point.y, origin = point.origin or source }
		end
	end
	provider:SetEntries(Dungeons.Entries(ns.Packs.Get("dungeons"), learned))
end

-- Entrances another source saw ({ [instance] = { map, x, y } }, nil drops
-- them): where the pack has no checked point (#401)
function Dungeons.SetExtra(source, entrances)
	extra[source] = entrances
	push()
end

ns.Registry.Trust("dungeons") -- our own: only the quick checks in the game
provider = MapScoutAPI:RegisterProvider("dungeons", {
	name = L.DUNGEONS_NAME,
	description = L.DUNGEONS_DESCRIPTION,
	icon = Dungeons.ICONS.dungeon,
	filter = "instance",
	filterAliases = ns.Words("INSTANCES"),
	categories = {
		{ id = "dungeons", name = L.DUNGEONS_DUNGEONS, filter = "dungeon", filterAliases = ns.Words("DUNGEONS") },
		{ id = "raids", name = L.DUNGEONS_RAIDS, filter = "raid", filterAliases = ns.Words("RAIDS") },
	},
	OnEnable = function()
		push()
	end,
	OnDisable = function()
		ns.Packs.Release("dungeons")
	end,
})
