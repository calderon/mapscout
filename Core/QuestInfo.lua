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

local function call(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, a, b, c, d, e, f = pcall(fn, ...)
	if ok then
		return a, b, c, d, e, f
	end
end

local function positive(value)
	return type(value) == "number" and value > 0 and value or nil
end

-- From the game's server (#627) ------------------------------------------------
-- For a quest not in the log, once the client has loaded it
-- (C_QuestLog.RequestLoadQuestByID), the game gives: its objective in a
-- line (the quest link's tooltip, as a quest linked in the chat shows it),
-- its money and XP, its level and whether it is elite. Never its item
-- rewards nor its long description. Seen in Forever on 22/12/2026.

-- The objective line of a quest link's tooltip lines (title, blank, the
-- objective, blank, "Requirements:" ...), or nil. Pure.
function QuestInfo.TooltipObjective(lines)
	for i = 2, #lines do
		local text = lines[i]
		if type(text) == "string" and text:match("%S") then
			return text -- the first line after the title with words
		end
	end
	return nil
end

-- What the game gives for a quest now: { objective, money, xp, level, elite },
-- or nil when it hasn't loaded it yet
function QuestInfo.FromServer(questID)
	local log = C_QuestLog
	if not (log and call(log.GetTitleForQuestID, questID)) then
		return nil
	end
	local found = {}
	local tip = C_TooltipInfo and call(C_TooltipInfo.GetHyperlink, "quest:" .. questID)
	if type(tip) == "table" and type(tip.lines) == "table" then
		local lines = {}
		for i, line in ipairs(tip.lines) do
			lines[i] = type(line) == "table" and line.leftText or nil
		end
		found.objective = QuestInfo.TooltipObjective(lines)
	end
	if call(rawget(_G, "HaveQuestRewardData"), questID) ~= false then
		found.money = positive(call(rawget(_G, "GetQuestLogRewardMoney"), questID))
		found.xp = positive(call(rawget(_G, "GetQuestLogRewardXP"), questID))
	end
	found.level = positive(call(log.GetQuestDifficultyLevel, questID))
	local tag = call(log.GetQuestTagInfo, questID)
	found.elite = type(tag) == "table" and tag.tagID == 1 or nil
	return found
end

-- What the server gives, added where info lacks it (info.server: it was
-- asked; info.waiting: still to come, the window draws it again then).
-- Only for a quest we know little of: no objective and no text.
function QuestInfo.AddServer(info)
	if info.fromLog or info.objective or info.text then
		return info
	end
	local found = QuestInfo.FromServer(info.questID)
	if not found then
		local log = C_QuestLog
		call(log and log.RequestLoadQuestByID, info.questID)
		info.waiting = true
		return info
	end
	info.waiting = nil
	local used = false
	for _, field in ipairs({ "objective", "money", "xp", "level" }) do
		if info[field] == nil and found[field] then
			info[field], used = found[field], true
		end
	end
	info.elite = info.elite or found.elite
	if used then
		info.known = true
	end
	return info
end

-- Quest chains (#605) --------------------------------------------------------

QuestInfo.CHAIN_MAX = 30 -- most steps followed each way (a loop in the data stops sooner)

-- The quests whose next is each quest in our pack: { [questID] = { id, ... } },
-- made once per pack table
local earlierOf = setmetatable({}, { __mode = "k" })
local function packEarlier(data)
	local quests = data and data.quests
	if type(quests) ~= "table" then
		return {}
	end
	local found = earlierOf[quests]
	if not found then
		found = {}
		for id, entry in pairs(quests) do
			local nextID = type(entry) == "table" and entry.next
			if type(nextID) == "number" then
				found[nextID] = found[nextID] or {}
				table.insert(found[nextID], id)
			end
		end
		for _, list in pairs(found) do
			table.sort(list)
		end
		earlierOf[quests] = found
	end
	return found
end

local function idList(list)
	local out = {}
	for _, id in ipairs(type(list) == "table" and list or {}) do
		if type(id) == "number" and id > 0 then
			out[#out + 1] = id
		end
	end
	return out
end

-- A quest's links: before = { questIDs } (those that lead to it), after =
-- questID (the next one). Our pack first, each side on its own; another
-- source ({ before, after }, API/Lookups.lua "questChain") only where ours
-- says nothing. Pure: data is the pack's category table, other(questID)
-- the other source's answer.
function QuestInfo.Links(questID, data, other)
	local entry = data and data.quests and data.quests[questID]
	local before = idList(packEarlier(data)[questID])
	local after = type(entry) == "table" and type(entry.next) == "number" and entry.next or nil
	if #before == 0 or not after then
		local theirs = other and other(questID)
		if type(theirs) == "table" then
			if #before == 0 then
				before = idList(theirs.before)
			end
			if not after and type(theirs.after) == "number" and theirs.after > 0 then
				after = theirs.after
			end
		end
	end
	return before, after
end

-- A quest's chain in order: { { questID, ... }, ... } (one step each; a step
-- with several quests: all those that lead to the next), and the current
-- quest's step; nil when it has no known earlier or next quest. Earlier
-- steps go back from every quest of a step; later ones follow the next
-- quest. Each quest once. Pure: links(questID) -> before, after.
function QuestInfo.Chain(questID, links)
	local seen = { [questID] = true }
	local steps = { { questID } }
	local layer = { questID }
	for _ = 1, QuestInfo.CHAIN_MAX do
		local earlier = {}
		for _, id in ipairs(layer) do
			for _, before in ipairs((links(id))) do
				if not seen[before] then
					seen[before] = true
					earlier[#earlier + 1] = before
				end
			end
		end
		if #earlier == 0 then
			break
		end
		table.sort(earlier)
		table.insert(steps, 1, earlier)
		layer = earlier
	end
	local current = #steps
	local id = questID
	for _ = 1, QuestInfo.CHAIN_MAX do
		local _, after = links(id)
		if not after or seen[after] then
			break
		end
		seen[after] = true
		steps[#steps + 1] = { after }
		id = after
	end
	if #steps == 1 then
		return nil
	end
	return steps, current
end

-- Where the character is with a quest: "done", "log" (in their quest log)
-- or nil
function QuestInfo.State(questID)
	local log = C_QuestLog
	if log and call(log.IsQuestFlaggedCompleted, questID) == true then
		return "done"
	end
	if log and call(log.GetLogIndexForQuestID, questID) then
		return "log"
	end
	return nil
end

local RANK = { done = 3, log = 2 }

-- A step of a chain as the card shows it (#667): one quest per title
-- (breadcrumbs often share theirs; the current one, else the done one, else
-- the one in the log stays), and in an earlier step the quests not done
-- marked "todo", unless another of the step is done or in the log (the way
-- they took). Pure.
function QuestInfo.TidyStep(step, earlier)
	local kept, byTitle, taken = {}, {}, false
	for _, quest in ipairs(step) do
		taken = taken or RANK[quest.state] ~= nil
		local title = quest.title or quest.id
		local other = byTitle[title]
		if not other then
			byTitle[title] = quest
			kept[#kept + 1] = quest
		elseif not other.current and (quest.current or (RANK[quest.state] or 0) > (RANK[other.state] or 0)) then
			for k, each in ipairs(kept) do
				if each == other then
					kept[k] = quest
				end
			end
			byTitle[title] = quest
		end
	end
	if earlier and not taken then
		for _, quest in ipairs(kept) do
			quest.state = quest.state or "todo"
		end
	end
	return kept
end

-- Whether a connector says the character can't take a quest for their race
-- (the other faction's version) or class ("questBlocked")
function QuestInfo.NotForMe(questID)
	local why = ns.Lookups and ns.Lookups.Ask("questBlocked", questID)
	return type(why) == "table" and (why.reason == "race" or why.reason == "class")
end

-- info.chain: { { { id, title, state, current }, ... }, ... } from the real
-- pack and another source, or nil (no known earlier or next quest); the
-- earlier quests the character hasn't done have state "todo" (#667)
function QuestInfo.AddChain(info, locale)
	local data = ns.Packs and ns.Packs.Get("quests")
	local function other(questID)
		return ns.Lookups and ns.Lookups.Ask("questChain", questID)
	end
	local steps, currentStep = QuestInfo.Chain(info.questID, function(questID)
		return QuestInfo.Links(questID, data, other)
	end)
	info.chain = nil
	if not steps then
		return info
	end
	local chain = {}
	for i, step in ipairs(steps) do
		local quests = {}
		for _, questID in ipairs(step) do
			local current = questID == info.questID
			-- the other faction's or another class's version is left out (#668)
			if current or not QuestInfo.NotForMe(questID) then
				local title = current and info.title or QuestInfo.Get(questID, nil, locale).title
				quests[#quests + 1] = { id = questID, title = title, state = QuestInfo.State(questID),
					current = current or nil }
			end
		end
		if #quests > 0 then
			chain[#chain + 1] = QuestInfo.TidyStep(quests, i < currentStep)
		end
	end
	if #chain < 2 then
		return info
	end
	info.chain = chain
	return info
end

-- The reputation a quest needs (#668) ------------------------------------------

-- The lowest points of each standing, 1 Hated to 8 Exalted, as the game
-- counts them (C_Reputation, checked in Forever on 22/12/2026)
QuestInfo.STANDINGS = { -42000, -6000, -3000, 0, 3000, 9000, 21000, 42000 }

-- The standing (1-8) of so many points
function QuestInfo.Standing(points)
	local standing = 1
	for i, lowest in ipairs(QuestInfo.STANDINGS) do
		if points >= lowest then
			standing = i
		end
	end
	return standing
end

-- A standing's name in the game's language ("Friendly"), or nil
function QuestInfo.StandingName(standing, female)
	local name = "FACTION_STANDING_LABEL" .. standing
	return female and rawget(_G, name .. "_FEMALE") or rawget(_G, name)
end

-- info.reputation: { faction, need, has, mine } (the faction's and the
-- standings' names; has: the character has it) from another source
-- ("questReputation"), or nil. Nothing when the game doesn't know the
-- faction. Only what the game says of this character: nothing is kept.
function QuestInfo.AddReputation(info)
	info.reputation = nil
	local wanted = ns.Lookups and ns.Lookups.Ask("questReputation", info.questID)
	if type(wanted) ~= "table" or type(wanted.faction) ~= "number" or type(wanted.points) ~= "number" then
		return info
	end
	local data = call(C_Reputation and C_Reputation.GetFactionDataByID, wanted.faction)
	if type(data) ~= "table" or type(data.name) ~= "string" or data.name == "" then
		return info
	end
	local female = UnitSex and UnitSex("player") == 3
	local need = QuestInfo.StandingName(QuestInfo.Standing(wanted.points), female)
	if not need then
		return info
	end
	local points = type(data.currentStanding) == "number" and data.currentStanding or nil
	local mine = type(data.reaction) == "number" and data.reaction or (points and QuestInfo.Standing(points))
	info.reputation = {
		faction = data.name,
		need = need,
		has = points ~= nil and points >= wanted.points,
		mine = mine and QuestInfo.StandingName(mine, female) or nil,
	}
	return info
end

-- How long a quest usually takes and how dangerous it is (#678), from what
-- players recorded (Core/RecorderQuestTime.lua, Core/RecorderDeaths.lua):
-- the pack's play = { minutes (median), handins, deaths, players, killer,
-- killerDeaths }. Nothing below PLAY_MIN_PLAYERS different players; below
-- PLAY_FEW_PLAYERS the lines say there is little data. Dangerous: at least
-- DANGER_PER_TEN deaths (with the quest in the log) per 10 hand-ins.
QuestInfo.PLAY_MIN_PLAYERS = 3
QuestInfo.PLAY_FEW_PLAYERS = 10
QuestInfo.DANGER_PER_TEN = 2

-- { minutes, few, dangerous, killer } of a pack entry's play, or nil;
-- killerName: the killer's name in the player's language
function QuestInfo.Play(play, killerName)
	if type(play) ~= "table" or type(play.minutes) ~= "number" or type(play.handins) ~= "number" or play.handins < 1
		or type(play.players) ~= "number" or play.players < QuestInfo.PLAY_MIN_PLAYERS then
		return nil
	end
	local deaths = type(play.deaths) == "number" and play.deaths or 0
	return {
		minutes = math.max(play.minutes, 1),
		few = play.players < QuestInfo.PLAY_FEW_PLAYERS,
		dangerous = deaths * 10 / play.handins >= QuestInfo.DANGER_PER_TEN,
		killer = killerName,
	}
end

-- info.play from our pack (data: its quests category, for the tests)
function QuestInfo.AddPlay(info, locale, data)
	if data == nil then
		data = ns.Packs and ns.Packs.Get("quests")
	end
	local entry = data and data.quests and data.quests[info.questID]
	local play = entry and entry.play
	local killer = type(play) == "table" and play.killer and packName(data, "npc", play.killer, locale or GetLocale())
	info.play = QuestInfo.Play(play, killer or nil)
	return info
end

-- "15 min", "1 h", "1 h 20 min"
function QuestInfo.Duration(minutes)
	local L = ns.L
	if minutes < 60 then
		return L.QUEST_WINDOW_MINUTES:format(minutes)
	end
	local hours, rest = math.floor(minutes / 60), minutes % 60
	return rest == 0 and L.QUEST_WINDOW_HOURS:format(hours) or L.QUEST_WINDOW_HOURS_MINUTES:format(hours, rest)
end

-- The card's lines of info.play: how long (or nil) and how dangerous (or nil)
function QuestInfo.PlayLines(play)
	if not play then
		return nil, nil
	end
	local L = ns.L
	local function few(text)
		return play.few and L.QUEST_WINDOW_FEW_DATA:format(text) or text
	end
	local time = few(L.QUEST_WINDOW_TIME:format(QuestInfo.Duration(play.minutes)))
	local danger
	if play.dangerous then
		danger = few(play.killer and L.QUEST_WINDOW_DANGER_KILLER:format(play.killer) or L.QUEST_WINDOW_DANGER)
	end
	return time, danger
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

-- A quest of the player's log, from the game (live: the objectives carry the
-- player's progress, "Boar Meat: 3/4"), in the same shape as QuestInfo.Get;
-- nil when it is not in the log. The log's text needs the quest selected: it
-- is selected for the reading and the old selection put back (as the game's
-- own quest log does; no frame is touched).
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

