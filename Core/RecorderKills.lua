-- MapScout recorder, kills: notices where creatures are killed by the player,
-- their pet or their group, and tells it as a "kill" moment (see
-- Core/Recorder.lua). It stores nothing, like the rest of the recorder.
-- What fn gets, once per kill:
--   { npc, name, level, reaction, locale, quests, map, x, y, at }
--   npc        the creature's NPC ID (from its GUID)
--   name       its name, as the game wrote it (the client's language)
--   level      its level, when the game tells it (not for a "??" one)
--   reaction   "hostile" (it attacks on sight: a red nameplate) or "neutral"
--              (it only fights back: yellow), when the game tells it
--   quests     the kill objectives of the player's log that name it, as
--              "quest:objective" ("83:1"), sorted; nil when none
--   map, x, y  where the player stood at the kill
-- Nothing about who dealt the killing blow is told.
-- Checked in Forever's client (#241): addons have no combat log there
-- (CombatLogGetCurrentEventInfo is missing, and registering
-- COMBAT_LOG_EVENT_UNFILTERED is blocked: the game offers to disable the
-- addon). Forever has events of its own instead: PARTY_KILL (the attacker's
-- GUID, the victim's GUID) for each kill by the player, their pet or their
-- group, also in combat; and UNIT_DIED (the victim's GUID) for any death
-- nearby, also other players' kills, so it is not used. What the creature is
-- (name, level, type, whether it can be attacked) comes from a unit that shows
-- it at that moment: its nameplate (also when it is not the target) or the
-- target. Critters have no nameplate: a kill no unit shows is left out. A
-- kill objective gives no NPC ID, only its text ("Gromug: 0/1", "Bandido
-- Defias asesinado: 3/15"), so a quest is linked to a creature by name.
-- At the kill (also in combat) only what its unit shows and where the player
-- stands are noted; the quests are looked up and the kill told once the fight
-- is over (PLAYER_REGEN_ENABLED).

local _, ns = ...

local Recorder = ns.Recorder
local round = Recorder.Round

-- Creature types left out (UnitCreatureType's second value): critters,
-- totems, non-combat pets and gas clouds
Recorder.SKIP_TYPES = { [8] = true, [11] = true, [12] = true, [13] = true }
Recorder.WAITING_KILLS = 30 -- most kills kept while in combat

-- The units that may show a dead creature
local UNITS = { "target", "focus", "mouseover", "softenemy" }
for i = 1, 40 do
	UNITS[#UNITS + 1] = "nameplate" .. i
end

-- Whether the game lets an addon read a value (not a secret one)
local function readable(value)
	return value ~= nil and not (issecretvalue and issecretvalue(value))
end

-- The unit showing a GUID now, or nil
local function unitOf(guid)
	for _, unit in ipairs(UNITS) do
		local shown = UnitGUID(unit)
		if readable(shown) and shown == guid then
			return unit
		end
	end
	return nil
end

-- A creature's reaction to the player, from UnitReaction's value: 1-3 hostile
-- (red), 4 neutral (yellow); nil for a friendly one or when the game doesn't
-- tell (a secret value)
function Recorder.Reaction(value)
	if not readable(value) or type(value) ~= "number" then
		return nil
	end
	if value <= 3 then
		return "hostile"
	end
	return value == 4 and "neutral" or nil
end

-- What a killed creature is, from the unit that shows it: { npc, name, level,
-- reaction, locale, map, x, y, at }, or nil when it is not one to keep (not a creature,
-- not shown, a player's or someone's pet, one that can't be attacked, a
-- critter, a totem) or the game gives no place
function Recorder.DescribeKill(guid)
	local kind, npcID = Recorder.ParseGUID(readable(guid) and guid or nil)
	if kind ~= "Creature" or not npcID or npcID <= 0 or IsInInstance() then
		return nil
	end
	local unit = unitOf(guid)
	if not unit then
		return nil
	end
	local name, level = UnitName(unit), UnitLevel(unit)
	local _, typeID = UnitCreatureType(unit)
	if typeID ~= nil and not readable(typeID) then
		return nil
	end
	if not readable(name) or (typeID and Recorder.SKIP_TYPES[typeID]) or UnitIsPlayer(unit)
		or UnitPlayerControlled(unit) or not UnitCanAttack("player", unit) then
		return nil
	end
	local mapID, x, y = Recorder.Where()
	if not mapID then
		return nil
	end
	return {
		npc = npcID, name = name, level = readable(level) and level > 0 and level or nil,
		reaction = Recorder.Reaction(UnitReaction(unit, "player")), locale = GetLocale(),
		map = mapID, x = round(x), y = round(y), at = time(),
	}
end

-- The kill objectives of the player's log: { { name, "quest:objective" }, ... }
function Recorder.KillObjectives()
	local log, list = C_QuestLog, {}
	for index = 1, (log and log.GetNumQuestLogEntries and log.GetNumQuestLogEntries()) or 0 do
		local info = log.GetInfo(index)
		local questID = info and not info.isHeader and info.questID
		if questID and questID > 0 then
			for i, objective in ipairs(log.GetQuestObjectives(questID) or {}) do
				local text = objective.type == "monster" and Recorder.ObjectiveText(objective.text)
				if text then
					list[#list + 1] = { text, questID .. ":" .. i }
				end
			end
		end
	end
	return list
end

-- Whether a kill objective's text names a creature: the name itself
-- ("Gromug"), or the name and one word more ("Bandido Defias asesinado",
-- "Defias Thug slain"). "Lobo gris del bosque asesinado" does not name "Lobo".
function Recorder.ObjectiveNames(text, name)
	if type(text) ~= "string" or type(name) ~= "string" or name == "" then
		return false
	end
	if text == name then
		return true
	end
	if text:sub(1, #name + 1) ~= name .. " " then
		return false
	end
	return text:sub(#name + 2):match("^%S+$") ~= nil
end

-- The kill objectives (from Recorder.KillObjectives) that name a creature,
-- sorted, or nil
function Recorder.QuestsKilling(objectives, name)
	local quests = {}
	for _, objective in ipairs(objectives) do
		if Recorder.ObjectiveNames(objective[1], name) then
			quests[#quests + 1] = objective[2]
		end
	end
	table.sort(quests)
	return #quests > 0 and quests or nil
end

-- Every name the kill objectives can name ({ [name] = true }): an objective's
-- text itself, and its text without the last word. A name is in it exactly
-- when Recorder.QuestsKilling finds a quest for it, but looking a name up
-- here makes no strings (#492: thousands of creatures on every log change).
function Recorder.KilledNames(objectives)
	local names = {}
	for _, objective in ipairs(objectives) do
		local text = objective[1]
		if type(text) == "string" and text ~= "" then
			names[text] = true
			local name = text:match("^(.*) %S+$")
			if name and name ~= "" then
				names[name] = true
			end
		end
	end
	return names
end

-- Kills noted in combat, told when it is over
local waiting = {}

local function tellKills()
	ns.UnregisterEvent("PLAYER_REGEN_ENABLED", "RecorderKills")
	local list = waiting
	waiting = {}
	local objectives = Recorder.KillObjectives()
	for _, record in ipairs(list) do
		record.quests = Recorder.QuestsKilling(objectives, record.name)
		Recorder.Tell("kill", record)
	end
	return #list
end
Recorder.TellKills = tellKills

-- PARTY_KILL: only the kills of the player's group come; who dealt the blow
-- is not looked at
function Recorder.OnKill(_, victim)
	local record = Recorder.DescribeKill(victim)
	if not record then
		return nil
	end
	if #waiting < Recorder.WAITING_KILLS then
		waiting[#waiting + 1] = record
	end
	if InCombatLockdown() then
		ns.RegisterEvent("PLAYER_REGEN_ENABLED", "RecorderKills", tellKills)
	else
		tellKills()
	end
	return record
end

Recorder.Listen("PARTY_KILL", function(_, attacker, victim) Recorder.OnKill(attacker, victim) end)

-- Keeping kills (pure, for whoever stores them) ----------------------------

-- The kept record of the same creature within yards of record's place (kills:
-- key -> record), or nil: its key and the record
function Recorder.FindKill(kills, record, yards)
	for key, entry in pairs(kills) do
		if entry.npc == record.npc and Recorder.SamePlace(entry, record, yards) then
			return key, entry
		end
	end
	return nil
end

-- The key of a new record ("116:1429:697:775")
function Recorder.KillKey(record)
	return record.npc .. ":" .. Recorder.PlaceKey(nil, record.map, record.x, record.y)
end

-- Adds a "kill" record to kills: a new one when no record of the same
-- creature is within yards of it (a creature killed in many spots leaves a
-- spread of points); otherwise only the quests and the reaction it did not
-- have. Returns the record kept, its key, whether it is a new place, and
-- whether a kept record learnt something.
function Recorder.AddKill(kills, record, yards)
	local key, entry = Recorder.FindKill(kills, record, yards)
	if entry then
		local learnt = Recorder.AddItemQuests(entry, record)
		if record.reaction and not entry.reaction then
			entry.reaction = record.reaction -- recorded before reactions were
			learnt = true
		end
		return entry, key, false, learnt
	end
	entry = {}
	for field, value in pairs(record) do
		entry[field] = value
	end
	entry.quests = {}
	Recorder.AddItemQuests(entry, record)
	key = Recorder.KillKey(record)
	kills[key] = entry
	return entry, key, true
end
