-- MapScout: trainers (built-in provider, through MapScoutAPI): class,
-- profession, riding and weapon trainers.
-- Each result is named after what it teaches ("Mage trainer", in the player's
-- language), with the place in the subtitle: the name the game gave it ("Sala
-- de los Misterios") when it was harvested in the player's language, else its
-- city. The player's own class comes first; other classes' trainers have their
-- own toggle. Trainers are shown inside Services in the options (spec.parent),
-- and @service finds them too.
--   @trainer (all)  @class  @otherclass  @profession  @riding  @weapon
-- From the static data pack (Core/Packs.lua, category "trainers"), harvested
-- in the game, like the city services (Providers/Services.lua). Trainers only
-- the other faction can use are left out. The pack is only loaded when this
-- provider is on, and its table is let go when it is turned off.
-- Other sources (a connector) add their entries
-- to these (Trainers.SetExtra), as with the services. Our places are named
-- after the trainers who teach there, as the services are: first those our
-- pack has (data.npcs, #400), then the player's own records and a
-- connector's (Trainers.SetNames).

local _, ns = ...
local L = ns.L

local Trainers = {}
ns.Trainers = Trainers

-- The toggles, in the order of the options: { id, word key }
Trainers.WHO_NEAR = 0.015 -- map units: an NPC this close to one of our places teaches there
Trainers.CATEGORIES = {
	{ id = "class", words = "TRAINER_CLASS" },
	{ id = "otherclass", words = "TRAINER_OTHERCLASS" },
	{ id = "profession", words = "TRAINER_PROFESSION" },
	{ id = "riding", words = "TRAINER_RIDING" },
	{ id = "weapon", words = "TRAINER_WEAPON" },
}

Trainers.ICONS = {
	class = "Interface\\Icons\\INV_Misc_Book_09",
	profession = "Interface\\Icons\\INV_Misc_Book_11",
	riding = "Interface\\Icons\\Ability_Mount_RidingHorse",
	weapon = "Interface\\Icons\\INV_Sword_04",
}
Trainers.OWN_WEIGHT = 1 -- the player's class trainer comes before the rest
Trainers.OTHER_WEIGHT = 0.3 -- and other classes' after them (the default is 0.5)

-- The pack's place names are in the language they were harvested in: shown
-- only to players of that language (esES and esMX count as one)
local SPANISH = { esES = true, esMX = true }
local function sameLanguage(a, b)
	return a == b or (SPANISH[a] and SPANISH[b]) or false
end

-- Adds the search words of a key (none if it has no words)
local function words(key, into)
	for _, word in ipairs(ns.Words(key)) do
		into[#into + 1] = word
	end
	return into
end

-- The name key of a trainer: TRAINER_MAGE, TRAINER_alchemy, TRAINER_riding...
local function nameKey(kind, what)
	return "TRAINER_" .. (what ~= "" and what or kind)
end

function Trainers.Entries(data)
	local entries = {}
	if not (data and data.maps) then
		return entries
	end
	local locale, names = GetLocale(), data.names or {}
	local faction = UnitFactionGroup("player")
	local _, ownClass = UnitClass("player")
	local function add(id, mapID, kind, what, x, y, place, roams)
		local category, weight = kind, nil
		if kind == "class" then
			if ownClass and what ~= ownClass then
				category, weight = "otherclass", Trainers.OTHER_WEIGHT
			else
				weight = Trainers.OWN_WEIGHT
			end
		end
		local keywords = words("TRAINER", {})
		words("TRAINER_" .. kind:upper(), keywords)
		if what ~= "" then
			words("TRAINER_" .. what:upper(), keywords)
		end
		if place then
			keywords[#keywords + 1] = place:lower()
		end
		local map = ns.MapPlace(mapID)
		entries[#entries + 1] = {
			id = id,
			name = L[nameKey(kind, what)],
			byService = true, -- named after its NPCs when others know them (#392)
			trainerKind = kind,
			trainerWhat = what,
			subtitle = place or (map and map.name) or nil,
			category = category,
			keywords = keywords,
			weight = weight,
			mapID = mapID,
			x = x,
			y = y,
			roams = roams,
			icon = Trainers.ICONS[kind],
		}
	end
	for mapID, rows in pairs(data.maps) do
		for i, row in ipairs(rows) do
			local kind, what, side = row[1], row[2], row[5]
			if Trainers.ICONS[kind] and (side == "" or not faction or side == faction) then
				local place = row[7] > 0 and sameLanguage(row[6], locale) and names[row[6]] and names[row[6]][row[7]]
				add(("%s:%s:%d:%d"):format(kind, what, mapID, i), mapID, kind, what, row[3] / 10000, row[4] / 10000,
					place or nil, row[8] == true or nil) -- roams: an NPC who walks a route
			end
		end
	end
	-- the trainers our pack has by name (data.npcs, #400) with no place of
	-- ours teaching the same near them: a place of their own, named after them
	local limit = Trainers.WHO_NEAR * Trainers.WHO_NEAR
	for i, npc in ipairs(data.npcs or {}) do
		local side = npc[7] or ""
		if sameLanguage(npc[4], locale) and (side == "" or not faction or side == faction) then
			local kind, what = Trainers.WhatOf(npc[6])
			local mapID, x, y = npc[1], npc[2] / 10000, npc[3] / 10000
			local near = false
			for _, row in ipairs(kind and data.maps[mapID] or {}) do
				local dx, dy = row[3] / 10000 - x, row[4] / 10000 - y
				if row[1] == kind and row[2] == what and dx * dx + dy * dy <= limit then
					near = true
					break
				end
			end
			if kind and not near then
				add(("%s:%s:%d:npc%d"):format(kind, what, mapID, i), mapID, kind, what, x, y)
			end
		end
	end
	table.sort(entries, function(a, b) return a.id < b.id end)
	return entries
end

-- Trainers' categories by the words of their title, in the order they are
-- tried: { category, word keys }. Classes last ("Weapon Master" is no class).
Trainers.TITLE_KINDS = {
	{ "riding", { "TRAINER_RIDING" } },
	{ "weapon", { "TRAINER_WEAPON" } },
	{ "profession", { "TRAINER_ALCHEMY", "TRAINER_BLACKSMITHING", "TRAINER_COOKING", "TRAINER_ENCHANTING",
		"TRAINER_ENGINEERING", "TRAINER_FISHING", "TRAINER_HERBALISM", "TRAINER_FIRSTAID", "TRAINER_SKINNING",
		"TRAINER_LEATHERWORKING", "TRAINER_TAILORING", "TRAINER_MINING" } },
}
Trainers.CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }

local function titleNames(text, key)
	for _, word in ipairs(ns.Words(key)) do
		if text:find(" " .. ns.Normalize(word) .. " ", 1, true) then
			return true
		end
	end
	return false
end

-- The Trainers category of a trainer by its title ("Mage Trainer",
-- "Instructora de herrería"), or nil when it doesn't say. ownClass: the
-- player's class (CLASS token): its trainers are "class", others "otherclass".
function Trainers.CategoryOf(title, ownClass)
	local text = " " .. ns.Normalize(title or "") .. " "
	for _, kind in ipairs(Trainers.TITLE_KINDS) do
		for _, key in ipairs(kind[2]) do
			if titleNames(text, key) then
				return kind[1]
			end
		end
	end
	for _, class in ipairs(Trainers.CLASSES) do
		if titleNames(text, "TRAINER_" .. class) then
			return (ownClass and class ~= ownClass) and "otherclass" or "class"
		end
	end
	return nil
end

-- What a trainer teaches, by its title: its Trainers kind ("class",
-- "profession", "riding", "weapon") and what ("MAGE", "alchemy", ""), as our
-- pack has them; nil when the title doesn't say
function Trainers.WhatOf(title)
	local text = " " .. ns.Normalize(title or "") .. " "
	for _, kind in ipairs(Trainers.TITLE_KINDS) do
		for _, key in ipairs(kind[2]) do
			if titleNames(text, key) then
				return kind[1], kind[1] == "profession" and key:sub(9):lower() or ""
			end
		end
	end
	for _, class in ipairs(Trainers.CLASSES) do
		if titleNames(text, "TRAINER_" .. class) then
			return "class", class
		end
	end
	return nil
end

-- Who trains what where, from our pack (data.npcs): { { kind, what, mapID,
-- x, y, name }, ... }, only those recorded in the player's language and
-- whose title says what they teach (Trainers.WhatOf) (#400). Those with no
-- place of ours near them have their own (Trainers.Entries).
function Trainers.Who(data)
	local list, locale = {}, GetLocale()
	for _, npc in ipairs(data and data.npcs or {}) do
		if sameLanguage(npc[4], locale) then
			local kind, what = Trainers.WhatOf(npc[6])
			if kind then
				list[#list + 1] = { kind = kind, what = what, mapID = npc[1], x = npc[2] / 10000, y = npc[3] / 10000,
					name = npc[5], npcID = npc[8] } -- their card: model and what they teach (#594)
			end
		end
	end
	return list
end

-- Whether the pack has a trainer on this map (for either faction): there, our
-- own data replaces other sources (a connector)
function Trainers.Covers(data, mapID)
	local rows = data and data.maps and data.maps[mapID]
	return rows ~= nil and #rows > 0
end

-- /ms debug trainers: every trainer and where it is
ns.RegisterDebug("trainers", function()
	local record = ns.Registry.Get("trainers")
	local entries = record and record.entries or {}
	local _, reason = ns.Packs.Get("trainers")
	ns.Print(L.DEBUG_TRAINERS_RESULT:format(#entries, tostring(reason or "ok")))
	for _, entry in ipairs(entries) do
		local map = ns.MapPlace(entry.mapID)
		DEFAULT_CHAT_FRAME:AddMessage(("  %s (%s): %s [%s] %.1f, %.1f"):format(entry.name, tostring(entry.subtitle),
			map and map.name or "?", tostring(entry.mapID), entry.x * 100, entry.y * 100))
	end
end, L.DEBUG_TRAINERS)

local categories = {}
for _, category in ipairs(Trainers.CATEGORIES) do
	local list = ns.Words(category.words)
	categories[#categories + 1] = {
		id = category.id,
		name = L["TRAINERS_" .. category.id],
		filter = table.remove(list, 1), -- the main @ word (English, singular)
		filterAliases = list,
	}
end

local provider
local own -- our pack's entries, while on
local ownWho -- our pack's trainers (Trainers.Who), while on
local extra = {} -- source -> its entries (Trainers.SetExtra)
local who = {} -- source -> who trains what where (Trainers.SetNames)

local function push()
	if not (provider and provider:IsEnabled()) then
		return
	end
	-- our places named after their NPCs (#392), then one per NPC and place:
	-- our pack's first (#400), then the player's own records and a connector's
	local lists = { ownWho }
	for _, source in ipairs({ "learned", "questiedb" }) do
		lists[#lists + 1] = who[source]
	end
	local joined = ns.JoinSources(own, extra, 0)
	provider:SetEntries(ns.DropNear(Trainers.Expand(joined, lists, Trainers.WHO_NEAR), Trainers.WHO_NEAR),
		{ frozen = true })
end

-- Entries from another source of ours (nil drops them), shown with the pack's
function Trainers.SetExtra(source, entries)
	extra[source] = entries
	push()
end

-- Who trains what where, from another source ({ { kind, what, mapID, x, y,
-- name }, ... }, or nil to drop it): our places are named after them (#392)
function Trainers.SetNames(source, list)
	who[source] = list
	push()
end

-- One entry per NPC who teaches the same (kind and class or profession) near
-- one of our places. Pure.
function Trainers.Expand(entries, lists, near)
	return ns.ExpandByNPC(entries, lists, near, function(entry, npc)
		return npc.kind == entry.trainerKind and tostring(npc.what):lower() == tostring(entry.trainerWhat):lower()
	end)
end

local aliases = ns.Words("TRAINER")
ns.Registry.Trust("trainers") -- our own: only the quick checks in the game
provider = MapScoutAPI:RegisterProvider("trainers", {
	name = L.TRAINERS_NAME,
	description = L.TRAINERS_DESCRIPTION,
	icon = Trainers.ICONS.class,
	parent = "services", -- trainers are one more kind of service: inside it in the options, found by @service
	filter = table.remove(aliases, 1),
	filterAliases = aliases,
	categories = categories,
	OnEnable = function()
		local data = ns.Packs.Get("trainers")
		own, ownWho = Trainers.Entries(data), Trainers.Who(data)
		push()
	end,
	OnDisable = function()
		own, ownWho = nil, nil
		ns.Packs.Release("trainers")
	end,
})
