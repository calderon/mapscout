-- MapScout: helpers for providers that live outside MapScout (#422).
-- What MapScout's own adapters use from inside it, made public so that a
-- connector (MapScout_QuestieDB, MapScout_GatherMate2, any other addon's)
-- needs nothing but MapScoutAPI. Each one is the very function MapScout uses
-- (no second copy): see API.md, "Helpers for providers".

local _, ns = ...
local API = ns.API

-- Work done in steps, sharing one budget per frame with MapScout's own -------

API.Define("FrameBudget", function()
	return ns.FrameBudget()
end)
-- who: the connector's name ("QuestieDB"), so the results say it is still
-- loading while its steps run (#569)
API.Define("SpendFrameBudget", function(ms, who)
	ns.SpendFrameBudget(ms, who)
end)
API.Define("RunInSteps", function(fn)
	return ns.RunInSteps(fn)
end)
API.Define("StepPause", function()
	ns.StepPause()
end)
API.Define("StopSteps", function(job)
	ns.StopSteps(job)
end)

-- Words and names --------------------------------------------------------------

API.Define("Normalize", function(text)
	return ns.Normalize(text)
end)
API.Define("Words", function(key)
	return ns.Words(key)
end)
API.Define("LocalName", function(names, locale)
	return ns.LocalName(names, locale or GetLocale())
end)

-- Maps and places --------------------------------------------------------------

API.Define("FindMapByName", function(text)
	return ns.FindMapByName(text)
end)
API.Define("Yards", function(mapA, xa, ya, mapB, xb, yb)
	return ns.Yards(mapA, xa, ya, mapB, xb, yb)
end)
API.Define("AreaMap", function(area)
	return ns.AreaMap(area)
end)
API.Define("AreaSize", function(area)
	return ns.AreaSize(area)
end)
API.Define("AreaPoint", function(area, i)
	return ns.AreaPoint(area, i)
end)
API.Define("AreaPoints", function(area)
	return ns.AreaPoints(area)
end)

-- Quests -----------------------------------------------------------------------

API.Define("QuestTrivialGap", function()
	return ns.QuestTrivialGap()
end)
API.Define("QuestDifficulty", function(questLevel, requiredLevel, playerLevel, trivialGap)
	return ns.QuestDifficulty(questLevel, requiredLevel, playerLevel, trivialGap or ns.QuestTrivialGap())
end)
API.Define("QuestDifficultyColor", function(difficulty)
	return ns.QuestDifficultyColor(difficulty)
end)

-- Where results come from (their tooltip, #412) ------------------------------------

API.Define("WithOrigin", function(entries, origin)
	return ns.WithOrigin(entries, origin)
end)
API.Define("JoinOrigins", function(a, b)
	return ns.JoinOrigins(a, b)
end)

-- The data pack: read only, never changed -------------------------------------------

API.Define("PackCategory", function(name)
	return ns.Packs.Get(name)
end)
API.Define("ReleasePackCategory", function(name)
	ns.Packs.Release(name)
end)
API.Define("IsPackCategoryBuilt", function(name)
	return ns.Packs.IsBuilt(name)
end)

-- What is on ---------------------------------------------------------------------------

API.Define("IsProviderEnabled", function(id)
	local record = ns.Registry.Get(id)
	return record ~= nil and record.enabled == true
end)
API.Define("IsCategoryEnabled", function(id, categoryID)
	return ns.Registry.IsCategoryEnabled(id, categoryID) == true
end)
API.Define("IsMapShown", function()
	return ns.Map ~= nil and ns.Map.IsShown() == true
end)

-- Developer checks ----------------------------------------------------------------

-- /ms debug <name>: fn(args) when typed; help in the list /ms debug prints
API.Define("AddDebugTopic", function(name, fn, help)
	if type(name) ~= "string" or name == "" or type(fn) ~= "function" then
		return false
	end
	ns.RegisterDebug(name, fn, type(help) == "string" and help or nil)
	return true
end)

-- Is it already found? (#84) -------------------------------------------------------

-- Whether a provider (other than except, and only those turned on) already
-- has a result of this name (compared normalized) within yards of the
-- point: another source's same place is left out, ours (and the others')
-- first. Found through the index's words (fast), measured in world yards.
function ns.HasNear(name, mapID, x, y, yards, except)
	local wanted = ns.Normalize(name)
	if wanted == "" or not (mapID and x and y) then
		return false
	end
	local word
	for each in wanted:gmatch("%S+") do
		if not word or #each > #word then
			word = each
		end
	end
	local ids = {}
	for _, record in ipairs(ns.Registry.List()) do
		if record.enabled and record.id ~= except then
			ids[#ids + 1] = record.id
		end
	end
	local found = false
	ns.Index.Lookup(word, false, ids, function(item)
		local entry = item.entry
		if found or not (entry and entry.mapID and entry.x and entry.y) then
			return
		end
		if ns.Normalize(entry.name) == wanted then
			local d = ns.Yards(entry.mapID, entry.x, entry.y, mapID, x, y)
			if d and d <= (yards or 0) then
				found = true
			end
		end
	end)
	return found
end

API.Define("HasNear", function(name, mapID, x, y, yards, except)
	return ns.HasNear(name, mapID, x, y, yards, except)
end)

-- Whether a provider turned on (other than except; only that one, with
-- only) has a place, whatever its name, within yards of the point (#84:
-- another addon's pin by one of ours is the same place, named another way).
-- Places only: a result at one point, not a creature's or an item's areas,
-- a node's spots nor a quest. Their points are kept in a grid per map, made
-- once and again when any provider's results change.
local GRID = 0.02 -- map units per cell
local grids -- except -> { [mapID] = { [cell] = { entry, ... } } }

ns.Registry.Listen(function(what)
	if what == "entries" or what == "toggled" or what == "removed" then
		grids = nil
	end
end)

local function cellOf(x, y)
	return math.floor(x / GRID) * 1000 + math.floor(y / GRID)
end

local function isPlace(entry)
	return entry.mapID and entry.x and entry.y and not (entry.sources or entry.loadSources or entry.areas
		or entry.spots or entry.points or entry.questID)
end

local function gridFor(except, only)
	grids = grids or {}
	local key = (except or "") .. "\0" .. (only or "")
	if grids[key] then
		return grids[key]
	end
	local grid = {}
	for _, record in ipairs(ns.Registry.List()) do
		if record.enabled and record.id ~= except and (not only or record.id == only) then
			for _, item in ipairs(ns.Index.Items(record.id)) do
				local entry = item.entry
				if entry and isPlace(entry) then
					local byMap = grid[entry.mapID]
					if not byMap then
						byMap = {}
						grid[entry.mapID] = byMap
					end
					local cell = cellOf(entry.x, entry.y)
					byMap[cell] = byMap[cell] or {}
					table.insert(byMap[cell], entry)
				end
			end
		end
	end
	grids[key] = grid
	return grid
end

function ns.ResultNear(mapID, x, y, yards, except, only)
	if not (mapID and x and y) then
		return false
	end
	local byMap = gridFor(except, only)[mapID]
	if not byMap then
		return false
	end
	local cx, cy = math.floor(x / GRID), math.floor(y / GRID)
	local reach = math.max(2, math.ceil((yards or 0) / 200)) -- cells around: more for a wider reach
	for dx = -reach, reach do
		for dy = -reach, reach do
			for _, entry in ipairs(byMap[(cx + dx) * 1000 + cy + dy] or {}) do
				local d = ns.Yards(entry.mapID, entry.x, entry.y, mapID, x, y)
				if d and d <= (yards or 0) then
					return true
				end
			end
		end
	end
	return false
end

API.Define("ResultNear", function(mapID, x, y, yards, except, only)
	return ns.ResultNear(mapID, x, y, yards, except, only)
end)
