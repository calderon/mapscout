-- MapScout: how many of each creature this character has killed (#372). The
-- game keeps no such count (no per-creature statistic in Forever), so
-- MapScout counts it: always, whether contributing or not, from the day it is
-- installed. Personal: per character (MapScoutCharDB.kills), never shared nor
-- in the contribution export.
--   kills[npcID] = { count, last = time of the last kill, class = "rare"... }
-- Only the player's and their pet's killing blows: PARTY_KILL (Forever's own
-- event; addons have no combat log there, see Core/RecorderKills.lua) also
-- comes for the group's, and its first value says who dealt the blow. A kill
-- whose GUIDs the game keeps secret (inside instances) is not counted.
-- A creature's result shows it in its tooltip (Providers/Creatures.lua):
-- "Killed: 5"; a rare one, when it was last killed.
-- It also counts the creatures that kill the player (#458):
--   kills[npcID].killedYou, .killedYouLast
-- from the game's death recap (C_DeathRecap: Forever has it, checked with a
-- probe on 2026-12-12; each hit gives its source's GUID): the killing blow's
-- creature. Each death once, by its recap (kept in MapScoutCharDB.lastDeath),
-- also when the player reloads before it is read.

local _, ns = ...
local L = ns.L

local Kills = {}
ns.Kills = Kills

-- Classifications told with the last kill (they don't respawn often)
Kills.RARE = { rare = true, rareelite = true, worldboss = true }

local MINUTE, HOUR, DAY = 60, 3600, 86400

-- The units that may show a dead creature (its classification)
local UNITS = { "target", "focus", "mouseover", "softenemy" }
for i = 1, 40 do
	UNITS[#UNITS + 1] = "nameplate" .. i
end

local function readable(value)
	return value ~= nil and not (issecretvalue and issecretvalue(value))
end

-- A creature's NPC ID from its GUID ("Creature-0-…-<npcID>-<spawn>"), or nil
function Kills.NpcOf(guid)
	if type(guid) ~= "string" then
		return nil
	end
	local kind, _, _, _, _, id = strsplit("-", guid)
	if kind ~= "Creature" and kind ~= "Vehicle" then
		return nil
	end
	id = tonumber(id)
	return id and id > 0 and id or nil
end

-- Did the player or their pet deal this blow?
function Kills.IsMine(attacker, player, pet)
	return attacker ~= nil and (attacker == player or (pet ~= nil and attacker == pet))
end

-- Counts one kill in store (kills by NPC ID); class only when known
function Kills.Add(store, npcID, class, at)
	local entry = store[npcID]
	if type(entry) ~= "table" then
		entry = { count = 0 }
		store[npcID] = entry
	end
	entry.count = (entry.count or 0) + 1
	entry.last = at
	if class and class ~= "" then
		entry.class = class
	end
	return entry
end

-- How long ago, in words: "just now", "5 minutes ago", "3 hours ago", "2 days ago"
function Kills.Ago(seconds)
	seconds = math.max(0, seconds or 0)
	if seconds < MINUTE then
		return L.KILLS_JUST_NOW
	end
	local amount, one, many
	if seconds < HOUR then
		amount, one, many = math.floor(seconds / MINUTE), L.KILLS_MINUTE_AGO, L.KILLS_MINUTES_AGO
	elseif seconds < DAY then
		amount, one, many = math.floor(seconds / HOUR), L.KILLS_HOUR_AGO, L.KILLS_HOURS_AGO
	else
		amount, one, many = math.floor(seconds / DAY), L.KILLS_DAY_AGO, L.KILLS_DAYS_AGO
	end
	return amount == 1 and one or many:format(amount)
end

-- The tooltip's line for a creature's count, or nil when never killed.
-- rare: its result says it is one (else the class seen at the kill says)
function Kills.Text(entry, now, rare)
	if type(entry) ~= "table" or (entry.count or 0) < 1 then
		return nil
	end
	if (rare or Kills.RARE[entry.class]) and entry.last then
		local ago = Kills.Ago(now - entry.last)
		if entry.count == 1 then
			return L.KILLS_ONCE_LAST:format(ago)
		end
		return L.KILLS_TIMES_LAST:format(entry.count, ago)
	end
	return L.KILLS_COUNT:format(entry.count)
end

local function store()
	local char = ns.charDB
	return char and char.kills
end

-- This character's count of a creature, or nil
function Kills.Of(npcID)
	local kills = store()
	return kills and kills[npcID] or nil
end

-- "Killed you: 2", or nil when it never has
function Kills.KilledYouText(entry)
	local times = type(entry) == "table" and entry.killedYou or 0
	return times > 0 and L.KILLS_KILLED_YOU:format(times) or nil
end

-- Adds the counts to a creature result's tooltip (its entry.id is the NPC ID)
function Kills.AddTooltip(tooltip, entry)
	local mine = Kills.Of(entry.id)
	local text = Kills.Text(mine, time(), entry.category == "rares" or entry.category == "worldbosses")
	if text then
		tooltip:AddLine(text, 0.9, 0.75, 0.55)
	end
	local killedYou = Kills.KilledYouText(mine)
	if killedYou then
		tooltip:AddLine(killedYou, 0.9, 0.45, 0.4)
	end
end

-- Who killed the player, from the death recap's hits (each { sourceGUID,
-- overkill, timestamp }): the killing blow (overkill 0 or more), else the
-- latest hit. Its creature's NPC ID, or nil (a player, a fall, nothing)
function Kills.KillerOf(events)
	if type(events) ~= "table" then
		return nil
	end
	local blow, latest
	for _, hit in ipairs(events) do
		if type(hit) == "table" then
			if type(hit.overkill) == "number" and hit.overkill >= 0 and not blow then
				blow = hit
			end
			if not latest or (hit.timestamp or 0) > (latest.timestamp or 0) then
				latest = hit
			end
		end
	end
	local hit = blow or latest
	local source = hit and hit.sourceGUID
	return readable(source) and Kills.NpcOf(source) or nil
end

-- The last death, told by the recap: { key, npc } (key: its link's ID and
-- its first hit's time, so a new session's same ID isn't taken for it), or
-- nil. The recorder reads it too (Core/RecorderDeaths.lua, #677)
function Kills.LastDeath()
	local recap = rawget(_G, "C_DeathRecap")
	if not (recap and recap.HasRecapEvents and recap.GetRecapEvents) then
		return nil
	end
	local ok, has = pcall(recap.HasRecapEvents)
	if not (ok and has) then
		return nil
	end
	local fine, events = pcall(recap.GetRecapEvents)
	if not (fine and type(events) == "table" and #events > 0) then
		return nil
	end
	local link = recap.GetRecapLink and select(2, pcall(recap.GetRecapLink))
	local id = type(link) == "string" and link:match("death:(%d+)") or "?"
	local first = events[1]
	return { key = id .. ":" .. tostring(first and first.timestamp), npc = Kills.KillerOf(events) }
end

-- Counts the player's last death, once
function Kills.OnDeath()
	local kills, char = store(), ns.charDB
	local death = kills and Kills.LastDeath()
	if not death or char.lastDeath == death.key then
		return nil
	end
	char.lastDeath = death.key
	if not death.npc then
		return nil
	end
	local entry = kills[death.npc]
	if type(entry) ~= "table" then
		entry = {}
		kills[death.npc] = entry
	end
	entry.killedYou = (entry.killedYou or 0) + 1
	entry.killedYouLast = time()
	return entry
end

-- The classification of the unit showing a GUID now, or nil
local function classOf(guid)
	for _, unit in ipairs(UNITS) do
		local shown = UnitGUID(unit)
		if readable(shown) and shown == guid then
			local class = UnitClassification(unit)
			return readable(class) and class or nil
		end
	end
	return nil
end

-- PARTY_KILL: (attacker GUID, victim GUID)
function Kills.OnKill(attacker, victim)
	local kills = store()
	if not (kills and readable(attacker) and readable(victim)) then
		return nil
	end
	local pet = UnitGUID("pet")
	if not Kills.IsMine(attacker, UnitGUID("player"), readable(pet) and pet or nil) then
		return nil
	end
	local npcID = Kills.NpcOf(victim)
	if not npcID then
		return nil
	end
	return Kills.Add(kills, npcID, classOf(victim), time())
end

local valid = C_EventUtils and C_EventUtils.IsEventValid
if not valid or valid("PARTY_KILL") then
	ns.RegisterEvent("PARTY_KILL", "Kills", function(_, attacker, victim)
		Kills.OnKill(attacker, victim)
	end)
end

-- The recap is filled a moment after the death; a death the player reloaded
-- over is read at login
Kills.RECAP_DELAY = 1
if not valid or valid("PLAYER_DEAD") then
	ns.RegisterEvent("PLAYER_DEAD", "Kills", function()
		C_Timer.After(Kills.RECAP_DELAY, Kills.OnDeath)
	end)
end
ns.RegisterEvent("PLAYER_LOGIN", "Kills", function()
	ns.UnregisterEvent("PLAYER_LOGIN", "Kills")
	C_Timer.After(Kills.RECAP_DELAY, Kills.OnDeath)
end)
