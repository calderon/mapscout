-- MapScout: the quest log's own actions for a quest in the player's log
-- (#553), in a result's menu and so on its card's buttons (UI/CardActions.lua,
-- MapScout's quest window, #370): what the game's panel offers, so MapScout's
-- window can stand for it (#550).
--   * Track / Untrack: C_QuestLog.AddQuestWatch / RemoveQuestWatch
--   * Share with the party: usable in a group when the quest can be shared
--     (C_QuestLog.IsPushableQuest; greyed on the card otherwise, left out of
--     the menu); QuestLogPushQuest shares the selected
--     quest, so it is selected for it and the selection put back
--   * Abandon: only when the game lets (C_QuestLog.CanAbandonQuest), after
--     MapScout's own confirmation (the game's StaticPopup would be tainted
--     by an addon opening it): SetAbandonQuest, then AbandonQuest
-- Forever's client has these (checked in the game, 15/12/2026), not the old
-- globals (AddQuestWatch, IsQuestWatched, GetQuestLogPushable...). They are
-- not protected: called from a button's click, nothing of the game's frames
-- is changed. Each shows only when its functions exist. On a card they are
-- the game's row at the bottom (cardRow), in its order and with its words.

local _, ns = ...
local L = ns.L

local QuestActions = {}
ns.QuestActions = QuestActions

local function log()
	return C_QuestLog or {}
end

-- The game's own words on its quest panel's buttons ("Abandonar",
-- "Compartir", "Seguir", "No seguim."), in the player's language; ours where
-- the client lacks them
local function gameWord(name, ours)
	local word = rawget(_G, name)
	return type(word) == "string" and word ~= "" and word or ours
end

-- The quest of a result, when it is in the player's log
function QuestActions.QuestOf(result)
	local entry = result and result.item and result.item.entry
	local questID = entry and type(entry.questID) == "number" and entry.questID or nil
	if questID and ns.QuestDetails.InLog(questID) then
		return questID, entry
	end
	return nil
end

function QuestActions.IsTracked(questID)
	local watchType = log().GetQuestWatchType and log().GetQuestWatchType(questID)
	return watchType ~= nil
end

function QuestActions.CanTrack(result)
	local L_ = log()
	return QuestActions.QuestOf(result) ~= nil and L_.AddQuestWatch ~= nil and L_.RemoveQuestWatch ~= nil
		and L_.GetQuestWatchType ~= nil
end

function QuestActions.ToggleTrack(result)
	local questID = QuestActions.QuestOf(result)
	if not questID then
		return
	end
	if QuestActions.IsTracked(questID) then
		log().RemoveQuestWatch(questID)
	else
		log().AddQuestWatch(questID)
	end
end

-- Shared with the party: offered for a quest of the log (greyed on its card
-- when it can't be now, as the game's panel does), usable in a group when
-- the game says it can be shared
function QuestActions.CanShare(result)
	local L_ = log()
	return QuestActions.QuestOf(result) ~= nil and type(QuestLogPushQuest) == "function"
		and L_.IsPushableQuest ~= nil and L_.SetSelectedQuest ~= nil
end

function QuestActions.ShareNow(result)
	local questID = QuestActions.QuestOf(result)
	return questID ~= nil and IsInGroup ~= nil and IsInGroup() == true and log().IsPushableQuest(questID) == true
end

function QuestActions.Share(result)
	local questID = QuestActions.QuestOf(result)
	if not questID then
		return
	end
	local L_ = log()
	local old = L_.GetSelectedQuest and L_.GetSelectedQuest()
	L_.SetSelectedQuest(questID)
	QuestLogPushQuest()
	L_.SetSelectedQuest(old or 0)
end

function QuestActions.CanAbandon(result)
	local questID = QuestActions.QuestOf(result)
	local L_ = log()
	return questID ~= nil and L_.SetAbandonQuest ~= nil and L_.AbandonQuest ~= nil and L_.SetSelectedQuest ~= nil
		and (L_.CanAbandonQuest == nil or L_.CanAbandonQuest(questID) == true)
end

-- Abandons a quest of the log, now (after the confirmation)
function QuestActions.AbandonNow(questID)
	local L_ = log()
	if not (questID and ns.QuestDetails.InLog(questID)) then
		return false
	end
	local old = L_.GetSelectedQuest and L_.GetSelectedQuest()
	L_.SetSelectedQuest(questID)
	L_.SetAbandonQuest()
	L_.AbandonQuest()
	if old and old ~= questID then
		L_.SetSelectedQuest(old)
	end
	return true
end

-- MapScout's own confirmation: "Abandon «title»?" with Abandon and Cancel
local dialog

local function buildDialog()
	dialog = CreateFrame("Frame", "MapScoutAbandonDialog", UIParent, "BackdropTemplate")
	dialog:SetSize(320, 110)
	dialog:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
	dialog:SetFrameStrata("DIALOG")
	dialog:EnableMouse(true)
	if dialog.SetBackdrop then
		dialog:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
			edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 32,
			insets = { left = 11, right = 12, top = 12, bottom = 11 } })
	end
	dialog.Text = dialog:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	dialog.Text:SetPoint("TOP", 0, -22)
	dialog.Text:SetWidth(280)
	local yes = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
	yes:SetSize(120, 24)
	yes:SetPoint("BOTTOMRIGHT", dialog, "BOTTOM", -6, 18)
	yes:SetText(L.QUEST_ABANDON)
	yes:SetScript("OnClick", function()
		local questID = dialog.questID
		dialog:Hide()
		QuestActions.AbandonNow(questID)
	end)
	local no = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
	no:SetSize(120, 24)
	no:SetPoint("BOTTOMLEFT", dialog, "BOTTOM", 6, 18)
	no:SetText(L.QUEST_CANCEL)
	no:SetScript("OnClick", function()
		dialog:Hide()
	end)
	dialog.Yes, dialog.No = yes, no
	table.insert(UISpecialFrames, "MapScoutAbandonDialog") -- ours: Escape closes it
	dialog:Hide()
