-- MapScout: what is known about a quest, for its details window (#370).
-- Our data pack first (its quests category, recorded in the game); what it
-- lacks, from another source (a connector, through API/Lookups.lua: title,
-- level and objective lines); what nobody knows is left out, and a quest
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

-- Another source's title, level and objective lines, with its name in
-- origin (nil when nobody knows)
local function fromOther(questID)
	local found, source = nil, nil
	if ns.Lookups then
		found, source = ns.Lookups.Ask("questInfo", questID)
	end
	if not (found and (found.title or found.level or found.lines)) then
		return nil
	end
	return { title = found.title, level = found.level, lines = found.lines, origin = source }
end

-- The player's own record of a quest (the contribution mode's, else the
-- harvest's: what they saw in the game, #519), or nil
local function ownRecord(questID)
	local db = ns.db
	for _, store in ipairs({ db and db.contribution, db and db.harvest }) do
		local record = store and store.quests and store.quests[questID]
		if type(record) == "table" then
			return record
		end
	end
	return nil
end
QuestInfo.OwnRecord = ownRecord

local SPANISH = { esES = true, esMX = true }
local function sameLanguage(a, b)
	return a == b or (SPANISH[a] and SPANISH[b]) or false
end

local function copyItems(list)
	local out = {}
	for i, item in ipairs(type(list) == "table" and list or {}) do
		out[i] = { id = item.id, count = item.count or 1 }
	end
	return out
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
-- = { { id, count } }, money, xp, origins = { "mapscout", <other source> },
-- known }. name: the result's, when no source has a title. pack and other
-- ({ title, level, lines, origin }, false: none) are for the tests (default:
-- the real ones).
function QuestInfo.Get(questID, name, locale, pack, otherInfo)
	locale = locale or GetLocale()
	local entry
	if pack ~= nil then
		entry = pack[questID]
	else
		entry = packEntry(questID)
	end
	local other
	if otherInfo ~= nil then
		other = otherInfo or nil
	else
		other = fromOther(questID)
	end
	local info = { questID = questID, objectives = {}, rewards = {}, choices = {}, origins = {} }
	local texts = QuestInfo.TextsFor(entry, locale)
	-- what the player saw themselves, when the pack lacks it (#519): its
	-- texts only in their language
	local own = not entry and ownRecord(questID)
	if own then
		info.origins[#info.origins + 1] = own.sent and "learned" or "pending"
		info.level, info.money, info.xp = own.level, own.money, own.xp
		info.rewards, info.choices = copyItems(own.rewards), copyItems(own.choices)
		local same = not own.locale or sameLanguage(own.locale, locale)
		for i, objective in ipairs(type(own.objectives) == "table" and own.objectives or {}) do
			info.objectives[i] = { text = same and objective.text ~= "" and objective.text or nil, amount = objective.amount }
		end
		if same then
			texts = { title = own.title, text = own.text, objective = own.objective, progress = own.progress,
				completion = own.completion }
		else
			info.title = own.title
		end
	end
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
		if not info.title and type(other.title) == "string" then
			info.title, used = other.title, true
		end
		if not info.level and type(other.level) == "number" and other.level > 0 then
			info.level, used = other.level, true
		end
		if not info.objective and type(other.lines) == "table" and #other.lines > 0 then
			info.objective, used = table.concat(other.lines, "\n"), true
		end
		if used then
			info.origins[#info.origins + 1] = other.origin or "other"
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
-- language), then another source's (API/Lookups.lua "questWho"). packData:
-- the pack's category table ({ quests, npcs, objects }); other: that
-- source's answer ({ givers, enders, requiredLevel }). Both nil: none.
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

-- Only the well-made ones of another source's list
local KINDS = { npc = true, object = true, item = true }
local function fromOtherList(list)
	local out = {}
	for _, one in ipairs(type(list) == "table" and list or {}) do
		if type(one) == "table" and type(one.name) == "string" and one.name ~= "" and KINDS[one.kind] then
			out[#out + 1] = { name = one.name, kind = one.kind, id = one.id }
		end
	end
	return out
end

-- The givers or enders of the player's own record ({ [key] = { kind, id,
-- name, seen } }), by name
local function fromOwn(list)
	local out = {}
	for _, one in pairs(type(list) == "table" and list or {}) do
		if type(one) == "table" and type(one.name) == "string" and one.name ~= "" and KINDS[one.kind] then
			out[#out + 1] = { name = one.name, kind = one.kind, id = one.id }
		end
	end
	table.sort(out, function(a, b) return a.name < b.name end)
	return out
end

function QuestInfo.Who(questID, locale, packData, other, own)
	local who = { givers = {}, enders = {} }
	local entry = packData and packData.quests and packData.quests[questID]
	if entry then
		who.givers = fromPack(packData, entry.givers, locale)
		who.enders = fromPack(packData, entry.enders, locale)
	end
	if type(own) == "table" then -- what the player saw, where the pack says nothing (#519)
		if #who.givers == 0 then
			who.givers = fromOwn(own.givers)
		end
		if #who.enders == 0 then
			who.enders = fromOwn(own.enders)
		end
	end
	if type(other) == "table" then
		if #who.givers == 0 then
			who.givers = fromOtherList(other.givers)
		end
		if #who.enders == 0 then
			who.enders = fromOtherList(other.enders)
		end
		local required = other.requiredLevel
		who.requiredLevel = type(required) == "number" and required > 0 and required or nil
	end
	return who
end

-- Who: from the real pack and another source, added to info
local function addWho(info, locale)
	local data = ns.Packs and ns.Packs.Get("quests")
	local other = ns.Lookups and ns.Lookups.Ask("questWho", info.questID)
	local who = QuestInfo.Who(info.questID, locale or GetLocale(), data, other, ownRecord(info.questID))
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
		ns.SelectQuest(questID)
		local text, objective = call(GetQuestLogQuestText, index)
		info.money = positive(call(GetQuestLogRewardMoney, questID))
		info.xp = positive(call(GetQuestLogRewardXP, questID))
		info.rewards = logItems(call(GetNumQuestLogRewards, questID), GetQuestLogRewardInfo, questID)
		info.choices = logItems(call(GetNumQuestLogChoices, questID), GetQuestLogChoiceInfo, questID)
		ns.SelectQuest(old or 0)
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

