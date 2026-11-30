-- MapScout: creatures, where they are found (built-in provider, through
-- MapScoutAPI).
--   @creature, @enemy (@criatura, @enemigo)
-- One result per creature ("Kobold Miner", subtitle the zones of its areas),
-- searchable by its name in every language the pack has (and, for a name the
-- pack fixes, by the game's misspelling too). Choosing it shows
-- its areas on the map: an outline each, or a dot for a place with fewer
-- than 3 kills (the result's areas field).
-- Creatures a quest of the player's log asks to kill come first: the pack
-- knows the quests some kills were for, and a kill objective names its
-- creature (Recorder.QuestsKilling, as the recorder links them).
-- From the static data pack (Core/Packs.lua, category "creatures"), made from
-- where kills were recorded in the game (#241). The pack is only loaded, and
-- the quest log only listened to, while this provider is on.

local _, ns = ...
local L = ns.L

local Creatures = {}
ns.Creatures = Creatures

Creatures.ICON = "Interface\\Icons\\Ability_Hunter_Pet_Wolf"
Creatures.WEIGHT = 0.5
Creatures.QUEST_WEIGHT = 0.8 -- a quest of the log asks to kill it
Creatures.LOG_DELAY = 1 -- seconds: the quest log changes in bursts

-- Locales that read each other's names when theirs is missing
local NEAR_LOCALES = { esES = "esMX", esMX = "esES" }

-- The name to show: the player's language, a close one, English, or any
function Creatures.Name(names, locale)
	local name = names[locale] or names[NEAR_LOCALES[locale] or ""] or names.enUS
	if name then
		return name
	end
	local first
	for key, other in pairs(names) do
		if not first or key < first then
			first, name = key, other
		end
	end
	return name
end

-- The middle of an outline's points (it is convex: the middle is inside)
local function middle(points)
	local sx, sy, n = 0, 0, #points / 2
	for i = 1, #points - 1, 2 do
		sx, sy = sx + points[i], sy + points[i + 1]
	end
	return sx / n, sy / n
end

-- A pack row { uiMapID, x1, y1, ... } (0-10000) as an area of the result
local function area(row)
	local points = {}
	for i = 2, #row do
		points[i - 1] = row[i] / 10000
	end
	return { mapID = row[1], points = points }
end

-- One result for a creature of the pack. wanted: a quest of the log asks to
-- kill it.
function Creatures.Entry(npc, creature, locale, wanted)
	local areas = {}
	for _, row in ipairs(creature.areas or {}) do
		areas[#areas + 1] = area(row)
	end
	for _, row in ipairs(creature.points or {}) do
		areas[#areas + 1] = area(row)
	end
	if #areas == 0 then
		return nil
	end
	local name = Creatures.Name(creature.names or {}, locale)
	if not name then
		return nil
	end
	local words, zones, seen = {}, {}, {}
	for _, other in pairs(creature.names) do
		if other ~= name then
			words[#words + 1] = other:lower() -- found in every language the pack has
		end
	end
	for _, other in ipairs(creature.also or {}) do
		words[#words + 1] = other:lower() -- the game's own misspelt name ("minero klbold")
	end
	table.sort(words)
	for _, each in ipairs(areas) do
		local place = ns.MapPlace(each.mapID)
		local zone = place and place.name
		if zone and not seen[zone] then
			seen[zone] = true
			zones[#zones + 1] = zone
			words[#words + 1] = zone:lower() -- "jabali elwynn"
		end
	end
	local x, y = middle(areas[1].points)
	return {
		id = npc,
		name = name,
		subtitle = #zones > 0 and table.concat(zones, ", ") or nil,
		keywords = words,
		icon = Creatures.ICON,
		weight = wanted and Creatures.QUEST_WEIGHT or Creatures.WEIGHT,
		mapID = areas[1].mapID,
		x = x,
		y = y,
		areas = areas,
	}
end

-- The creatures a quest of the log asks to kill: { [npc] = true }. questIDs:
-- the log's quests { [questID] = true }; objectives: Recorder.KillObjectives()
function Creatures.Wanted(data, questIDs, objectives)
	local wanted = {}
	for npc, creature in pairs(data and data.creatures or {}) do
		for _, questID in ipairs(creature.quests or {}) do
			if questIDs[questID] then
				wanted[npc] = true
				break
			end
		end
		if not wanted[npc] and #objectives > 0 then
			for _, name in pairs(creature.names or {}) do
				if ns.Recorder.QuestsKilling(objectives, name) then
					wanted[npc] = true
					break
				end
			end
		end
	end
	return wanted
end

-- The quests of the player's log: { [questID] = true }
local function logQuests()
	local log, list = C_QuestLog, {}
	for index = 1, (log and log.GetNumQuestLogEntries and log.GetNumQuestLogEntries()) or 0 do
		local info = log.GetInfo(index)
		if info and not info.isHeader and info.questID and info.questID > 0 then
			list[info.questID] = true
		end
	end
	return list
end

function Creatures.Entries(data, locale, wanted)
	local entries = {}
	for npc, creature in pairs(data and data.creatures or {}) do
		entries[#entries + 1] = Creatures.Entry(npc, creature, locale, wanted and wanted[npc])
	end
	table.sort(entries, function(a, b) return a.id < b.id end)
	return entries
end

local provider
local data, wantedKey -- the pack's creatures while on, and which ones a quest wants
local waiting -- a look at the quest log is due

local function keyOf(wanted)
	local list = {}
	for npc in pairs(wanted) do
		list[#list + 1] = npc
	end
	table.sort(list)
	return table.concat(list, ",")
end

-- (Re)builds the results when what the quest log wants changes
local function push(force)
	if not (provider and provider:IsEnabled() and data) then
		return
	end
	local wanted = Creatures.Wanted(data, logQuests(), ns.Recorder.KillObjectives())
	local key = keyOf(wanted)
	if force or key ~= wantedKey then
		wantedKey = key
		provider:SetEntries(Creatures.Entries(data, GetLocale(), wanted))
	end
end

-- /ms debug creatures: how many, and the pack's state
ns.RegisterDebug("creatures", function()
	local found, reason = ns.Packs.Get("creatures")
	local count = 0
	for _ in pairs(found and found.creatures or {}) do
		count = count + 1
	end
	ns.Print(L.DEBUG_CREATURES_RESULT:format(count, tostring(reason or "ok")))
end, L.DEBUG_CREATURES)

local aliases = ns.Words("CREATURES")
provider = MapScoutAPI:RegisterProvider("creatures", {
	name = L.CREATURES_NAME,
	description = L.CREATURES_DESCRIPTION,
	icon = Creatures.ICON,
	filter = table.remove(aliases, 1), -- the main @ word (English, singular)
	filterAliases = aliases,
	OnEnable = function()
		data = ns.Packs.Get("creatures")
		wantedKey = nil
		push(true)
		ns.RegisterEvent("QUEST_LOG_UPDATE", "Creatures", function()
			if not waiting then
				waiting = true
				C_Timer.After(Creatures.LOG_DELAY, function()
					waiting = nil
					push()
				end)
			end
		end)
	end,
	OnDisable = function()
		ns.UnregisterEvent("QUEST_LOG_UPDATE", "Creatures")
		data, wantedKey = nil, nil
		ns.Packs.Release("creatures")
	end,
})
