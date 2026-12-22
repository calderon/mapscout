-- MapScout ATT: what AllTheThings knows of WoW Forever that MapScout and
-- QuestieDB don't (#603). AllTheThings (ATT) ships a database just for
-- Forever, with Forever's own quests. It is read at runtime through its
-- global (_G.AllTheThings: SearchForField / SearchForFieldContainer, its
-- internal API, with no documentation); nothing is copied into MapScout
-- (its licence files disagree: nothing of it goes into our data packs).
--
-- Our data and QuestieDB come first, always; ATT only fills in:
--   * the quests nobody else knows (in a probe on 20/12/2026: 184 of its
--     5,512 Forever quests) are found by their title (MapScout's "known
--     quests", MapScoutAPI:SetExtra("knownquests", "att", ...)). ATT has no
--     quest titles: they come from the game's server, asked for a few at a
--     time (C_QuestLog.RequestLoadQuestByID, about 30 answered in 0.3 s) and
--     kept per language in MapScoutATTDB, so each is asked once. A quest the
--     server doesn't know (from another version of the game) is kept as
--     such and never asked again. Quests of the other faction are left out.
--   * the questions MapScout asks (API/Lookups.lua), answered after
--     QuestieDB's (they are given later, at login) and only when ATT knows:
--     a quest's title and level ("questInfo"), who gives it ("questWho"),
--     the quests before it ("questChain"), the reputation it needs
--     ("questReputation", #668), an NPC's title ("npcTitle") and where it
--     stands ("npcSpot").
-- If ATT's functions are missing or answer in another shape, the connector
-- turns itself off quietly (Att.Read).

local _, ns = ...
local L = ns.L

local Att = {}
ns.Att = Att

Att.ASK_STEP = 20 -- quest titles asked of the server at a time
Att.ASK_EVERY = 1 -- seconds between asks
Att.START = 10 -- seconds after login before asking (MapScout's own work first)
Att.HORDE, Att.ALLIANCE = 1, 2 -- ATT's r (the side a quest is for)

local att -- AllTheThings' functions, once they read well

-- AllTheThings' functions, or nil when they are missing (the connector does
-- nothing then)
function Att.Read(global)
	if type(global) ~= "table" then
		return nil
	end
	if type(global.SearchForField) ~= "function" or type(global.SearchForFieldContainer) ~= "function" then
		return nil
	end
	return global
end

-- The first record ATT has for field = id, or nil (its errors count as not knowing)
function Att.First(field, id)
	if not att then
		return nil
	end
	local ok, found = pcall(att.SearchForField, field, id)
	local first = ok and type(found) == "table" and found[1]
	return type(first) == "table" and first or nil
end

-- A field of an ATT record (they work it out through metatables, and may fail)
local function get(record, key)
	local ok, value = pcall(function() return record[key] end)
	return ok and value or nil
end

local function ids(list)
	local out = {}
	for _, id in ipairs(type(list) == "table" and list or {}) do
		if type(id) == "number" and id > 0 then
			out[#out + 1] = id
		end
	end
	return out
end

-- One place of an ATT record's coords ({ [mapID] = { { x, y }, ... } }, 0-100):
-- mapID, x, y (0-1), the lowest map ID first so it is always the same; nil
-- when it has none
function Att.Spot(coords)
	if type(coords) ~= "table" then
		return nil
	end
	local maps = {}
	for mapID in pairs(coords) do
		if type(mapID) == "number" then
			maps[#maps + 1] = mapID
		end
	end
	table.sort(maps)
	for _, mapID in ipairs(maps) do
		for _, point in ipairs(type(coords[mapID]) == "table" and coords[mapID] or {}) do
			local x, y = type(point) == "table" and point[1], type(point) == "table" and point[2]
			if type(x) == "number" and type(y) == "number" and x >= 0 and x <= 100 and y >= 0 and y <= 100 then
				return mapID, x / 100, y / 100
			end
		end
	end
	return nil
end

-- Titles ----------------------------------------------------------------------

-- The saved titles of this language: { [questID] = title, or false (the
-- server doesn't know it) }
function Att.Titles(saved, locale)
	saved.titles = type(saved.titles) == "table" and saved.titles or {}
	saved.titles[locale] = type(saved.titles[locale]) == "table" and saved.titles[locale] or {}
	return saved.titles[locale]
end

local titles = {} -- this language's, once read

-- The saved titles to use (Att.Titles' table): set at login
function Att.UseTitles(saved)
	titles = saved
end

-- A quest's title: the game's when it has it, else the one saved, else nil
function Att.Title(questID)
	local log = C_QuestLog
	local title = log and log.GetTitleForQuestID and log.GetTitleForQuestID(questID)
	if type(title) == "string" and title ~= "" then
		titles[questID] = title
		return title
	end
	local saved = titles[questID]
	return type(saved) == "string" and saved or nil
end

-- The quests only ATT knows, for this side: those not in our pack (pack:
-- { [questID] = ... }) and that no other source names (known(questID):
-- true when it does). Sorted. Pure.
function Att.OnlyHere(all, pack, known, side)
	local out = {}
	for questID, records in pairs(all or {}) do
		if type(questID) == "number" and not (pack and pack[questID]) and not known(questID) then
			local record = type(records) == "table" and records[1]
			local r = record and get(record, "r")
			if not (side and type(r) == "number" and r ~= side) then
				out[#out + 1] = questID
			end
		end
	end
	table.sort(out)
	return out
end

-- MapScout's "known quests" list: { { questID, title }, ... } of those with a title
function Att.Known(list)
	local out = {}
	for _, questID in ipairs(list) do
		local title = Att.Title(questID)
		if title then
			out[#out + 1] = { questID, title }
		end
	end
	return out
end

local only = {} -- the quests only ATT knows, for this character
local asking = {} -- questID -> true while asked
local ticker

Att.stats = {}

local function publish()
	MapScoutAPI:SetExtra("knownquests", ns.SOURCE, Att.Known(only))
end

-- Those still to ask: no title known, and not known to be missing
function Att.ToAsk(list)
	local out = {}
	for _, questID in ipairs(list) do
		if titles[questID] == nil and not Att.Title(questID) then
			out[#out + 1] = questID
		end
	end
	return out
end

local function askSome()
	local list = Att.ToAsk(only)
	if #list == 0 then
		if ticker then
			ticker:Cancel()
			ticker = nil
		end
		publish()
		return
	end
	local n = 0
	for _, questID in ipairs(list) do
		if n >= Att.ASK_STEP then
			break
		end
		if not asking[questID] then
			asking[questID] = true
			n = n + 1
			C_QuestLog.RequestLoadQuestByID(questID)
		end
	end
	ns.SpendFrameBudget(0) -- the results say AllTheThings is still loading meanwhile (#569)
	publish()
end

-- The server's answer for a title asked
local function answered(_, questID, success)
	if not asking[questID] then
		return
	end
	asking[questID] = nil
	if success then
		local title = Att.Title(questID)
		titles[questID] = title or false
	else
		titles[questID] = false -- not a quest of this server: never asked again
	end
end

-- Works out the quests only ATT knows and asks for their titles
function Att.Start()
	local ok, all = pcall(att.SearchForFieldContainer, "questID")
	if not ok or type(all) ~= "table" then
		att = nil
		return
	end
	local data = ns.PackCategory("quests")
	local pack = data and data.quests
	local faction = UnitFactionGroup("player")
	local side = faction == "Horde" and Att.HORDE or faction == "Alliance" and Att.ALLIANCE or nil
	only = Att.OnlyHere(all, pack, function(questID)
		-- another source's answer: our own (given at login) doesn't count
		local info, source = MapScoutAPI:AskLookup("questInfo", questID)
		return source ~= ns.SOURCE and type(info) == "table" and type(info.title) == "string" and info.title ~= ""
	end, side)
	ns.ReleasePackCategory("quests")
	Att.stats = { only = #only }
	publish()
	if #Att.ToAsk(only) > 0 and not ticker then
		ticker = C_Timer.NewTicker(Att.ASK_EVERY, askSome)
		askSome()
	end
end

-- MapScout's questions -----------------------------------------------------------

local function npcName(npcID)
	local npc = Att.First("npcID", npcID)
	local name = npc and get(npc, "name")
	return type(name) == "string" and name ~= "" and name or nil
end

Att.LOOKUPS = {
	questInfo = function(questID)
		local quest = Att.First("questID", questID)
		if not quest then
			return nil
		end
		local title, level = Att.Title(questID), get(quest, "lvl")
		level = type(level) == "number" and level > 0 and level or nil
		return (title or level) and { title = title, level = level } or nil
	end,
	questWho = function(questID)
		local quest = Att.First("questID", questID)
		local givers = {}
		for _, npcID in ipairs(ids(quest and get(quest, "qgs"))) do
			local name = npcName(npcID)
			if name then
				givers[#givers + 1] = { name = name, kind = "npc", id = npcID }
			end
		end
		return #givers > 0 and { givers = givers, enders = {} } or nil
	end,
	questChain = function(questID)
		local quest = Att.First("questID", questID)
		local before = ids(quest and get(quest, "sourceQuests"))
		return #before > 0 and { before = before } or nil
	end,
	-- ATT's minReputation: { factionID, points } (checked in Forever, 22/12/2026)
	questReputation = function(questID)
		local quest = Att.First("questID", questID)
		local wanted = quest and get(quest, "minReputation")
		if type(wanted) == "table" and type(wanted[1]) == "number" and type(wanted[2]) == "number" then
			return { faction = wanted[1], points = wanted[2] }
		end
		return nil
	end,
	npcTitle = function(npcID)
		local npc = Att.First("npcID", npcID)
		local title = npc and get(npc, "title")
		return type(title) == "string" and title ~= "" and title or nil
	end,
	npcSpot = function(npcID)
		local npc = Att.First("npcID", npcID)
		local mapID, x, y = Att.Spot(npc and get(npc, "coords"))
		return mapID and { mapID, x, y } or nil
	end,
}

-- Starting --------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(_, event, ...)
	if event == "QUEST_DATA_LOAD_RESULT" then
		answered(event, ...)
		return
	end
	att = Att.Read(rawget(_G, "AllTheThings"))
	if not att then
		return -- not readable: nothing at all
	end
	MapScoutATTDB = type(MapScoutATTDB) == "table" and MapScoutATTDB or {}
	Att.UseTitles(Att.Titles(MapScoutATTDB, GetLocale()))
	-- given now, after QuestieDB's (set when it loads): theirs answer first
	for name, fn in pairs(Att.LOOKUPS) do
		MapScoutAPI:SetLookup(ns.SOURCE, name, fn)
	end
	frame:RegisterEvent("QUEST_DATA_LOAD_RESULT")
	C_Timer.After(Att.START, function()
		if att then
			Att.Start()
		end
	end)
end)

ns.RegisterDebug("att", function()
	local state = att and L.DEBUG_ATT_ON or L.DEBUG_ATT_OFF
	local titled = #Att.Known(only)
	ns.Print(L.DEBUG_ATT_RESULT:format(state, #only, titled, #Att.ToAsk(only)))
	for _, quest in ipairs(Att.Known(only)) do
		DEFAULT_CHAT_FRAME:AddMessage(("  %d %s"):format(quest[1], quest[2]))
	end
end, L.DEBUG_ATT)
