-- MapScout: what is known about a quest, for its details window (#370).
-- Our data pack first (its quests category, recorded in the game); what it
-- lacks, from QuestieDB when installed (title, level and objective lines:
-- it has no texts nor rewards); what nobody knows is left out, and a quest
-- nobody knows says so ("No data yet").
-- Texts are the player's language's (es: esES or esMX, whichever was
-- recorded); the rest (level, rewards, money, XP) is the same in any. Texts
-- keep the game's marks for the player ($N, $R, $C, $gmale:female;):
-- QuestInfo.Fill puts the current character in them.

local _, ns = ...

local QuestInfo = {}
ns.QuestInfo = QuestInfo

-- Languages whose texts are the same language
local SAME = { esES = "esMX", esMX = "esES" }

-- The texts of a pack entry in the player's language, or nil
function QuestInfo.TextsFor(entry, locale)
	local texts = entry and entry.texts
	if type(texts) ~= "table" then
		return nil
	end
	return texts[locale] or SAME[locale] and texts[SAME[locale]] or nil
end

local function packEntry(questID)
	local pack = ns.Packs and ns.Packs.Get("quests")
	return pack and pack.quests and pack.quests[questID] or nil
end

-- QuestieDB's title, level and objective lines (nil without it)
local function questie(questID)
	local DB = ns.QuestieAdapter and ns.QuestieAdapter.db
	local Q = DB and DB.Quest
	if not (Q and Q.name) then
		return nil
	end
	local function read(field)
		local ok, value = pcall(Q[field], questID)
		return ok and value or nil
	end
	local found = { title = read("name"), level = read("questLevel"), lines = read("objectivesText") }
	if not (found.title or found.level or found.lines) then
		return nil
	end
	return found
end

local function copyPairs(list)
	local out = {}
	for i, pair in ipairs(list or {}) do
		out[i] = { id = pair[1], count = pair[2] or 1 }
	end
	return out
end

-- What is known of a quest: { questID, title, level, text, objective,
-- progress, completion, objectives = { { text, amount } }, rewards, choices
-- = { { id, count } }, money, xp, origins = { "mapscout", "questiedb" },
-- known }. name: the result's, when no source has a title. pack and
-- fromQuestie are for the tests (default: the real ones).
function QuestInfo.Get(questID, name, locale, pack, fromQuestie)
	locale = locale or GetLocale()
	local entry
	if pack ~= nil then
		entry = pack[questID]
	else
		entry = packEntry(questID)
	end
	local other
	if fromQuestie ~= nil then
		other = fromQuestie or nil
	else
		other = questie(questID)
	end
	local info = { questID = questID, objectives = {}, rewards = {}, choices = {}, origins = {} }
	local texts = QuestInfo.TextsFor(entry, locale)
	if entry then
		info.origins[#info.origins + 1] = "mapscout"
		info.level, info.money, info.xp = entry.level, entry.money, entry.xp
		info.rewards, info.choices = copyPairs(entry.rewards), copyPairs(entry.choices)
		for i, objective in ipairs(entry.objectives or {}) do
			local text = texts and texts.objectives and texts.objectives[i]
			info.objectives[i] = { text = text ~= "" and text or nil, amount = objective[2] }
		end
	end
	if texts then
		info.title, info.text, info.objective = texts.title, texts.text, texts.objective
		info.progress, info.completion = texts.progress, texts.completion
	end
	if other then
		local used = false
		if not info.title and other.title then
			info.title, used = other.title, true
		end
		if not info.level and other.level and other.level > 0 then
			info.level, used = other.level, true
		end
		if not info.objective and type(other.lines) == "table" and #other.lines > 0 then
			info.objective, used = table.concat(other.lines, "\n"), true
		end
		if used then
			info.origins[#info.origins + 1] = "questiedb"
		end
	end
	info.known = info.text ~= nil or info.objective ~= nil or #info.objectives > 0 or #info.rewards > 0
		or #info.choices > 0 or info.money ~= nil or info.xp ~= nil
	info.title = info.title or name or ("#" .. tostring(questID))
	return info
end

-- Who gives a quest and who takes it back, and the level it needs (#454):
-- { givers = { { name, kind, id } }, enders = { ... }, requiredLevel }.
-- kind: "npc", "object" or "item" (an item that starts it). Our pack first
-- (its quests category: givers, enders and their names in the player's
-- language), then QuestieDB (startedBy, finishedBy, requiredLevel, and its
-- names). packData: the pack's category table ({ quests, npcs, objects });
-- DB: QuestieDB's library. Both nil: none of them.
local function packName(data, kind, id, locale)
	local names = data and data[kind == "object" and "objects" or "npcs"]
	local byLocale = names and names[id]
	if type(byLocale) ~= "table" then
		return nil
	end
	return byLocale[locale] or (SAME[locale] and byLocale[SAME[locale]]) or byLocale.enUS or select(2, next(byLocale))
end

local function fromPack(data, list, locale)
	local out = {}
	for _, pair in ipairs(list or {}) do
		local kind, id = pair[1], pair[2]
		local name = packName(data, kind, id, locale)
		if name then
			out[#out + 1] = { name = name, kind = kind, id = id }
		end
	end
	return out
end

local function fromQuestie(DB, starters)
	local out = {}
	if type(starters) ~= "table" then
		return out
	end
	local kinds = { { "npc", DB.Npc }, { "object", DB.Object }, { "item", DB.Item } }
	for i, kind in ipairs(kinds) do
		local entity = kind[2]
		for _, id in ipairs(type(starters[i]) == "table" and starters[i] or {}) do
			local ok, name = pcall(entity and entity.name or error, id)
			if ok and type(name) == "string" and name ~= "" then
				out[#out + 1] = { name = name, kind = kind[1], id = id }
			end
		end
	end
	return out
end

function QuestInfo.Who(questID, locale, packData, DB)
	local who = { givers = {}, enders = {} }
	local entry = packData and packData.quests and packData.quests[questID]
	if entry then
		who.givers = fromPack(packData, entry.givers, locale)
		who.enders = fromPack(packData, entry.enders, locale)
	end
	local Q = DB and DB.Quest
	if Q then
		local function read(field)
			if type(Q[field]) ~= "function" then
				return nil
			end
			local ok, value = pcall(Q[field], questID)
			return ok and value or nil
		end
		if #who.givers == 0 then
			who.givers = fromQuestie(DB, read("startedBy"))
		end
		if #who.enders == 0 then
			who.enders = fromQuestie(DB, read("finishedBy"))
		end
		local required = read("requiredLevel")
		who.requiredLevel = type(required) == "number" and required > 0 and required or nil
	end
	return who
end

-- Who: from the real pack and QuestieDB, added to info
local function addWho(info, locale)
	local data = ns.Packs and ns.Packs.Get("quests")
	local who = QuestInfo.Who(info.questID, locale or GetLocale(), data, ns.QuestieAdapter and ns.QuestieAdapter.db)
	info.givers, info.enders, info.requiredLevel = who.givers, who.enders, who.requiredLevel
	return info
end
QuestInfo.AddWho = addWho

-- The current character, for Fill: { name, race, class, female }
function QuestInfo.Player()
	return {
		name = UnitName and UnitName("player") or nil,
		race = UnitRace and UnitRace("player") or nil,
		class = UnitClass and UnitClass("player") or nil,
		female = UnitSex and UnitSex("player") == 3 or false,
	}
end

-- A text with the character in it: $N, $R, $C (also $n, $r, $c) and
-- $gmale:female; ($G too). Pure: who from QuestInfo.Player().
function QuestInfo.Fill(text, who)
	if type(text) ~= "string" then
		return text
	end
	text = text:gsub("%$[gG]([^:;]*):([^;]*);", function(male, female)
		return who.female and female or male
	end)
	local words = { n = who.name, r = who.race, c = who.class }
	text = text:gsub("%$([nNrRcC])", function(letter)
		local word = words[letter:lower()]
		return word or ("$" .. letter)
	end)
	return text
end

-- A quest of the player's log, from the game (live: the objectives carry the
-- player's progress, "Boar Meat: 3/4"), in the same shape as QuestInfo.Get;
-- nil when it is not in the log. The log's text needs the quest selected: it
-- is selected for the reading and the old selection put back (as the game's
-- own quest log does; no frame is touched).
local function call(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, a, b, c, d, e, f = pcall(fn, ...)
	if ok then
		return a, b, c, d, e, f
	end
end

local function logItems(count, read, questID)
	local list = {}
	for i = 1, count or 0 do
		local _, _, amount, _, _, itemID = call(read, i, questID)
		if type(itemID) == "number" and itemID > 0 then
			list[#list + 1] = { id = itemID, count = amount or 1 }
		end
	end
	return list
end

local function positive(value)
	return type(value) == "number" and value > 0 and value or nil
end

function QuestInfo.FromLog(questID)
	local log = C_QuestLog
	local index = log and call(log.GetLogIndexForQuestID, questID)
	local entry = index and call(log.GetInfo, index)
	if not entry then
		return nil
	end
	local info = { questID = questID, title = entry.title, level = positive(entry.level), objectives = {},
		origins = {}, known = true, fromLog = true }
	-- The client may not have loaded a quest's rewards yet (it gives none):
	-- ask for them; the panel reads the quest again when they arrive
	if HaveQuestRewardData and call(HaveQuestRewardData, questID) == false then
		info.loading = true
		call(log.RequestLoadQuestByID, questID)
		if C_TaskQuest then
			call(C_TaskQuest.RequestPreloadRewardData, questID)
		end
	end
	if GetQuestLogQuestText and log.SetSelectedQuest then
		local old = call(log.GetSelectedQuest)
		call(log.SetSelectedQuest, questID)
		local text, objective = call(GetQuestLogQuestText, index)
		info.money = positive(call(GetQuestLogRewardMoney, questID))
		info.xp = positive(call(GetQuestLogRewardXP, questID))
		info.rewards = logItems(call(GetNumQuestLogRewards, questID), GetQuestLogRewardInfo, questID)
		info.choices = logItems(call(GetNumQuestLogChoices, questID), GetQuestLogChoiceInfo, questID)
		call(log.SetSelectedQuest, old or 0)
		info.text = text ~= "" and text or nil
		info.objective = objective ~= "" and objective or nil
	end
	info.rewards, info.choices = info.rewards or {}, info.choices or {}
	for _, objective in ipairs(call(log.GetQuestObjectives, questID) or {}) do
		if type(objective.text) == "string" and objective.text ~= "" then
			-- the game's line, with the progress: no amount added
			info.objectives[#info.objectives + 1] = { text = objective.text, done = objective.finished == true }
		end
	end
	info.title = info.title or ("#" .. tostring(questID))
	return info
end

