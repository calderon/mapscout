-- MapScout: books out in the world (built-in provider, through MapScoutAPI,
-- #387): the ones players open, such as Westfall's "Spell Book".
--   @book (@libro)
-- A book is also where a "book quest" starts (one handed in to an NPC, #195):
-- while this provider is on, QuestieDB's adapter gives its book quests here
-- as books (Books.SetExtra) instead of listing them as available quests, so
-- each book is one result, ours first (#390).
-- One result per book ("Spell Book", subtitle its zones). A book never moves
-- (Daniel, 2026-12-07): one copy is a single point, with the pin; several
-- copies are the result's named points (each with its zone), not spots,
-- which would say it may be at any of them and not be there now.
-- From the static data pack (Core/Packs.lua, category "gathering", kind
-- "book"), recorded in the game: the recorder notes each object opened
-- (Core/RecorderOpened.lua) and the generator's manual/objects.csv says
-- which ones are books. The pack is only loaded while this provider is on.
-- Its tooltip says whether the player has the book's item or handed it in,
-- else who to hand it in to (read when shown).
-- A book the player opened where the pack has none of it (#401: the
-- contribution mode's records, through Gathering.SetOpened) is one more
-- place of that book's result, when the pack knows the object is a book.

local _, ns = ...
local L = ns.L

local Books = {}
ns.Books = Books

Books.ICON = "Interface\\Icons\\INV_Misc_Book_09"
Books.KIND = "book"
Books.MAX_ZONES = 3
Books.DONE_COLOR = { 0.25, 1, 0.25 } -- the game's green

-- The name of an item a book gives: the pack's, else the client's (when it
-- has it cached), else nil
function Books.ItemName(data, itemID, locale)
	local name = ns.LocalName(data and data.items and data.items[itemID], locale)
	if not name and C_Item and C_Item.GetItemNameByID then
		local ok, value = pcall(C_Item.GetItemNameByID, itemID)
		name = ok and type(value) == "string" and value ~= "" and value or nil
	end
	return name
end

-- The quests that start at a book: the pack's, and QuestieDB's while it is
-- installed (read now, nothing kept)
function Books.Quests(entry)
	local list, seen = {}, {}
	for _, questID in ipairs(entry.bookQuests or {}) do
		seen[questID] = true
		list[#list + 1] = questID
	end
	local DB = ns.QuestieAdapter and ns.QuestieAdapter.db
	local starts = DB and DB.Object and DB.Object.questStarts and DB.Object.questStarts(entry.id)
	for _, questID in ipairs(type(starts) == "table" and starts or {}) do
		if not seen[questID] then
			seen[questID] = true
			list[#list + 1] = questID
		end
	end
	return list
end

local function itemCount(itemID)
	local count = (C_Item and C_Item.GetItemCount) or rawget(_G, "GetItemCount")
	local ok, value = pcall(count or function() return 0 end, itemID, true) -- with the bank
	return ok and type(value) == "number" and value or 0
end

-- What the player has done with a book: "done" (a quest that starts at it is
-- handed in), "have" (its item is in the bags or the bank) or nil, read now
function Books.Status(entry)
	local log = C_QuestLog
	for _, questID in ipairs(Books.Quests(entry)) do
		if log and log.IsQuestFlaggedCompleted and log.IsQuestFlaggedCompleted(questID) then
			return "done"
		end
	end
	for _, itemID in ipairs(entry.bookItems or {}) do
		if itemCount(itemID) > 0 then
			return "have"
		end
	end
	return nil
end

-- Who a book's quest is handed in to: the first NPC QuestieDB knows as its
-- finisher, or nil (read now)
function Books.HandIn(entry)
	local DB = ns.QuestieAdapter and ns.QuestieAdapter.db
	if not (DB and DB.Quest and DB.Quest.finishedBy and DB.Npc) then
		return nil
	end
	for _, questID in ipairs(Books.Quests(entry)) do
		local finishers = DB.Quest.finishedBy(questID)
		local npcID = finishers and finishers[1] and finishers[1][1]
		local name = npcID and DB.Npc.name(npcID)
		if name then
			return name
		end
	end
	return nil
end

-- The book's lines in its tooltip (Preview.FillTooltip calls it when shown):
-- whether the player has it or handed it in, else who to hand it in to
function Books.AddStatus(tooltip, entry)
	local status = Books.Status(entry)
	if status then
		local r, g, b = unpack(Books.DONE_COLOR)
		tooltip:AddLine(status == "done" and L.BOOKS_DONE or L.BOOKS_HAVE, r, g, b)
	end
	if status ~= "done" then
		local handIn = Books.HandIn(entry)
		if handIn then
			tooltip:AddLine(L.AVAILABLE_HAND_IN:format(handIn), 0.6, 0.8, 1)
		end
	end
end

-- The books: the pack's, then other sources' (QuestieDB's, Books.SetExtra:
-- { [objectID] = { name, title, places, quests } }) for objects the pack
-- hasn't. One result per object, with its places on every map.
function Books.Entries(data, locale, extra, opened)
	local byObject, origins = {}, {} -- objectID -> its spots, where they come from (#412)
	local added = {} -- row -> where the spots the player opened come from (Gathering.WithOpened)
	local maps = ns.Gathering and ns.Gathering.WithOpened and ns.Gathering.WithOpened(data, opened, { book = true }, added)
		or (data and data.maps) or {}
	for mapID, kinds in pairs(maps) do
		for objectID, row in pairs(kinds[Books.KIND] or {}) do
			local points = {}
			for i, value in ipairs(row) do
				points[i] = value / 10000
			end
			if #points >= 2 then
				byObject[objectID] = byObject[objectID] or {}
				table.insert(byObject[objectID], { mapID = mapID, points = points })
				local rowOrigin = ns.Gathering and ns.Gathering.RowOrigin
					and ns.Gathering.RowOrigin(data, mapID, Books.KIND, objectID, row, added) or "mapscout"
				origins[objectID] = ns.JoinOrigins(origins[objectID], rowOrigin)
			end
		end
	end
	local others = {} -- objectID -> another source's book, where the pack has none
	local sources = {}
	for source in pairs(extra or {}) do
		sources[#sources + 1] = source
	end
	table.sort(sources) -- the same result on every build
	for _, source in ipairs(sources) do
		for objectID, book in pairs(extra[source]) do
			if not byObject[objectID] and not others[objectID] and book.places and #book.places > 0 then
				others[objectID] = book
				byObject[objectID] = book.places -- shared, not copied
				origins[objectID] = source
			end
		end
	end
	data = data or {}
	local list = {}
	for objectID, spots in pairs(byObject) do
		local other = others[objectID]
		local names = other and { [locale] = other.name } or data.names and data.names[objectID] or {}
		local objectName = ns.LocalName(names, locale) -- "Spell Book": what the game calls the object
		local book = other and { quests = other.quests } or data.books and data.books[objectID] or {}
		local items = book.items or {}
		-- named after what it gives ("Bewitchments and Glamours", #390), or its quest's title
		local name = items[1] and Books.ItemName(data, items[1], locale) or other and other.title or objectName
		if name then
			if not other then
				table.sort(spots, function(a, b) return a.mapID < b.mapID end)
			end
			local words = {}
			for _, alias in pairs(names) do
				if alias ~= name then
					words[#words + 1] = alias:lower() -- the object's name, in every language the pack has
				end
			end
			for _, alias in pairs(items[1] and data.items and data.items[items[1]] or {}) do
				if alias ~= name then
					words[#words + 1] = alias:lower()
				end
			end
			local zones = ns.ZonesOf(spots)
			for _, zone in ipairs(zones) do
				words[#words + 1] = zone:lower() -- "libro paramos de poniente"
			end
			local places = {}
			for _, spot in ipairs(spots) do
				local place = ns.MapPlace(spot.mapID)
				for i = 1, #spot.points - 1, 2 do
					places[#places + 1] = { name = name, subtitle = place and place.name, icon = Books.ICON,
						mapID = spot.mapID, x = spot.points[i], y = spot.points[i + 1] }
				end
			end
			list[#list + 1] = {
				id = objectID,
				name = name,
				subtitle = objectName ~= name and objectName .. " · " .. (ns.ZonesText(zones, Books.MAX_ZONES) or "")
					or ns.ZonesText(zones, Books.MAX_ZONES),
				keywords = words,
				icon = Books.ICON,
				mapID = places[1].mapID,
				x = places[1].x,
				y = places[1].y,
				points = #places > 1 and places or nil, -- copies: each one a place of its own
				bookItems = items,
				bookQuests = book.quests,
				moreTooltip = Books.AddStatus,
				origin = origins[objectID],
			}
		end
	end
	table.sort(list, function(a, b) return a.id < b.id end)
	return list
end

local provider

local extra = {} -- source -> its books (Books.SetExtra)

local function push()
	if provider and provider:IsEnabled() then
		local gathering = ns.Gathering
		provider:SetEntries(Books.Entries(ns.Packs.Get("gathering"), GetLocale(), extra,
			gathering and gathering.AllOpened and gathering.AllOpened()), { frozen = true })
	end
end

-- Another source's books ({ [objectID] = { name, title, places, quests } }),
-- or nil to drop them: shown with this provider's option and @ words
function Books.SetExtra(source, books)
	extra[source] = books
	push()
end

-- The objects opened changed (Gathering.SetOpened): their books again
Books.Refresh = push

ns.Registry.Trust("books") -- our own: only the quick checks in the game
provider = MapScoutAPI:RegisterProvider("books", {
	name = L.BOOKS_NAME,
	description = L.BOOKS_DESCRIPTION,
	icon = Books.ICON,
	filter = "book", -- as the book quests' category (#195): @book finds both
	filterAliases = ns.Words("BOOKS"),
	OnEnable = function()
		push()
	end,
	OnDisable = function()
		local gathering = ns.Registry.Get("gathering")
		if not (gathering and gathering.enabled) then
			ns.Packs.Release("gathering") -- shared with Gathering: let go only when both are off
		end
	end,
})
