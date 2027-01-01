-- MapScout: any other quest we know of, found by its title (built-in
-- provider, through MapScoutAPI, #519). The quests of the player's log
-- (Providers/Quests.lua) and the available ones (a connector's) are found
-- already; any other one never was: done, above the player's level, or
-- missing a prerequisite. These are the quests of our data pack (category
-- "quests", recorded in the game), each found by its title in every
-- language the pack has, ranked below the log's and the available ones,
-- one result each (a quest in the log or available is left out here).
-- Its subtitle says why it can't be taken when we know (done; the level it
-- needs, from a connector's answer), else its level. It stands where its
-- giver does: where players talked to it (the pack's npcSpots, #784), else
-- where a connector says that NPC is (API/Lookups.lua "npcSpot"); otherwise
-- it is found but leads nowhere, as a log quest with no place. The player's own quest records add those the pack lacks yet
-- (KnownQuests.SetOwn, from Adapters/Learned.lua), placed where their giver
-- was talked to: a quest just handed in is found at once. "Show details" opens MapScout's quest window, as for any quest.
-- Another source's quests (KnownQuests.SetExtra, #556: QuestieDB's, those
-- neither in the log nor available) come last, a quest of ours or the
-- player's left out of them: only their titles are kept; why each can't be
-- taken (a connector's "questBlocked") and where its giver stands are worked
-- out when the result is shown (KnownQuests.Describe).
-- Same checkbox as the other quests (group "quests"), and @quest/@mision
-- find them. The pack is loaded while building and let go after: only the
-- titles stay.

local _, ns = ...
local L = ns.L

local KnownQuests = {}
ns.KnownQuests = KnownQuests

KnownQuests.WEIGHT = 0.2 -- below the log's (0.5) and the available ones
KnownQuests.ICON = "Interface\\GossipFrame\\IncompleteQuestIcon"
KnownQuests.THROTTLE = 1 -- seconds after the log or the available quests change
KnownQuests.EXTRA_ORDER = { questiedb = 1, att = 2 } -- AllTheThings only fills in (#603)
KnownQuests.EVENTS = { "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "PLAYER_LEVEL_UP" }

-- esES and esMX share their texts
local SPANISH = { esES = true, esMX = true }

-- A quest's title in the player's language (the other Spanish, English, or
-- any), and its titles in the other languages
function KnownQuests.Titles(texts, locale)
	local title
	local order = { locale }
	if SPANISH[locale] then
		order[#order + 1] = locale == "esES" and "esMX" or "esES"
	end
	order[#order + 1] = "enUS"
	for _, each in ipairs(order) do
		local t = texts and texts[each]
		if t and t.title and t.title ~= "" then
			title = t.title
			break
		end
	end
	local others = {}
	for _, t in pairs(texts or {}) do
		if t.title and t.title ~= "" then
			title = title or t.title
			if t.title ~= title then
				others[#others + 1] = t.title:lower()
			end
		end
	end
	table.sort(others)
	return title, others
end

local function inLog(questID)
	return ns.QuestDetails and ns.QuestDetails.InLog(questID) or false
end

-- The quests another provider of the group already finds (the available
-- ones): { [questID] = true }
function KnownQuests.Elsewhere()
	local found = {}
	for _, record in ipairs(ns.Registry.List()) do
		if record.id ~= "knownquests" and record.id ~= "quests" and record.spec.group == "quests" and record.enabled then
			for _, item in ipairs(ns.Index.Items(record.id)) do
				local questID = item.entry and item.entry.questID
				if questID then
					found[questID] = true
				end
			end
		end
	end
	return found
end

local function done(questID)
	return C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(questID) == true
end

local ownLists = {} -- source -> the quests the player saw (KnownQuests.SetOwn)
local givenAt = {} -- questID -> { mapID, x, y }: where the pack says it is given (#784)

-- Where each quest of the pack is given (#784): its first giver the pack
-- has a place for (npcSpots, objectSpots: where players talked to it), an
-- NPC first (pure)
function KnownQuests.GivenAt(data)
	local found = {}
	local places = { npc = data and data.npcSpots or {}, object = data and data.objectSpots or {} }
	for questID, quest in pairs(data and data.quests or {}) do
		for _, kind in ipairs({ "npc", "object" }) do
			for _, giver in ipairs(quest.givers or {}) do
				local spot = giver[1] == kind and places[kind][giver[2]]
				if not found[questID] and type(spot) == "table" and type(spot[1]) == "number" then
					found[questID] = { spot[1], spot[2], spot[3] }
				end
			end
		end
	end
	return found
end

-- Where a quest with no place yet is given (#556), worked out once, when
-- a search finds it (the engine calls entry.locate before the list groups
-- its results by place, #577): its first giver NPC's spot, by a connector,
-- else, for a quest started by using an item, where that item is found
-- (its result's first place: "El barril vacío de Chen" at its barrel)
local function spotOf(giver)
	if giver.kind == "npc" then
		local spot = ns.Lookups.Ask("npcSpot", giver.id)
		if spot and type(spot[1]) == "number" and type(spot[2]) == "number" and type(spot[3]) == "number" then
			return spot[1], spot[2], spot[3]
		end
	elseif giver.kind == "item" and ns.Index and ns.Index.Find then
		local item = ns.Index.Find("items:" .. giver.id)
		local found = item and item.entry
		if found and found.mapID and found.x and found.y then
			return found.mapID, found.x, found.y
		end
	end
end

-- Where a quest is given: where the player talked to its giver (their own
-- records), else where our pack says (#784), else where a connector says
-- its giver stands; nil when none knows
function KnownQuests.GiverSpot(questID)
	for _, list in pairs(ownLists) do
		for _, quest in ipairs(list) do
			if quest.questID == questID and quest.mapID and quest.x and quest.y then
				return quest.mapID, quest.x, quest.y
			end
		end
	end
	local ours = givenAt[questID]
	if ours then
		return ours[1], ours[2], ours[3]
	end
	local who = ns.Lookups and ns.Lookups.Ask("questWho", questID)
	for _, kind in ipairs({ "npc", "item" }) do -- an NPC first
		for _, giver in ipairs(who and who.givers or {}) do
			if giver.kind == kind then
				local mapID, x, y = spotOf(giver)
				if mapID then
					return mapID, x, y
				end
			end
		end
	end
end

function KnownQuests.Locate(entry)
	if entry.located or entry.mapID then
		return
	end
	entry.located = true
	local mapID, x, y = KnownQuests.GiverSpot(entry.questID)
	if mapID then
		entry.mapID, entry.x, entry.y = mapID, x, y
	end
end

-- Why a connector says it can't be taken (#556): { reason = "level", level
-- = N } | { reason = "prerequisite" } | { reason = "race" } | { reason =
-- "class" }; its text, or nil
local BLOCKED = {
	prerequisite = "KNOWNQUESTS_PREREQUISITE", race = "KNOWNQUESTS_RACE", class = "KNOWNQUESTS_CLASS",
}
local function blocked(questID)
	local why = ns.Lookups and ns.Lookups.Ask("questBlocked", questID)
	if type(why) ~= "table" then
		return nil
	end
	if why.reason == "level" and type(why.level) == "number" then
		return L.KNOWNQUESTS_NEEDS:format(why.level), true
	end
	return BLOCKED[why.reason] and L[BLOCKED[why.reason]] or nil
end

-- Its level: ours, else a connector's (#577: one recorded without it)
local function levelOf(entry)
	if entry.level then
		return entry.level
	end
	local info = ns.Lookups and ns.Lookups.Ask("questInfo", entry.questID)
	return info and type(info.level) == "number" and info.level > 0 and info.level or nil
end

-- Why it can't be taken, worked out when shown: done, what a connector says
-- blocks it, the level it needs (a connector's answer), else its level.
-- Another source's quest is placed then too (KnownQuests.Locate).
-- A quest's level goes first, so a chain of quests with the same title
-- ("El barril vacío de Chen": 15, 15, 24) can be told apart (#577)
function KnownQuests.Describe(entry)
	KnownQuests.Locate(entry)
	if done(entry.questID) then
		return L.KNOWNQUESTS_DONE
	end
	local why, isLevel = blocked(entry.questID)
	if why then
		local level = not isLevel and levelOf(entry)
		return level and L.KNOWNQUESTS_LEVEL_AND:format(level, why) or why
	end
	local who = ns.Lookups and ns.Lookups.Ask("questWho", entry.questID)
	local need = who and who.requiredLevel
	local playerLevel = UnitLevel and UnitLevel("player") or 1
	if type(need) == "number" and need > playerLevel then
		return L.KNOWNQUESTS_NEEDS:format(need)
	end
	local level = levelOf(entry)
	return level and L.KNOWNQUESTS_LEVEL:format(level) or nil
end

-- One result for a quest of the pack, or nil (no title, or found elsewhere).
-- given: where the pack says it is given (KnownQuests.GivenAt), or nil
function KnownQuests.Entry(questID, quest, locale, elsewhere, given)
	if elsewhere[questID] or inLog(questID) then
		return nil
	end
	local title, others = KnownQuests.Titles(quest.texts, locale)
	if not title then
		return nil
	end
	local entry = {
		id = questID,
		name = title,
		questID = questID,
		level = quest.level,
		describe = KnownQuests.Describe,
		keywords = others,
		icon = KnownQuests.ICON,
		weight = KnownQuests.WEIGHT,
		origin = "mapscout",
	}
	-- where its giver stands: ours (#784), else a connector's
	if given then
		entry.mapID, entry.x, entry.y = given[1], given[2], given[3]
	end
	for _, giver in ipairs(not entry.mapID and quest.givers or {}) do
		local spot = giver[1] == "npc" and ns.Lookups and ns.Lookups.Ask("npcSpot", giver[2])
		if spot and type(spot[1]) == "number" and type(spot[2]) == "number" and type(spot[3]) == "number" then
			entry.mapID, entry.x, entry.y = spot[1], spot[2], spot[3]
			break
		end
	end
	if not entry.mapID then
		entry.locate = KnownQuests.Locate -- a connector may know (an item it starts from, #577)
	end
	return entry
end

-- One result for a quest the player saw (another source's: their own
-- records, KnownQuests.SetOwn), or nil (found elsewhere)
function KnownQuests.OwnEntry(quest, elsewhere)
	if elsewhere[quest.questID] or inLog(quest.questID) then
		return nil
	end
	return {
		id = quest.questID,
		name = quest.title,
		questID = quest.questID,
		level = quest.level,
		describe = KnownQuests.Describe,
		keywords = {},
		icon = KnownQuests.ICON,
		weight = KnownQuests.WEIGHT,
		origin = quest.origin,
		mapID = quest.mapID,
		x = quest.x,
		y = quest.y,
		locate = not quest.mapID and KnownQuests.Locate or nil, -- a connector may know where
	}
end

-- What every result of another source's quests shares, once per source
-- (#556: thousands of them; each holds only its ID and title)
local shared = {}
local function sharedOf(origin)
	if not shared[origin] then
		shared[origin] = { __index = {
			describe = KnownQuests.Describe,
			icon = KnownQuests.ICON,
			weight = KnownQuests.WEIGHT,
			origin = origin,
			locate = KnownQuests.Locate, -- where: when a search finds it
		} }
	end
	return shared[origin]
end

-- One result for another source's quest ({ questID, title }, KnownQuests.
-- SetExtra), or nil (found elsewhere): its title only (no other language: a
-- word per quest costs MBs), the rest shared and worked out when shown
function KnownQuests.ExtraEntry(quest, origin, elsewhere)
	if elsewhere[quest[1]] or inLog(quest[1]) then
		return nil
	end
	return setmetatable({ id = quest[1], name = quest[2], questID = quest[1] }, sharedOf(origin))
end

-- Every result (built in steps by the provider; whole here): the pack's,
-- then the player's own quests the pack lacks (own: lists of
-- KnownQuests.SetOwn), then other sources' (extra: { [source] = list })
function KnownQuests.Entries(data, locale, elsewhere, own, extra)
	elsewhere = elsewhere or {}
	local entries, seen = {}, {}
	local ids = {}
	local given = KnownQuests.GivenAt(data)
	for questID in pairs(data and data.quests or {}) do
		ids[#ids + 1] = questID
	end
	table.sort(ids)
	for _, questID in ipairs(ids) do
		seen[questID] = true
		entries[#entries + 1] = KnownQuests.Entry(questID, data.quests[questID], locale, elsewhere, given[questID])
		ns.StepPause()
	end
	for _, list in ipairs(own or {}) do
		for _, quest in ipairs(list) do
			if not seen[quest.questID] then
				seen[quest.questID] = true
				entries[#entries + 1] = KnownQuests.OwnEntry(quest, elsewhere)
			end
		end
		ns.StepPause()
	end
	local sources = {}
	for source in pairs(extra or {}) do
		sources[#sources + 1] = source
	end
	table.sort(sources, function(a, b) -- QuestieDB's before AllTheThings' (#603), then by name
		local pa, pb = KnownQuests.EXTRA_ORDER[a] or 9, KnownQuests.EXTRA_ORDER[b] or 9
		if pa ~= pb then
			return pa < pb
		end
		return a < b
	end)
	for _, source in ipairs(sources) do
		for i, quest in ipairs(extra[source]) do
			if type(quest) == "table" and type(quest[1]) == "number" and type(quest[2]) == "string"
				and not seen[quest[1]] then
				seen[quest[1]] = true
				entries[#entries + 1] = KnownQuests.ExtraEntry(quest, source, elsewhere)
			end
			if i % 200 == 0 then
				ns.StepPause()
			end
		end
	end
	return entries
end

-- The quests of each dungeon (or zone) by the quest log's heading they were
-- under (#743, #744): { [normalized heading] = { { questID, title, level,
-- faction, hint, repeatable }, ... } } (hint: its objective's text, to tell
-- apart quests with the same title, #750). From the pack (each quest's texts[locale].zone, its
-- factions: one of them, else nil for both), the player's own records (their
-- header and faction), then other sources' (#749: zoned = { [source] = { {
-- questID, title, level, zone, faction } } }, QuestieDB's), each only adding
-- quests the earlier ones lack. Pure: tested.
function KnownQuests.Zones(data, locale, own, zoned)
	local zones, seen = {}, {}
	local function add(heading, quest)
		local key = heading and ns.Normalize(heading)
		if not key or key == "" then
			return
		end
		seen[key] = seen[key] or {}
		if seen[key][quest.questID] then
			return
		end
		seen[key][quest.questID] = true
		zones[key] = zones[key] or {}
		table.insert(zones[key], quest)
	end
	for questID, quest in pairs(data and data.quests or {}) do
		local title = KnownQuests.Titles(quest.texts, locale)
		local factions = quest.factions or {}
		local faction = #factions == 1 and factions[1] or nil
		local mine = quest.texts and (quest.texts[locale] or quest.texts.enUS)
		local hint = mine and mine.objective or nil
		for _, texts in pairs(quest.texts or {}) do
			if texts.zone then
				add(texts.zone, { questID = questID, title = title, level = quest.level, faction = faction, hint = hint,
					next = quest.next }) -- its chain's next (#754)
			end
		end
	end
	for _, list in ipairs(own or {}) do
		for _, quest in ipairs(list) do
			add(quest.header, { questID = quest.questID, title = quest.title, level = quest.level,
				faction = quest.faction, hint = quest.hint, repeatable = quest.repeatable })
		end
	end
	local sources = {}
	for source in pairs(zoned or {}) do
		sources[#sources + 1] = source
	end
	table.sort(sources)
	for _, source in ipairs(sources) do
		for _, quest in ipairs(zoned[source]) do
			if type(quest) == "table" and type(quest[1]) == "number" and type(quest[2]) == "string" then
				add(quest[4], { questID = quest[1], title = quest[2], level = quest[3], faction = quest[5],
					hint = quest[6], repeatable = quest[7] })
			end
		end
	end
	for _, list in pairs(zones) do
		table.sort(list, function(a, b) return a.questID < b.questID end)
	end
	return zones
end

local zones = {}

-- The quests the quest log puts under this heading (a dungeon's name): a
-- copy of the list, or nil when none is known
function KnownQuests.InZone(heading)
	local list = heading and zones[ns.Normalize(heading)]
	if not list then
		return nil
	end
	local copy = {}
	for i, quest in ipairs(list) do
		copy[i] = { questID = quest.questID, title = quest.title, level = quest.level, faction = quest.faction,
			hint = quest.hint, repeatable = quest.repeatable, next = quest.next }
	end
	return copy
end

local zoned = {} -- source -> each quest's zone (#749, KnownQuestZones.SetExtra)

local provider
local job, timer
local extra = {} -- source -> another source's quests (KnownQuests.SetExtra)

local function build()
	if timer then
		timer:Cancel()
		timer = nil
	end
	if not (provider and provider:IsEnabled()) then
		return
	end
	ns.StopSteps(job)
	job = ns.RunInSteps(function()
		local data = ns.Packs.Get("quests")
		local lists = {}
		for _, list in pairs(ownLists) do
			lists[#lists + 1] = list
		end
		givenAt = KnownQuests.GivenAt(data) -- kept: the log's quests the game doesn't place (#784)
		local entries = KnownQuests.Entries(data, GetLocale(), KnownQuests.Elsewhere(), lists, extra)
		zones = KnownQuests.Zones(data, GetLocale(), lists, zoned) -- each dungeon's quests (#744, #749)
		ns.Packs.Release("quests") -- only the titles stay (the quest window loads it again)
		if provider:IsEnabled() then
			provider:SetEntries(entries, { frozen = true })
		end
	end)
end
KnownQuests.Build = build

-- The log or the available quests changed: build again after a pause
local function changed()
	if provider and provider:IsEnabled() and not timer then
		timer = C_Timer.NewTimer(KnownQuests.THROTTLE, build)
	end
end

-- The available quests were rebuilt (another provider of the group): ours
-- leave theirs out, so build again
ns.Registry.Listen(function(what, id)
	if what ~= "entries" or id == "knownquests" or id == "quests" then
		return
	end
	local record = ns.Registry.Get(id)
	if record and record.spec.group == "quests" then
		changed()
	end
end)

-- The quests a source of the player's own saw ({ { questID, title, locale,
-- level, mapID, x, y, origin }, ... }, nil to drop them): those the pack
-- lacks are found too, at once (Adapters/Learned.lua)
function KnownQuests.SetOwn(source, list)
	ownLists[source] = list
	changed()
end

-- Another source's quests, neither in the log nor available (#556): { {
-- questID, title }, ... } (nil drops them). Ours win: a quest
-- of the pack or the player's is left out of them.
function KnownQuests.SetExtra(source, list)
	extra[source] = list
	changed()
end

-- Another source's zone of each quest ({ { questID, title, level, zone,
-- faction } }, nil drops them), for the dungeons' quests: what ours lack (#749)
ns.KnownQuestZones = {
	SetExtra = function(source, list)
		zoned[source] = list
		changed()
	end,
}

local aliases = ns.Words("KNOWNQUESTS")
for _, word in ipairs(ns.Words("QUESTS")) do
	aliases[#aliases + 1] = word -- found with @mision / @quest too
end
aliases[#aliases + 1] = "quest"

ns.Registry.Trust("knownquests") -- our own: only the quick checks in the game
provider = MapScoutAPI:RegisterProvider("knownquests", {
	name = L.KNOWNQUESTS_NAME,
	description = L.KNOWNQUESTS_DESCRIPTION,
	icon = KnownQuests.ICON,
	group = "quests",
	groupName = L.GROUP_QUESTS,
	filter = table.remove(aliases, 1), -- the main @ word (English, singular)
	filterAliases = aliases,
	OnEnable = function()
		build()
		for _, event in ipairs(KnownQuests.EVENTS) do
			ns.RegisterEvent(event, "KnownQuests", changed)
		end
	end,
	OnDisable = function()
		for _, event in ipairs(KnownQuests.EVENTS) do
			ns.UnregisterEvent(event, "KnownQuests")
		end
		ns.StopSteps(job)
		job = nil
		if timer then
			timer:Cancel()
			timer = nil
		end
	end,
})
