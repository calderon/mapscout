-- MapScout adapter: mining veins, herbs, treasure chests and fishing pools from
-- GatherMate2.
-- A stopgap until our own data (harvested in the game, #252) covers the
-- world: the nodes GatherMate2 has (imported from its data addon or gathered
-- by the player), read at runtime through its own functions (nothing copied,
-- and its data addon is never loaded by us), handed to MapScout's Gathering
-- (Providers/Gathering.lua, Gathering.SetExtra).
-- One result per kind of node and map, with all its points.
-- Where our pack has a kind of node on a map, GatherMate2's are left out there.
-- Without GatherMate2 it does nothing. Built in small steps while Gathering is
-- on, only for its categories that are on; built again (a little later) when
-- GatherMate2 adds, removes or imports nodes, or a category is turned on or
-- off. Treasure chests and fishing pools are the ones GatherMate2 noted when
-- the player opened or fished them: its data addon has none for Forever.

local _, ns = ...
local L = ns.L

local Own = ns.Gathering
if not Own then
	return
end

local Adapter = {}
ns.GatherMateAdapter = Adapter

Adapter.STEP = 4 -- most maps read per frame
Adapter.REBUILD_DELAY = 3 -- seconds after GatherMate2 changes, to join many changes in one build
Adapter.TYPES = { { kind = "ore", db = "Mining" }, { kind = "herb", db = "Herb Gathering" },
	{ kind = "treasure", db = "Treasure" }, { kind = "fishing", db = "Fishing" } }
Adapter.MESSAGES = { "GatherMate2NodeAdded", "GatherMate2NodeDeleted", "GatherMate2Cleanup", "GatherMateData2Import",
	"GatherMate2DataImport" }

-- GatherMate2, if it is loaded and readable, or nil
function Adapter.Addon()
	local stub = rawget(_G, "LibStub")
	local ace = stub and stub("AceAddon-3.0", true)
	local gm = ace and ace:GetAddon("GatherMate2", true)
	if gm and type(gm.GetNodesForZone) == "function" and type(gm.GetNameForNode) == "function"
		and type(gm.gmdbs) == "table" then
		return gm
	end
	return nil
end

-- The maps (uiMapIDs) GatherMate2 has nodes of a type on, sorted. It keeps
-- them in its own saved tables (one, plus one per storage addon) behind its
-- database: their keys are the maps.
function Adapter.Maps(gm, dbType)
	local db = gm.gmdbs[dbType]
	local seen, list = {}, {}
	local function add(tbl)
		if type(tbl) ~= "table" then
			return
		end
		for mapID in pairs(tbl) do
			if type(mapID) == "number" and not seen[mapID] then
				seen[mapID] = true
				list[#list + 1] = mapID
			end
		end
	end
	if type(db) == "table" then
		add(rawget(db, "__gm2_base_storage"))
		for _, storage in pairs(rawget(db, "__gm2_storage_map") or {}) do
			add(storage)
		end
		add(db) -- a database registered as a plain table
	end
	table.sort(list)
	return list
end

-- English names of the nodes, by their name in the player's language
-- (GatherMate2's own translations), so English words find them everywhere
local englishNames
function Adapter.EnglishNames()
	if englishNames then
		return englishNames
	end
	englishNames = {}
	local stub = rawget(_G, "LibStub")
	local locale = stub and stub("AceLocale-3.0", true)
	if locale then
		for _, name in ipairs({ "GatherMate2Nodes", "GatherMate2NodesVanilla" }) do
			local ok, list = pcall(locale.GetLocale, locale, name, true)
			if ok and type(list) == "table" then
				for english, translated in pairs(list) do
					if type(english) == "string" and type(translated) == "string" then
						englishNames[translated] = english
					end
				end
			end
		end
	end
	return englishNames
end

-- The entries of one map and type: one per kind of node, with all its points
function Adapter.EntriesFor(gm, kind, dbType, mapID, into)
	into = into or {}
	local byNode, order = {}, {}
	for coord, nodeID in gm:GetNodesForZone(mapID, dbType, true) do
		if type(coord) == "number" and nodeID then
			local points = byNode[nodeID]
			if not points then
				points = {}
				byNode[nodeID] = points
				order[#order + 1] = nodeID
			end
			-- GatherMate2's coordinate: XXXXYYYY00 (0-9999 each)
			points[#points + 1] = math.floor(coord / 1000000) / 10000
			points[#points + 1] = math.floor(coord % 1000000 / 100) / 10000
		end
	end
	table.sort(order)
	local english = Adapter.EnglishNames()
	local icons = type(gm.nodeTextures) == "table" and type(gm.nodeTextures[dbType]) == "table" and gm.nodeTextures[dbType]
		or {}
	for _, nodeID in ipairs(order) do
		local icon = icons[nodeID]
		local name = gm:GetNameForNode(dbType, nodeID)
		if type(name) == "string" and name ~= "" then
			into[#into + 1] = Own.Entry(("gm:%s:%d:%d"):format(kind, mapID, nodeID), kind, mapID, name, byNode[nodeID],
				english[name], type(icon) == "string" and icon or nil)
		end
	end
	return into
end

local building
Adapter.stats = {}

local function isOn()
	local record = ns.Registry.Get("gathering")
	return record ~= nil and record.enabled == true
end

local step
step = function(build)
	if build ~= building then
		return -- replaced by a newer build, or turned off
	end
	local budget = ns.FrameBudget() -- shared with the other builds
	if budget <= 0 then
		C_Timer.After(0, function()
			step(build)
		end)
		return
	end
	local started = debugprofilestop()
	local done = 0
	while build.index <= #build.jobs and done < Adapter.STEP do
		local job = build.jobs[build.index]
		Adapter.EntriesFor(build.gm, job.kind, job.db, job.mapID, build.entries)
		build.index = build.index + 1
		done = done + 1
		if debugprofilestop() - started > budget then
			break
		end
	end
	ns.SpendFrameBudget(debugprofilestop() - started)
	if build.index <= #build.jobs then
		C_Timer.After(0, function()
			step(build)
		end)
		return
	end
	building = nil
	Adapter.stats = { maps = #build.jobs, results = #build.entries, ms = debugprofilestop() - build.start }
	if isOn() then
		Own.SetExtra("gathermate2", build.entries)
	end
end

function Adapter.Build()
	local gm = Adapter.Addon()
	if not gm then
		building = nil
		Own.SetExtra("gathermate2", nil)
		return
	end
	local data = ns.Packs.Get("gathering")
	local jobs = {}
	for _, kind in ipairs(Adapter.TYPES) do
		local maps = ns.Registry.IsCategoryEnabled("gathering", kind.kind) and Adapter.Maps(gm, kind.db) or {}
		for _, mapID in ipairs(maps) do
			if not Own.Covers(data, kind.kind, mapID) then
				jobs[#jobs + 1] = { kind = kind.kind, db = kind.db, mapID = mapID }
			end
		end
	end
	local build = { gm = gm, jobs = jobs, index = 1, entries = {}, start = debugprofilestop() }
	building = build
	C_Timer.After(0, function()
		step(build)
	end)
end

-- GatherMate2 changed its nodes: build again a little later (once for many changes)
local listening, waiting = false, false
local function changed()
	if waiting then
		return
	end
	waiting = true
	C_Timer.After(Adapter.REBUILD_DELAY, function()
		waiting = false
		if isOn() then
			Adapter.Build()
		end
	end)
end

-- Listens to GatherMate2's messages only while Gathering is on
local function listen(on)
	local gm = Adapter.Addon()
	if not (gm and gm.RegisterMessage and gm.UnregisterMessage) or listening == on then
		return
	end
	listening = on
	for _, message in ipairs(Adapter.MESSAGES) do
		if on then
			pcall(gm.RegisterMessage, Adapter, message, changed)
		else
			pcall(gm.UnregisterMessage, Adapter, message)
		end
	end
end

-- Gathering or one of its categories turned on or off (all of them back to
-- their defaults: no id): build, or let go of what was built
local pending = false
ns.Registry.Listen(function(what, id)
	if (what == "toggled" or what == "categories") and (id == "gathering" or (what == "categories" and id == nil))
		and not pending then
		pending = true
		C_Timer.After(0, function()
			pending = false
			if isOn() then
				listen(true)
				Adapter.Build()
			else
				listen(false)
				building = nil
				Own.SetExtra("gathermate2", nil)
			end
		end)
	end
end)

ns.RegisterDebug("gathermate", function()
	local s = Adapter.stats
	ns.Print(L.DEBUG_GATHERMATE_RESULT:format(s.maps or 0, s.results or 0, s.ms or 0))
end, L.DEBUG_GATHERMATE)
