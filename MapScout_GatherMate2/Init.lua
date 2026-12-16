-- MapScout GatherMate2: GatherMate2's nodes in MapScout's search (#427). A
-- connector of its own: the game loads it only when GatherMate2 is there
-- (Dependencies in its .toc), and it talks to MapScout through MapScoutAPI
-- alone. Here, its chat line and short names for the public functions it uses.

local _, ns = ...
local API = MapScoutAPI

-- For MapScout's development checks only (Debug/Perf.lua, not in the zip):
-- what this connector holds, measured there. Nothing else reads it.
MapScoutGatherMate2 = ns

function ns.Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MapScout|r: " .. tostring(msg))
end

local function call(name)
	return function(...)
		return API[name](...)
	end
end

ns.FrameBudget = call("FrameBudget")
-- with its name: the results say GatherMate2 is still loading while it works (#569)
ns.SpendFrameBudget = function(ms)
	return API.SpendFrameBudget(ms, "GatherMate2")
end
ns.IsOn = call("IsProviderEnabled")
ns.IsCategoryOn = call("IsCategoryEnabled")

function ns.RegisterDebug(name, fn, help)
	API:AddDebugTopic(name, fn, help)
end

-- fn(what, providerID, ...) on every change in MapScout's providers
function ns.ListenProviders(fn)
	API:ListenProviders("gathermate2", fn)
end