end

function QuestActions.Abandon(result)
	local questID, entry = QuestActions.QuestOf(result)
	if not questID then
		return
	end
	if not dialog then
		buildDialog()
	end
	local title = log().GetTitleForQuestID and log().GetTitleForQuestID(questID) or entry.name or ("#" .. questID)
	dialog.questID = questID
	dialog.Text:SetText(L.QUEST_ABANDON_CONFIRM:format(title))
	dialog:Show()
end

-- On a card, the game's row at the bottom, in its order (cardRow): Abandon,
-- Share, Track, with its own words
ns.Menu.Add({
	id = "questtrack",
	order = 16,
	cardRow = 3,
	keepOpen = true,
	text = function(result)
		local questID = QuestActions.QuestOf(result)
		return questID and QuestActions.IsTracked(questID) and L.QUEST_UNTRACK or L.QUEST_TRACK
	end,
	cardText = function(result)
		local questID = QuestActions.QuestOf(result)
		if questID and QuestActions.IsTracked(questID) then
			return gameWord("UNTRACK_QUEST_ABBREV", L.QUEST_UNTRACK)
		end
		return gameWord("TRACK_QUEST_ABBREV", L.QUEST_TRACK)
	end,
	IsAvailable = QuestActions.CanTrack,
	OnClick = QuestActions.ToggleTrack,
})

ns.Menu.Add({
	id = "questshare",
	order = 17,
	cardRow = 2,
	text = L.QUEST_SHARE,
	cardText = function()
		return gameWord("SHARE_QUEST_ABBREV", L.QUEST_SHARE)
	end,
	IsAvailable = QuestActions.CanShare,
	IsEnabled = QuestActions.ShareNow,
	OnClick = QuestActions.Share,
})

ns.Menu.Add({
	id = "questabandon",
	order = 90,
	cardRow = 1,
	text = L.QUEST_ABANDON,
	cardText = function()
		return gameWord("ABANDON_QUEST_ABBREV", L.QUEST_ABANDON)
	end,
	IsAvailable = QuestActions.CanAbandon,
	OnClick = QuestActions.Abandon,
})
