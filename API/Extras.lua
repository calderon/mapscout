-- MapScout: another addon adds entries to a built-in provider (#423).
-- QuestieDB's and GatherMate2's connectors add their services, creatures,
-- items, nodes... to MapScout's own providers, each under its own source
-- name, so one can be cleared (nil) without touching the others. The
-- provider still decides: what our data pack has wins, as for MapScout's own
-- sources. Each function calls the provider's own (no second copy): see
-- API.md, "Adding to MapScout's providers".

local _, ns = ...
local API = ns.API

local Extras = {}
ns.Extras = Extras

-- provider id -> its module in ns (looked up when called: providers load
-- after the API) and the data pack category its Covers reads
Extras.PROVIDERS = {
	services = { module = "Services", pack = "services", names = true },
	trainers = { module = "Trainers", pack = "trainers", names = true },
	spirithealers = { module = "SpiritHealers", pack = "spirithealers", entry = true },
	meetingstones = { module = "MeetingStones", pack = "meetingstones", entry = true },
	gathering = { module = "Gathering", pack = "gathering", entry = true },
	creatures = { module = "Creatures" },
	items = { module = "Items" },
	books = { module = "Books" },
	dungeons = { module = "Dungeons" },
	knownquests = { module = "KnownQuests" }, -- #556
	knownquestzones = { module = "KnownQuestZones" }, -- each quest's zone, for DungeonQuests (#749)
}

local function moduleOf(providerID, field)
	local known = Extras.PROVIDERS[providerID]
	local module = known and ns[known.module]
	if not (module and type(module[field]) == "function") then
		return nil
	end
	return module, known
end

local function validSource(source)
	return type(source) == "string" and source ~= "" and source ~= "mapscout"
end

-- What another source has for a built-in provider (nil: clear it). Its shape
-- is the provider's (API.md). load (items only): how it works out an item's
-- sources later. Returns true, or false for an unknown provider or source.
function Extras.SetExtra(providerID, source, data, load)
	local module = moduleOf(providerID, "SetExtra")
	if not (module and validSource(source)) or (data ~= nil and type(data) ~= "table") then
		return false
	end
	module.SetExtra(source, data, load)
	return true
end

-- Who gives each service where (services and trainers: our places are named
-- after them, #392); nil clears it
function Extras.SetNames(providerID, source, list)
	local module, known = moduleOf(providerID, "SetNames")
	if not (module and known.names and validSource(source)) or (list ~= nil and type(list) ~= "table") then
		return false
	end
	module.SetNames(source, list)
	return true
end

-- Whether our data pack already has that there (then another source's is
-- left out): the provider's own question, with its pack category
function Extras.Covers(providerID, ...)
	local module, known = moduleOf(providerID, "Covers")
	if not (module and known.pack) then
		return false
	end
	local data = ns.Packs.Get(known.pack)
	return data ~= nil and module.Covers(data, ...) == true
end

-- One entry as the provider makes its own (spirit healers: id, mapID, x, y,
-- keywords; meeting stones: id, mapID, x, y, dungeons, keywords, also), so
-- another source's look the same; nil for a provider that doesn't
function Extras.Entry(providerID, ...)
	local module, known = moduleOf(providerID, "Entry")
	if not (module and known.entry) then
		return nil
	end
	return module.Entry(...)
end

API.Define("SetExtra", Extras.SetExtra)
API.Define("ExtraEntry", Extras.Entry)
API.Define("SetNames", Extras.SetNames)
API.Define("Covers", Extras.Covers)

-- An item's sources (items' SetExtra): one table per vendor or per creature,
-- object or container, shared by every item it sells or drops
API.Define("ItemVendorSource", function(npcID, name, mapID, x, y, title)
	return ns.Items.VendorSource(npcID, name, mapID, x, y, title)
end)
API.Define("ItemDropSource", function(kind, id, name, areas, levels)
	return ns.Items.DropSource(kind, id, name, areas, levels)
end)

-- A trainer by its title: its category in Trainers (the player's class:
-- "class", another one "otherclass") and what it teaches
API.Define("TrainerCategory", function(title, ownClass)
	return ns.Trainers.CategoryOf(title, ownClass)
end)
API.Define("TrainerKind", function(title)
	return ns.Trainers.WhatOf(title)
end)
-- A service's name in the player's language ("bank": "Banker"), or nil
API.Define("ServiceName", function(id)
	local name = type(id) == "string" and rawget(ns.L, "SERVICE_" .. id)
	return type(name) == "string" and name or nil
end)
-- A trainer category's icon and weight ("class": the player's own, first)
API.Define("TrainerStyle", function(category)
	local trainers = ns.Trainers
	if not (trainers and category) then
		return nil
	end
	local weight = (category == "class" and trainers.OWN_WEIGHT) or (category == "otherclass" and trainers.OTHER_WEIGHT)
		or nil
	return trainers.ICONS[category == "otherclass" and "class" or category], weight
end)
