-- MapScout: creatures, where they are found (built-in provider, through
-- MapScoutAPI).
--   @creature, @enemy (@criatura, @enemigo); categories @rare (@raro) and
--   @boss (@jefe) for the rares and world bosses players have seen (#78; the
--   pack's rank), each with its own toggle; the others have no category
-- One result per creature ("Kobold Miner", subtitle its rank, its level when
-- known and the zones of its areas),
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
-- Other sources (a connector, Creatures.SetExtra, #301) add
-- creatures in the pack's own shape; where the pack has a creature on a map,
-- theirs is left out there, so each map recorded moves to our data by itself.

local _, ns = ...
local L = ns.L

local Creatures = {}
ns.Creatures = Creatures

Creatures.ICON = "Interface\\Icons\\Ability_Hunter_Pet_Wolf"
Creatures.WEIGHT = 0.5
Creatures.QUEST_WEIGHT = 0.8 -- a quest of the log asks to kill it
Creatures.LOG_DELAY = 1 -- seconds: the quest log changes in bursts
Creatures.SYNC_LIMIT = 1000 -- more creatures than this get their entries built in steps (#420)
Creatures.MAX_ZONES = 3 -- zones named in the subtitle, then "... and N more" (all of them are search words)
-- Whether it attacks on sight (#302), a line of its tooltip in the colour of
-- its nameplate (#407: its areas take the colour of its level); nothing when
-- it isn't known (recorded before reactions were, or from another source)
Creatures.REACTIONS = {
	hostile = { text = "CREATURES_HOSTILE", color = { 1, 0.2, 0.15 } },
	neutral = { text = "CREATURES_NEUTRAL", color = { 1, 0.9, 0.1 } },
}
-- A rank of the pack -> its category and the words its subtitle starts with
Creatures.RANKS = {
	rare = { category = "rares", text = "CREATURES_RANK_RARE" },
	rareelite = { category = "rares", text = "CREATURES_RANK_RAREELITE" },
	worldboss = { category = "worldbosses", text = "CREATURES_RANK_WORLDBOSS" },
	elite = { text = "CREATURES_RANK_ELITE" }, -- no category: an elite is no rare, but says so (#383)
}

-- What a creature is, for the start of its subtitle: its rank's words and
-- its level ("Elite · Level 7–10"), either, or nil
function Creatures.Prefix(rankText, levels)
	local level = Creatures.LevelText(levels)
	if rankText and level then
		return rankText .. " · " .. level
	end
	return rankText or level
end

-- Its level for the tooltip ("Level 10", "Level 7–10"), from { min, max }
function Creatures.LevelText(levels)
	if type(levels) ~= "table" or not levels[1] then
		return nil
	end
	if levels[2] and levels[2] ~= levels[1] then
		return L.CREATURES_LEVELS:format(levels[1], levels[2])
	end
	return L.CREATURES_LEVEL:format(levels[1])
end

Creatures.Name = ns.LocalName

-- The middle of an outline's points (it is convex: the middle is inside)
local function middle(place)
	local sx, sy, n = 0, 0, ns.AreaSize(place)
	for i = 1, n do
		local x, y = ns.AreaPoint(place, i)
		sx, sy = sx + x, sy + y
	end
	return sx / n, sy / n
end

-- A pack row { uiMapID, x1, y1, ... } (0-10000) as an area of the result (a
-- string: #418)
local function area(row)
	local points = {}
	for i = 2, #row do
		points[i - 1] = row[i] / 10000
	end
	return ns.Area(row[1], points)
end

-- A creature's subtitle, worked out when shown (ns.Subtitle, #419): what it is
-- before where (#406), "Rare elite · Level 7–10 · Elwynn Forest", and that
-- first part on its own
function Creatures.Describe(entry)
	local rank = Creatures.RANKS[entry.rank]
	local prefix = Creatures.Prefix(rank and L[rank.text], entry.levels)
	local zones = ns.ZonesText(ns.ZonesOf(entry.areas), Creatures.MAX_ZONES)
	if prefix then
		return zones and (prefix .. " · " .. zones) or prefix, prefix
	end
	return zones, nil
end

-- One result for a creature of the pack (what a quest wants: the index, #416)
function Creatures.Entry(npc, creature, locale)
	local areas = {}
	for _, row in ipairs(creature.areas or {}) do
		areas[#areas + 1] = area(row)
	end
	for _, row in ipairs(creature.points or {}) do
		areas[#areas + 1] = area(row)
	end
	for _, each in ipairs(creature.shaped or {}) do
		areas[#areas + 1] = each -- another source's, already in this shape: shared
	end
	if #areas == 0 then
		return nil
	end
	local name = Creatures.Name(creature.names or {}, locale)
	if not name then
		return nil
	end
	local words, seen = {}, {}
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
		local place = ns.MapPlace(ns.AreaMap(each))
		local zone = place and place.name
		if zone and not seen[zone] then
			seen[zone] = true
			words[#words + 1] = zone:lower() -- "jabali elwynn"
		end
	end
	local x, y = middle(areas[1])
	local rank = Creatures.RANKS[creature.rank]
	-- 16 fields at most (#419): a table of 17 keeps room for 32. Its subtitle
	-- is worked out when shown (describe), and how much it weighs comes from
	-- the index (Creatures.WEIGHT, or QUEST_WEIGHT when a quest wants it: #416)
	return ns.ShareFields({
		id = npc,
		name = name,
		rank = creature.rank, -- its subtitle says it ("Rare elite")
		describe = Creatures.Describe, -- the list names only the zones of part of its places (#376)
		category = rank and rank.category or nil,
		keywords = words,
		icon = Creatures.ICON,
		mapID = ns.AreaMap(areas[1]),
		x = x,
		y = y,
		areas = areas,
		levels = creature.levels, -- shared, not copied: thousands of creatures
		levelColors = true, -- its areas in the colour of its level for the player (#407)
		reaction = creature.reaction,
		origin = creature.origin or "mapscout", -- the pack's, unless Creatures.Joined says (#412)
		moreTooltip = Creatures.AddTooltip, -- whether it attacks on sight; how many this character has killed (#372)
	}, Creatures.SHARED)
end

-- What creatures hold alike, kept once for all (ns.ShareFields, #574)
Creatures.SHARED = { "rank", "describe", "category", "icon", "levelColors", "reaction", "origin", "moreTooltip" }

-- Its tooltip's own lines: whether it attacks on sight (#302) and how many
-- of it this character has killed (Core/Kills.lua)
function Creatures.AddTooltip(tooltip, entry)
	local reaction = Creatures.REACTIONS[entry.reaction]
	if reaction then
		local r, g, b = unpack(reaction.color)
		tooltip:AddLine(L[reaction.text], r, g, b)
	end
	if ns.Kills then
		ns.Kills.AddTooltip(tooltip, entry)
	end
end

-- The creatures a quest of the log asks to kill: { [npc] = true }. questIDs:
-- the log's quests { [questID] = true }; objectives: Recorder.KillObjectives()
function Creatures.Wanted(data, questIDs, objectives)
	local wanted = {}
	local killed = ns.Recorder.KilledNames(objectives)
	for npc, creature in pairs(data and data.creatures or {}) do
		for _, questID in ipairs(creature.quests or {}) do
			if questIDs[questID] then
				wanted[npc] = true
				break
			end
		end
		if not wanted[npc] and #objectives > 0 then
			for _, name in pairs(creature.names or {}) do
				if killed[name] then
					wanted[npc] = true
					break
				end
			end
		end
		ns.StepPause() -- thousands with a connector's: in steps when asked so (lookWanted)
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

-- The creatures' NPC IDs in order (an entry's id is its NPC ID): the same
-- list on every build
function Creatures.Order(data)
	local npcs = {}
	for npc in pairs(data and data.creatures or {}) do
		npcs[#npcs + 1] = npc
	end
	table.sort(npcs)
	return npcs
end

function Creatures.Entries(data, locale, wanted)
	local entries = {}
	for _, npc in ipairs(Creatures.Order(data)) do
		entries[#entries + 1] = Creatures.Entry(npc, data.creatures[npc], locale, wanted and wanted[npc])
	end
	return entries
end

-- The maps a creature of the pack is on: { [uiMapID] = true }
local function mapsOf(creature)
	local maps = {}
	for _, rows in ipairs({ creature.areas or {}, creature.points or {} }) do
		for _, row in ipairs(rows) do
			maps[row[1]] = true
		end
	end
	return maps
end

-- The areas of another source (shaped) that are not on the given maps
local function areasOff(areas, maps)
	local list = {}
	for _, each in ipairs(areas or {}) do
		if not maps[ns.AreaMap(each)] then
			list[#list + 1] = each
		end
	end
	return list
end

-- The pack's creatures joined with other sources' ({ [source] = { [npc] =
-- { names, shaped } } }, shaped: areas as entries carry them): { creatures =
-- { [npc] = creature } }. The pack wins: another source's areas on a map
-- where the pack has that creature are left out. Tables are shared, not
-- copied.
function Creatures.Joined(data, extra)
	local packed = data and data.creatures or {}
	if not next(extra or {}) then
		return data
	end
	local creatures = {}
	for npc, creature in pairs(packed) do
		creatures[npc] = creature
	end
	local sources = {}
	for source in pairs(extra) do
		sources[#sources + 1] = source
	end
	table.sort(sources) -- the same result on every build
	for _, source in ipairs(sources) do
		for npc, other in pairs(extra[source]) do
			local mine = creatures[npc]
			if not mine then
				other.origin = other.origin or source -- the source's own table: the same every build
				creatures[npc] = other
			else
				local shaped = areasOff(other.shaped, mapsOf(mine))
				for _, each in ipairs(mine.shaped or {}) do -- an earlier source's
					shaped[#shaped + 1] = each
				end
				-- what ours doesn't know (its rank, its level) comes from the other source (#383)
				local learns = (other.rank and not mine.rank) or (other.levels and not mine.levels)
				if #shaped > 0 or learns then
					local names = {}
					for locale, name in pairs(other.names or {}) do
						names[locale] = name
					end
					for locale, name in pairs(mine.names or {}) do
						names[locale] = name -- the pack's names first
					end
					creatures[npc] = { names = names, quests = mine.quests, also = mine.also,
						rank = mine.rank or other.rank, levels = mine.levels or other.levels,
						reaction = mine.reaction, areas = mine.areas, points = mine.points,
						shaped = #shaped > 0 and shaped or mine.shaped,
						origin = ns.JoinOrigins(mine.origin or "mapscout", other.origin or source) }
				end
			end
		end
	end
	return { creatures = creatures }
end

local provider
local building -- the entries being built in steps (push)
local extra = {} -- source -> its creatures (Creatures.SetExtra)
local data, wantedKey -- the pack's creatures (joined with extra) while on, and which ones a quest wants
local wantedNow = {} -- npc -> true: a quest of the log asks to kill it (Index.SetWanted, #416)
local waiting -- a look at the quest log is due

local function keyOf(wanted)
	local list = {}
	for npc in pairs(wanted) do
		list[#list + 1] = npc
	end
	table.sort(list)
	return table.concat(list, ",")
end

-- What the quest log wants: which creatures go first. Nothing is built
-- again (#416): the index scores them with QUEST_WEIGHT through
-- Index.SetWanted, and searches are told it changed.
local looking -- what the quest log wants, being worked out in steps

local function lookWanted()
	if not (provider and provider:IsEnabled() and data) then
		return
	end
	ns.StopSteps(looking)
	looking = ns.RunInSteps(function() -- up to 18 ms at once with a connector's creatures
		local wanted = Creatures.Wanted(data, logQuests(), ns.Recorder.KillObjectives())
		local key = keyOf(wanted)
		if key ~= wantedKey and provider:IsEnabled() then
			wantedKey, wantedNow = key, wanted
			ns.Index.WantedChanged("creatures")
		end
	end)
end

ns.Index.SetWanted("creatures", function(entry)
	return wantedNow[entry.id]
end, Creatures.QUEST_WEIGHT)

-- (Re)builds the results: only when the creatures themselves change (the
-- pack, another source's), never for the quest log (lookWanted)
local function push()
	if not (provider and provider:IsEnabled() and data) then
		return
	end
	local npcs, locale = Creatures.Order(data), GetLocale()
	if #npcs <= Creatures.SYNC_LIMIT then
		building = nil
		provider:SetEntries(Creatures.Entries(data, locale), { frozen = true })
		return
	end
	-- thousands (with a connector's): a few each frame, so the game never
	-- stalls (#420: 81 ms in one frame at login)
	local build = { npcs = npcs, creatures = data.creatures, index = 1, entries = {} }
	building = build
	local function step()
		if building ~= build then
			return -- replaced by a newer build, or turned off
		end
		local budget = ns.FrameBudget()
		local started = debugprofilestop()
		while build.index <= #npcs and budget > 0 do
			local npc = npcs[build.index]
			build.entries[#build.entries + 1] = Creatures.Entry(npc, build.creatures[npc], locale)
			build.index = build.index + 1
			if debugprofilestop() - started > budget then
				break
			end
		end
		ns.SpendFrameBudget(debugprofilestop() - started, ns.LOADING_SELF) -- still loading (#628)
		if build.index <= #npcs then
			C_Timer.After(0, step)
			return
		end
		building = nil
		if provider:IsEnabled() then
			provider:SetEntries(build.entries, { frozen = true })
		end
	end
	C_Timer.After(0, step)
end

-- Another source's creatures ({ [npc] = { names = { [locale] = name },
-- shaped = { { mapID, points = { x1, y1, ... } } } } }: areas as result
-- entries carry them, 0-1, shared with the entries), or nil to drop them.
-- Shown with this provider's option and @ words.
function Creatures.SetExtra(source, creatures)
	extra[source] = creatures
	if provider and provider:IsEnabled() then
		data = Creatures.Joined(ns.Packs.Get("creatures"), extra)
		push()
		lookWanted() -- new creatures a quest may want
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

local function category(id, name, words)
	local list = ns.Words(words)
	return { id = id, name = name, filter = table.remove(list, 1), filterAliases = list }
end

local aliases = ns.Words("CREATURES")
ns.Registry.Trust("creatures") -- our own: only the quick checks in the game
provider = MapScoutAPI:RegisterProvider("creatures", {
	name = L.CREATURES_NAME,
	description = L.CREATURES_DESCRIPTION,
	icon = Creatures.ICON,
	filter = table.remove(aliases, 1), -- the main @ word (English, singular)
	filterAliases = aliases,
	categories = { category("rares", L.CREATURES_RARES, "CREATURES_RARES"),
		category("worldbosses", L.CREATURES_WORLDBOSSES, "CREATURES_WORLDBOSSES") },
	OnEnable = function()
		data = Creatures.Joined(ns.Packs.Get("creatures"), extra)
		wantedKey = nil
		push()
		lookWanted()
		ns.RegisterEvent("QUEST_LOG_UPDATE", "Creatures", function()
			if not waiting then
				waiting = true
				C_Timer.After(Creatures.LOG_DELAY, function()
					waiting = nil
					lookWanted()
				end)
			end
		end)
	end,
	OnDisable = function()
		ns.UnregisterEvent("QUEST_LOG_UPDATE", "Creatures")
		ns.StopSteps(looking)
		data, wantedKey, building, wantedNow, looking = nil, nil, nil, {}, nil
		ns.Packs.Release("creatures")
	end,
})
