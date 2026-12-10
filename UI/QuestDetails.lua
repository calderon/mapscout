-- MapScout: "Show details" in a quest's menu (#370).
-- Opens MapScout's quest window (UI/QuestWindow.lua) with what is known of
-- the quest (Core/QuestInfo.lua: our data pack, then QuestieDB). Forever's
-- own quest details live only in the world map's quest panel, and opening
-- them from an addon leaves the map tainted, so MapScout never does.
-- Any result with a questID gets it, whichever provider made it, as long as
-- the quest is not in the player's log (those come with #369).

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
	local questID = questOf(result)
	return questID ~= nil and not QuestDetails.InLog(questID)
end

function QuestDetails.Show(result)
	local questID, entry = questOf(result)
	if not questID then
		return false
	end
	ns.QuestWindow.Open(ns.QuestInfo.Get(questID, entry.name))
	return true
end

ns.Menu.Add({
	id = "questdetails",
	order = 15,
	text = L.MENU_QUEST_DETAILS,
	IsAvailable = QuestDetails.CanShow,
	OnClick = QuestDetails.Show,
})
