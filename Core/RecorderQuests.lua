-- MapScout recorder, quests: notices when a quest is offered, accepted or
-- handed in, and tells it as a "quest" moment (see Core/Recorder.lua). It
-- stores nothing, like the rest of the recorder.
-- What fn gets: { id, step, title, locale, at, ... } with step
--   "offer"     the quest window with Accept (QUEST_DETAIL): text, objective,
--               money, xp, rewards, choices, spells; who (the giver); follows
--               (the quest just handed in to that same NPC, when this one is
--               offered right after it: its next quest)
--   "accept"    taken into the quest log (QUEST_ACCEPTED): level, group,
--               frequency, repeatable, tag, elite, dungeon, raid, timed,
--               objectives ({ type, amount, text: what is asked, without the
--               player's progress "3/8"; read again a moment later when the
--               game had not loaded an item's name yet), text and objective;
--               header (the quest log's heading it is under: its zone, or
--               its dungeon's name, #743) and faction (the character's,
--               "Alliance" or "Horde": a quest seen by one only is of hers)
--               Also every quest already in the log when the recorder starts,
--               with scan = true and the rewards the log gives (money, xp,
--               rewards, choices, spells, where the client tells them:
--               Forever does, checked in the game); a
--               quest already kept adds nothing (Recorder.AddQuest)
--   "listed"    a quest an NPC offers in its gossip window or its quest
--               greeting (several quests and no gossip), taken or not
--               (GOSSIP_SHOW, QUEST_GREETING): title, level, frequency,
--               repeatable; who (the giver)
--   "active"    a quest of the player's log in one of those windows: that
--               NPC takes it; who (the ender)
--   "progress"  the window that asks for what the quest needs (QUEST_PROGRESS):
--               progress text, required items, requiredMoney; who (the ender);
--               direct when the quest is not in the player's log (an exchange
--               the NPC asks for straight away: it gives the quest too);
--               repeatable when it was handed in earlier this session (the
--               game does not flag a repeatable quest as done; only kept in
--               memory, never stored)
--   "complete"  the window with the rewards (QUEST_COMPLETE): completion text,
--               money, xp, rewards, choices, spells; who (the ender)
--   "provided"  the items the player received on accepting it (#238):
--               provided ({ id, count }), told PROVIDED_WINDOW seconds after
--               QUEST_ACCEPTED, only when there was one
-- who is { kind = "npc", id, spawn, name, map, x, y }, { kind = "object", id,
-- map, x, y } or { kind = "item", id } (a quest started from a bag item: no
-- place); nil when the game names nobody. Items are { id, count }; spells
-- their IDs. The player's name, race and class in the texts are $N, $R, $C;
-- some words of a text change with the character's sex ("chico"/"chica") and
-- the game gives them already chosen, so every record says the character's
-- sex (sex: 2 male, 3 female): the generator compares the texts seen by each
-- to mark those words ($gchico:chica;). Nothing else about the player is told
-- (no level, progress nor choices).
-- What Forever's client lacks is left out (checked in the game, #231):
-- GetRewardSpell (C_QuestInfoSystem.GetQuestRewardSpells instead),
-- GetSuggestedGroupNum (the quest log's suggestedGroup instead),
-- GetQuestTagInfo (C_QuestLog.GetQuestTagInfo instead) and reward currencies.
-- The quest window keeps the last quest's rewards while it asks for items: they
-- are read only where the window shows them (offer, complete).

local _, ns = ...

local Recorder = ns.Recorder
local round = Recorder.Round

Recorder.NEXT_WINDOW = 10 -- seconds after a hand-in: a quest offered by the same NPC is its next one
Recorder.OBJECTIVES_AGAIN = 2 -- seconds: objectives read again when an item's name had not loaded

-- Enum.QuestTag values that say where a quest is done
local DUNGEON_TAGS = { [81] = true, [85] = true }
local RAID_TAGS = { [62] = true, [88] = true, [89] = true }

-- Texts: the player's name, race and class become $N, $R, $C --------------

-- Whether the character that starts at byte i (UTF-8) is part of a word: a
-- letter or digit, also an accented one; not a space nor a mark such as
-- ¡ ¿ « » (U+0080-U+00BF) or — “ ” … (U+2000-U+206F)
local function isWordChar(text, i)
	local byte = text:byte(i)
	if not byte then
		return false
	end
	if byte < 128 then
		return text:sub(i, i):match("%w") ~= nil
	end
	if byte == 0xC2 then
		return false
	end
	local second = text:byte(i + 1)
	return not (byte == 0xE2 and second and second >= 0x80 and second <= 0x81)
end

-- The byte where the character that ends at byte i starts
local function charStart(text, i)
	while i > 1 and (text:byte(i) or 0) >= 0x80 and text:byte(i) < 0xC0 do
		i = i - 1
	end
	return i
end

-- word as a whole word, first letter as written or in lower case
local function replaceWord(text, word, token)
	if type(word) ~= "string" or word == "" then
		return text
	end
	local lower = word:sub(1, 1):lower() .. word:sub(2)
	for _, form in ipairs({ word, lower }) do
		local out, from = {}, 1
		while true do
			local first, last = text:find(form, from, true)
			if not first then
				break
			end
			local before = first > 1 and isWordChar(text, charStart(text, first - 1))
			local after = isWordChar(text, last + 1)
			out[#out + 1] = text:sub(from, first - 1)
			out[#out + 1] = (before or after) and form or token
			from = last + 1
		end
		out[#out + 1] = text:sub(from)
		text = table.concat(out)
	end
	return text
end

-- The words that name the player: { name, races..., classes... }
function Recorder.PlayerWords()
	local words = { N = {}, R = {}, C = {} }
	words.N[1] = UnitName("player")
	local race = UnitRace("player")
	words.R[1] = race
	local class, classFile = UnitClass("player")
	words.C[1] = class
	for _, names in ipairs({ _G.LOCALIZED_CLASS_NAMES_MALE, _G.LOCALIZED_CLASS_NAMES_FEMALE }) do
		if type(names) == "table" and classFile and names[classFile] then
			words.C[#words.C + 1] = names[classFile]
		end
	end
	return words
end

-- text without the player in it (pure: words from Recorder.PlayerWords)
function Recorder.Anonymize(text, words)
	if type(text) ~= "string" or not Recorder.Readable(text) or text == "" then
		return nil -- none, or secret (inside an instance, #591)
	end
	for _, token in ipairs({ "N", "R", "C" }) do
		local list = words[token] or {}
		-- longer words first: "Elfa de sangre" before "Elfa"
		table.sort(list, function(a, b)
			return #a > #b
		end)
		for _, word in ipairs(list) do
			text = replaceWord(text, word, "$" .. token)
		end
	end
	return text
end

-- What an objective asks for, without the player's progress: "Trozo de carne
-- de jabalí: 3/4" and "3/4 Boar Meat" are "Trozo de carne de jabalí" and
-- "Boar Meat"; nil when nothing is left (" : 0/8": the item's name had not
-- loaded yet)
function Recorder.ObjectiveText(text)
	if type(text) ~= "string" then
		return nil
	end
	text = text:gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", ""):gsub("^%s*%d+%s*/%s*%d+%s+", "")
	text = text:gsub("%s*:?%s*%(?%d+%s*%%%)?%s*$", "")
	text = strtrim(text)
	return text ~= "" and text or nil
end

-- Reading the game ---------------------------------------------------------

local function call(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	return fn(...)
end

-- The items of a part of the quest window ("reward", "choice", "required")
local function windowItems(what, count)
	local list = {}
	for i = 1, count or 0 do
		local _, _, amount, _, _, itemID = GetQuestItemInfo(what, i)
		if not itemID and GetQuestItemLink then
			local link = GetQuestItemLink(what, i)
			itemID = link and tonumber(link:match("|Hitem:(%d+)"))
		end
		if itemID and itemID > 0 then
			list[#list + 1] = { id = itemID, count = amount or 1 }
		end
	end
	return #list > 0 and list or nil
end

local function rewardSpells(questID)
	local info = C_QuestInfoSystem
	local spells = info and call(info.GetQuestRewardSpells, questID)
	local list = {}
	for _, spellID in ipairs(type(spells) == "table" and spells or {}) do
		if type(spellID) == "number" and spellID > 0 then
			list[#list + 1] = spellID
		end
	end
	return #list > 0 and list or nil
end

local function positive(value)
	return type(value) == "number" and value > 0 and value or nil
end

-- The name of an item by its ID, when the client knows it (Forever has no
-- GetItemInfo)
local function itemName(itemID)
	local item = C_Item
	local ok, name = pcall(call, item and item.GetItemNameByID, itemID)
	return ok and type(name) == "string" and name ~= "" and name or nil
end

local function guidOfWindowRaw()
	return UnitGUID("questnpc") or UnitGUID("npc")
end

-- Who the quest window is with: an NPC or an object where the player stands
-- (with its name), or the bag item that started it (with its name, no place)
function Recorder.QuestWho(itemID)
	if positive(itemID) then
		return { kind = "item", id = itemID, name = itemName(itemID) }
	end
	local kind, id, spawn = Recorder.ParseGUID(guidOfWindowRaw())
	if not id then
		return nil
	end
	local mapID, x, y = Recorder.Where()
	local who = { id = id, map = mapID, x = mapID and round(x), y = mapID and round(y) }
	if kind == "Creature" then
		who.kind, who.spawn = "npc", spawn
	elseif kind == "GameObject" then
		who.kind = "object"
	else
		return nil
	end
	who.name = Recorder.Readable(UnitName("questnpc") or UnitName("npc"))
	return who
end

-- The quest window's unit's GUID, or nil when the game keeps it secret (a
-- quest shared by a player inside an instance, #591): compared as text after
local function guidOfWindow()
	return Recorder.Readable(UnitGUID("questnpc") or UnitGUID("npc"))
end

local function base(step, questID, title)
	local sex = UnitSex("player")
	return { id = questID, step = step, title = Recorder.Readable(title), locale = GetLocale(), sex = (sex == 2 or sex == 3) and sex or nil,
		at = time() }
end

-- The quest just handed in, to know the next one: { id, guid, time }
local lastTurnIn
-- The quests handed in this session: offered or asked for again, they repeat
local handedIn = {}

function Recorder.RecordOffer(itemID)
	local questID = GetQuestID()
	if not positive(questID) then
		return nil
	end
	local words = Recorder.PlayerWords()
	local record = base("offer", questID, GetTitleText())
	record.text = Recorder.Anonymize(GetQuestText(), words)
	record.objective = Recorder.Anonymize(GetObjectiveText(), words)
	record.money, record.xp = positive(GetRewardMoney()), positive(GetRewardXP())
	record.rewards = windowItems("reward", GetNumQuestRewards())
	record.choices = windowItems("choice", GetNumQuestChoices())
	record.spells = rewardSpells(questID)
	record.who = Recorder.QuestWho(itemID)
	record.repeatable = handedIn[questID]
	local guid = guidOfWindow()
	if lastTurnIn and not lastTurnIn.pending and lastTurnIn.guid == guid and lastTurnIn.id ~= questID
		and GetTime() - lastTurnIn.time <= Recorder.NEXT_WINDOW then
		record.follows = lastTurnIn.id
	end
	return Recorder.Tell("quest", record)
end

-- The items of a part of a quest in the log ("reward", "choice"): the quest
-- is selected, and its ID given too, for clients that ask for it
local function logItems(count, info, questID)
	local list = {}
	for i = 1, count or 0 do
		local _, _, amount, _, _, itemID = call(info, i, questID)
		if positive(itemID) then
			list[#list + 1] = { id = itemID, count = amount or 1 }
		end
	end
	return #list > 0 and list or nil
end

-- What the quest log says a quest gives, where the client can tell it
local function logRewards(record, questID)
	record.money = positive(call(GetQuestLogRewardMoney, questID))
	record.xp = positive(call(GetQuestLogRewardXP, questID))
	record.rewards = logItems(call(GetNumQuestLogRewards, questID), GetQuestLogRewardInfo, questID)
	record.choices = logItems(call(GetNumQuestLogChoices, questID), GetQuestLogChoiceInfo, questID)
	record.spells = rewardSpells(questID)
end

-- The quest log's text of a quest (and its rewards, when rewards), keeping the
-- quest selected in the log
local function logText(questID, index, record, rewards)
	local log = C_QuestLog
	if not (GetQuestLogQuestText and log.SetSelectedQuest) then
		return nil
	end
	local old = call(log.GetSelectedQuest)
	ns.SelectQuest(questID)
	local text, objective = GetQuestLogQuestText(index)
	if rewards then
		logRewards(record, questID)
	end
	ns.SelectQuest(old or 0)
	return text, objective
end

-- The quest log's objectives of a quest, and whether one had no text yet
local function objectivesOf(questID, words)
	local list, missing = {}, false
	for _, objective in ipairs(call(C_QuestLog.GetQuestObjectives, questID) or {}) do
		local text = Recorder.Anonymize(Recorder.ObjectiveText(objective.text), words)
		missing = missing or not text
		list[#list + 1] = { type = objective.type, amount = objective.numRequired, text = text }
	end
	return #list > 0 and list or nil, missing
end

-- again: the second look, a moment later, for the objectives' texts. fromLog: a
-- quest already in the log when the recorder started (scan, with the rewards
-- the log gives: no quest window told them)
-- The quest log's heading above an entry (its zone or its dungeon's name)
function Recorder.LogHeader(index)
	local log = C_QuestLog
	for i = index - 1, 1, -1 do
		local info = call(log.GetInfo, i)
		if info and info.isHeader then
			return info.title ~= "" and info.title or nil
		end
	end
	return nil
end

function Recorder.RecordAccept(questID, again, fromLog)
	local log = C_QuestLog
	local index = positive(questID) and log and call(log.GetLogIndexForQuestID, questID)
	local info = index and call(log.GetInfo, index)
	if not info then
		return nil
	end
	local words = Recorder.PlayerWords()
	local record = base("accept", questID, info.title)
	record.level = positive(info.level)
	record.group = positive(info.suggestedGroup)
	record.frequency = positive(info.frequency)
	local tag = call(log.GetQuestTagInfo, questID)
	if type(tag) == "table" then
		record.tag = positive(tag.tagID)
		record.elite = tag.isElite and true or nil
		record.dungeon = DUNGEON_TAGS[tag.tagID] or nil
		record.raid = RAID_TAGS[tag.tagID] or nil
	end
	record.timed = positive(call(log.GetTimeAllowed, questID)) and true or nil
	record.repeatable = call(log.IsRepeatableQuest, questID) and true or nil
	local missing
	record.objectives, missing = objectivesOf(questID, words)
	local text, objective = logText(questID, index, record, fromLog)
	record.text = Recorder.Anonymize(text, words)
	record.objective = Recorder.Anonymize(objective, words)
	record.scan = fromLog and true or nil
	record.header = Recorder.LogHeader(index)
	local faction = UnitFactionGroup and UnitFactionGroup("player")
	record.faction = (faction == "Alliance" or faction == "Horde") and faction or nil
	if missing and not again then
		C_Timer.After(Recorder.OBJECTIVES_AGAIN, function()
			if Recorder.IsRunning() then
				Recorder.RecordAccept(questID, true)
			end
		end)
	end
	return Recorder.Tell("quest", record)
end

function Recorder.RecordProgress()
	local questID = GetQuestID()
	if not positive(questID) then
		return nil
	end
	local record = base("progress", questID, GetTitleText())
	record.progress = Recorder.Anonymize(GetProgressText(), Recorder.PlayerWords())
	record.required = windowItems("required", GetNumQuestItems())
	record.requiredMoney = positive(GetQuestMoneyToGet())
	record.who = Recorder.QuestWho()
	local log = C_QuestLog
	if log and log.GetLogIndexForQuestID and not log.GetLogIndexForQuestID(questID) then
		record.direct = true
	end
	record.repeatable = handedIn[questID]
	if Recorder.NoteRequired then -- the loot knows these items are asked for (Core/RecorderLoot.lua)
		Recorder.NoteRequired(questID, record.required)
	end
	return Recorder.Tell("quest", record)
end

function Recorder.RecordComplete()
	local questID = GetQuestID()
	if not positive(questID) then
		return nil
	end
	local record = base("complete", questID, GetTitleText())
	record.completion = Recorder.Anonymize(GetRewardText(), Recorder.PlayerWords())
	record.money, record.xp = positive(GetRewardMoney()), positive(GetRewardXP())
	record.rewards = windowItems("reward", GetNumQuestRewards())
	record.choices = windowItems("choice", GetNumQuestChoices())
	record.spells = rewardSpells(questID)
	record.who = Recorder.QuestWho()
	lastTurnIn = { id = questID, guid = guidOfWindow(), time = GetTime(), pending = true }
	return Recorder.Tell("quest", record)
end

-- Only a quest really handed in can have a next one
function Recorder.TurnedIn(questID)
	if positive(questID) then
		handedIn[questID] = true
	end
	if lastTurnIn and lastTurnIn.id == questID then
		lastTurnIn.pending, lastTurnIn.time = nil, GetTime()
	end
end

-- The quests an NPC's gossip window lists: the ones it offers and the ones of
-- the player's log it takes
function Recorder.RecordGossipQuests()
	local gossip = C_GossipInfo
	if not gossip or UnitIsGhost("player") then
		return
	end
	local who = Recorder.QuestWho()
	if not (who and who.kind == "npc") then
		return
	end
	for _, quest in ipairs(call(gossip.GetAvailableQuests) or {}) do
		if positive(quest.questID) then
			local record = base("listed", quest.questID, quest.title)
			record.level = positive(quest.questLevel)
			record.frequency = positive(quest.frequency)
			record.repeatable = quest.repeatable and true or nil
			record.who = who
			Recorder.Tell("quest", record)
		end
	end
	for _, quest in ipairs(call(gossip.GetActiveQuests) or {}) do
		if positive(quest.questID) then
			local record = base("active", quest.questID, quest.title)
			record.who = who
			Recorder.Tell("quest", record)
		end
	end
end

-- The quest greeting: an NPC with several quests and no gossip
function Recorder.RecordGreetingQuests()
	local who = Recorder.QuestWho()
	if not (who and who.kind) then
		return
	end
	for i = 1, call(GetNumAvailableQuests) or 0 do
		local _, frequency, repeatable, _, questID = call(GetAvailableQuestInfo, i)
		if positive(questID) then
			local record = base("listed", questID, call(GetAvailableTitle, i))
			record.level = positive(call(GetAvailableLevel, i))
			record.frequency = positive(frequency)
			record.repeatable = repeatable and true or nil
			record.who = who
			Recorder.Tell("quest", record)
		end
	end
	for i = 1, call(GetNumActiveQuests) or 0 do
		local questID = call(GetActiveQuestID, i)
		if positive(questID) then
			local record = base("active", questID, call(GetActiveTitle, i))
			record.who = who
			Recorder.Tell("quest", record)
		end
	end
end

-- The quests already in the log: taken before the recorder ran (before
-- MapScout was installed, or before contributing). Each one is told as if just
-- accepted (scan = true): no giver nor place, and no chat line. Returns how
-- many were told.
function Recorder.RecordLog()
	local log = C_QuestLog
	local told = 0
	for index = 1, (log and call(log.GetNumQuestLogEntries)) or 0 do
		local info = call(log.GetInfo, index)
		if info and not info.isHeader and not info.isHidden and positive(info.questID)
			and Recorder.RecordAccept(info.questID, nil, true) then
			told = told + 1
		end
	end
	return told
end

-- The IDs of the quests in the player's log now, sorted (empty when it has
-- none or has not loaded yet)
function Recorder.LogQuests()
	local log = C_QuestLog
	local list = {}
	for index = 1, (log and call(log.GetNumQuestLogEntries)) or 0 do
		local info = call(log.GetInfo, index)
		if info and not info.isHeader and not info.isHidden and positive(info.questID) then
			list[#list + 1] = info.questID
		end
	end
	table.sort(list)
	return list
end

-- When the recorder starts (logging in, or contributing or the harvest turned
-- on), the log is read once the game has loaded it: at the first
-- QUEST_LOG_UPDATE or SCAN_DELAY seconds later, whichever comes first, and
-- never in combat. An empty log may not have loaded yet: it waits for the next
-- QUEST_LOG_UPDATE.
Recorder.SCAN_DELAY = 3
local scanWanted

local function stopWaiting()
	ns.UnregisterEvent("QUEST_LOG_UPDATE", "RecorderScan")
	ns.UnregisterEvent("PLAYER_REGEN_ENABLED", "RecorderScan")
end

local function scan()
	if not scanWanted then
		return
	end
	if not Recorder.IsRunning() then
		scanWanted = nil
		stopWaiting()
		return
	end
	if InCombatLockdown() then
		ns.RegisterEvent("PLAYER_REGEN_ENABLED", "RecorderScan", scan)
		return
	end
	ns.UnregisterEvent("PLAYER_REGEN_ENABLED", "RecorderScan")
	if ((C_QuestLog and call(C_QuestLog.GetNumQuestLogEntries)) or 0) == 0 then
		return -- maybe not loaded yet
	end
	scanWanted = nil
	stopWaiting()
	Recorder.RecordLog()
end

function Recorder.WantScan()
	if scanWanted then
		return
	end
	scanWanted = true
	ns.RegisterEvent("QUEST_LOG_UPDATE", "RecorderScan", scan)
	C_Timer.After(Recorder.SCAN_DELAY, scan)
end

Recorder.OnStart(function() Recorder.WantScan() end)

Recorder.Listen("GOSSIP_SHOW", function() Recorder.RecordGossipQuests() end)
Recorder.Listen("QUEST_GREETING", function() Recorder.RecordGreetingQuests() end)
Recorder.Listen("QUEST_DETAIL", function(_, itemID) Recorder.RecordOffer(itemID) end)
Recorder.Listen("QUEST_ACCEPTED", function(_, a, b)
	local record = Recorder.RecordAccept(b or a)
	Recorder.NoteAccepted(b or a, record and record.title)
end)
Recorder.Listen("QUEST_PROGRESS", function() Recorder.RecordProgress() end)
Recorder.Listen("QUEST_COMPLETE", function()
	local record = Recorder.RecordComplete()
	Recorder.NoteRewards(record)
end)
Recorder.Listen("QUEST_TURNED_IN", function(_, questID) Recorder.TurnedIn(questID) end)

-- Items given on accepting a quest (#238) -----------------------------------
-- Checked in Forever's client (#238): the item comes with a chat line
-- "Recibes: [item]" (LOOT_ITEM_PUSHED_SELF, "... x5" with
-- LOOT_ITEM_PUSHED_SELF_MULTIPLE), about 0.3 s before QUEST_ACCEPTED. The same
-- line tells a quest's rewards and an item bought; loot says "Recibes botín:"
-- (LOOT_ITEM_SELF) and is never taken. So an item received counts for a
-- quest when it comes within PROVIDED_WINDOW seconds of accepting it, and not
-- while a merchant, trade or mail window is open, nor while a quest's reward
-- window is (or from that quest's rewards a moment later). ITEM_PUSH and
-- BAG_UPDATE say nothing of the item (only the bag and icon), and the item is
-- not in the bags yet when the line comes. A delivery's item is not an
-- objective of the quest (its objective is of type "log"), but the game
-- makes it a quest item (class 12): only such items, or one a quest of the
-- log asks for, are kept. The amount is the line's, not the bags'.

Recorder.PROVIDED_WINDOW = 3 -- seconds around QUEST_ACCEPTED
Recorder.QUEST_ITEM_CLASS = 12 -- Enum.ItemClass.Questitem

-- A Lua pattern of one of the game's chat formats ("Recibes: %s x%d" ->
-- "^Recibes: (.+) x(%d+)$")
function Recorder.FormatPattern(format)
	if type(format) ~= "string" or format == "" then
		return nil
	end
	local pattern = format:gsub("%%s", "\1"):gsub("%%d", "\2"):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
	return "^" .. pattern:gsub("\1", "(.+)"):gsub("\2", "(%%d+)") .. "$"
end

-- The item a chat line says the player received (pure: single and multiple
-- are the game's formats, LOOT_ITEM_PUSHED_SELF and its _MULTIPLE): its ID,
-- count and name, or nil when the line is something else (loot, money, someone
-- else's)
function Recorder.ReceivedItem(text, single, multiple)
	if type(text) ~= "string" then
		return nil
	end
	local link, count
	local pattern = Recorder.FormatPattern(multiple)
	if pattern then
		link, count = text:match(pattern)
	end
	pattern = not link and Recorder.FormatPattern(single)
	if pattern then
		link = text:match(pattern)
	end
	local id = link and tonumber(link:match("|Hitem:(%d+)"))
	if not id or id <= 0 then
		return nil
	end
	return id, tonumber(count) or 1, link:match("|h%[(.-)%]|h")
end

-- Items received lately: { id, count, name, time, quest }, quest once a quest
-- took it
local received = {}
-- Windows that give items with the same chat line: merchant, trade, mail;
-- and the quest reward window ("reward")
local busy = {}
-- The last quest reward window's items: { items = { [id] = true }, time }
local lastRewards

local function forget(now)
	for i = #received, 1, -1 do
		if now - received[i].time > 2 * Recorder.PROVIDED_WINDOW then
			table.remove(received, i)
		end
	end
end

function Recorder.NoteRewards(record)
	busy.reward = true
	local items = {}
	for _, list in ipairs({ record and record.rewards or {}, record and record.choices or {} }) do
		for _, item in ipairs(list) do
			items[item.id] = true
		end
	end
	lastRewards = { items = items, time = GetTime() }
end

function Recorder.NoteReceived(text)
	local id, count, name = Recorder.ReceivedItem(text, _G.LOOT_ITEM_PUSHED_SELF, _G.LOOT_ITEM_PUSHED_SELF_MULTIPLE)
	if not id or next(busy) then
		return nil
	end
	local now = GetTime()
	if lastRewards and lastRewards.items[id] and now - lastRewards.time <= Recorder.NEXT_WINDOW then
		return nil
	end
	forget(now)
	local entry = { id = id, count = count, name = name, time = now }
	received[#received + 1] = entry
	return entry
end

-- The item's class, where the client can tell it without loading it
local function itemClass(id)
	local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	if type(fn) ~= "function" then
		return nil
	end
	local ok, _, _, _, _, _, classID = pcall(fn, id)
	return ok and classID or nil
end

-- Whether an item received on accepting a quest is kept: a quest item, or one
-- a quest of the log asks for (wanted from Recorder.QuestItemsWanted)
function Recorder.IsQuestGiven(id, name, wanted)
	if itemClass(id) == Recorder.QUEST_ITEM_CLASS then
		return true
	end
	return wanted ~= nil and Recorder.QuestsAsking(wanted, id, name) ~= nil
end

-- The items received for a quest accepted at time: the ones before it that no
-- quest took yet, and with after, the ones after it too (an item belongs to
-- the next accept, if one comes)
local function take(questID, time, after)
	local list = {}
	for _, entry in ipairs(received) do
		local before = entry.time <= time and time - entry.time <= Recorder.PROVIDED_WINDOW
		local later = after and entry.time > time and entry.time - time <= Recorder.PROVIDED_WINDOW
		if not entry.quest and (before or later) then
			entry.quest = questID
		end
		if entry.quest == questID then
			list[#list + 1] = entry
		end
	end
	return list
end

-- Tells what the player received on accepting the quest, PROVIDED_WINDOW
-- seconds later (an item may come after QUEST_ACCEPTED too): a "provided"
-- step, only when something is kept
function Recorder.NoteAccepted(questID, title)
	if not positive(questID) then
		return
	end
	local time = GetTime()
	forget(time)
	take(questID, time, false)
	C_Timer.After(Recorder.PROVIDED_WINDOW, function()
		if not Recorder.IsRunning() then
			return
		end
		local wanted = Recorder.QuestItemsWanted and Recorder.QuestItemsWanted()
		local counts, order = {}, {}
		for _, entry in ipairs(take(questID, time, true)) do
			if Recorder.IsQuestGiven(entry.id, entry.name, wanted) then
				if not counts[entry.id] then
					order[#order + 1] = entry.id
				end
				counts[entry.id] = (counts[entry.id] or 0) + entry.count
			end
		end
		if #order == 0 then
			return
		end
		local record = base("provided", questID, title)
		record.provided = {}
		for i, id in ipairs(order) do
			record.provided[i] = { id = id, count = counts[id] }
		end
		Recorder.Tell("quest", record)
	end)
end

Recorder.Listen("CHAT_MSG_LOOT", function(_, text) Recorder.NoteReceived(text) end)
Recorder.Listen("QUEST_FINISHED", function() busy.reward = nil end)
for open, close in pairs({ MERCHANT_SHOW = "MERCHANT_CLOSED", TRADE_SHOW = "TRADE_CLOSED", MAIL_SHOW = "MAIL_CLOSED" }) do
	Recorder.Listen(open, function() busy[open] = true end)
	Recorder.Listen(close, function() busy[open] = nil end)
end
Recorder.OnStart(function()
	busy, received = {}, {}
end)

-- Keeping quests (pure, for whoever stores them) ---------------------------

-- What a quest record keeps, by step; a field already known is not changed
Recorder.QUEST_FIELDS = {
	"title", "locale", "text", "objective", "progress", "completion", "money", "xp", "rewards", "choices",
	"spells", "required", "requiredMoney", "level", "group", "frequency", "tag", "elite", "dungeon", "raid",
	"timed", "repeatable", "objectives", "provided", "header",
}

-- The texts that may change with the character's sex
Recorder.QUEST_TEXTS = { text = true, objective = true, progress = true, completion = true }

-- Who a step names: the giver or the ender
local ROLES = { offer = "givers", listed = "givers", progress = "enders", complete = "enders", active = "enders" }

-- "npc:264943", "object:1561", "item:6766"
local function whoKey(who)
	return who.kind .. ":" .. tostring(who.id)
end

-- Adds a "quest" record to quests (quest ID -> what is known of it). Only what
-- was missing is added: a field, a giver or ender, or a new place of one.
-- givers and enders are { [whoKey] = { kind, id, name, seen = { { map, x, y,
-- spawn }, ... } } }. sexes says the sex of the character each text was seen
-- by ({ text = 2 }), and other has a text as a character of the other sex saw
-- it, when it differed ({ text = "Hola, chica." }). A quest offered right after another was handed in to
-- the same NPC is that one's next. Returns the quest's entry and what was new
-- ({ quest = true, giver = who, ender = who, place = true, fields = true }), or
-- nil when nothing was.
-- factions has the factions of the characters who had it ({ Alliance = true }).
-- A quest read from the log (record.scan) adds to one already known only its
-- header and its faction, when they were missing (#743).
function Recorder.AddQuest(quests, record)
	local entry = quests[record.id]
	if entry and record.scan then
		local added
		if entry.header == nil and record.header then
			entry.header, added = record.header, true
		end
		if record.faction and not (entry.factions and entry.factions[record.faction]) then
			entry.factions = entry.factions or {}
			entry.factions[record.faction], added = true, true
		end
		return entry, added and { fields = true } or nil
	end
	local new = {}
	if not entry then
		entry = { id = record.id }
		quests[record.id] = entry
		new.quest = true
	end
	for _, field in ipairs(Recorder.QUEST_FIELDS) do
		local value = record[field]
		if entry[field] == nil and value ~= nil then
			entry[field] = value
			new.fields = true
			if Recorder.QUEST_TEXTS[field] and record.sex then
				entry.sexes = entry.sexes or {}
				entry.sexes[field] = record.sex
			end
		elseif Recorder.QUEST_TEXTS[field] and value ~= nil and value ~= entry[field] and record.sex
			and entry.sexes and entry.sexes[field] and entry.sexes[field] ~= record.sex
			and not (entry.other and entry.other[field]) then
			-- the same text seen by a character of the other sex
			entry.other = entry.other or {}
			entry.other[field] = value
			new.fields = true
		end
	end
	if record.faction and not (entry.factions and entry.factions[record.faction]) then
		entry.factions = entry.factions or {}
		entry.factions[record.faction] = true
		new.fields = true
	end
	-- an objective's text that was missing (its item's name had not loaded)
	if entry.objectives ~= record.objectives then
		for i, objective in ipairs(record.objectives or {}) do
			local known = entry.objectives[i]
			if known and not known.text and objective.text then
				known.text = objective.text
				new.fields = true
			end
		end
	end
	local who = record.who
	if who and who.kind then
		for _, role in ipairs({ ROLES[record.step], record.direct and "givers" or nil }) do
			entry[role] = entry[role] or {}
			local key = whoKey(who)
			local known = entry[role][key]
			if not known then
				known = { kind = who.kind, id = who.id, name = who.name }
				entry[role][key] = known
				new[role == "givers" and "giver" or "ender"] = who
			end
			known.name = known.name or who.name
			if who.map then
				local before = #(known.seen or {})
				Recorder.AddSighting(known, who.map, who.x, who.y, who.spawn)
				if #known.seen > before and before > 0 then
					new.place = true
				end
			end
		end
	end
	if record.follows and quests[record.follows] and not quests[record.follows].next then
		quests[record.follows].next = record.id
		new.fields = true
	end
	if next(new) == nil then
		return entry, nil
	end
	return entry, new
end
