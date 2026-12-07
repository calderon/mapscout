-- MapScout: gathering nodes, mining veins, herbs and treasure chests
-- (built-in provider, through MapScoutAPI). Also for players without Mining
-- or Herbalism.
--   @gathering (@recoleccion), categories @ore (@mena), @herb (@hierba) and
--   @chest/@treasure (@cofre/@tesoro: where chests may appear, #257) and
--   @fishing/@pool (@pesca/@peces: fishing pools, #256; not @banco, which is
--   the bank's)
-- One result per kind of node and map ("Copper Vein", subtitle "Elwynn
-- Forest"), with every point where it may be (spots): a node appears at one
-- of them, and moves, so choosing the result shows all of them, not a pin.
-- Our own data comes from the pack (category "gathering", #252: recorded in
-- the game; treasure chests first). The GatherMate2 adapter fills the gaps
-- (Adapters/GatherMate2.lua, through Gathering.SetExtra), and leaves out a
-- kind of node on a map where our pack has that kind.
-- Pack format: { names = { [objectID] = { [locale] = name } },
--   maps = { [mapID] = { [kind] = { [objectID] = { x1, y1, ... } } } } }
-- (x, y 0-10000), one result per object and map.
-- The pack is only loaded while this provider is on.

local _, ns = ...
local L = ns.L

local Gathering = {}
ns.Gathering = Gathering

Gathering.ICON = "Interface\\Icons\\Trade_Herbalism"
Gathering.KINDS = {
	ore = { icon = "Interface\\Icons\\INV_Ore_Copper_01", words = "GATHERING_ORE" },
	herb = { icon = "Interface\\Icons\\INV_Misc_Herb_07", words = "GATHERING_HERB" },
	treasure = { icon = "Interface\\Icons\\INV_Box_01", words = "GATHERING_TREASURE" },
	fishing = { icon = "Interface\\Icons\\Trade_Fishing", words = "GATHERING_FISHING" },
}

-- Whether our pack has nodes of this kind on this map: there, other sources
-- are left out
function Gathering.Covers(data, kind, mapID)
	local map = data and data.maps and data.maps[mapID]
	return map ~= nil and type(map[kind]) == "table" and next(map[kind]) ~= nil
end

-- The point of a list (x1, y1, x2, y2...) nearest to their middle: one of the
-- real spots, so the result's own point is a place where the node may be
function Gathering.Middle(points)
	local sx, sy, n = 0, 0, #points / 2
	for i = 1, #points - 1, 2 do
		sx, sy = sx + points[i], sy + points[i + 1]
	end
	sx, sy = sx / n, sy / n
	local bestX, bestY, best
	for i = 1, #points - 1, 2 do
		local dx, dy = points[i] - sx, points[i + 1] - sy
		local d = dx * dx + dy * dy
		if not best or d < best then
			bestX, bestY, best = points[i], points[i + 1], d
		end
	end
	return bestX, bestY
end

-- One result: a kind of node ("ore", "herb") on a map, with its spots.
-- id: unique for its source; name: in the player's language; english: its
-- English name too, when known (searchable in every language);
-- points: x1, y1, x2, y2... (0-1) on mapID; icon: the node's own, if known
function Gathering.Entry(id, kind, mapID, name, points, english, icon)
	local map = ns.MapPlace(mapID)
	local words = { name:lower() }
	if english and english ~= "" and english:lower() ~= words[1] then
		words[#words + 1] = english:lower()
	end
	for _, word in ipairs(ns.Words(Gathering.KINDS[kind].words)) do
		words[#words + 1] = word
	end
	if map and map.name then
		words[#words + 1] = map.name:lower() -- "cobre bosque de elwynn"
	end
	local x, y = Gathering.Middle(points)
	return {
		id = id,
		name = name,
		subtitle = map and map.name or nil,
		keywords = words,
		category = kind,
		icon = icon or Gathering.KINDS[kind].icon,
		spotIcon = icon, -- on the map, each spot drawn with the node's own icon (a star without one)
		mapID = mapID,
		x = x,
		y = y,
		spots = { { mapID = mapID, points = points } },
	}
end

local provider
local extra = {} -- source -> its entries (Gathering.SetExtra)
local description = L.GATHERING_DESCRIPTION

-- With no nodes at all, the help in the options says where they come from;
-- with no treasure chests or fishing pools (GatherMate2's data has none for
-- Forever: only what the player gathers), where those come from
local function updateHelp(count, chests, pools)
	if provider then
		local record = ns.Registry.Get("gathering")
		if record then
			local text = count > 0 and description or (description .. "\n\n" .. L.GATHERING_HELP_IMPORT)
			if chests == 0 and ns.Registry.IsCategoryEnabled("gathering", "treasure") then
				text = text .. "\n\n" .. L.GATHERING_HELP_TREASURE
			end
			if pools == 0 and ns.Registry.IsCategoryEnabled("gathering", "fishing") then
				text = text .. "\n\n" .. L.GATHERING_HELP_FISHING
			end
			record.spec.description = text
		end
	end
end

-- The pack's results: one per kind of object and map
function Gathering.PackEntries(data, locale)
	local list = {}
	for mapID, kinds in pairs(data and data.maps or {}) do
		for kind, objects in pairs(kinds) do
			if Gathering.KINDS[kind] then
				for objectID, row in pairs(objects) do
					local names = data.names and data.names[objectID] or {}
					local name = ns.LocalName(names, locale)
					if name and #row >= 2 then
						local points = {}
						for i, value in ipairs(row) do
							points[i] = value / 10000
						end
						list[#list + 1] = Gathering.Entry(("pack:%s:%d:%d"):format(kind, mapID, objectID), kind, mapID,
							name, points, names.enUS)
					end
				end
			end
		end
	end
	table.sort(list, function(a, b) return a.id < b.id end)
	return list
end

local function push()
	if not (provider and provider:IsEnabled()) then
		return
	end
	local list, chests, pools = Gathering.PackEntries(ns.Packs.Get("gathering"), GetLocale()), 0, 0
	for _, entry in ipairs(list) do
		if entry.category == "treasure" then
			chests = chests + 1
		end
	end
	for _, entries in pairs(extra) do
		for _, entry in ipairs(entries) do
			list[#list + 1] = entry
			if entry.category == "treasure" then
				chests = chests + 1
			elseif entry.category == "fishing" then
				pools = pools + 1
			end
		end
	end
	updateHelp(#list, chests, pools)
	provider:SetEntries(list, { frozen = true })
end

-- Entries from another source (nil drops them), shown with the pack's
function Gathering.SetExtra(source, entries)
	extra[source] = entries
	push()
end

-- /ms debug gathering: how many results, from where
ns.RegisterDebug("gathering", function()
	local others = 0
	for _, entries in pairs(extra) do
		others = others + #entries
	end
	local _, reason = ns.Packs.Get("gathering")
	ns.Print(L.DEBUG_GATHERING_RESULT:format(others, tostring(reason or "ok")))
end, L.DEBUG_GATHERING)

local function category(kind, name)
	local words = ns.Words(Gathering.KINDS[kind].words .. "S")
	return { id = kind, name = name, filter = table.remove(words, 1), filterAliases = words }
end

local aliases = ns.Words("GATHERING")
provider = MapScoutAPI:RegisterProvider("gathering", {
	name = L.GATHERING_NAME,
	description = description .. "\n\n" .. L.GATHERING_HELP_IMPORT, -- until some nodes are found
	icon = Gathering.ICON,
	filter = table.remove(aliases, 1), -- the main @ word (English, singular)
	filterAliases = aliases,
	categories = { category("ore", L.GATHERING_ORE), category("herb", L.GATHERING_HERB),
		category("treasure", L.GATHERING_TREASURE), category("fishing", L.GATHERING_FISHING) },
	OnEnable = function()
		push()
	end,
	OnDisable = function()
		local books = ns.Registry.Get("books")
		if not (books and books.enabled) then
			ns.Packs.Release("gathering") -- shared with Books: let go only when both are off
		end
	end,
})
