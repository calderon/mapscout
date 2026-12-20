-- MapScout: city services (built-in provider, through MapScoutAPI): banks,
-- auction houses, inns, mailboxes, stable masters, repair vendors, barbers,
-- transmogrifiers, guild masters, battlemasters, anvils and forges.
-- Each result is named after its service ("Bank", in the player's language;
-- a battlemaster after its battleground, "Alterac Valley battlemaster"), with
-- the place in the subtitle: the name the game gave it ("Las Arcas") when it
-- was harvested in the player's language, else its city.
--   @service (all)  @bank  @auction  @inn  @mailbox  @stable  @repair  @barber
--   @transmog  @guild  @battlemaster  @anvil  @forge
-- From the static data pack (Core/Packs.lua, category "services"), harvested in
-- the game: the client has neither the NPCs nor the mailboxes. Services only
-- the other faction can use are left out. The pack is only loaded when this
-- provider is on, and its table is let go when it is turned off.
-- Other sources of MapScout's own (a connector, a stopgap)
-- add their entries to these (Services.SetExtra): the player sees one
-- Services, and its toggles work for every source.
-- A service an NPC gives is named after the NPC (#392): "Morg Tuerzarbol",
-- subtitle "Repairs · Darkshire". Our places (from city guards, which don't
-- say who) take the names of the NPCs who give that service there: first
-- those our pack has (data.npcs, recorded in the game, #400), then those
-- other sources know of (Services.SetNames: the player's own records, a
-- connector's), one result each; with none known, it keeps the service's
-- name. Objects (mailbox, anvil, forge) keep it always.
-- NPCs who only sell (data.vendors, #611) are found by their name, with
-- their title ("Smokywood Pastures") and city as the subtitle, in Vendor;
-- another source's entry for the same NPC is left out.

local _, ns = ...
local L = ns.L

local Services = {}
ns.Services = Services

-- The services, in the order of the options: { id, word key, icon }
Services.KINDS = {
	{ id = "bank", words = "BANK", icon = "Interface\\Icons\\INV_Misc_Bag_10_Blue" },
	{ id = "auction", words = "AUCTION", icon = "Interface\\Icons\\INV_Misc_Coin_02" },
	{ id = "inn", words = "INN", icon = "Interface\\Icons\\INV_Drink_04" },
	{ id = "mailbox", words = "MAILBOX", icon = "Interface\\Icons\\INV_Letter_15" },
	{ id = "stable", words = "STABLE", icon = "Interface\\Icons\\Ability_Hunter_BeastTaming" },
	{ id = "repair", words = "REPAIR", icon = "Interface\\Icons\\Trade_BlackSmithing" },
	{ id = "barber", words = "BARBER", icon = "Interface\\Icons\\INV_Misc_Comb_02" },
	{ id = "transmog", words = "TRANSMOG", icon = "Interface\\Icons\\INV_Chest_Cloth_17" },
	{ id = "guild", words = "GUILD", icon = "Interface\\Icons\\INV_Misc_Note_05" },
	{ id = "battle", words = "BATTLEMASTER", icon = "Interface\\Icons\\INV_BannerPVP_02" },
	{ id = "anvil", words = "ANVIL", icon = "Interface\\Icons\\INV_Hammer_01" },
	{ id = "forge", words = "FORGE", icon = "Interface\\Icons\\Spell_Fire_Fire" },
	{ id = "vendor", words = "VENDOR", icon = "Interface\\Icons\\INV_Misc_Bag_08" },
}
-- The battlegrounds a battlemaster sends to (row[7]): their name and search
-- words are BATTLE_<id> and BATTLEGROUND_<ID>
Services.BATTLEGROUNDS = { alterac = true, arathi = true, warsong = true }
Services.OBJECTS = { mailbox = true, anvil = true, forge = true } -- not given by an NPC
Services.WHO_NEAR = 0.015 -- map units: an NPC this close to one of our places gives that service there
local BY_ID = {}
for _, kind in ipairs(Services.KINDS) do
	BY_ID[kind.id] = kind
end

-- The pack's place names are in the language they were harvested in: shown
-- only to players of that language (esES and esMX count as one)
local SPANISH = { esES = true, esMX = true }
local function sameLanguage(a, b)
	return a == b or (SPANISH[a] and SPANISH[b]) or false
end

function Services.Entries(data)
	local entries = {}
	if not (data and data.maps) then
		return entries
	end
	local locale, names = GetLocale(), data.names or {}
	local faction = UnitFactionGroup("player")
	for mapID, rows in pairs(data.maps) do
		for i, row in ipairs(rows) do
			local kind, side = BY_ID[row[1]], row[4]
			if kind and (side == "" or not faction or side == faction) then
				local place = row[6] > 0 and sameLanguage(row[5], locale) and names[row[5]] and names[row[5]][row[6]]
				local keywords = ns.Words(kind.words)
				local battleground = Services.BATTLEGROUNDS[row[7] or ""] and row[7]
				if battleground then
					for _, word in ipairs(ns.Words("BATTLEGROUND_" .. battleground:upper())) do
						keywords[#keywords + 1] = word
					end
				end
				if place then
					keywords[#keywords + 1] = place:lower()
				end
				local map = ns.MapPlace(mapID)
				entries[#entries + 1] = {
					id = ("%s:%d:%d"):format(kind.id, mapID, i),
					name = battleground and L["BATTLE_" .. battleground] or L["SERVICE_" .. kind.id],
					subtitle = place or (map and map.name) or nil,
					byService = not Services.OBJECTS[kind.id] or nil, -- to be named after its NPCs (#392)
					category = kind.id,
					keywords = keywords,
					mapID = mapID,
					x = row[2] / 10000,
					y = row[3] / 10000,
					roams = row[8] == true or nil, -- an NPC who walks a route
					icon = kind.icon,
				}
			end
		end
	end
	table.sort(entries, function(a, b) return a.id < b.id end)
	return entries
end

-- The NPCs who only sell (data.vendors, #611): one entry each, named after
-- them, for players of the language they were recorded in and their faction
function Services.Vendors(data)
	local entries, locale = {}, GetLocale()
	local faction = UnitFactionGroup("player")
	local kind = BY_ID.vendor
	for _, row in ipairs(data and data.vendors or {}) do
		local side = row[4]
		if sameLanguage(row[5], locale) and (side == "" or not faction or side == faction) then
			local title = row[7] ~= "" and row[7] or L.SERVICE_vendor
			local map = ns.MapPlace(row[1])
			local keywords = ns.Words(kind.words)
			if row[7] ~= "" then
				keywords[#keywords + 1] = row[7]:lower()
			end
			entries[#entries + 1] = {
				id = "vendor:" .. row[8],
				name = row[6],
				subtitle = map and map.name and (title .. " · " .. map.name) or title,
				category = kind.id,
				keywords = keywords,
				mapID = row[1],
				x = row[2] / 10000,
				y = row[3] / 10000,
				npcID = row[8], -- their card shows their model and what they sell (#594)
				roams = row[9] == true or nil,
				icon = kind.icon,
			}
		end
	end
	table.sort(entries, function(a, b) return a.id < b.id end)
	return entries
end

-- Other sources' entries without the NPCs our own entries are (npcID): the
-- vendors of our pack win (#611). Each source's list as it is when none goes.
function Services.WithoutOwnNPCs(own_, extras)
	local mine = {}
	for _, entry in ipairs(own_ or {}) do
		if entry.npcID then
			mine[entry.npcID] = true
		end
	end
	if not next(mine) then
		return extras
	end
	local out = {}
	for source, entries in pairs(extras) do
		local kept, dropped = {}, false
		for _, entry in ipairs(entries) do
			if entry.npcID and mine[entry.npcID] then
				dropped = true
			else
				kept[#kept + 1] = entry
			end
		end
		out[source] = dropped and kept or entries
	end
	return out
end

-- Who gives each service, from our pack (data.npcs): { { category, mapID, x,
-- y, name }, ... }, only those recorded in the player's language (#400)
function Services.Who(data)
	local list, locale = {}, GetLocale()
	for _, npc in ipairs(data and data.npcs or {}) do
		if BY_ID[npc[1]] and sameLanguage(npc[5], locale) then
			list[#list + 1] = { category = npc[1], mapID = npc[2], x = npc[3] / 10000, y = npc[4] / 10000, name = npc[6],
				npcID = npc[7] } -- their card shows their model and what they sell (#594)
		end
	end
	return list
end

-- Whether the pack has this service on this map (for either faction): there,
-- our own data replaces other sources (a connector)
function Services.Covers(data, mapID, kindID)
	for _, row in ipairs(data and data.maps and data.maps[mapID] or {}) do
		if row[1] == kindID then
			return true
		end
	end
	return false
end

-- /ms debug services: every service and where it is
ns.RegisterDebug("services", function()
	local record = ns.Registry.Get("services")
	local entries = record and record.entries or {}
	local _, reason = ns.Packs.Get("services")
	ns.Print(L.DEBUG_SERVICES_RESULT:format(#entries, tostring(reason or "ok")))
	for _, entry in ipairs(entries) do
		local map = ns.MapPlace(entry.mapID)
		DEFAULT_CHAT_FRAME:AddMessage(("  %s (%s): %s [%s] %.1f, %.1f"):format(entry.name, tostring(entry.subtitle),
			map and map.name or "?", tostring(entry.mapID), entry.x * 100, entry.y * 100))
	end
end, L.DEBUG_SERVICES)

local categories = {}
for _, kind in ipairs(Services.KINDS) do
	local words = ns.Words(kind.words)
	categories[#categories + 1] = {
		id = kind.id,
		name = L["SERVICE_" .. kind.id],
		filter = table.remove(words, 1), -- the main @ word (English, singular)
		filterAliases = words,
	}
end

local provider
local own -- our pack's entries, while on
local ownWho -- our pack's NPCs (Services.Who), while on
local extra = {} -- source -> its entries (Services.SetExtra)
local who = {} -- source -> { { category, mapID, x, y, name }, ... } (Services.SetNames)

-- One entry per NPC of others (who: Services.SetNames' lists) who gives an
-- entry's service near it (#392); an entry with none, or not named after its
-- service, as it is. Pure.
function Services.Expand(entries, lists, near)
	return ns.ExpandByNPC(entries, lists, near, function(entry, npc)
		return npc.category == entry.category
	end)
end

local function push()
	if not (provider and provider:IsEnabled()) then
		return
	end
	-- named after their NPCs, then one per NPC and place: our pack's first
	-- (#400), then the player's own records (#212), then other sources
	local lists, sources = { ownWho }, {}
	for source in pairs(who) do
		sources[#sources + 1] = source
	end
	table.sort(sources, function(a, b)
		return (ns.SOURCE_ORDER[a] or 9) < (ns.SOURCE_ORDER[b] or 9) or (ns.SOURCE_ORDER[a] == ns.SOURCE_ORDER[b] and a < b)
	end)
	for _, source in ipairs(sources) do
		lists[#lists + 1] = who[source]
	end
	local joined = ns.JoinSources(own, Services.WithoutOwnNPCs(own, extra), 0)
	provider:SetEntries(ns.DropNear(Services.Expand(joined, lists, Services.WHO_NEAR), Services.WHO_NEAR),
		{ frozen = true })
end

-- Who gives services where, from another source (nil drops it): our places
-- are named after them (#392)
function Services.SetNames(source, list)
	who[source] = list
	push()
end

-- Entries from another source of ours (nil drops them), shown with the pack's
function Services.SetExtra(source, entries)
	extra[source] = entries
	push()
end

ns.Registry.Trust("services") -- our own: only the quick checks in the game
provider = MapScoutAPI:RegisterProvider("services", {
	name = L.SERVICES_NAME,
	description = L.SERVICES_DESCRIPTION,
	icon = Services.KINDS[1].icon,
	filter = "service",
	filterAliases = ns.Words("SERVICES"),
	categories = categories,
	OnEnable = function()
		local data = ns.Packs.Get("services")
		own, ownWho = Services.Entries(data), Services.Who(data)
		for _, entry in ipairs(Services.Vendors(data)) do
			own[#own + 1] = entry
		end
		push()
	end,
	OnDisable = function()
		own, ownWho = nil, nil
		ns.Packs.Release("services")
	end,
})
