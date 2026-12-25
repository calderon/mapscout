-- MapScout Inventory: how many of an item you and your other characters have,
-- on MapScout's item cards and tooltips (#676). A connector of its own: the
-- game loads it only when its bag addon is there (Dependencies in its .toc),
-- and it talks to MapScout through MapScoutAPI alone. It answers MapScout's
-- question "itemCount" (API.md, "Answering MapScout's questions"); MapScout
-- writes the line. Here, short names for the public functions it uses.

local _, ns = ...
local API = MapScoutAPI

ns.SOURCE = "bagbrother" -- its name in MapScout's lookups

function ns.Answer(question, fn)
	return API:SetLookup(ns.SOURCE, question, fn)
end

function ns.RegisterDebug(name, fn, help)
	API:AddDebugTopic(name, fn, help)
end

function ns.Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MapScout|r: " .. tostring(msg))
end
