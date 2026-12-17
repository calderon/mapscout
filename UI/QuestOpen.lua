-- MapScout: when something opens the map on a quest's details (#550).
-- Questie's tracker, the game's objective tracker or a quest link select the
-- quest (C_QuestLog.SetSelectedQuest) and open the map on it. Since #484 the
-- map opens on MapScout's tab, which then covered the details the player had
-- just asked for. Now, when the map opens right after a quest was selected:
--   * by default the quest log stays in front (our tab is not chosen)
--   * with options.questDetailsInMapScout, our tab stays chosen and shows
--     MapScout's own quest window for that quest (UI/QuestWindow.lua, with
--     the log's actions: UI/QuestActions.lua)
-- Opening the map with M, an Alt-click on a chat link (#507) and an empty
-- box open on the search as before.
-- Only reads and hooks: hooksecurefunc on C_QuestLog.SetSelectedQuest (our
-- own selections, ns.SelectQuest, are told apart), nothing of the game's
-- frames changed.

local _, ns = ...

local QuestOpen = {}
ns.QuestOpen = QuestOpen

QuestOpen.RECENT = 1.5 -- seconds: a map shown this soon after a quest was selected opened on it

local lastQuest, lastAt
local current -- the quest someone else last selected (a new one: another click)

-- Someone selected a quest (not MapScout itself). With the map already
-- open, a new one (another click in a tracker) is shown at once, as when
-- the map opens on it; with it closed, MapShown does when it opens.
function QuestOpen.Selected(questID)
	if ns.ownSelection or type(questID) ~= "number" or questID <= 0 then
		return
	end
	lastQuest, lastAt = questID, GetTime()
	local changed = questID ~= current
	current = questID
	if changed and ns.Map and ns.Map.IsShown() then
		C_Timer.After(0, function() -- after whoever selected it has done the rest (the details)
			if ns.Map.IsShown() then
				QuestOpen.MapShown()
			end
		end)
	end
end

-- The quest the map was just opened on, or nil
function QuestOpen.Recent(now)
	if lastQuest and lastAt and (now or GetTime()) - lastAt <= QuestOpen.RECENT then
		return lastQuest
	end
	return nil
end

function QuestOpen.Forget()
	lastQuest, lastAt = nil, nil
end

-- Back in the quest log's list (#601): the next click, on the same quest
-- too, is a new one (else the same quest again is taken for a repeat)
function QuestOpen.Reset()
	current = nil
end

-- What to do when the map has opened and laid out (UI/SidePanel.lua): "log"
-- (leave the game's quest log in front), "mapscout" (our window for the
-- quest) or nil (as always), and the quest
function QuestOpen.Decide(options, now)
	local questID = QuestOpen.Recent(now)
	if not questID then
		return nil
	end
	if options and options.questDetailsInMapScout == true then
		return "mapscout", questID
	end
	return "log", questID
end

-- Our quest window for a quest of the log, with its title in the box (as a
-- chat link opens it, #507)
function QuestOpen.ShowInMapScout(questID)
	local info = ns.QuestDetails.InLog(questID) and ns.QuestInfo.FromLog(questID) or ns.QuestInfo.Get(questID)
	local result = ns.ChatLinks and ns.ChatLinks.QuestResult(questID)
		or { item = { entry = { id = questID, questID = questID, name = info.title } } }
	local box = ns.SearchBar and ns.SearchBar.box
	if box and info.title then
		box:SetText(info.title)
		box:SetCursorPosition(#info.title)
		ns.SearchBar.Search()
	end
	ns.QuestWindow.Open(info, result, { fromLog = true }) -- "Back" leads to the log (#601)
end

-- The map has opened and laid out its quest panel, or a quest was chosen
-- with it open
function QuestOpen.MapShown()
	local what, questID = QuestOpen.Decide(ns.db and ns.db.options)
	QuestOpen.Forget()
	if what == "log" then
		ns.SidePanel.Select(false) -- the game's details stay in front
	elseif what == "mapscout" then
		QuestOpen.ShowInMapScout(questID) -- its window chooses our tab
	end
	return what
end

if C_QuestLog and type(C_QuestLog.SetSelectedQuest) == "function" and hooksecurefunc then
	hooksecurefunc(C_QuestLog, "SetSelectedQuest", QuestOpen.Selected)
end
