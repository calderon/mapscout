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
}
Items.COINS = { -- copper in each coin, and its icon
	{ 10000, "Interface\\MoneyFrame\\UI-GoldIcon" },
	{ 100, "Interface\\MoneyFrame\\UI-SilverIcon" },
	{ 1, "Interface\\MoneyFrame\\UI-CopperIcon" },
}
Items.WEIGHT = 0.5
Items.QUEST_WEIGHT = 0.8 -- a quest of the log asks for it
Items.LOG_DELAY = 1 -- seconds: the quest log changes in bursts

-- The middle of an outline's points (it is convex: the middle is inside)
local function middle(points)
	local sx, sy, n = 0, 0, #points / 2
	for i = 1, #points - 1, 2 do
		sx, sy = sx + points[i], sy + points[i + 1]
	end
	return sx / n, sy / n
end

-- A pack row { uiMapID, x1, y1, ... } (0-10000) as an area of a result
local function area(row)
	local points = {}
	for i = 2, #row do
		points[i - 1] = row[i] / 10000
	end
	return { mapID = row[1], points = points }
end

-- The names of the zones of some areas, once each, in their order
local function zonesOf(areas)
	local zones, seen = {}, {}
	for _, each in ipairs(areas) do
		local place = ns.MapPlace(each.mapID)
		local zone = place and place.name
		if zone and not seen[zone] then
			seen[zone] = true
			zones[#zones + 1] = zone
		end
	end
	return zones
end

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
-- gives several), the tokens instead of it, and whether it has only some
function Items.VendorText(row)
	local parts = {}
	if row.extended then
		parts[1] = L.ITEMS_TOKENS
	elseif (row.price or 0) > 0 then
		local price = Items.Money(row.price)
		parts[1] = (row.quantity or 1) > 1 and L.ITEMS_PER:format(row.quantity, price) or price
	end
	if row.limited then
		parts[#parts + 1] = L.ITEMS_LIMITED
	end
	return #parts > 0 and table.concat(parts, " · ") or nil
end

-- The name of a source: its creature's or object's name in the pack, a
-- container's item name, or what it is
function Items.SourceName(data, kind, id, locale)
	if kind == "npc" or kind == "vendor" then
		return ns.LocalName(data.npcs and data.npcs[id], locale)
			or (kind == "vendor" and L.ITEMS_SOURCE_VENDOR or L.ITEMS_SOURCE_NPC)
	elseif kind == "object" then
		return ns.LocalName(data.objects and data.objects[id], locale) or L.ITEMS_SOURCE_OBJECT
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
-- place for a container from the bags whose own drops the pack doesn't know)
function Items.Source(data, itemID, row, locale)
	local kind, id = row[1], row[2]
	local areas = Items.Places(data, row, { [itemID] = true })
	local source = {
		id = ("%d:%s:%d"):format(itemID, kind, id),
		name = Items.SourceName(data, kind, id, locale),
		icon = Items.SOURCE_ICONS[kind],
	}
	local parts = {}
	if kind == "item" then
		parts[1] = L.ITEMS_FROM_BAGS -- "opened from the bags · Elwynn Forest"
	end
	if #areas > 0 then
		local zones = zonesOf(areas)
		if #zones > 0 then
			parts[#parts + 1] = table.concat(zones, ", ")
		end
		source.mapID = areas[1].mapID
		source.x, source.y = middle(areas[1].points)
		-- a vendor stands on its point: the map shows it with the pin, as an NPC
		-- of a service; the others are found around their areas
		source.areas = kind ~= "vendor" and areas or nil
	end
	if kind == "vendor" then
		parts[#parts + 1] = Items.VendorText(row)
	end
	source.subtitle = #parts > 0 and table.concat(parts, " · ") or nil
	return source
end

-- Whether a source of the pack is for the player: a vendor of the other
-- faction is not (faction: the player's, "Alliance" or "Horde")
function Items.ForPlayer(row, faction)
	return not (row[1] == "vendor" and row.faction and faction and row.faction ~= faction)
end

-- One result for an item of the pack. quest: the name of a quest of the log
-- that asks for it, if any; faction: the player's (vendors of the other one
-- are left out; an item none of whose sources is left has no result).
function Items.Entry(data, itemID, item, locale, quest, faction)
	local name = ns.LocalName(item.names, locale)
	if not name then
		return nil
	end
	local sources, areas, words = {}, {}, {}
	for _, row in ipairs(item.sources or {}) do
		if Items.ForPlayer(row, faction) then
			local source = Items.Source(data, itemID, row, locale)
			sources[#sources + 1] = source
			local places = source.areas or (source.mapID and { { mapID = source.mapID, points = { source.x, source.y } } })
			for _, each in ipairs(places or {}) do
				areas[#areas + 1] = each
			end
		end
	end
	if #sources == 0 then
		return nil
	end
	for _, other in pairs(item.names) do
		if other ~= name then
			words[#words + 1] = other:lower() -- found in every language the pack has
		end
	end
	table.sort(words)
	local zones = zonesOf(areas)
	for _, zone in ipairs(zones) do
		words[#words + 1] = zone:lower() -- "lino elwynn"
	end
	local entry = {
		id = itemID,
		name = name,
		subtitle = quest and L.ITEMS_FOR_QUEST:format(quest) or (#zones > 0 and table.concat(zones, ", ")) or nil,
		keywords = words,
		icon = clientItem("GetItemIconByID", itemID) or Items.ICON,
		weight = quest and Items.QUEST_WEIGHT or Items.WEIGHT,
		sources = sources,
	}
	if #sources == 1 and not sources[1].areas and sources[1].mapID then
		-- only one vendor sells it, and it never dropped: that vendor's point,
		-- drawn with the pin, as the vendor's own line
		entry.mapID, entry.x, entry.y = sources[1].mapID, sources[1].x, sources[1].y
	elseif #areas > 0 then
		entry.areas = areas
		entry.mapID = areas[1].mapID
		entry.x, entry.y = middle(areas[1].points)
	end
	return entry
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

-- The items a quest of the log asks for: { [itemID] = quest name }. log: the
-- log's quests { [questID] = name }; asked: Recorder.QuestItemsWanted() (item
-- objectives by name, items progress windows asked for by ID), or nil.
function Items.Wanted(data, log, asked)
	local wanted = {}
	for itemID, item in pairs(data and data.items or {}) do
		local quest = inLog(item.quests, log)
		if not quest and asked then
			for _, name in pairs(item.names or {}) do
				quest = quest or inLog(ns.Recorder.QuestsAsking(asked, itemID, name), log)
			end
		end
		wanted[itemID] = quest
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

function Items.Entries(data, locale, wanted, faction)
	local entries = {}
	for itemID, item in pairs(data and data.items or {}) do
		entries[#entries + 1] = Items.Entry(data, itemID, item, locale, wanted and wanted[itemID], faction)
	end
	table.sort(entries, function(a, b) return a.id < b.id end)
	return entries
end

local provider
local data, wantedKey -- the pack's items while on, and which ones a quest wants
local waiting -- a look at the quest log is due

local function keyOf(wanted)
	local list = {}
	for itemID, quest in pairs(wanted) do
		list[#list + 1] = itemID .. "=" .. quest
	end
	table.sort(list)
	return table.concat(list, ",")
end

-- (Re)builds the results when what the quest log wants changes
local function push(force)
	if not (provider and provider:IsEnabled() and data) then
		return
	end
	local locale = GetLocale()
	local wanted = Items.Wanted(data, logQuests(), ns.Recorder.QuestItemsWanted())
	local key = keyOf(wanted)
	if force or key ~= wantedKey then
		wantedKey = key
		provider:SetEntries(Items.Entries(data, locale, wanted, (UnitFactionGroup("player"))), { frozen = true })
	end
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
provider = MapScoutAPI:RegisterProvider("items", {
	name = L.ITEMS_NAME,
	description = L.ITEMS_DESCRIPTION,
	icon = Items.ICON,
	filter = table.remove(aliases, 1), -- the main @ word (English, singular)
	filterAliases = aliases,
	OnEnable = function()
		data = ns.Packs.Get("items")
		wantedKey = nil
		push(true)
		ns.RegisterEvent("QUEST_LOG_UPDATE", "Items", function()
			if not waiting then
				waiting = true
				C_Timer.After(Items.LOG_DELAY, function()
					waiting = nil
					push()
				end)
			end
		end)
	end,
	OnDisable = function()
		ns.UnregisterEvent("QUEST_LOG_UPDATE", "Items")
		data, wantedKey = nil, nil
		ns.Packs.Release("items")
	end,
})
