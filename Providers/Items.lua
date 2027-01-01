-- MapScout: items, where to get them (built-in provider, through MapScoutAPI).
--   @item (@objeto)
-- One result per item ("Linen Cloth"), searchable by its name in every
-- language the pack has and by the zones it drops in. Under it, its sources
-- (the result's sources field): each creature, object (a chest, a plant...)
-- or container from the bags it was looted from, with its zones ("Kobold
-- Miner · Elwynn Forest"; a container takes the places where it drops
-- itself); the list puts the nearest first. Choosing the item
-- shows every place it drops on the map; choosing a source, only that
-- source's (the creature's area, the object's point).
-- Vendors are sources too (#262): the NPC's point, its zone and the price
-- ("Aldren Córdono · Stormwind · 10s 12c"), "limited" when it has only some
-- in stock, and the tokens it asks for instead of a price. An item only sold
-- is found the same way. Vendors of the other faction are left out.
-- Other sources (a connector, Items.SetExtra, #263) add vendors
-- without a price; a vendor whose stock the pack knows comes only from the
-- pack, and an item only they know is a result too.
-- A connector knows where thousands of items drop (#384): of those, the result
-- keeps only the item's names and the maps of its sources (entry.zones); the
-- sources are worked out when a search finds it (entry.loadSources, read
-- through ns.SourcesOf), never kept in the item. The list shows an item once
-- per zone with every source it has there (UI/Results.lua).
-- Items a quest of the player's log asks for come first, with the quest's
-- name: the pack knows the quests some items were looted for, and an item
-- objective names its item (Recorder.QuestsAsking, as the recorder links
-- them).
-- From the static data pack (Core/Packs.lua, category "items"), made from
-- where items were looted in the game (#239, #242). The pack is only loaded,
-- and the quest log only listened to, while this provider is on.

local _, ns = ...
local L = ns.L

local Items = {}
ns.Items = Items

Items.ICON = "Interface\\Icons\\INV_Misc_Bag_10"
Items.SOURCE_ICONS = {
	npc = "Interface\\Icons\\Ability_Hunter_Pet_Wolf",
	object = "Interface\\Icons\\INV_Box_01",
	item = "Interface\\Icons\\INV_Misc_Bag_08",
	vendor = "Interface\\Icons\\INV_Misc_Coin_01",
	instance = "Interface\\Icons\\INV_Misc_Key_03", -- inside a dungeon (#733): Dungeons.ICONS.dungeon
	skin = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01", -- skinned (#719): the game's skinning icon
}
Items.INSIDE_NAMES = 2 -- creatures named in an "inside a dungeon" source's subtitle (#733)
-- What is fished comes from the bobber (object 35591: the game tells no
-- water nor pool, #462): that source is "Fishing", where players fished
Items.FISHING_BOBBER = 35591
Items.FISHING_ICON = "Interface\\Icons\\Trade_Fishing"
Items.COINS = { -- copper in each coin, and its icon
	{ 10000, "Interface\\MoneyFrame\\UI-GoldIcon" },
	{ 100, "Interface\\MoneyFrame\\UI-SilverIcon" },
	{ 1, "Interface\\MoneyFrame\\UI-CopperIcon" },
}
Items.WEIGHT = 0.5
Items.MAX_ZONES = 3 -- zones named in an item's subtitle, then "... and N more"
Items.QUEST_WEIGHT = 0.8 -- a quest of the log asks for it
Items.LOG_DELAY = 1 -- seconds: the quest log changes in bursts
Items.MIN_LOOTS = 30 -- corpses looted: below, a drop rate is a rough figure, shown softer (#625)

-- The middle of an outline's points (it is convex: the middle is inside)
-- The middle of a place's points (a string or a table, #418)
local function middle(place)
	local sx, sy, n = 0, 0, ns.AreaSize(place)
	for i = 1, n do
		local x, y = ns.AreaPoint(place, i)
		sx, sy = sx + x, sy + y
	end
	return sx / n, sy / n
end

-- A pack row { uiMapID, x1, y1, ... } (0-10000) as an area of a result (a
-- string: #418)
local function area(row)
	local points = {}
	for i = 2, #row do
		points[i - 1] = row[i] / 10000
	end
	return ns.Area(row[1], points)
end

local zonesOf = ns.ZonesOf -- the names of the zones of some areas, once each

-- What the client knows of an item by its ID (name, icon), when it does
local function clientItem(field, itemID)
	local item = C_Item
	local fn = item and item[field]
	if not fn then
		return nil
	end
	local ok, value = pcall(fn, itemID)
	return ok and value or nil
end

-- An item's zones for its subtitle: the first MAX_ZONES, then "... and N
-- more" (an item sold everywhere would fill the screen); nil for none
function Items.ZonesText(zones)
	return ns.ZonesText(zones, Items.MAX_ZONES)
end

-- A price in copper as the game writes it: "1[gold] 5[copper]" with the
-- coins' icons (nothing for 0)
function Items.Money(copper)
	local parts = {}
	copper = math.floor(tonumber(copper) or 0)
	for _, coin in ipairs(Items.COINS) do
		local n = math.floor(copper / coin[1])
		copper = copper - n * coin[1]
		if n > 0 then
			parts[#parts + 1] = ("%d|T%s:0:0:2:0|t"):format(n, coin[2])
		end
	end
	return table.concat(parts, " ")
end

-- What a vendor asks for an item: its price ("5 for 1[gold]" when one purchase
-- gives several), the tokens instead of it, and whether it has only some.
-- The pack's price is the base one: the player's own, with their standing
-- with that vendor (a pack row: { "vendor", npcID, ... }, #618)
function Items.VendorText(row)
	local parts = {}
	if row.extended then
		parts[1] = L.ITEMS_TOKENS
	elseif (row.price or 0) > 0 then
		local npcID = row[1] == "vendor" and row[2] or nil
		local paid = ns.Standing and ns.Standing.Price(row.price, npcID) or row.price
		local price = Items.Money(paid)
		parts[1] = (row.quantity or 1) > 1 and L.ITEMS_PER:format(row.quantity, price) or price
	end
	if row.limited then
		parts[#parts + 1] = L.ITEMS_LIMITED
	end
	return #parts > 0 and table.concat(parts, " · ") or nil
end

-- "Only during Hallow's End" for a vendor row sold only during a holiday
-- (#595: the pack's holidays, named as the game's calendar wrote them), or nil
function Items.HolidayText(data, holiday, locale)
	if not holiday then
		return nil
	end
	local name = ns.LocalName(data and data.holidays and data.holidays[holiday], locale)
	return name and L.ITEMS_ONLY_DURING:format(name) or L.ITEMS_ONLY_HOLIDAY
end

-- The name of a source: its creature's or object's name in the pack, a
-- container's item name, or what it is
function Items.SourceName(data, kind, id, locale)
	if kind == "npc" or kind == "vendor" or kind == "skin" then
		return ns.LocalName(data.npcs and data.npcs[id], locale)
			or (kind == "vendor" and L.ITEMS_SOURCE_VENDOR or L.ITEMS_SOURCE_NPC)
	elseif kind == "object" and id == Items.FISHING_BOBBER then
		return L.ITEMS_SOURCE_FISHING
	elseif kind == "object" then
		return ns.LocalName(data.objects and data.objects[id], locale) or L.ITEMS_SOURCE_OBJECT
	elseif kind == "instance" then -- the dungeon or raid it drops inside (#733)
		return ns.LocalName(data.instances and data.instances[id], locale) or L.ITEMS_SOURCE_INSTANCE
	end
	local item = data.items and data.items[id]
	return ns.LocalName(item and item.names, locale) or clientItem("GetItemNameByID", id) or L.ITEMS_SOURCE_ITEM
end

-- Where a source of the pack drops an item: its areas and points as areas of
-- a result. A container from the bags has no place of its own: it takes the
-- places where that container drops (and so on, when it comes from another
-- container; seen: the items already followed, so a loop stops).
function Items.Places(data, row, seen)
	local areas = {}
	if row[1] == "item" then
		local container = data.items and data.items[row[2]]
		if container and not seen[row[2]] then
			seen[row[2]] = true
			for _, inner in ipairs(container.sources or {}) do
				for _, each in ipairs(Items.Places(data, inner, seen)) do
					areas[#areas + 1] = each
				end
			end
		end
		return areas
	end
	for _, each in ipairs(row.areas or {}) do
		areas[#areas + 1] = area(each)
	end
	for _, each in ipairs(row.points or {}) do
		areas[#areas + 1] = area(each)
	end
	return areas
end

-- One source of an item: { name, subtitle, icon, mapID, x, y, areas } (no
-- place for a container from the bags whose own drops the pack doesn't know).
-- A creature skinned for it (the pack's "skin", #719) is a creature's source
-- ("npc", skinned = true): coloured by its level and opening its card as one.
function Items.Source(data, itemID, row, locale)
	local kind, id = row[1], row[2]
	local areas = Items.Places(data, row, { [itemID] = true })
	local source = {
		id = ("%d:%s:%d"):format(itemID, kind, id),
		name = Items.SourceName(data, kind, id, locale),
		icon = Items.SOURCE_ICONS[kind],
		kind = kind == "skin" and "npc" or kind, -- "npc", "object", "item" or "vendor"
		skinned = kind == "skin" or nil,
		origin = "mapscout", -- our pack's (#412)
	}
	if #areas > 0 then
		source.mapID = ns.AreaMap(areas[1])
		source.x, source.y = middle(areas[1])
		local point = kind == "vendor" and row.points and row.points[1]
		if point then -- a vendor stands on a point: its own, not the compact place's (#418)
			source.mapID, source.x, source.y = point[1], point[2] / 10000, point[3] / 10000
		end
		-- a vendor stands on its point: the map shows it with the pin, as an NPC
		-- of a service; the others are found around their areas
		source.areas = kind ~= "vendor" and areas or nil
	end
	-- what it is, not where: the list shows it under its zone (#384); a
	-- creature's level when known (#406)
	if kind == "vendor" then
		-- its title ("Tailoring Supplies") and price, either, or "Vendor"
		local title, price = Items.NpcTitle(id), Items.VendorText(row)
		source.subtitle = title and price and (title .. " · " .. price) or title or price or L.ITEMS_KIND_VENDOR
		-- for the item card, apart (#768): its title, and its price to show in coins
		source.title = title
		source.npcID = id -- its card says what else it sells
		source.price, source.quantity, source.extended = row.price, row.quantity, row.extended or nil
		-- only sold during a holiday (#595): said first, it is what matters
		local season = Items.HolidayText(data, row.holiday, locale)
		if season then
			source.subtitle = season .. " · " .. source.subtitle
			source.holiday = row.holiday
		end
	elseif kind == "instance" then
		-- inside a dungeon (#733): "Inside the dungeon", with the creatures
		-- seen dropping it there whose names we know (from outside it)
		source.subtitle = Items.InsideText(data, row, locale)
		source.rate = Items.Rate(row)
	else
		local creatures = ns.Creatures
		local creature = kind == "npc" or kind == "skin"
		local levels = creature and creatures and Items.CreatureLevels(id)
		source.subtitle = levels and creatures.LevelText(levels) or Items.KindText(kind)
		if kind == "skin" and levels then -- skinned, then its level
			source.subtitle = ("%s · %s"):format(L.ITEMS_KIND_SKIN, source.subtitle)
		end
		source.levels = levels or nil -- its areas' colour on the map (#407)
		source.rate = creature and Items.Rate(row, kind == "skin") or nil -- on its card (#625)
	end
	if kind == "object" and id == Items.FISHING_BOBBER then -- fished (#462): no "object" about it
		source.icon, source.subtitle = Items.FISHING_ICON, L.ITEMS_KIND_FISHING
	end
	return source
end

-- How often a creature of the pack drops an item (#625), from its source's
-- loot counts: { text = "44 %", value = 0.44, note = "Dropped in 15 of 34 corpses
-- looted" (and "few yet", "only while on the quest" lines), few = true below
-- MIN_LOOTS (a rough figure, shown softer) }; nil without a count (never 0 %)
-- skinned: counted on corpses skinned (#719), "Given by 12 of 20 corpses skinned"
function Items.Rate(row, skinned)
	local loots, times = type(row) == "table" and row.loots, type(row) == "table" and row.times
	if type(loots) ~= "number" or loots <= 0 or type(times) ~= "number" or times < 0 then
		return nil
	end
	local percent = math.floor(times * 100 / loots + 0.5)
	local notes = { (skinned and L.ITEMS_RATE_SKIN_NOTE or L.ITEMS_RATE_NOTE):format(times, loots) }
	local few = loots < Items.MIN_LOOTS
	if few then
		notes[#notes + 1] = L.ITEMS_RATE_FEW
	end
	if row.onQuest then
		notes[#notes + 1] = L.ITEMS_RATE_ON_QUEST
	end
	return {
		text = (percent < 1 and times > 0) and L.ITEMS_RATE_UNDER_ONE or L.ITEMS_RATE:format(percent),
		note = table.concat(notes, "\n"),
		few = few or nil,
		value = times / loots, -- to put those that drop it most first
	}
end

-- Where to farm an item (#721, from "Drops most at", #680): its subzone rows
-- ({ areaID, loots, times, lowest, highest, areas = { pack rows }, skinned },
-- the best first, as the pack has them) with MIN_LOOTS corpses or more and a
-- name (names: { [areaID] = { [locale] = name } }), the first SUBZONES of
-- them, those fitting the player's level first (their strongest creature
-- neither gray nor far above: as quests' colours), each { name, subtitle
-- ("Level 9–11", "Skinned · Level 9–11"), rate (Items.Rate), levels, fits,
-- skinned, areas (as a result's), mapID, x, y, levelColors }: a place the map
-- draws and goes to. Empty when none has enough.
Items.SUBZONES = 3
Items.FAR_ABOVE = { impossible = true, verydifficult = true }

function Items.Spots(rows, names, locale, playerLevel, trivialGap)
	local fitting, rest = {}, {}
	for _, row in ipairs(type(rows) == "table" and rows or {}) do
		local areaID, loots, times = row[1], row[2], row[3]
		local name = names and ns.LocalName(names[areaID], locale)
		if name and type(loots) == "number" and loots >= Items.MIN_LOOTS and type(times) == "number" and times > 0 then
			local levels = type(row[4]) == "number" and { row[4], type(row[5]) == "number" and row[5] or row[4] } or nil
			local spot = { name = name, levels = levels, skinned = row.skinned or nil,
				rate = Items.Rate({ loots = loots, times = times }, row.skinned), areas = {} }
			local level = levels and ns.Creatures and ns.Creatures.LevelText(levels)
			spot.subtitle = row.skinned and (level and ("%s · %s"):format(L.ITEMS_KIND_SKIN, level) or L.ITEMS_KIND_SKIN)
				or level
			for _, each in ipairs(row.areas or {}) do
				spot.areas[#spot.areas + 1] = area(each)
			end
			if #spot.areas > 0 then
				spot.mapID = ns.AreaMap(spot.areas[1])
				spot.x, spot.y = middle(spot.areas[1])
				spot.levelColors = levels ~= nil or nil -- coloured by its creatures' level (#407)
			end
			if levels and playerLevel then
				local strongest = ns.QuestDifficulty(levels[2], nil, playerLevel, trivialGap or 0)
				spot.fits = not Items.FAR_ABOVE[strongest] and strongest ~= "trivial"
			end
			if spot.fits then
				fitting[#fitting + 1] = spot
			else
				rest[#rest + 1] = spot
			end
		end
	end
	local spots = {}
	for _, list in ipairs({ fitting, rest }) do
		for _, spot in ipairs(list) do
			if #spots < Items.SUBZONES then
				spots[#spots + 1] = spot
			end
		end
	end
	return spots
end

-- An "inside a dungeon" source's subtitle (#733): "Inside the dungeon ·
-- Blackfathom Oracle, Aku'mai Fisher and 2 more", the creatures seen dropping
-- it there that the pack names (INSIDE_NAMES at most), or only what it is
function Items.InsideText(data, row, locale)
	local names, unnamed = {}, 0
	for _, npc in ipairs(row.npcs or {}) do
		local name = ns.LocalName(data.npcs and data.npcs[npc], locale)
		if name and #names < Items.INSIDE_NAMES then
			names[#names + 1] = name
		elseif name then
			unnamed = unnamed + 1
		end
	end
	local text = L.ITEMS_KIND_INSTANCE
	if #names > 0 then
		local who = table.concat(names, ", ")
		if unnamed > 0 then
			who = L.ITEMS_INSIDE_MORE:format(who, unnamed)
		end
		text = text .. " · " .. who
	end
	return text
end

-- What drops inside a dungeon of the pack (#733): { [itemID] = its row }
function Items.Inside(data, instanceID)
	local found = {}
	for itemID, item in pairs(data and data.items or {}) do
		for _, row in ipairs(item.sources or {}) do
			if row[1] == "instance" and row[2] == instanceID then
				found[itemID] = row
				break
			end
		end
	end
	return found
end

-- An NPC's title ("Tailoring Supplies"), from another source (a connector:
-- API/Lookups.lua), or nil
function Items.NpcTitle(npcID)
	local title = ns.Lookups and ns.Lookups.Ask("npcTitle", npcID)
	return title ~= "" and title or nil
end

-- A creature's levels { lowest, highest }: our pack's when its creatures are
-- loaded (@creature on), else another source's, else nil
function Items.CreatureLevels(npcID)
	local packs = ns.Packs
	if packs.IsBuilt("creatures") then
		local pack = packs.Get("creatures")
		local creature = pack and pack.creatures and pack.creatures[npcID]
		if creature and creature.levels then
			return creature.levels
		end
	end
	local levels = ns.Lookups and ns.Lookups.Ask("npcLevels", npcID)
	local low, high = levels and levels[1], levels and levels[2]
	if type(low) == "number" and low > 0 then
		return { low, type(high) == "number" and high >= low and high or low }
	end
	return nil
end

-- What a source is, for its subtitle ("Creature", "Object", "Opened from the
-- bags", "Vendor")
function Items.KindText(kind)
	if kind == "npc" then
		return L.ITEMS_KIND_NPC
	elseif kind == "object" then
		return L.ITEMS_KIND_OBJECT
	elseif kind == "item" then
		return L.ITEMS_FROM_BAGS
	elseif kind == "instance" then
		return L.ITEMS_KIND_INSTANCE
	elseif kind == "skin" then
		return L.ITEMS_KIND_SKIN
	end
	return L.ITEMS_KIND_VENDOR
end

-- Whether a source of the pack is for the player: a vendor of the other
-- faction is not (faction: the player's, "Alliance" or "Horde")
function Items.ForPlayer(row, faction)
	return not (row[1] == "vendor" and row.faction and faction and row.faction ~= faction)
end

-- A vendor from another source (Items.SetExtra): its point, its name and its
-- zone, without a price (only our pack knows prices). It is the same for
-- every item it sells, so one table is shared by all of them (spot: its point
-- as an area of the item, shared too). npcID: so that a vendor whose stock the
-- pack knows is left out (Items.PackVendors).
-- title: the NPC's ("Tailoring Supplies"), its subtitle; else "Vendor".
function Items.VendorSource(npcID, name, mapID, x, y, title)
	return {
		id = "vendor:" .. npcID,
		name = name,
		subtitle = title or L.ITEMS_KIND_VENDOR,
		icon = Items.SOURCE_ICONS.vendor,
		kind = "vendor",
		mapID = mapID,
		x = x,
		y = y,
		npcID = npcID,
		spot = { mapID = mapID, points = { x, y }, icon = Items.SOURCE_ICONS.vendor },
	}
end

-- Where another source says an item drops (#384): a creature ("npc", areas:
-- its areas as result entries carry them), an object ("object", areas: its
-- spawns) or a container from the bags ("item", no areas). The same for every
-- item it drops, so one table is shared by all of them, as vendors.
-- packKey: "npc:<id>"... so that a source the pack has for that item wins.
-- levels: a creature's { min, max }, its subtitle then ("Level 5–7").
function Items.DropSource(kind, id, name, areas, levels)
	local creatures = ns.Creatures
	local source = {
		id = kind .. ":" .. id,
		name = name,
		icon = Items.SOURCE_ICONS[kind],
		kind = kind,
		packKey = kind .. ":" .. id,
		subtitle = levels and creatures and creatures.LevelText(levels) or Items.KindText(kind),
		levels = levels, -- its areas' colour on the map (#407)
	}
	if areas and #areas > 0 then
		source.areas = areas
		source.mapID = ns.AreaMap(areas[1])
		source.x, source.y = middle(areas[1])
	end
	return source
end

-- The vendors whose stock the pack knows: { [npcID] = true }. For those NPCs,
-- the pack wins over any other source (all factions: it is what they sell).
function Items.PackVendors(data)
	local known = {}
	for _, item in pairs(data and data.items or {}) do
		for _, row in ipairs(item.sources or {}) do
			if row[1] == "vendor" then
				known[row[2]] = true
			end
		end
	end
	return known
end

-- The names of some maps' zones, once each, in their order
local zoneNames -- below

-- An item's subtitle when shown (ns.Subtitle, #419): the zones of its sources
-- (none for a part of it by zone, which has no zones of its own: #384)
function Items.Describe(entry)
	if entry.zones and #entry.zones > 0 then
		return Items.ZonesText(zoneNames(entry.zones)), nil
	end
	-- no place on any map: why, when its sources tell (#579): only from
	-- containers opened from the bags, none of them placed where it drops
	local sources = type(entry.sources) == "table" and entry.sources or nil
	if not (sources and #sources > 0) then
		return nil, nil
	end
	for _, source in ipairs(sources) do
		if source.kind ~= "item" or source.mapID then
			return nil, nil
		end
	end
	return L.ITEMS_ONLY_FROM_BAGS, nil
end

function zoneNames(mapIDs)
	local names, seen = {}, {}
	for _, mapID in ipairs(mapIDs) do
		local place = ns.MapPlace(mapID)
		local name = place and place.zoneName
		if name and not seen[name] then
			seen[name] = true
			names[#names + 1] = name
		end
	end
	return names
end

-- Whether another source's source is left out of an item: a vendor whose
-- stock the pack knows (known: Items.PackVendors), a creature or object the
-- pack has for that item (packed: { ["npc:<id>"] = true })
local function leftOut(source, known, packed)
	return (known and source.npcID and known[source.npcID]) or (packed and source.packKey and packed[source.packKey])
end

-- The pack's sources of an item as { ["kind:id"] = true }
local function packedOf(item)
	local packed = {}
	for _, row in ipairs(item and item.sources or {}) do
		packed[row[1] .. ":" .. row[2]] = true
	end
	return packed
end

-- The game's names of items, in the player's language, as it sends them
-- this session (Items.Learn)
Items.gameNames = {}

-- An item's name in the player's language from the game, when its names
-- lack that language (none, or the same as the English one), or nil
function Items.GameName(itemID, names, locale)
	if locale == "enUS" or locale == "enGB" or not names then
		return nil
	end
	local own = names[locale]
	if own and own ~= names.enUS then
		return nil
	end
	local name = Items.gameNames[itemID] or clientItem("GetItemNameByID", itemID)
	return type(name) == "string" and name ~= "" and name or nil
end

-- The game sent an item's name in the player's language (a creature's card
-- asked for it): its result takes it, kept for the next builds (#560).
-- true when the result was renamed.
function Items.Learn(itemID, name)
	if type(name) ~= "string" or name == "" or GetLocale() == "enUS" or GetLocale() == "enGB" then
		return false
	end
	Items.gameNames[itemID] = name
	return ns.Index ~= nil and ns.Index.Rename("items:" .. itemID, name)
end

-- How many of an item you and your characters have (#676) ---------------------------
-- A bag addon knows every character's bags and bank (the game, only the
-- current character's): its connector answers MapScout's question
-- "itemCount" (API/Lookups.lua). The tooltip sums it up in two lines (some
-- players have many characters): "You have 3 (bags 2, bank 1)" and "Your
-- other characters: 5"; the card lists each character. Nothing when nobody
-- has it.

local COUNT_PLACES = { { "bags", "ITEMS_COUNT_BAGS" }, { "bank", "ITEMS_COUNT_BANK" },
	{ "equipped", "ITEMS_COUNT_EQUIPPED" }, { "mail", "ITEMS_COUNT_MAIL" } }

local function counted(n)
	return type(n) == "number" and n > 0 and n or 0
end

-- An answer's characters who have any: { { name, current, total, where = "bags 2, bank 1" } },
-- the current character first, then the others from the most to the fewest
function Items.Owners(owners)
	local list = {}
	for _, owner in ipairs(type(owners) == "table" and owners or {}) do
		if type(owner) == "table" and type(owner.name) == "string" then
			local total, parts = 0, {}
			for _, place in ipairs(COUNT_PLACES) do
				local n = counted(owner[place[1]])
				if n > 0 then
					total = total + n
					parts[#parts + 1] = L[place[2]]:format(n)
				end
			end
			if total > 0 then
				list[#list + 1] = { name = owner.name, current = owner.current and true or false, total = total,
					where = table.concat(parts, ", ") }
			end
		end
	end
	table.sort(list, function(a, b)
		if a.current ~= b.current then
			return a.current
		elseif a.total ~= b.total then
			return a.total > b.total
		end
		return a.name < b.name
	end)
	return list
end

-- The tooltip's lines for an answer, or an empty list when no character has any
function Items.CountText(owners)
	local list, lines, others = Items.Owners(owners), {}, 0
	for _, owner in ipairs(list) do
		if owner.current and #lines == 0 then
			lines[1] = L.ITEMS_COUNT_YOU:format(owner.total, owner.where)
		elseif not owner.current then
			others = others + owner.total
		end
	end
	if others > 0 then
		lines[1] = lines[1] or L.ITEMS_COUNT_NONE
		lines[2] = L.ITEMS_COUNT_OTHERS:format(others)
	end
	return lines
end

-- The card's lines: every character, "Iggy Fuegoeterno: 6 (bags 6)"
function Items.CountLines(owners)
	local lines = {}
	for _, owner in ipairs(Items.Owners(owners)) do
		local name = owner.current and L.ITEMS_COUNT_ME:format(owner.name) or owner.name
		lines[#lines + 1] = L.ITEMS_COUNT_LINE:format(name, owner.total, owner.where)
	end
	return lines
end

-- Who has it, asked to whoever knows (nil: nobody answers)
function Items.Count(itemID)
	return type(itemID) == "number" and ns.Lookups and ns.Lookups.Ask("itemCount", itemID) or nil
end

-- An item's live tooltip lines (entry.moreTooltip); its card has a section instead
function Items.AddCount(tooltip, entry)
	if tooltip.card then
		return
	end
	for _, text in ipairs(Items.CountText(Items.Count(entry.id))) do
		tooltip:AddLine(text, 0.6, 0.8, 1, true)
	end
end

-- An item's last auction price (#675) ---------------------------------------------
-- The game gives no auction prices while the auction house is closed; an
-- auction addon keeps the last ones it saw, and its connector answers
-- MapScout's question "auctionPrice" (API/Lookups.lua). One line, on the
-- tooltip and the card: "Auction: 1[gold] 20[silver] · seen 2 days ago".
-- Nothing when no price is known.

-- The line for an answer ({ price = copper, days = N }), or nil
function Items.AuctionText(answer)
	local price = type(answer) == "table" and tonumber(answer.price)
	if not price or price < 1 then
		return nil
	end
	return L.ITEMS_AUCTION:format(Items.Money(price), Items.AuctionSeen(answer.days))
end

-- When the price was seen: "today", "yesterday", "2 days ago" (the item card's
-- auction row says it apart, #768)
function Items.AuctionSeen(days)
	days = tonumber(days)
	if not days or days < 0 then
		return L.ITEMS_AUCTION_OLD
	elseif days < 1 then
		return L.ITEMS_AUCTION_TODAY
	elseif days < 2 then
		return L.ITEMS_AUCTION_DAY
	end
	return L.ITEMS_AUCTION_DAYS:format(days)
end

-- Its price, asked to whoever knows (nil: nobody answers)
function Items.Auction(itemID)
	return type(itemID) == "number" and ns.Lookups and ns.Lookups.Ask("auctionPrice", itemID) or nil
end

-- An item's live lines (entry.moreTooltip): its auction price, on the tooltip
-- and the card's notes, and how many you have, on the tooltip only (the
-- card has a section for it)
function Items.AddMore(tooltip, entry)
	local price = Items.AuctionText(Items.Auction(entry.id))
	if price then
		tooltip:AddLine(price, 1, 1, 1, true)
	end
	Items.AddCount(tooltip, entry)
end

-- What items hold alike, kept once for all (ns.ShareFields, #574)
Items.SHARED = { "describe", "weight", "origin", "loadSources", "load", "moreTooltip" }

-- One result for an item. item: the pack's (or nil); more: what another
-- source knows of it (Items.SetExtra: { names, sources } with its vendors, or
-- { names, zones } with the maps of sources it works out later, more.load:
-- the function that does), its vendors added to the pack's unless the pack
-- knows that vendor's stock (known: Items.PackVendors). quest: the name of a
-- quest of the log that asks for it, if any; faction: the player's (vendors
-- of the other one are left out; an item none of whose sources is left has no
-- result).
-- entry.zones: the maps of all its sources, each once (the search tells with
-- them whether it is in the open map). Sources known now are in
-- entry.sources; with more.load, entry.loadSources joins them to the others
-- when they are needed (ns.SourcesOf). moreOrigin: which sources more comes
-- from (#412: entry.origin, with ours when the pack has any of its sources).
function Items.Entry(data, itemID, item, locale, quest, faction, more, known, moreOrigin)
	local names = item and item.names or more and more.names
	local name = ns.LocalName(names, locale)
	if not name then
		return nil
	end
	local sources, words, maps, seen = {}, {}, {}, {}
	-- a source without the player's language (QuestieDB's English): the game's
	-- name, when it has it; the English one is still a word below (#560)
	name = Items.GameName(itemID, names, locale) or name
	local looted = {} -- the areas of what it drops from in the pack: their zones are search words
	local function onMap(mapID)
		if mapID and not seen[mapID] then
			seen[mapID] = true
			maps[#maps + 1] = mapID
		end
	end
	local function add(source)
		sources[#sources + 1] = source
		for _, place in ipairs(ns.SourcePlaces(source)) do
			onMap(ns.AreaMap(place))
		end
		if source.areas and not source.packKey then
			for _, each in ipairs(source.areas) do
				looted[#looted + 1] = each
			end
		end
	end
	for _, row in ipairs(item and item.sources or {}) do
		if Items.ForPlayer(row, faction) then
			add(Items.Source(data, itemID, row, locale))
		end
	end
	local packSources = #sources
	-- what the pack has as a source of this item wins: another source's same
	-- creature or object is left out
	local packed = packedOf(item)
	for _, source in ipairs(more and more.sources or {}) do
		if not leftOut(source, known, packed) then
			add(source)
		end
	end
	local later = more and more.load ~= nil
	local origin = packSources > 0 and "mapscout" or nil
	if later or #sources > packSources then
		origin = origin and ns.JoinOrigins(origin, moreOrigin) or moreOrigin
	end
	for _, mapID in ipairs(later and more.zones or {}) do
		onMap(mapID)
	end
	if #sources == 0 and not later then
		return nil
	end
	for _, other in pairs(names) do
		if other ~= name then
			words[#words + 1] = other:lower() -- found in every language the pack has
		end
	end
	table.sort(words)
	-- "lino elwynn": the zones it drops in in the pack, not its vendors' (an
	-- item sold in every city would turn up for any city's name, over the
	-- city itself) nor those of other sources (thousands of items: tens of MB)
	for _, zone in ipairs(zonesOf(looted)) do
		words[#words + 1] = zone:lower()
	end
	-- its subtitle (the zones of its sources) is worked out when shown
	-- (describe, #419); what a quest of the log wants comes from the index (#416)
	local entry = {
		id = itemID,
		name = name,
		subtitle = quest and L.ITEMS_FOR_QUEST:format(quest) or nil,
		describe = not quest and Items.Describe or nil,
		keywords = words,
		icon = clientItem("GetItemIconByID", itemID) or Items.ICON,
		weight = quest and Items.QUEST_WEIGHT or nil,
		forQuest = quest, -- its subtitle says so, also in each zone (UI/Results.lua)
		zones = (later and #sources == 0 and more.zones) or maps, -- the other source's own list: shared by many items
		origin = origin,
		moreTooltip = Items.AddMore, -- its auction price (#675) and how many you have (#676)
		subzones = item and item.subzones or nil, -- where it drops most (#680): the pack's own table, not a copy
	}
	if later then
		entry.loadSources = Items.LoadSources
		entry.ownSources = #sources > 0 and sources or nil
		entry.load = more.load -- one function for every item: no table of its own kept
	else
		entry.sources = sources
	end
	-- its first place (the click and the map look at all of them: ns.PlacesOf)
	for _, source in ipairs(sources) do
		if source.mapID then
			entry.mapID, entry.x, entry.y = source.mapID, source.x, source.y
			break
		end
	end
	if not entry.mapID and maps[1] then
		entry.mapID, entry.x, entry.y = maps[1], 0.5, 0.5
	end
	return ns.ShareFields(entry, Items.SHARED) -- #574: thousands of items
end

-- What the last build was made from: { data, known } (the pack's items and
-- Items.PackVendors of them), for the sources worked out later
local made = {}

-- Where to farm an item of the pack (#721), for its card: Items.Spots of
-- its subzones, for the player's level now
function Items.SpotsOf(entry)
	local data = made.data
	if not (entry and entry.subzones) then
		return {}
	end
	return Items.Spots(entry.subzones, data and data.subzoneNames, GetLocale(), UnitLevel and UnitLevel("player"),
		ns.QuestTrivialGap and ns.QuestTrivialGap())
end

-- Kinds of source another source adds only to an item the pack has no
-- source of (#734: our data first): a chest, a container from the bags
Items.FALLBACK_KINDS = { object = true, item = true }

-- An item's sources when a search needs them (entry.loadSources, through
-- ns.SourcesOf): those known when it was built, then those its other source
-- works out now (entry.load), without what the pack already has; and, when
-- the pack has sources of it, without another source's chests and containers
function Items.LoadSources(entry)
	local list = {}
	for _, source in ipairs(entry.ownSources or {}) do
		list[#list + 1] = source
	end
	local data = made.data
	local item = data and data.items and data.items[entry.id]
	local packed = packedOf(item)
	local ours = item ~= nil and item.sources ~= nil and #item.sources > 0
	for _, source in ipairs(entry.load(entry.id) or {}) do
		if not leftOut(source, made.known, packed) and not (ours and Items.FALLBACK_KINDS[source.kind]) then
			list[#list + 1] = source
		end
	end
	return list
end

-- The first quest of list that is in the log: its name, or nil
local function inLog(list, log)
	for _, questID in ipairs(list or {}) do
		if log[questID] then
			return log[questID]
		end
	end
	return nil
end

-- The quest of the log that asks for an item by its ID or one of its names
local function asking(itemID, names, log, asked)
	local quest
	for _, name in pairs(asked and names or {}) do
		if not quest and (asked.names[name] or asked.ids[itemID]) then
			quest = inLog(ns.Recorder.QuestsAsking(asked, itemID, name), log)
		end
	end
	return quest
end

-- The items a quest of the log asks for: { [itemID] = quest name }. log: the
-- log's quests { [questID] = name }; asked: Recorder.QuestItemsWanted() (item
-- objectives by name, items progress windows asked for by ID), or nil;
-- extra: the items of other sources (Items.SetExtra), or nil.
function Items.Wanted(data, log, asked, extra)
	local wanted = {}
	for itemID, item in pairs(data and data.items or {}) do
		wanted[itemID] = inLog(item.quests, log) or asking(itemID, item.names, log, asked)
		ns.StepPause()
	end
	for _, items in pairs(extra or {}) do
		for itemID, more in pairs(items) do
			wanted[itemID] = wanted[itemID] or asking(itemID, more.names, log, asked)
			ns.StepPause()
		end
	end
	return wanted
end

-- The quests of the player's log: { [questID] = name }
local function logQuests()
	local log, list = C_QuestLog, {}
	for index = 1, (log and log.GetNumQuestLogEntries and log.GetNumQuestLogEntries()) or 0 do
		local info = log.GetInfo(index)
		if info and not info.isHeader and info.questID and info.questID > 0 then
			list[info.questID] = info.title or tostring(info.questID)
		end
	end
	return list
end

-- What other sources know of each item, joined: { [itemID] = { names,
-- sources, zones, load } } (the first source's names; every source's
-- vendors; the maps and the way to work out the rest of the one that works
-- them out later: loads[source], Items.SetExtra), and which sources know
-- each one: { [itemID] = origin } (#412)
local function joined(extra, loads)
	local list, origins = {}, {}
	local ids = {}
	for source in pairs(extra or {}) do
		ids[#ids + 1] = source
	end
	table.sort(ids) -- the same order on every build
	for _, source in ipairs(ids) do
		local load = loads and loads[source]
		for itemID, more in pairs(extra[source]) do
			local seen = list[itemID]
			origins[itemID] = seen and ns.JoinOrigins(origins[itemID], source) or source
			if load then
				more = { names = more.names, sources = more.sources, zones = more.zones, load = load }
			end
			if not seen then
				list[itemID] = more
			else
				local sources = {}
				for _, each in ipairs(seen.sources or {}) do
					sources[#sources + 1] = each
				end
				for _, each in ipairs(more.sources or {}) do
					sources[#sources + 1] = each
				end
				list[itemID] = { names = seen.names, sources = sources, zones = seen.zones or more.zones,
					load = seen.load or more.load }
			end
			ns.StepPause()
		end
	end
	return list, origins
end

-- The work of building every result: { ids, make(itemID) -> entry or nil }.
-- ids: the pack's items, then the items only other sources know (extra: {
-- [source] = { [itemID] = { names, sources } or { names, zones } } }, or nil;
-- loads: { [source] = function(itemID) -> its sources } for those that work
-- them out later, Items.SetExtra)
function Items.Job(data, locale, wanted, faction, extra, loads)
	local more, origins = joined(extra, loads)
	local known = next(more) and Items.PackVendors(data) or nil
	made = { data = data, known = known }
	local items = data and data.items or {}
	local ids = {}
	for itemID in pairs(items) do
		ids[#ids + 1] = itemID
	end
	for itemID in pairs(more) do
		if not items[itemID] then
			ids[#ids + 1] = itemID
		end
	end
	table.sort(ids)
	return ids, function(itemID)
		return Items.Entry(data, itemID, items[itemID], locale, wanted and wanted[itemID], faction, more[itemID], known,
			origins[itemID])
	end
end

-- Every result at once (few items, and the tests)
function Items.Entries(data, locale, wanted, faction, extra, loads)
	local ids, make = Items.Job(data, locale, wanted, faction, extra, loads)
	local entries = {}
	for _, itemID in ipairs(ids) do
		entries[#entries + 1] = make(itemID)
	end
	return entries
end

local provider
local data, wantedKey -- the pack's items while on, and which ones a quest wants
local job -- the results being built in steps (ns.RunInSteps), or nil
local looking -- what the quest log wants, being worked out in steps (lookWanted)
local wantedNow = {} -- itemID -> the quest's name that asks for it (#416)
local waiting -- a look at the quest log is due
local extra = {} -- source -> its items (Items.SetExtra)
local loads = {} -- source -> how it works out an item's sources later, if it does

-- What Items holds besides its entries (/ms debug perf memory, #489)
function Items.Held()
	return { pack = data, extra = extra, made = made, job = job }
end

local function keyOf(wanted)
	local list = {}
	for itemID, quest in pairs(wanted) do
		list[#list + 1] = itemID .. "=" .. quest
	end
	table.sort(list)
	return table.concat(list, ",")
end

-- What the quest log wants (#416): which items go first and say "For:
-- <quest>". Nothing is built again: the index scores them with QUEST_WEIGHT
-- (Index.SetWanted) and the list asks Items.QuestFor. In steps: thousands.
local function lookWanted()
	if not (provider and provider:IsEnabled() and data) then
		return
	end
	ns.StopSteps(looking)
	looking = ns.RunInSteps(function()
		local wanted = Items.Wanted(data, logQuests(), ns.Recorder.QuestItemsWanted(), extra)
		local key = keyOf(wanted)
		if key ~= wantedKey and provider:IsEnabled() then
			wantedKey, wantedNow = key, wanted
			ns.Index.WantedChanged("items")
		end
	end)
end

-- The quest of the log that asks for an item (its name), or nil
function Items.QuestFor(entry)
	return wantedNow[entry.id]
end

ns.Index.SetWanted("items", function(entry)
	return wantedNow[entry.id]
end, Items.QUEST_WEIGHT)

-- (Re)builds the results: only when the items themselves change (the pack,
-- another source's), never for the quest log (lookWanted). In steps
-- (ns.RunInSteps, #488). A newer push replaces one still running.
local function push()
	if not (provider and provider:IsEnabled() and data) then
		return
	end
	ns.StopSteps(job)
	job = ns.RunInSteps(function()
		local ids, make = Items.Job(data, GetLocale(), nil, (UnitFactionGroup("player")), extra, loads)
		local entries = {}
		for _, itemID in ipairs(ids) do
			entries[#entries + 1] = make(itemID)
			ns.StepPause()
		end
		if provider:IsEnabled() then
			provider:SetEntries(entries, { frozen = true })
		end
	end)
	lookWanted() -- new items a quest may want
end

-- What another source knows of items (nil drops it): { [itemID] = { names =
-- { [locale] = name }, sources = { Items.VendorSource(...), ... } } }. Its
-- vendors join the pack's sources, except those whose stock the pack knows;
-- its items the pack lacks are results too.
-- With load (#384): { [itemID] = { names, zones = { mapID, ... } } }, the
-- maps of its sources, and load(itemID) works the sources out when a search
-- needs them (Items.VendorSource and Items.DropSource tables).
function Items.SetExtra(source, items, load)
	extra[source] = items
	loads[source] = items and load or nil
	push()
end

-- /ms debug items: how many, and the pack's state
ns.RegisterDebug("items", function()
	local found, reason = ns.Packs.Get("items")
	local count = 0
	for _ in pairs(found and found.items or {}) do
		count = count + 1
	end
	ns.Print(L.DEBUG_ITEMS_RESULT:format(count, tostring(reason or "ok")))
end, L.DEBUG_ITEMS)

local aliases = ns.Words("ITEMS")
ns.Registry.Trust("items") -- our own: only the quick checks in the game
provider = MapScoutAPI:RegisterProvider("items", {
	name = L.ITEMS_NAME,
	description = L.ITEMS_DESCRIPTION,
	icon = Items.ICON,
	filter = table.remove(aliases, 1), -- the main @ word (English, singular)
	filterAliases = aliases,
	OnEnable = function()
		local started = debugprofilestop()
		data = ns.Packs.Get("items")
		ns.SpendFrameBudget(debugprofilestop() - started) -- ~11 ms: the build starts in the next frame
		wantedKey = nil
		push()
		ns.RegisterEvent("QUEST_LOG_UPDATE", "Items", function()
			if not waiting then
				waiting = true
				C_Timer.After(Items.LOG_DELAY, function()
					waiting = nil
					lookWanted()
				end)
			end
		end)
	end,
	OnDisable = function()
		ns.UnregisterEvent("QUEST_LOG_UPDATE", "Items")
		ns.StopSteps(job)
		ns.StopSteps(looking)
		data, wantedKey, job, looking, wantedNow, made = nil, nil, nil, nil, {}, {}
		ns.Packs.Release("items")
	end,
})
