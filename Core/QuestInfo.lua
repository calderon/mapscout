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
