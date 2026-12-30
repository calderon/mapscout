-- MapScout recorder, loot: notices where items drop, and tells it as moments
-- (see Core/Recorder.lua). It stores nothing, like the rest of the recorder.
-- Two moments, both from the same loot window:
--   "questitem"  an item a quest of the player's log asks for (#239)
--   "drop"       any item worth noting, whatever quests ask for (#242): of at
--                least Recorder.DROP_QUALITY, or a quest item of any quality
--                (one that starts a quest, or is handed in for one the player
--                doesn't have yet, as Forever's library books)
-- What a "drop" fn gets, once per item and source:
--   { item, name, source, sourceID, locale, map, x, y, at }
-- as below, without quests nor the creature's name (a "kill" has it: the NPC
-- ID and the place join them).
-- What fn gets, once per item and source of a loot window (LOOT_OPENED):
--   { item, name, quests, source, sourceID, sourceName, locale, map, x, y, at }
--   item       the item's ID (from its link)
--   name       its name, as the game wrote it (the client's language)
--   quests     the IDs of the quests of the log that ask for it, sorted
--   source     what it came from: "npc" (a creature), "object" (a chest, a
--              plant, a bundle in the world) or "item" (a container opened
--              from the bags)
--   sourceID   that creature's NPC ID, object's ID or item's ID
--   sourceName the creature's name, when it is the target or under the mouse
--   map, x, y  where the player stood when looting; none for a container
--              opened from the bags, nor inside an instance
--   instance, difficulty, instanceName
--              inside an instance (#432): its ID, its difficulty ID and its
--              name (GetInstanceInfo), instead of a place. The game keeps
--              secret there what a creature is called (#249): a source or a
--              name it hides is left out, and the creature's name is not asked.
-- A quest asks for an item when one of its objectives of type item has the
-- item's name (the objective's text without the player's progress, "Fardo de
-- madera: 3/8"), or when its progress window asked for that item ID earlier
-- this session (kept only in memory).
-- Checked in Forever's client (#239): GetLootSourceInfo gives the GUID of
-- each source (a creature's or an object's, also in combat); quest
-- objectives give no item ID, only their text; the game flags quest items in
-- GetLootSlotInfo, but the name is what tells which quest asks for it.
-- What Forever can't give is left out: a container opened from the bags (or
-- an item disenchanted) has an Item GUID that does not say which item it is,
-- so its loot is told only where the client can tell its ID
-- (C_Item.GetItemIDByGUID); and GetItemInfo does not exist there.
-- A loot slot's quality is GetLootSlotInfo's fifth value (or the link's
-- "|cnIQ<n>:" colour); money and currencies have no item link and are left out.
-- A third moment, "loot" (#624), counts what each creature's corpse gave, to
-- know how often an item drops: once per corpse looted (its GUID, remembered
-- for the last LOOT_MEMORY corpses, in memory only: opening it again counts
-- nothing), every item of any quality with its units (GetLootSourceInfo's
-- quantity for that corpse), quest items apart:
--   { npc, quests, items = { { item, quest, units }, ... } }
--   quests  the quests of the log with an item objective not done yet: a
--           quest item only drops while one is, so its rate counts only
--           those corpses
--   quest   for a quest item, the first of those quests that asks for it
-- Only creatures; a corpse that gave only money counts too (it gave no
-- item). A loot window just after skinning or picking a pocket
-- (GATHER_SPELLS, within GATHER_WINDOW seconds) counts nothing: it is not
-- what the corpse dropped.
-- A fourth moment, "skin" (#719), is that window after skinning: what each
-- creature's corpse gave when skinned, once per corpse (its GUID, remembered
-- apart from the looted ones, as many):
--   { npc, items = { { item, units }, ... } }
-- The game doesn't say the skill a corpse asks for, so it isn't told; picking
-- a pocket stays left out.

local _, ns = ...

local Recorder = ns.Recorder
local round = Recorder.Round

-- The kind of a source's GUID -> what it is
Recorder.LOOT_SOURCES = { Creature = "npc", Vehicle = "npc", GameObject = "object", Item = "item" }

-- The lowest quality a "drop" is told of: 1, common (white); poor (grey) items
-- are left out, unless they are quest items
Recorder.DROP_QUALITY = 1

local function call(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	return fn(...)
end

local function positive(value)
	return type(value) == "number" and value > 0 and value or nil
end

-- A value the game lets addons read (inside an instance it keeps some secret)
local function readable(value)
	return value ~= nil and not (issecretvalue and issecretvalue(value))
end

-- Items that progress windows asked for this session: item ID -> { [quest] = true }
local required = {}

function Recorder.NoteRequired(questID, items)
	if not positive(questID) then
		return
	end
	for _, item in ipairs(items or {}) do
		if positive(item.id) then
			required[item.id] = required[item.id] or {}
			required[item.id][questID] = true
		end
	end
end

-- What the quests of the player's log ask for: { names = { [name] = { quest,
-- ... } }, ids = { [item] = { quest, ... } } }, or nil when nothing
function Recorder.QuestItemsWanted()
	local log = C_QuestLog
	local names, ids, any = {}, {}, false
	local inLog = {}
	for index = 1, (log and call(log.GetNumQuestLogEntries)) or 0 do
		local info = call(log.GetInfo, index)
		local questID = info and not info.isHeader and positive(info.questID)
		if questID then
			inLog[questID] = true
			for _, objective in ipairs(call(log.GetQuestObjectives, questID) or {}) do
				local name = objective.type == "item" and Recorder.ObjectiveText(objective.text)
				if name then
					names[name] = names[name] or {}
					table.insert(names[name], questID)
					any = true
				end
			end
		end
	end
	for itemID, quests in pairs(required) do
		for questID in pairs(quests) do
			if inLog[questID] then
				ids[itemID] = ids[itemID] or {}
				table.insert(ids[itemID], questID)
				any = true
			end
		end
	end
	return any and { names = names, ids = ids } or nil
end

-- The quests that ask for an item (pure: wanted from Recorder.QuestItemsWanted),
-- sorted, or nil
function Recorder.QuestsAsking(wanted, itemID, name)
	local set = {}
	for _, list in ipairs({ wanted.names[name or ""] or {}, wanted.ids[itemID or 0] or {} }) do
		for _, questID in ipairs(list) do
			set[questID] = true
		end
	end
	local quests = {}
	for questID in pairs(set) do
		quests[#quests + 1] = questID
	end
	table.sort(quests)
	return #quests > 0 and quests or nil
end

-- The ID of a container's item from its GUID, where the client can tell it
local function itemOfGUID(guid)
	local item = C_Item
	if not (item and item.GetItemIDByGUID) then
		return nil
	end
	local ok, id = pcall(item.GetItemIDByGUID, guid)
	return ok and positive(id) or nil
end

-- The sources of a loot slot: { { source, id, guid }, ... }. Without
-- GetLootSourceInfo, the dead target.
local function sourcesOf(slot)
	local guids = {}
	if GetLootSourceInfo then
		local info = { GetLootSourceInfo(slot) }
		for i = 1, #info, 2 do -- GUID, quantity, GUID, quantity...
			guids[#guids + 1] = info[i]
		end
	elseif UnitIsDead("target") then
		guids[1] = UnitGUID("target")
	end
	local list = {}
	for _, guid in ipairs(guids) do
		local kind, id
		if readable(guid) then
			kind, id = Recorder.ParseGUID(guid)
		end
		local source = Recorder.LOOT_SOURCES[kind]
		if source == "item" then
			id = itemOfGUID(guid)
		end
		if source and positive(id) then
			list[#list + 1] = { source, id, guid }
		end
	end
	return list
end

-- A creature's name, when it is the target or under the mouse (and the game
-- doesn't keep it secret)
local function nameOf(guid)
	for _, unit in ipairs({ "target", "mouseover" }) do
		local shown = UnitGUID(unit)
		if readable(shown) and shown == guid then
			local name = UnitName(unit)
			return readable(name) and name or nil
		end
	end
	return nil
end

-- Inside an instance: { instance, difficulty, instanceName } (GetInstanceInfo),
-- else nil
function Recorder.InstanceNow()
	if not (IsInInstance and IsInInstance()) then
		return nil
	end
	local name, _, difficulty, _, _, _, _, instanceID = GetInstanceInfo()
	if not (readable(instanceID) and positive(instanceID)) then
		return nil
	end
	return { instance = instanceID, difficulty = readable(difficulty) and positive(difficulty) or 0,
		instanceName = readable(name) and name or nil }
end

-- Puts a record's place: where the player stood, or inside an instance which one
local function place(record, where, inside)
	if inside then
		record.instance, record.difficulty, record.instanceName = inside.instance, inside.difficulty,
			inside.instanceName
	elseif where[1] then
		record.map, record.x, record.y = where[1], round(where[2]), round(where[3])
	end
end

-- A loot slot's quality, from its info or its link (nil when neither says)
local function qualityOf(quality, link)
	if type(quality) == "number" then
		return quality
	end
	return tonumber(link:match("|cnIQ(%d+)"))
end

-- Whether a loot slot is told as a "drop" (pure): of at least DROP_QUALITY,
-- or a quest item (isQuestItem, or the quest it starts), whatever its quality
function Recorder.IsDrop(quality, isQuestItem, startsQuest)
	if isQuestItem == true or positive(startsQuest) then
		return true
	end
	return type(quality) == "number" and quality >= Recorder.DROP_QUALITY
end

-- Tells each item of the loot window: as a "questitem" when a quest of the log
-- asks for it, and as a "drop" when it is worth noting; once per source each.
-- Returns how many were told.
function Recorder.RecordLoot()
	local count = call(GetNumLootItems) or 0
	if count == 0 then
		return 0
	end
	local wanted = Recorder.QuestItemsWanted()
	local inside = Recorder.InstanceNow()
	local where = inside and {} or { Recorder.Where() }
	local locale, now = GetLocale(), time()
	local told = 0
	for slot = 1, count do
		local _, name, _, _, quality, _, isQuestItem, startsQuest = GetLootSlotInfo(slot)
		local link = call(GetLootSlotLink, slot)
		link = readable(link) and link or nil
		name = readable(name) and name or nil
		local itemID = link and tonumber(link:match("|Hitem:(%d+)"))
		local quests = itemID and wanted and Recorder.QuestsAsking(wanted, itemID, name)
		local drop = itemID and Recorder.IsDrop(qualityOf(quality, link), isQuestItem, startsQuest)
		if quests or drop then
			for _, source in ipairs(sourcesOf(slot)) do
				local container = source[1] == "item"
				if quests then
					local record = {
						item = itemID, name = name, quests = quests, source = source[1], sourceID = source[2],
						sourceName = source[1] == "npc" and not inside and nameOf(source[3]) or nil, locale = locale,
						at = now,
					}
					if not container then
						place(record, where, inside)
					end
					Recorder.Tell("questitem", record)
					told = told + 1
				end
				if drop then
					local record = { item = itemID, name = name, source = source[1], sourceID = source[2], locale = locale,
						at = now }
					if not container then
						place(record, where, inside)
					end
					Recorder.Tell("drop", record)
					told = told + 1
				end
			end
		end
	end
	return told
end

-- Counting loots (#624) -------------------------------------------------------

Recorder.LOOT_MEMORY = 50 -- corpses remembered, so one is counted once
Recorder.SKINNING = 8613
Recorder.GATHER_SPELLS = { Recorder.SKINNING, 921 } -- Skinning, Pick Pocket: by name, any rank
Recorder.GATHER_WINDOW = 2 -- seconds: a loot window this soon after one is theirs

-- Corpses remembered, so each is counted once: GUID -> true, and in order
local function memory()
	return { set = {}, list = {} }
end
local counted, skinned = memory(), memory()
local gatheredAt, gatheredBy -- GetTime() of the last skinning or pickpocket, and which (its GATHER_SPELLS ID)

local function spellName(id)
	local spell = C_Spell
	if spell and spell.GetSpellName then
		return spell.GetSpellName(id)
	end
	return GetSpellInfo and (GetSpellInfo(id)) or nil
end

function Recorder.NoteCast(unit, _, spellID)
	if unit ~= "player" or not readable(spellID) then
		return
	end
	local name = spellName(spellID)
	for _, id in ipairs(Recorder.GATHER_SPELLS) do
		if name and name == spellName(id) then
			gatheredAt, gatheredBy = GetTime(), id
			return
		end
	end
end

-- The GATHER_SPELLS ID cast just before this loot window, or nil
local function gathering()
	if gatheredAt and GetTime() - gatheredAt < Recorder.GATHER_WINDOW then
		return gatheredBy
	end
	return nil
end

-- Remembers a corpse in a memory; true when it was not in it yet
local function firstTime(guid, remembered)
	remembered = remembered or counted
	if remembered.set[guid] then
		return false
	end
	remembered.set[guid] = true
	remembered.list[#remembered.list + 1] = guid
	if #remembered.list > Recorder.LOOT_MEMORY then
		remembered.set[table.remove(remembered.list, 1)] = nil
	end
	return true
end

-- The quests of the log with an item objective not done yet, as a set
function Recorder.QuestsNeedingItems()
	local log = C_QuestLog
	local set = {}
	for index = 1, (log and call(log.GetNumQuestLogEntries)) or 0 do
		local info = call(log.GetInfo, index)
		local questID = info and not info.isHeader and positive(info.questID)
		if questID then
			for _, objective in ipairs(call(log.GetQuestObjectives, questID) or {}) do
				if objective.type == "item" and not objective.finished then
					set[questID] = true
				end
			end
		end
	end
	return set
end

local function sortedSet(set)
	local list = {}
	for key in pairs(set) do
		list[#list + 1] = key
	end
	table.sort(list)
	return list
end

-- Tells a "loot" moment for each creature's corpse of the loot window not
-- counted yet. Returns how many were told.
function Recorder.CountLoot()
	local count = call(GetNumLootItems) or 0
	if count == 0 or not GetLootSourceInfo or gathering() then
		return 0
	end
	local needing = Recorder.QuestsNeedingItems()
	local wanted = next(needing) and Recorder.QuestItemsWanted()
	local corpses, order = {}, {}
	for slot = 1, count do
		local _, name = GetLootSlotInfo(slot)
		local link = call(GetLootSlotLink, slot)
		link = readable(link) and link or nil
		local itemID = link and tonumber(link:match("|Hitem:(%d+)"))
		local quest
		if itemID and wanted then
			for _, questID in ipairs(Recorder.QuestsAsking(wanted, itemID, readable(name) and name or nil) or {}) do
				if needing[questID] then
					quest = questID
					break
				end
			end
		end
		local info = { GetLootSourceInfo(slot) }
		for i = 1, #info, 2 do -- GUID, quantity, GUID, quantity...
			local guid, units = info[i], info[i + 1]
			local kind, npc
			if readable(guid) then
				kind, npc = Recorder.ParseGUID(guid)
			end
			if Recorder.LOOT_SOURCES[kind] == "npc" and positive(npc) then
				local corpse = corpses[guid]
				if not corpse then
					corpse = { npc = npc, items = {} }
					corpses[guid] = corpse
					order[#order + 1] = guid
				end
				if itemID then
					corpse.items[#corpse.items + 1] = { item = itemID, quest = quest,
						units = readable(units) and positive(units) or 1 }
				end
			end
		end
	end
	local quests = sortedSet(needing)
	local told = 0
	for _, guid in ipairs(order) do
		if firstTime(guid) then
			local corpse = corpses[guid]
			Recorder.Tell("loot", { npc = corpse.npc, quests = quests, items = corpse.items })
			told = told + 1
		end
	end
	return told
end

-- Tells a "skin" moment for each creature's corpse of a loot window opened
-- just after skinning (#719), not told yet. Returns how many were told.
function Recorder.CountSkinning()
	local count = call(GetNumLootItems) or 0
	if count == 0 or not GetLootSourceInfo or gathering() ~= Recorder.SKINNING then
		return 0
	end
	local corpses, order = {}, {}
	for slot = 1, count do
		local link = call(GetLootSlotLink, slot)
		link = readable(link) and link or nil
		local itemID = link and tonumber(link:match("|Hitem:(%d+)"))
		local info = { GetLootSourceInfo(slot) }
		for i = 1, #info, 2 do -- GUID, quantity, GUID, quantity...
			local guid, units = info[i], info[i + 1]
			local kind, npc
			if readable(guid) then
				kind, npc = Recorder.ParseGUID(guid)
			end
			if itemID and Recorder.LOOT_SOURCES[kind] == "npc" and positive(npc) then
				local corpse = corpses[guid]
				if not corpse then
					corpse = { npc = npc, items = {} }
					corpses[guid] = corpse
					order[#order + 1] = guid
				end
				corpse.items[#corpse.items + 1] = { item = itemID, units = readable(units) and positive(units) or 1 }
			end
		end
	end
	local told = 0
	for _, guid in ipairs(order) do
		if firstTime(guid, skinned) then
			Recorder.Tell("skin", corpses[guid])
			told = told + 1
		end
	end
	return told
end

-- Forgets the corpses counted and skinned (for the tests)
function Recorder.ForgetCounted()
	counted, skinned, gatheredAt, gatheredBy = memory(), memory(), nil, nil
end

Recorder.Listen("UNIT_SPELLCAST_SUCCEEDED", function(_, ...)
	Recorder.NoteCast(...)
end)

-- One listener per event: the objects opened (Core/RecorderOpened.lua) come
-- from the same loot window
Recorder.Listen("LOOT_OPENED", function()
	Recorder.RecordLoot()
	Recorder.CountLoot()
	Recorder.CountSkinning()
	if Recorder.RecordOpened then
		Recorder.RecordOpened()
		Recorder.RecordPool() -- a fishing pool named just before (#462)
	end
end)

-- Keeping quest items (pure, for whoever stores them) ----------------------

-- Whether two records are the same place: both without one (a container; or
-- in the same instance and difficulty, #432), or closer than yards (or, where
-- yards can't be measured, the same spot of one map). Kills use it too
-- (Core/RecorderKills.lua).
local function samePlace(a, b, yards)
	if not (a.map and b.map) then
		return not (a.map or b.map) and a.instance == b.instance and a.difficulty == b.difficulty
	end
	local distance = ns.Yards(a.map, a.x, a.y, b.map, b.x, b.y)
	if distance then
		return distance <= yards
	end
	return a.map == b.map and math.abs(a.x - b.x) < Recorder.SAME_SPOT and math.abs(a.y - b.y) < Recorder.SAME_SPOT
end
Recorder.SamePlace = samePlace

-- The kept record of the same item and source within yards of record's
-- place (drops: key -> record), or nil: its key and the record
function Recorder.FindQuestItem(drops, record, yards)
	for key, entry in pairs(drops) do
		if entry.item == record.item and entry.source == record.source and entry.sourceID == record.sourceID
			and samePlace(entry, record, yards) then
			return key, entry
		end
	end
	return nil
end

-- The key of a new record ("3169:npc:822:1429:870:647", "1234:item:5678";
-- inside an instance its ID and difficulty, "2589:npc:263389:i3065:1")
function Recorder.QuestItemKey(record)
	local key = ("%d:%s:%d"):format(record.item, record.source, record.sourceID)
	if record.map then
		key = key .. ":" .. Recorder.PlaceKey(nil, record.map, record.x, record.y)
	elseif record.instance then
		key = ("%s:i%d:%d"):format(key, record.instance, record.difficulty or 0)
	end
	return key
end

-- Adds to entry the quests of record it did not have. Returns true when one
-- was added.
function Recorder.AddItemQuests(entry, record)
	local known, added = {}, false
	entry.quests = entry.quests or {}
	for _, questID in ipairs(entry.quests) do
		known[questID] = true
	end
	for _, questID in ipairs(record.quests or {}) do
		if not known[questID] then
			entry.quests[#entry.quests + 1] = questID
			known[questID] = true
			added = true
		end
	end
	table.sort(entry.quests)
	return added
end

-- Adds a "questitem" record to drops: a new one when no record of the same
-- item and source is within yards of it (an item looted many times leaves a
-- spread of points); otherwise only the quests it did not have. Returns the
-- record kept, its key, and whether it is a new place.
function Recorder.AddQuestItem(drops, record, yards)
	local key, entry = Recorder.FindQuestItem(drops, record, yards)
	if entry then
		Recorder.AddItemQuests(entry, record)
		return entry, key, false
	end
	entry = {}
	for field, value in pairs(record) do
		entry[field] = value
	end
	entry.quests = {}
	Recorder.AddItemQuests(entry, record)
	key = Recorder.QuestItemKey(record)
	drops[key] = entry
	return entry, key, true
end

-- Keeping drops (pure) -------------------------------------------------------

-- The kept drop of the same item and source within yards of record's place
-- (drops: key -> record), or nil: its key and the record
Recorder.FindDrop = Recorder.FindQuestItem

-- Adds a "drop" record to drops: a new one when no record of the same item and
-- source is within yards of it, as quest items. Returns the record kept, its
-- key ("2589:npc:40:1429:644:621", as Recorder.QuestItemKey), and whether it is
-- a new place.
function Recorder.AddDrop(drops, record, yards)
	local key, entry = Recorder.FindDrop(drops, record, yards)
	if entry then
		return entry, key, false
	end
	entry = {}
	for field, value in pairs(record) do
		entry[field] = value
	end
	key = Recorder.QuestItemKey(record)
	drops[key] = entry
	return entry, key, true
end

-- Keeping loot counts (pure) -------------------------------------------------

-- The key of an item's count in a creature's: "2672", or "2672:5545" for a
-- quest item counted while on quest 5545
function Recorder.LootKey(item, quest)
	return quest and ("%d:%d"):format(item, quest) or tostring(item)
end

-- Adds a "loot" record to counts ({ [npc] = { npc, loots, quests = { [quest]
-- = loots }, items = { [key] = { item, quest, times, units } } } }): one more
-- corpse of its creature, one more for each quest it was looted on, and per
-- item one more time and its units. Returns the creature's entry.
function Recorder.AddLoot(counts, record)
	local entry = counts[record.npc]
	if not entry then
		entry = { npc = record.npc, loots = 0, quests = {}, items = {} }
		counts[record.npc] = entry
	end
	entry.loots = entry.loots + 1
	for _, questID in ipairs(record.quests or {}) do
		entry.quests[questID] = (entry.quests[questID] or 0) + 1
	end
	local seen = {} -- an item in two slots of one corpse is one time
	for _, got in ipairs(record.items or {}) do
		local key = Recorder.LootKey(got.item, got.quest)
		local item = entry.items[key]
		if not item then
			item = { item = got.item, quest = got.quest, times = 0, units = 0 }
			entry.items[key] = item
		end
		if not seen[key] then
			seen[key] = true
			item.times = item.times + 1
		end
		item.units = item.units + (got.units or 1)
	end
	return entry
end
