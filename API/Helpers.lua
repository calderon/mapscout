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
API.Define("SpendFrameBudget", function(ms)
	ns.SpendFrameBudget(ms)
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
