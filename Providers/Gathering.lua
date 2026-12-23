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
-- (MapScout_GatherMate2, through Gathering.SetExtra), and leaves out a
-- kind of node on a map where our pack has that kind.
-- Pack format: { names = { [objectID] = { [locale] = name } },
--   maps = { [mapID] = { [kind] = { [objectID] = { x1, y1, ... } } } } }
-- (x, y 0-10000), one result per object and map.
-- The pack is only loaded while this provider is on.
-- Objects the player opened where the pack has none of them (#401: the
-- contribution mode's records, Gathering.SetOpened) join the pack's result
-- of that object: the same object (one the pack knows, so it knows what it
-- is), another spot; on a map where the pack has none of it, a result of its
-- own, as the pack's are.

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
		spots = { ns.Area(mapID, points) }, -- a string (#418)
		english = english, -- the pack's skills go by it (#670)
	}
end

-- The skill a node needs (#670) -------------------------------------------------
-- The pack's skills (#669: { ore = { [English name] = skill }, herb = ... })
-- give each vein and herb the skill it needs (entry.skill); the result's
-- subtitle and card say it ("Mining 75"), coloured by the character's skill
-- now, and the list puts the ones they can gather first within a zone.

Gathering.SKILL_LINES = { ore = 186, herb = 182 } -- the game's skill lines of Mining and Herbalism
Gathering.SKILL_TEXT = { ore = "GATHERING_SKILL_ORE", herb = "GATHERING_SKILL_HERB" }
-- "can": enough skill; "low": not yet; "none": not their profession.
-- On the dark list and tooltips, and on the card's parchment
Gathering.SKILL_COLORS = {
	can = "|cff40d040", low = "|cff9d9d9d", none = "|cffff4040",
	parchment = { can = "|cff1e6e0e", low = "|cff6b5d4f", none = "|cff9e140a" },
}
Gathering.SKILL_ORDER = { can = 1, low = 2, none = 3 }

-- Gives the pack's skill to each vein and herb of a list (by its English
-- name, else its name)
function Gathering.AddSkills(list, skills)
	for _, entry in ipairs(list) do
		local byName = type(skills) == "table" and Gathering.SKILL_LINES[entry.category] and skills[entry.category]
		if type(byName) == "table" then
			entry.skill = byName[entry.english or entry.name] or byName[entry.name]
		end
	end
end

-- Whether the character can gather a result now: "can", "low", "none", or
-- nil (not a node with a known skill). professions: ns.Professions()
function Gathering.SkillState(entry, professions)
	local line = entry and entry.skill and Gathering.SKILL_LINES[entry.category]
	if not line then
		return nil
	end
	local mine = (professions or ns.Professions())[line]
	if not mine then
		return "none"
	end
	return mine.rank >= entry.skill and "can" or "low"
end

-- "Mining 75", coloured by SkillState (parchment: the card's colours), or nil
function Gathering.SkillText(entry, parchment, professions)
	local state = Gathering.SkillState(entry, professions)
	if not state then
		return nil
	end
	local colors = parchment and Gathering.SKILL_COLORS.parchment or Gathering.SKILL_COLORS
	return colors[state] .. L[Gathering.SKILL_TEXT[entry.category]]:format(entry.skill) .. "|r"
end

-- Results ordered: what isn't a node with a known skill first, then the
-- nodes the character can gather, those they can't yet, and those of a
-- profession they haven't; each kind in the order it had (a new list, or
-- the same when none is such a node). entryOf: a result's entry.
function Gathering.GatherableFirst(results, entryOf)
	local professions, keyed = nil, {}
	for i, result in ipairs(results) do
		local entry = entryOf and entryOf(result) or result
		local order = 0
		if entry and entry.skill then
			professions = professions or ns.Professions()
			order = Gathering.SKILL_ORDER[Gathering.SkillState(entry, professions)] or 0
		end
		keyed[i] = { result = result, order = order, i = i }
	end
	if not professions then
		return results
	end
	table.sort(keyed, function(a, b)
		if a.order ~= b.order then
			return a.order < b.order
		end
		return a.i < b.i
	end)
	local out = {}
	for i, each in ipairs(keyed) do
		out[i] = each.result
	end
	return out
end

local provider
local extra = {} -- source -> its entries (Gathering.SetExtra)
local openedBy = {} -- source -> objects opened (Gathering.SetOpened)

-- Every source's opened objects in one list
local function allOpened()
	local list = {}
	for _, records in pairs(openedBy) do
		for _, record in ipairs(records) do
			list[#list + 1] = record
		end
	end
	return list
end
local description = L.GATHERING_DESCRIPTION

-- A category's text for an @ search of it that finds nothing (Results:
-- instead of the usual hint), or none
local function setEmpty(record, id, text)
	for _, category in ipairs(record.spec.categories or {}) do
		if category.id == id then
			category.empty = text
		end
	end
end

-- With no nodes at all, the help in the options says where they come from;
-- with no treasure chests or fishing pools (GatherMate2's data has none for
-- Forever: only what the player gathers), where those come from, and so does
-- an @ search of them (@pesca)
local function updateHelp(count, chests, pools)
	if provider then
		local record = ns.Registry.Get("gathering")
		if record then
			setEmpty(record, "treasure", chests == 0 and L.GATHERING_HELP_TREASURE or nil)
			setEmpty(record, "fishing", pools == 0 and L.GATHERING_HELP_FISHING or nil)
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

-- What kind each object of the pack is: { [objectID] = kind } (any kind:
-- Books asks for its own, "book")
function Gathering.KindsOf(data)
	local kinds = {}
	for _, byKind in pairs(data and data.maps or {}) do
		for kind, objects in pairs(byKind) do
			for objectID in pairs(objects) do
				kinds[objectID] = kinds[objectID] or kind
			end
		end
	end
	return kinds
end

Gathering.SAME_SPOT = 30 -- 0-10000 map units (the generator's NEAR): spots this close are one

-- The pack's rows with the spots of opened objects added (#401): a copy of
-- data.maps where something is added ({ [mapID] = { [kind] = { [objectID] =
-- { x1, y1, ... } } } }, 0-10000), the pack's own tables elsewhere. opened:
-- lists of { object, map, x, y, origin } (0-1); only objects the pack knows,
-- of the kinds wanted (nil: any). origins: a table to fill with where the
-- spots added to each row come from ({ [row] = origin }, #412), or nil.
function Gathering.WithOpened(data, opened, wanted, origins)
	local maps = data and data.maps or {}
	if not opened or #opened == 0 then
		return maps
	end
	local kinds = Gathering.KindsOf(data)
	local copy, copied = {}, {}
	for mapID, byKind in pairs(maps) do
		copy[mapID] = byKind
	end
	for _, record in ipairs(opened) do
		local kind = kinds[record.object]
		if kind and (not wanted or wanted[kind]) and record.map and record.x and record.y then
			local mapID = record.map
			if not copied[mapID] then -- this map's tables copied once, the pack's never changed
				local byKind = {}
				for k, objects in pairs(copy[mapID] or {}) do
					local objectsCopy = {}
					for objectID, row in pairs(objects) do
						objectsCopy[objectID] = row
					end
					byKind[k] = objectsCopy
				end
				copy[mapID], copied[mapID] = byKind, {}
			end
			local byKind = copy[mapID]
			byKind[kind] = byKind[kind] or {}
			local key = kind .. ":" .. record.object
			if not copied[mapID][key] then
				local row = {}
				for i, value in ipairs(byKind[kind][record.object] or {}) do
					row[i] = value
				end
				byKind[kind][record.object], copied[mapID][key] = row, true
			end
			local row = byKind[kind][record.object]
			if origins then
				origins[row] = ns.JoinOrigins(origins[row], record.origin or "learned")
			end
			-- a spot the row already has (the pack's, once a pack takes the
			-- player's record in) is not added again (#545)
			local x, y = math.floor(record.x * 10000 + 0.5), math.floor(record.y * 10000 + 0.5)
			local same = false
			for i = 1, #row - 1, 2 do
				if math.abs(row[i] - x) <= Gathering.SAME_SPOT and math.abs(row[i + 1] - y) <= Gathering.SAME_SPOT then
					same = true
					break
				end
			end
			if not same then
				row[#row + 1] = x
				row[#row + 1] = y
			end
		end
	end
	return copy
end

-- Where a row of Gathering.WithOpened comes from (#412): the pack's as it is
-- ("mapscout"), with spots the player opened added (both), or only those;
-- the player's as origins (WithOpened's) says, else "learned"
function Gathering.RowOrigin(data, mapID, kind, objectID, row, origins)
	local byKind = data and data.maps and data.maps[mapID]
	local packed = byKind and byKind[kind] and byKind[kind][objectID]
	if row == packed then
		return "mapscout"
	end
	local own = origins and origins[row] or "learned"
	return packed and ns.JoinOrigins("mapscout", own) or own
end

-- The pack's results: one per kind of object and map (opened: the player's
-- opened objects to add, Gathering.WithOpened)
function Gathering.PackEntries(data, locale, opened)
	local list, origins = {}, {}
	for mapID, kinds in pairs(Gathering.WithOpened(data, opened, Gathering.KINDS, origins)) do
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
						local entry = Gathering.Entry(("pack:%s:%d:%d"):format(kind, mapID, objectID), kind, mapID,
							name, points, names.enUS)
						entry.origin = Gathering.RowOrigin(data, mapID, kind, objectID, row, origins)
						if kind == "fishing" then -- where players fished, not the pool itself (#462)
							entry.details = { L.GATHERING_POOL_APPROX }
						end
						list[#list + 1] = entry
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
	local list, chests, pools = Gathering.PackEntries(ns.Packs.Get("gathering"), GetLocale(), allOpened()), 0, 0
	for _, entry in ipairs(list) do
		if entry.category == "treasure" then
			chests = chests + 1
		end
	end
	for source, entries in pairs(extra) do
		ns.WithOrigin(entries, source)
		for _, entry in ipairs(entries) do
			list[#list + 1] = entry
			if entry.category == "treasure" then
				chests = chests + 1
			elseif entry.category == "fishing" then
				pools = pools + 1
			end
		end
	end
	local data = ns.Packs.Get("gathering")
	Gathering.AddSkills(list, data and data.skills)
	updateHelp(#list, chests, pools)
	provider:SetEntries(list, { frozen = true })
end

-- Entries from another source (nil drops them), shown with the pack's
function Gathering.SetExtra(source, entries)
	extra[source] = entries
	push()
end

-- Objects a source saw opened ({ { object, map, x, y }, ... }, nil drops
-- them): new spots of the pack's objects (#401)
function Gathering.SetOpened(source, records)
	openedBy[source] = records
	push()
	if ns.Books and ns.Books.Refresh then
		ns.Books.Refresh() -- its books too
	end
end

-- Every source's opened objects (Books joins its own kind's)
Gathering.AllOpened = allOpened

-- Nodes as sources of items (#467) ---------------------------------------------
-- An item's plants and veins are one more of its sources ("Silverleaf · Herb",
-- with all their spots, ours and another source's): an herb gives the item
-- with its own name; any node, the items the pack saw looted from it (an
-- item's source "object" that is one of the pack's nodes). Nodes of the same
-- name (on every map, from every source) are one source. Built from the
-- results shown now: nothing while Gathering is off.

Gathering.SOURCE_KINDS = { herb = "ITEMS_KIND_HERB", ore = "ITEMS_KIND_ORE" }

local index -- { entries, byName = { [name] = { entry, ... } }, byObject = { [objectID] = name }, sources }

-- The nodes of the results shown now, by name (normalized), made again when
-- they change; nil while Gathering is off
local function nodeIndex()
	local record = ns.Registry.Get("gathering")
	local entries = record and record.enabled and record.entries
	if type(entries) ~= "table" then
		return nil
	end
	if index and index.entries == entries then
		return index
	end
	index = { entries = entries, byName = {}, byObject = {}, sources = {} }
	for _, entry in ipairs(entries) do
		if Gathering.SOURCE_KINDS[entry.category] and entry.name then
			local key = ns.Normalize(entry.name)
			index.byName[key] = index.byName[key] or {}
			table.insert(index.byName[key], entry)
			local objectID = type(entry.id) == "string" and tonumber(entry.id:match("^pack:%a+:%d+:(%d+)$"))
			if objectID then
				index.byObject[objectID] = key
			end
		end
	end
	return index
end

-- The source of the nodes of a name: every spot of them as a point
local function nodeSource(nodes, key)
	local cached = nodes.sources[key]
	if cached ~= nil then
		return cached or nil
	end
	local list, areas, origin = nodes.byName[key], {}, nil
	for _, entry in ipairs(list) do
		for _, spot in ipairs(entry.spots or {}) do
			local spotMap = ns.AreaMap(spot)
			for i = 1, ns.AreaSize(spot) do
				areas[#areas + 1] = ns.Area(spotMap, { ns.AreaPoint(spot, i) })
			end
		end
		origin = ns.JoinOrigins(origin, entry.origin)
	end
	local first = list[1]
	local source = #areas > 0 and {
		id = "node:" .. key,
		name = first.name,
		subtitle = L[Gathering.SOURCE_KINDS[first.category]],
		icon = first.icon,
		kind = "node",
		category = first.category,
		areas = areas,
		mapID = ns.AreaMap(areas[1]),
		x = (ns.AreaPoint(areas[1], 1)),
		y = select(2, ns.AreaPoint(areas[1], 1)),
		origin = origin,
	} or false
	nodes.sources[key] = source
	return source or nil
end

-- An item's node sources (#467): { source, ... }, and the item's own sources
-- they stand for ({ [source] = true }: its "object" sources that are nodes),
-- or nil. sources: the item's other sources.
function Gathering.NodeSources(entry, sources)
	local nodes = nodeIndex()
	if not (nodes and entry.name) then
		return nil
	end
	local keys, seen, replaced = {}, {}, {}
	local function want(key)
		if key and nodes.byName[key] and not seen[key] then
			seen[key] = true
			keys[#keys + 1] = key
		end
	end
	for _, source in ipairs(sources or {}) do
		local objectID = source.kind == "object" and tonumber(tostring(source.id):match("object:(%d+)$"))
		local key = objectID and nodes.byObject[objectID]
		if key then
			want(key)
			replaced[source] = true
		end
	end
	local own = ns.Normalize(entry.name)
	for _, node in ipairs(nodes.byName[own] or {}) do
		if node.category == "herb" then -- an herb gives the item of its name; a vein doesn't
			want(own)
			break
		end
	end
	local list = {}
	for _, key in ipairs(keys) do
		list[#list + 1] = nodeSource(nodes, key)
	end
	return #list > 0 and list or nil, replaced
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
ns.Registry.Trust("gathering") -- our own: only the quick checks in the game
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
