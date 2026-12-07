-- MapScout: books out in the world (built-in provider, through MapScoutAPI,
-- #387): the ones players open, such as Westfall's "Spell Book".
--   @book (@libro), which also finds the available quests that start at a
--   book (#195, a category of QuestieDB's available quests)
-- One result per book ("Spell Book", subtitle its zones). A book never moves
-- (Daniel, 2026-12-07): one copy is a single point, with the pin; several
-- copies are the result's named points (each with its zone), not spots,
-- which would say it may be at any of them and not be there now.
-- From the static data pack (Core/Packs.lua, category "gathering", kind
-- "book"), recorded in the game: the recorder notes each object opened
-- (Core/RecorderOpened.lua) and the generator's manual/objects.csv says
-- which ones are books. The pack is only loaded while this provider is on.

local _, ns = ...
local L = ns.L

local Books = {}
ns.Books = Books

Books.ICON = "Interface\\Icons\\INV_Misc_Book_09"
Books.KIND = "book"
Books.MAX_ZONES = 3

-- The pack's books: one result per object, with its places on every map
function Books.Entries(data, locale)
	local byObject = {}
	for mapID, kinds in pairs(data and data.maps or {}) do
		for objectID, row in pairs(kinds[Books.KIND] or {}) do
			local points = {}
			for i, value in ipairs(row) do
				points[i] = value / 10000
			end
			if #points >= 2 then
				byObject[objectID] = byObject[objectID] or {}
				table.insert(byObject[objectID], { mapID = mapID, points = points })
			end
		end
	end
	local list = {}
	for objectID, spots in pairs(byObject) do
		local names = data.names and data.names[objectID] or {}
		local name = ns.LocalName(names, locale)
		if name then
			table.sort(spots, function(a, b) return a.mapID < b.mapID end)
			local words = {}
			for _, other in pairs(names) do
				if other ~= name then
					words[#words + 1] = other:lower() -- found in every language the pack has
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
				subtitle = ns.ZonesText(zones, Books.MAX_ZONES),
				keywords = words,
				icon = Books.ICON,
				mapID = places[1].mapID,
				x = places[1].x,
				y = places[1].y,
				points = #places > 1 and places or nil, -- copies: each one a place of its own
			}
		end
	end
	table.sort(list, function(a, b) return a.id < b.id end)
	return list
end

local provider

local function push()
	if provider and provider:IsEnabled() then
		provider:SetEntries(Books.Entries(ns.Packs.Get("gathering"), GetLocale()), { frozen = true })
	end
end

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
