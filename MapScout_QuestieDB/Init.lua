-- MapScout QuestieDB: QuestieDB's quests, NPCs, creatures and vendors in
-- MapScout's search (#426). A connector of its own: the game loads it only
-- when QuestieDB is there (Dependencies in its .toc), and it talks to
-- MapScout through MapScoutAPI alone. Here, the few things its files share:
-- chat, its own events, and short names for the public functions they use.

local _, ns = ...
local API = MapScoutAPI

ns.SOURCE = "questiedb" -- its name in MapScout (saved settings, origins)

-- For MapScout's development checks only (Debug/Perf.lua, not in the zip):
-- what this connector holds, measured there. Nothing else reads it.
MapScoutQuestieDB = ns

function ns.Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MapScout|r: " .. tostring(msg))
end

-- Events: ns.RegisterEvent(event, owner, fn), one function per owner -------

local frame = CreateFrame("Frame")
local handlers = {} -- event -> owner -> fn

function ns.RegisterEvent(event, owner, fn)
	if not handlers[event] then
		handlers[event] = {}
		frame:RegisterEvent(event)
	end
	handlers[event][owner] = fn
end

function ns.UnregisterEvent(event, owner)
	local list = handlers[event]
	if not list then
		return
	end
	list[owner] = nil
	if not next(list) then
		handlers[event] = nil
		frame:UnregisterEvent(event)
	end
end

frame:SetScript("OnEvent", function(_, event, ...)
	local copy = {}
	for owner, fn in pairs(handlers[event] or {}) do
		copy[owner] = fn
	end
	for _, fn in pairs(copy) do
		xpcall(fn, geterrorhandler(), event, ...)
	end
end)

-- MapScout's public functions, by the names these files use -------------------

local function call(name)
	return function(...)
		return API[name](...)
	end
end

ns.FrameBudget = call("FrameBudget")
-- with its name: the results say QuestieDB is still loading while it works (#569)
ns.SpendFrameBudget = function(ms)
	return API.SpendFrameBudget(ms, "QuestieDB")
end
ns.Words = call("Words")
ns.Normalize = call("Normalize")
ns.LocalName = call("LocalName")
ns.FindMapByName = call("FindMapByName")
ns.Yards = call("Yards")
ns.Area = call("Area")
ns.AreaSize = call("AreaSize")
ns.QuestTrivialGap = call("QuestTrivialGap")
ns.QuestDifficulty = call("QuestDifficulty")
ns.QuestDifficultyColor = call("QuestDifficultyColor")
ns.WithOrigin = call("WithOrigin")
ns.IsOn = call("IsProviderEnabled")
ns.Packs = { Get = call("PackCategory"), IsBuilt = call("IsPackCategoryBuilt"), Release = call("ReleasePackCategory") }

function ns.RegisterDebug(name, fn, help)
	API:AddDebugTopic(name, fn, help)
end

-- fn("shown") when the world map opens
ns.Map = {
	IsShown = call("IsMapShown"),
	Listen = function(fn)
		API:RegisterCallback(fn, "MAP_SHOWN", function()
			fn("shown")
		end)
	end,
}

-- fn(what, providerID, ...) on every change in MapScout's providers
local listeners = 0
function ns.ListenProviders(fn)
	listeners = listeners + 1
	API:ListenProviders("questiedb" .. listeners, fn)
end
