-- MapScout adapter: where to buy an item, from QuestieDB (#263).
-- QuestieDB's items carry the NPCs that sell them (vendors). Read at runtime
-- (nothing copied) they tell @item where to buy an item before our own vendor
-- data (#261) covers the world; our data stays needed for players without
-- QuestieDB and for what QuestieDB doesn't give (price, limited stock, tokens).
-- Needs Adapters/QuestieDB.lua (loaded first): without QuestieDB it does nothing.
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
	return ns.Items.VendorSource(npcID, name, mapID, x, y)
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

-- What QuestieDB knows of one item: { names, sources }, or nil when no vendor
-- of it is for the player. npcs: the NPCs already looked at (Vendors.Npc).
function Vendors.ItemFor(itemID, who, npcs)
	local list = DB.Item.vendors(itemID)
	if type(list) ~= "table" or #list == 0 then
		return nil
	end
	local sources = {}
	for _, npcID in ipairs(list) do
		local npc = npcs[npcID]
		if npc == nil then
			npc = Vendors.Npc(npcID, who)
			npcs[npcID] = npc
		end
		if npc then
			sources[#sources + 1] = npc
		end
	end
	if #sources == 0 then
		return nil
	end
	local names = namesOf(itemID, who.locale)
	return names and { names = names, sources = sources } or nil
end

local building
Vendors.stats = {}

local function isOn()
	local record = ns.Registry.Get("items")
	return record ~= nil and record.enabled == true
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
		local item = Vendors.ItemFor(itemID, build.who, build.npcs)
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
	for _, npc in pairs(build.npcs) do
		if npc then
			vendors = vendors + 1
		end
	end
	Vendors.stats = { items = #build.ids, sold = build.count, vendors = vendors, ms = debugprofilestop() - build.start }
	if ns.Items and isOn() then
		ns.Items.SetExtra("questiedb", build.items)
	end
end

function Vendors.Build()
	local who = Adapter.Player()
	who.locale = GetLocale()
	local build = {
		ids = DB.Item.GetAllIds() or {}, index = 1, items = {}, npcs = {}, count = 0, who = who,
		start = debugprofilestop(),
	}
	building = build
	C_Timer.After(0, function()
		step(build)
	end)
end

ns.Registry.Listen(function(what, id)
	if what ~= "toggled" or id ~= "items" then
		return
	end
	if isOn() then
		Vendors.Build()
	else
		building = nil
		if ns.Items then
			ns.Items.SetExtra("questiedb", nil)
		end
	end
end)

ns.RegisterDebug("questievendors", function()
	local s = Vendors.stats
	ns.Print(L.DEBUG_QUESTIE_VENDORS_RESULT:format(s.items or 0, s.sold or 0, s.vendors or 0, s.ms or 0))
end, L.DEBUG_QUESTIE_VENDORS)
