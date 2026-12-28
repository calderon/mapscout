-- MapScout adapter: where to buy an item, from QuestieDB (#263), and where it
-- drops (#384).
-- QuestieDB's items carry the NPCs that sell them (vendors). Read at runtime
-- (nothing copied) they tell @item where to buy an item before our own vendor
-- data (#261) covers the world; our data stays needed for players without
-- QuestieDB and for what QuestieDB doesn't give (price, limited stock, tokens).
-- Needs QuestieDB.lua (loaded first): without QuestieDB it does nothing.
--
-- Not a provider of its own: its vendors go into MapScout's Items
-- (Providers/Items.lua, Items.SetExtra), so @item's option turns both sources
-- on and off. Each vendor is a source of the item, placed where the NPC
-- stands, named in the player's language, without a price; an item QuestieDB
-- says is sold but never looted is a result too, found by its name in the
-- player's language and in English. Only NPCs friendly to the player's faction.
-- A stopgap until our pack covers the world: Items leaves out a vendor whose
-- stock the pack knows, so each vendor recorded moves to our data by itself.
-- Built in small steps once Items is turned on (at login, or later); dropped
-- when it is turned off.
-- Drops (#384): the creatures that drop an item (DB.Item.npcDrops), with
-- their areas (QCreatures.Get: shared with Creatures, not copied), the
-- objects (objectDrops: their spawns) and the containers (itemDrops). One
-- source table per creature, object or container, shared by every item.
-- Thousands of items drop from something: at login only their names and the
-- maps they are found on are kept (the maps' list shared by every item with
-- the same ones); their sources are worked out when a search finds the item
-- (Vendors.SourcesOf, through Items.SetExtra), not before.
-- Random loot (#734): a chest or a container that drops more than
-- RANDOM_LOOT different items holds random loot (a world chest, a lockbox):
-- of no use as a place to get one item, so it is no source. Counted while
-- the items are looked at (Vendors.ItemFor), used when sources are worked out.

local _, ns = ...
local L = ns.L

local Adapter = ns.QuestieAdapter
if not (Adapter and Adapter.db and Adapter.db.Item and Adapter.db.Item.GetAllIds and Adapter.db.Item.vendors) then
	return -- no QuestieDB, or one we can't read
end
local DB = Adapter.db

local Vendors = {}
ns.QuestieVendors = Vendors

Vendors.STEP = 500 -- most items checked per frame
Vendors.RANDOM_LOOT = 15 -- a chest or container dropping more different items holds random loot (#734)
Vendors.lootCounts = { object = {}, item = {} } -- how many different items each one drops (the last build's)

-- A source of ours, marked as QuestieDB's for its tooltip (#412)
local function fromQuestie(source)
	source.origin = "questiedb"
	return source
end

-- An NPC as a vendor: its source (Items.VendorSource, one table for every
-- item it sells), or false when it is hostile to the player (who:
-- Adapter.Player()) or has no place on a known map
function Vendors.Npc(npcID, who)
	local friendly = DB.Npc.friendlyToFaction(npcID)
	if friendly and who.faction and not friendly:find(who.faction, 1, true) then
		return false
	end
	local mapID, x, y = Adapter.FirstSpawn(DB.Npc.spawns(npcID))
	local name = DB.Npc.name(npcID)
	if not (mapID and name and name ~= "") then
		return false
	end
	-- what it sells, as its title says ("Tailoring Supplies"), when it has one
	local title = DB.Npc.subName and DB.Npc.subName(npcID)
	return fromQuestie(MapScoutAPI:ItemVendorSource(npcID, name, mapID, x, y,
		type(title) == "string" and title ~= "" and title or nil))
end

-- An item's names: { [locale] = name, enUS = its English name }
local function namesOf(itemID, locale)
	local name = DB.Item.name(itemID)
	if not name or name == "" then
		return nil
	end
	local names = { [locale] = name }
	local english = DB.Item.GetRaw and DB.Item.GetRaw(itemID, "name")
	if type(english) == "string" and english ~= "" then
		names.enUS = english
	end
	return names
end

-- A creature that drops items: its source (Items.DropSource, its areas
-- shared with Creatures), or false when it can't be fought or has no place
function Vendors.DropNpc(npcID, who)
	local creatures = ns.QuestieCreatures
	local creature = creatures and creatures.Get(npcID, who)
	if not (creature and creature.shaped and #creature.shaped > 0) then
		return false
	end
	return fromQuestie(MapScoutAPI:ItemDropSource("npc", npcID, ns.LocalName(creature.names, who.locale), creature.shaped,
		creature.levels))
end

-- An object that drops items (a chest, a plant): its source, or false
function Vendors.DropObject(objectID)
	local name = DB.Object and DB.Object.name(objectID)
	local places = {}
	for _, spawns in ipairs(name and Adapter.AllSpawns(DB.Object.spawns(objectID)) or {}) do
		for i = 1, #spawns.points - 1, 2 do -- each spawn a dot, not one outline through all of them
			places[#places + 1] = ns.Area(spawns.mapID, { spawns.points[i], spawns.points[i + 1] }) -- a string (#418)
		end
	end
	if #places == 0 then
		return false
	end
	return fromQuestie(MapScoutAPI:ItemDropSource("object", objectID, name, places))
end

-- A container opened from the bags: its source, or false
function Vendors.DropItem(containerID)
	local name = DB.Item.name(containerID)
	if not name or name == "" then
		return false
	end
	return fromQuestie(MapScoutAPI:ItemDropSource("item", containerID, name))
end

-- Each ID of a list through make, once per ID (cache: { [id] = value or false })
local function eachOf(list, cache, make, fn)
	for _, id in ipairs(type(list) == "table" and list or {}) do
		local value = cache[id]
		if value == nil then
			value = make(id) or false
			cache[id] = value
		end
		if value then
			fn(value)
		end
	end
end

-- The maps an object (a chest, a plant) is found on, or false
local function objectZones(objectID)
	local name = DB.Object and DB.Object.name(objectID)
	local maps = name and name ~= "" and Adapter.SpawnMaps(DB.Object.spawns(objectID))
	return maps and #maps > 0 and maps or false
end

-- Whether a container from the bags is known by name
local function containerKnown(containerID)
	local name = DB.Item.name(containerID)
	return name ~= nil and name ~= ""
end

-- What QuestieDB knows of one item, kept for the whole session: { names,
-- zones = { mapID, ... } } (the maps of its sources: the search tells with
-- them whether it is in the open map without working the sources out), or
-- nil when nothing of it is for the player. cache: what was already looked
-- at ({ npcs, creatures, objects, containers, lists }; lists: one table per
-- different list of maps, shared).
function Vendors.ItemFor(itemID, who, cache)
	local maps, any = {}, false
	local function add(list)
		any = true
		for _, mapID in ipairs(list) do
			maps[mapID] = true
		end
	end
	local creatures = ns.QuestieCreatures
	local droppers = DB.Item.npcDrops and DB.Item.npcDrops(itemID)
	if type(droppers) == "table" then -- what each creature drops, the other way round (#560)
		local drops = Vendors.drops
		for _, npcID in ipairs(droppers) do
			if type(npcID) == "number" then
				drops[npcID] = drops[npcID] and (drops[npcID] .. "," .. itemID) or tostring(itemID)
			end
		end
	end
	if creatures and DB.Item.npcDrops then
		eachOf(droppers, cache.creatures, function(id)
			return creatures.Zones(id, who)
		end, add)
	end
	local counts = cache.counts
	local function count(kind, list)
		if counts and type(list) == "table" then
			for _, id in ipairs(list) do
				counts[kind][id] = (counts[kind][id] or 0) + 1
			end
		end
		return list
	end
	if DB.Item.objectDrops then
		eachOf(count("object", DB.Item.objectDrops(itemID)), cache.objects, objectZones, add)
	end
	if DB.Item.itemDrops then
		eachOf(count("item", DB.Item.itemDrops(itemID)), cache.containers, containerKnown, function()
			any = true
		end)
	end
	local sellers = DB.Item.vendors(itemID)
	if type(sellers) == "table" then -- what each NPC sells, the other way round (#594)
		local sells = Vendors.sells
		for _, npcID in ipairs(sellers) do
			if type(npcID) == "number" then
				sells[npcID] = sells[npcID] and (sells[npcID] .. "," .. itemID) or tostring(itemID)
			end
		end
	end
	eachOf(sellers, cache.npcs, function(id)
		return Vendors.Npc(id, who)
	end, function(vendor)
		add({ vendor.mapID })
	end)
	if not any then
		return nil
	end
	local names = namesOf(itemID, who.locale)
	if not names then
		return nil
	end
	local list = {}
	for mapID in pairs(maps) do
		list[#list + 1] = mapID
	end
	table.sort(list)
	local key = table.concat(list, ",")
	local zones = cache.lists[key]
	if not zones then
		zones = list
		cache.lists[key] = zones
	end
	return { names = names, zones = zones }
end

-- What each creature drops, by QuestieDB (DB.Item.npcDrops the other way
-- round, noted while the items are walked): { [npcID] = "itemID,itemID" },
-- a string each rather than a table (thousands of creatures). Answered to
-- MapScout's "creatureDrops" (a creature's card, #560).
Vendors.drops = {}
-- And what each NPC sells (DB.Item.vendors the other way round, #594): {
-- [npcID] = "itemID,itemID" }, answered to "npcSells" (an NPC's card)
Vendors.sells = {}

local function idList(text)
	if not text then
		return nil
	end
	local list = {}
	for id in text:gmatch("%d+") do
		list[#list + 1] = tonumber(id)
	end
	return list
end

function Vendors.NpcSells(npcID)
	return idList(Vendors.sells[npcID])
end

MapScoutAPI:SetLookup("questiedb", "npcSells", Vendors.NpcSells)

function Vendors.CreatureDrops(npcID)
	local text = Vendors.drops[npcID]
	if not text then
		return nil
	end
	local list = {}
	for id in text:gmatch("%d+") do
		list[#list + 1] = tonumber(id)
	end
	return list
end

MapScoutAPI:SetLookup("questiedb", "creatureDrops", Vendors.CreatureDrops)

-- The sources of the session: one table per creature, object, container and
-- vendor, shared by every item (made when a search first needs them)
local sources = { npc = {}, object = {}, item = {}, vendor = {} }
local player -- Adapter.Player() of the last build

-- Where one item drops and who sells it (Items.DropSource and
-- Items.VendorSource tables), worked out when a search finds it
function Vendors.SourcesOf(itemID)
	local who = player
	local list = {}
	if not who then
		return list
	end
	local function keep(source)
		list[#list + 1] = source
	end
	-- a chest or a container of random loot is no source (#734)
	local function notRandom(kind, make)
		return function(id)
			if (Vendors.lootCounts[kind][id] or 0) > Vendors.RANDOM_LOOT then
				return false
			end
			return make(id)
		end
	end
	if DB.Item.npcDrops then
		eachOf(DB.Item.npcDrops(itemID), sources.npc, function(id)
			return Vendors.DropNpc(id, who)
		end, keep)
	end
	if DB.Item.objectDrops then
		eachOf(DB.Item.objectDrops(itemID), sources.object, notRandom("object", Vendors.DropObject), keep)
	end
	if DB.Item.itemDrops then
		eachOf(DB.Item.itemDrops(itemID), sources.item, notRandom("item", Vendors.DropItem), keep)
	end
	eachOf(DB.Item.vendors(itemID), sources.vendor, function(id)
		return Vendors.Npc(id, who)
	end, keep)
	return list
end

local building
Vendors.stats = {}

-- What the adapter holds (/ms debug perf memory, #489)
function Vendors.Held()
	return { sources = sources, building = building, player = player }
end

local function isOn()
	return ns.IsOn("items") == true
end

local step
step = function(build)
	if build ~= building then
		return
	end
	local budget = ns.FrameBudget() -- shared with the other builds
	if budget <= 0 then
		C_Timer.After(0, function()
			step(build)
		end)
		return
	end
	local stop = math.min(build.index + Vendors.STEP - 1, #build.ids)
	local started = debugprofilestop()
	local i = build.index
	while i <= stop do
		local itemID = build.ids[i]
		local item = Vendors.ItemFor(itemID, build.who, build.cache)
		if item then
			build.items[itemID] = item
			build.count = build.count + 1
		end
		i = i + 1
		if debugprofilestop() - started > budget then
			break
		end
	end
	ns.SpendFrameBudget(debugprofilestop() - started)
	build.index = i
	if build.index <= #build.ids then
		C_Timer.After(0, function()
			step(build)
		end)
		return
	end
	building = nil
	local vendors = 0
	for _, npc in pairs(build.cache.npcs) do
		if npc then
			vendors = vendors + 1
		end
	end
	Vendors.stats = { items = #build.ids, sold = build.count, vendors = vendors, ms = debugprofilestop() - build.start }
	Vendors.lootCounts = build.cache.counts
	if isOn() then
		MapScoutAPI:SetExtra("items", "questiedb", build.items, Vendors.SourcesOf)
	end
end

function Vendors.Build()
	Vendors.drops, Vendors.sells = {}, {}
	local who = Adapter.Player()
	who.locale = GetLocale()
	player = who
	sources = { npc = {}, object = {}, item = {}, vendor = {} }
	local build = {
		ids = DB.Item.GetAllIds() or {}, index = 1, items = {}, count = 0, who = who,
		cache = { npcs = {}, creatures = {}, objects = {}, containers = {}, lists = {},
			counts = { object = {}, item = {} } },
		start = debugprofilestop(),
	}
	building = build
	C_Timer.After(0, function()
		step(build)
	end)
end

ns.ListenProviders(function(what, id)
	if what ~= "toggled" or id ~= "items" then
		return
	end
	if isOn() then
		Vendors.Build()
	else
		building, player = nil, nil
		sources = { npc = {}, object = {}, item = {}, vendor = {} }
		MapScoutAPI:SetExtra("items", "questiedb", nil)
		if ns.QuestieCreatures and not ns.IsOn("creatures") then
			ns.QuestieCreatures.Forget()
		end
	end
end)

ns.RegisterDebug("questievendors", function()
	local s = Vendors.stats
	ns.Print(L.DEBUG_QUESTIE_VENDORS_RESULT:format(s.items or 0, s.sold or 0, s.vendors or 0, s.ms or 0))
end, L.DEBUG_QUESTIE_VENDORS)
