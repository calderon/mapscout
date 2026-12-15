-- MapScout HandyNotes: the pins of HandyNotes and its plugins in MapScout's
-- search (#84). A connector of its own: the game loads it only when
-- HandyNotes is there (Dependencies in its .toc), and it talks to MapScout
-- through MapScoutAPI alone. Here, its chat line and short names for the
-- public functions it uses.

local _, ns = ...
local API = MapScoutAPI

-- For MapScout's development checks only (Debug/Perf.lua, not in the zip):
-- what this connector holds, measured there. Nothing else reads it.
MapScoutHandyNotes = ns

function ns.Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MapScout|r: " .. tostring(msg))
end

local function call(name)
	return function(...)
		return API[name](...)
	end
end

ns.RunInSteps = call("RunInSteps")
ns.StepPause = call("StepPause")
ns.StopSteps = call("StopSteps")
ns.HasNear = call("HasNear")
ns.ResultNear = call("ResultNear")
ns.IsOn = call("IsProviderEnabled")

function ns.RegisterDebug(name, fn, help)
	API:AddDebugTopic(name, fn, help)
end
