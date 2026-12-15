-- MapScout: "Show details" in a quest's menu (#370).
-- Opens MapScout's quest panel (UI/QuestWindow.lua) with what is known of
-- the quest (Core/QuestInfo.lua): a quest in the player's log from the game,
-- live, with the player's progress (#369); any other from our data pack,
-- then a connector's (#370). Forever's own quest details live only in the world
-- map's quest panel, and opening them from an addon leaves the map tainted,
-- so MapScout never does. Any result with a questID gets it, whichever
-- provider made it.

local _, ns = ...
local L = ns.L

local QuestDetails = {}
ns.QuestDetails = QuestDetails

local function questOf(result)
	local entry = result and result.item and result.item.entry
	return entry and type(entry.questID) == "number" and entry.questID or nil, entry
end

-- Is the quest in the player's log?
function QuestDetails.InLog(questID)
	if not (questID and C_QuestLog) then
		return false
	end
	if C_QuestLog.GetLogIndexForQuestID then
		return C_QuestLog.GetLogIndexForQuestID(questID) ~= nil
	end
	return C_QuestLog.IsOnQuest ~= nil and C_QuestLog.IsOnQuest(questID) == true
end

function QuestDetails.CanShow(result)
	return questOf(result) ~= nil
end

function QuestDetails.Show(result)
	local questID, entry = questOf(result)
	if not questID then
		return false
	end
	local info = QuestDetails.InLog(questID) and ns.QuestInfo.FromLog(questID)
	ns.QuestWindow.Open(info or ns.QuestInfo.Get(questID, entry.name), result)
	return true
end

ns.Menu.Add({
	id = "questdetails",
	order = 15,
	text = L.MENU_QUEST_DETAILS,
	IsAvailable = QuestDetails.CanShow,
	OnClick = QuestDetails.Show,
})
