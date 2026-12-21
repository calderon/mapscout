-- MapScout ATT: AllTheThings' WoW Forever quests and NPCs in MapScout's
-- search (#603). A connector of its own: the game loads it only when
-- AllTheThings is there (Dependencies in its .toc), and it talks to MapScout
-- through MapScoutAPI alone. Here, its chat line and short names for the
-- public functions it uses.

local _, ns = ...
local API = MapScoutAPI

ns.SOURCE = "att" -- its name in MapScout (origins, lookups)

-- For MapScout's development checks only (Debug/Perf.lua, not in the zip):
-- what this connector holds, measured there. Nothing else reads it.
MapScoutATT = ns

function ns.Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MapScout|r: " .. tostring(msg))
end

local function call(name)
	return function(...)
		return API[name](...)
	end
end

ns.FrameBudget = call("FrameBudget")
-- with its name: the results say AllTheThings is still loading while it works (#569)
ns.SpendFrameBudget = function(ms)
	return API.SpendFrameBudget(ms, "AllTheThings")
end
ns.IsOn = call("IsProviderEnabled")
ns.PackCategory = call("PackCategory")
ns.ReleasePackCategory = call("ReleasePackCategory")
ns.IsPackCategoryBuilt = call("IsPackCategoryBuilt")

function ns.RegisterDebug(name, fn, help)
	API:AddDebugTopic(name, fn, help)
end

-- fn(what, providerID, ...) on every change in MapScout's providers
function ns.ListenProviders(fn)
	API:ListenProviders("att", fn)
end
