-- MapScout contributions: the window that shows what was saved, readable,
-- before sending it (the copy window, UI/CopyWindow.lua, without an address
-- nor a button). Every record kept, sent or not, by group:
--   services   NPCs with a service (vendors and quartermasters too)
--   trainers   NPCs that teach (with the skill)
--   objects    mailboxes, anvils, forges and meeting stones
--   directions what city guards marked when asked
--   entrances  dungeon and raid entrances
--   graveyards graveyards (on dying, or talking to a spirit healer)
--   quests     quests, with who gives and who takes them
--   questitems where items that quests ask for drop, and from what
--   kills      where creatures are killed
--   sightings  where rares and world bosses were seen, and creatures
--              reached as the focus
--   opened     world objects opened (chests, books)
--   pools      fishing pools fished in (#462)
--   drops      where items drop, and from what
--   stock      what vendors sell (how many items)
--   training   what trainers teach (how many spells)
--   loot       what creatures dropped (#624): corpses looted, items seen
--   skinning   what creatures gave when skinned (#719): corpses skinned, items seen
--   questtimes how long each quest handed in took (#677)
--   deaths     where the player was killed, and by what (#677)
--   nothing    searches that found nothing (#679)
-- Each group says how many it has and how many are not sent yet, and one line
-- per record with what will be sent of it (name, what it is, where); a sent
-- one says so. Opened from the options and the link in /ms contribute status
-- (Contribute.SavedLink), which also lists each group's counts.

local _, ns = ...
local L = ns.L

local Contribute = ns.Contribute

local LINK = "addon:MapScout:saved"
local LINK_COLOR = "ff71d5ff" -- as the game's links

local View = {}
Contribute.View = View

View.GROUPS = { "services", "trainers", "objects", "directions", "entrances", "graveyards", "quests", "questitems", "kills", "sightings", "opened", "pools", "drops", "stock", "training", "loot", "skinning", "questtimes", "deaths", "nothing" }

-- Which group a kept record is in (kind as in Contribute.KINDS)
local function groupOf(kind, entry)
	if kind == "npcs" then
		return entry.services and entry.services.trainer and "trainers" or "services"
	end
	return kind
end

local function zoneName(mapID)
	local info = mapID and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
	return info and info.name or nil
end

-- "Ironforge 35.6, 60.4" (without a known name, only the numbers)
local function where(mapID, x, y)
	local spot = (x and y) and ("%.1f, %.1f"):format(x * 100, y * 100) or nil
	local zone = zoneName(mapID)
	if zone and spot then
		return zone .. " " .. spot
	end
	return zone or spot or "?"
end

local function serviceName(service)
	local key = "SERVICE_" .. service
	return ns.L_EN[key] and L[key] or service
end

-- What the record's services are called: "Bank, Repairs"
local SERVICE_KEYS = {
	bank = "bank", auction = "auction", vendor = "vendor", stable = "stable", guild = "guild", tabard = "guild",
	battlemaster = "battle", innkeeper = "inn", transmog = "transmog", barber = "barber", repair = "repair",
	mailbox = "mailbox", anvil = "anvil", forge = "forge",
}

local function servicesText(services)
	local names = {}
	for service, on in pairs(services or {}) do
		if on and service ~= "trainer" then
			if service == "guildbank" then
				names[#names + 1] = L.CONTRIBUTE_GUILD_BANK
			else
				names[#names + 1] = serviceName(SERVICE_KEYS[service] or service)
			end
		end
	end
	table.sort(names)
	return table.concat(names, ", ")
end

local function named(entry)
	if entry.title and entry.title ~= "" then
		return ("%s (%s)"):format(entry.name or "?", entry.title)
	end
	return entry.name or "?"
end

local function whoNames(list)
	local names = {}
	for _, who in pairs(list or {}) do
		names[#names + 1] = who.name or "?"
	end
	table.sort(names)
	return table.concat(names, ", ")
end

-- One line per record: what it is and where
local LINE = {}

function LINE.services(e)
	local what = servicesText(e.services)
	return ("%s: %s · %s"):format(named(e), what ~= "" and what or "?", where(e.map, e.x, e.y))
end

function LINE.trainers(e)
	local what = e.skill and e.skill ~= "" and L.CONTRIBUTE_VIEW_TRAINER:format(e.skill) or L.SERVICE_trainer
	return ("%s: %s · %s"):format(named(e), what, where(e.map, e.x, e.y))
end

function LINE.objects(e)
	local what = e.service == "meetingstone" and L.CONTRIBUTE_MEETING_STONE
		or serviceName(SERVICE_KEYS[e.service] or e.service or "?")
	return ("%s · %s"):format(what, where(e.map, e.x, e.y))
end

function LINE.directions(e)
	local text = ("%s · %s"):format(e.name or L.CONTRIBUTE_PLACE, where(e.map, e.x, e.y))
	if e.asked and e.asked ~= "" then
		text = text .. " · " .. L.CONTRIBUTE_VIEW_ASKED:format(e.asked)
	end
	return text
end

function LINE.entrances(e)
	return ("%s (%s) · %s"):format(e.name or "?", e.kind == "raid" and L.DUNGEONS_RAID or L.DUNGEONS_DUNGEON,
		where(e.map, e.x, e.y))
end

function LINE.graveyards(e)
	local how = e.how == "healer" and L.CONTRIBUTE_VIEW_HEALER or L.CONTRIBUTE_VIEW_DIED
	return ("%s (%s) · %s"):format(L.CONTRIBUTE_GRAVEYARD, how, where(e.map, e.x, e.y))
end

function LINE.quests(e)
	local text = e.title or "?"
	if e.level then
		text = text .. " · " .. L.CONTRIBUTE_VIEW_LEVEL:format(e.level)
	end
	local givers, enders = whoNames(e.givers), whoNames(e.enders)
	if givers ~= "" then
		text = text .. " · " .. L.CONTRIBUTE_VIEW_GIVER:format(givers)
	end
	if enders ~= "" then
		text = text .. " · " .. L.CONTRIBUTE_VIEW_ENDER:format(enders)
	end
	return text
end

function LINE.questitems(e)
	local text = ("%s · %s"):format(e.name or "?", Contribute.FromText(e))
	if e.map then
		text = text .. " · " .. where(e.map, e.x, e.y)
	end
	return text
end

-- A drop keeps no creature name (a kill has it): the name of a kept kill of
-- the same creature, or only what kind of source it was, as the place follows
local function dropFrom(e)
	if e.source == "item" then
		return L.CONTRIBUTE_FROM_CONTAINER
	elseif e.source == "npc" then
		local data = ns.db and ns.db.contribution or {}
		for _, kill in pairs(data.kills or {}) do
			if kill.npc == e.sourceID and kill.name then
				return L.CONTRIBUTE_FROM:format(kill.name)
			end
		end
		return L.CONTRIBUTE_FROM_CREATURE_PLAIN
	end
	return L.CONTRIBUTE_FROM_OBJECT_PLAIN
end

function LINE.drops(e)
	local text = ("%s · %s"):format(e.name or "?", dropFrom(e))
	if e.map then
		text = text .. " · " .. where(e.map, e.x, e.y)
	elseif e.instanceName then -- inside a dungeon or raid (#432)
		text = text .. " · " .. e.instanceName
	end
	return text
end

function LINE.stock(e)
	local n = 0
	for _ in pairs(e.items or {}) do
		n = n + 1
	end
	return ("%s · %s"):format(e.name or "?", n == 1 and L.CONTRIBUTE_STOCK_ONE or L.CONTRIBUTE_STOCK:format(n))
end

function LINE.training(e)
	local n = 0
	for _ in pairs(e.services or {}) do
		n = n + 1
	end
	return ("%s · %s"):format(e.name or "?", n == 1 and L.CONTRIBUTE_TRAINING_ONE or L.CONTRIBUTE_TRAINING:format(n))
end

-- A creature's name for a loot count's line (#647; the count keeps only its
-- ID): a kill or sighting of it that was kept, else our pack's creatures
-- (when built), else nil. Looked up for the line only: nothing is recorded
function View.CreatureName(npc)
	local data = ns.db and ns.db.contribution or {}
	for _, kind in ipairs({ "kills", "sightings" }) do
		for _, entry in pairs(data[kind] or {}) do
			if entry.npc == npc and entry.name and entry.name ~= "" then
				return entry.name
			end
		end
	end
	local packs = ns.Packs
	local pack = packs and packs.IsBuilt and packs.IsBuilt("creatures") and packs.Get("creatures")
	local creature = pack and pack.creatures and pack.creatures[npc]
	return creature and ns.LocalName and ns.LocalName(creature.names, GetLocale()) or nil
end

function LINE.loot(e)
	local n = 0
	for _ in pairs(e.items or {}) do
		n = n + 1
	end
	local name = View.CreatureName(e.npc) or L.CONTRIBUTE_LOOT_CREATURE:format(e.npc or 0)
	local corpses = e.loots == 1 and L.CONTRIBUTE_LOOT_CORPSES_ONE or L.CONTRIBUTE_LOOT_CORPSES:format(e.loots or 0)
	local items = n == 1 and L.CONTRIBUTE_LOOT_ITEMS_ONE or L.CONTRIBUTE_LOOT_ITEMS:format(n)
	return ("%s · %s · %s"):format(name, corpses, items)
end

function LINE.skinning(e)
	local n = 0
	for _ in pairs(e.items or {}) do
		n = n + 1
	end
	local name = View.CreatureName(e.npc) or L.CONTRIBUTE_LOOT_CREATURE:format(e.npc or 0)
	local corpses = e.loots == 1 and L.CONTRIBUTE_SKIN_CORPSES_ONE or L.CONTRIBUTE_SKIN_CORPSES:format(e.loots or 0)
	local items = n == 1 and L.CONTRIBUTE_LOOT_ITEMS_ONE or L.CONTRIBUTE_LOOT_ITEMS:format(n)
	return ("%s · %s · %s"):format(name, corpses, items)
end

-- A quest's title for a quest time's line: a quest kept, else the game's
-- (when it knows it), else nil
function View.QuestTitle(quest)
	local data = ns.db and ns.db.contribution or {}
	local kept = data.quests and data.quests[quest]
	if kept and kept.title and kept.title ~= "" then
		return kept.title
	end
	local title = C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(quest)
	return type(title) == "string" and title ~= "" and title or nil
end

function LINE.questtimes(e)
	local title = View.QuestTitle(e.quest) or L.CONTRIBUTE_QUEST_UNKNOWN:format(e.quest or 0)
	local minutes = e.minutes == 1 and L.CONTRIBUTE_MINUTES_ONE or L.CONTRIBUTE_MINUTES:format(e.minutes or 0)
	return ("%s · %s"):format(title, minutes)
end

function LINE.deaths(e)
	local name = View.CreatureName(e.npc) or L.CONTRIBUTE_LOOT_CREATURE:format(e.npc or 0)
	if e.level then
		name = ("%s · %s"):format(name, L.CONTRIBUTE_DEATH_LEVEL:format(e.level))
	end
	return ("%s · %s"):format(name, where(e.map, e.x, e.y))
end

function LINE.nothing(e)
	local zone = zoneName(e.map)
	local words = L.CONTRIBUTE_SEARCH_WORDS:format(e.words or "")
	return zone and ("%s · %s"):format(words, zone) or words
end

function LINE.kills(e)
	return ("%s · %s · %s"):format(e.name or "?", Contribute.KillText(e), where(e.map, e.x, e.y))
end

function LINE.sightings(e)
	local what = e.rank and L["CONTRIBUTE_RANK_" .. e.rank] or L.CONTRIBUTE_FOCUSED
	if e.level then
		what = L.CONTRIBUTE_RANK_LEVEL:format(what, e.level)
	end
	return ("%s · %s · %s"):format(e.name or "?", what, where(e.map, e.x, e.y))
end

function LINE.pools(e)
	return ("%s · %s"):format(e.name or "?", where(e.map, e.x, e.y))
end

function LINE.opened(e)
	return ("%s · %s"):format(e.name or L.CONTRIBUTE_OPENED_PLAIN, where(e.map, e.x, e.y))
end

-- Every group with what it has: { group, total, new, lines }, in GROUPS'
-- order; lines sorted, the ones not sent yet first
function View.Groups()
	local data = ns.db and ns.db.contribution or {}
	local byGroup = {}
	for _, group in ipairs(View.GROUPS) do
		byGroup[group] = { group = group, total = 0, new = 0, unsent = {}, sent = {} }
	end
	for _, kind in ipairs(Contribute.KINDS) do
		for _, entry in pairs(data[kind] or {}) do
			local g = byGroup[groupOf(kind, entry)]
			g.total = g.total + 1
			local text = LINE[g.group](entry)
			if entry.sent then
				g.sent[#g.sent + 1] = text .. " " .. L.CONTRIBUTE_VIEW_SENT
			else
				g.new = g.new + 1
				g.unsent[#g.unsent + 1] = text
			end
		end
	end
	local list = {}
	for _, group in ipairs(View.GROUPS) do
		local g = byGroup[group]
		table.sort(g.unsent)
		table.sort(g.sent)
		g.lines = g.unsent
		for _, text in ipairs(g.sent) do
			g.lines[#g.lines + 1] = text
		end
		g.unsent, g.sent = nil, nil
		list[#list + 1] = g
	end
	return list
end

-- The groups of some records (Export.Collect's picked: { kind, key, entry }),
-- for the share window (#645): { { group, label, count, lines } } in GROUPS'
-- order, only those with something, lines sorted
function View.PickedGroups(picked)
	local byGroup = {}
	for _, item in ipairs(picked or {}) do
		local group = groupOf(item[1], item[3])
		local g = byGroup[group]
		if not g then
			g = { group = group, label = L["CONTRIBUTE_GROUP_" .. group], count = 0, lines = {} }
			byGroup[group] = g
		end
		g.count = g.count + 1
		g.lines[#g.lines + 1] = LINE[group](item[3])
	end
	local list = {}
	for _, group in ipairs(View.GROUPS) do
		local g = byGroup[group]
		if g then
			table.sort(g.lines)
			list[#list + 1] = g
		end
	end
	return list
end

-- "Services: 3 in all, 2 not sent" for each group that has something
function View.CountLines(groups)
	local lines = {}
	for _, g in ipairs(groups or View.Groups()) do
		if g.total > 0 then
			lines[#lines + 1] = "· " .. L.CONTRIBUTE_VIEW_COUNT:format(L["CONTRIBUTE_GROUP_" .. g.group], g.total, g.new)
		end
	end
	return lines
end

-- What the copy window is given (nil when nothing is kept)
function View.Spec()
	local groups = View.Groups()
	local counts = View.CountLines(groups)
	if #counts == 0 then
		return nil
	end
	local text = {}
	for _, g in ipairs(groups) do
		if g.total > 0 then
			if #text > 0 then
				text[#text + 1] = ""
			end
			text[#text + 1] = L["CONTRIBUTE_GROUP_" .. g.group]
			for _, line in ipairs(g.lines) do
				text[#text + 1] = "· " .. line
			end
		end
	end
	return {
		title = L.CONTRIBUTE_VIEW_TITLE,
		intro = L.CONTRIBUTE_VIEW_INTRO .. "\n" .. table.concat(counts, "\n"),
		text = table.concat(text, "\n"),
	}
end

-- Opens the window; with nothing kept, says so in the chat instead
function Contribute.ShowSaved()
	local spec = View.Spec()
	if spec then
		ns.CopyWindow.Open(spec)
	else
		ns.Print(L.CONTRIBUTE_NOTHING_SAVED)
	end
end

-- The chat link that opens the window: "See what was saved"
function Contribute.SavedLink()
	return ("|c%s|H%s|h%s|h|r"):format(LINK_COLOR, LINK, L.CONTRIBUTE_VIEW_LINK)
end

local function onLink(link)
	if link == LINK then
		Contribute.ShowSaved()
		return true
	end
	return false
end
View.OnLink = onLink

if EventRegistry and EventRegistry.RegisterCallback then
	EventRegistry:RegisterCallback("SetItemRef", function(_, link)
		onLink(link)
	end, View)
elseif hooksecurefunc then
	hooksecurefunc("SetItemRef", onLink)
end
