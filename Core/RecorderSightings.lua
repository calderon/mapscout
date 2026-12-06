-- MapScout recorder, sightings: notices rare creatures and world bosses when
-- the game shows them (a nameplate, the target, the mouseover), and any
-- creature the player set as their focus once they get close to it (#265),
-- and tells it as a "sighting" moment (see Core/Recorder.lua). It stores
-- nothing.
-- What fn gets, once per creature spawn (and once more when reached as the
-- focus) while the recorder runs:
--   { npc, name, level, rank, reaction, radius, locale, map, x, y, at }
--   npc        the creature's NPC ID (from its GUID)
--   name       its name, as the game wrote it (the client's language)
--   level      its level, when the game tells it (not for a "??" one)
--   rank       "rare", "rareelite" or "worldboss" (UnitClassification); nil
--              for any other creature reached as the focus
--   radius     only when reached as the focus: how far off it may be (yards)
--   reaction   "hostile" or "neutral" (Recorder.Reaction), when told
--   map, x, y  where the player stood when it was seen (the game gives no
--              creature's position: a nameplate shows up to ~40 yards away)
-- Checked in Forever's client (#78, a probe on 2026-12-06): it shows no
-- vignettes for rares (no minimap skull), but UnitClassification tells them
-- on the nameplate, the target and the mouseover (Narg the Taskmaster:
-- "rare"). Mother Fang, a rare on fan sites, is "elite" in Forever: only what
-- the game says counts.
-- The focus (#264, checked on 2026-12-06): CheckInteractDistance("focus", 3)
-- turns true at about 10 yards, also in combat, and is never a secret
-- value; the focus is cleared when the creature dies.

local _, ns = ...

local Recorder = ns.Recorder
local round = Recorder.Round

Recorder.SIGHTING_RANKS = { rare = true, rareelite = true, worldboss = true }

-- Spawns already told while the recorder runs: a nameplate comes and goes
-- many times while the player walks around one
local told = {}

local function readable(value)
	return value ~= nil and not (issecretvalue and issecretvalue(value))
end

-- What a unit shows, if it is a rare or a world boss to note: { npc, name,
-- level, rank, reaction, locale, map, x, y, at }, and its GUID; nil for
-- anything else (not a creature, a player's pet, a normal or elite one, a
-- hidden value, inside an instance, no place)
function Recorder.DescribeSighting(unit)
	if IsInInstance() or not UnitExists(unit) then
		return nil
	end
	local guid = UnitGUID(unit)
	local kind, npcID = Recorder.ParseGUID(readable(guid) and guid or nil)
	if kind ~= "Creature" or not npcID or npcID <= 0 then
		return nil
	end
	local rank = UnitClassification(unit)
	if not (readable(rank) and Recorder.SIGHTING_RANKS[rank]) then
		return nil
	end
	local name, level = UnitName(unit), UnitLevel(unit)
	if not readable(name) or UnitIsPlayer(unit) or UnitPlayerControlled(unit) then
		return nil
	end
	local mapID, x, y = Recorder.Where()
	if not mapID then
		return nil
	end
	return {
		npc = npcID, name = name, level = readable(level) and level > 0 and level or nil, rank = rank,
		reaction = Recorder.Reaction(UnitReaction(unit, "player")), locale = GetLocale(),
		map = mapID, x = round(x), y = round(y), at = time(),
	}, guid
end

-- A unit the game shows now: told once per spawn
function Recorder.OnSeen(unit)
	if type(unit) ~= "string" then
		return nil
	end
	local record, guid = Recorder.DescribeSighting(unit)
	if not record or told[guid] then
		return nil
	end
	told[guid] = true
	Recorder.Tell("sighting", record)
	return record
end

-- The focus (#265) ----------------------------------------------------------

Recorder.FOCUS_EVERY = 0.25 -- seconds between distance checks, only while the focus is a creature
Recorder.FOCUS_INDEX = 3 -- CheckInteractDistance's index: about 10 yards (#264)
Recorder.FOCUS_RADIUS = 10 -- yards the creature may be from where the player stands

local reached = {} -- focus GUIDs already told while the recorder runs
local waiting = {} -- reached in combat, told when it is over
local ticker

-- What the focus is, if it is a creature to note: { npc, name, level, rank,
-- reaction, radius, locale } and its GUID (no place yet); nil for no focus,
-- a player, a pet, a totem, a critter, one that can't be attacked, a hidden
-- value, or inside an instance. The same filters as kills (#241).
function Recorder.FocusCreature()
	if IsInInstance() or not UnitExists("focus") then
		return nil
	end
	local guid = UnitGUID("focus")
	local kind, npcID = Recorder.ParseGUID(readable(guid) and guid or nil)
	if kind ~= "Creature" or not npcID or npcID <= 0 then
		return nil
	end
	local name, level = UnitName("focus"), UnitLevel("focus")
	local _, typeID = UnitCreatureType("focus")
	if (typeID ~= nil and not readable(typeID)) or not readable(name) then
		return nil
	end
	if (typeID and Recorder.SKIP_TYPES[typeID]) or UnitIsPlayer("focus") or UnitPlayerControlled("focus")
		or not UnitCanAttack("player", "focus") then
		return nil
	end
	local rank = UnitClassification("focus")
	return {
		npc = npcID, name = name, level = readable(level) and level > 0 and level or nil,
		rank = readable(rank) and Recorder.SIGHTING_RANKS[rank] and rank or nil,
		reaction = Recorder.Reaction(UnitReaction("focus", "player")), radius = Recorder.FOCUS_RADIUS,
		locale = GetLocale(),
	}, guid
end

local function tellWaiting()
	ns.UnregisterEvent("PLAYER_REGEN_ENABLED", "RecorderFocus")
	local list = waiting
	waiting = {}
	for _, record in ipairs(list) do
		Recorder.Tell("sighting", record)
	end
end

-- One check: the focus close enough, noted once per GUID. Returns the record
-- when it was noted now.
function Recorder.CheckFocus()
	local record, guid = Recorder.FocusCreature()
	if not record or reached[guid] then
		return nil
	end
	local close = CheckInteractDistance("focus", Recorder.FOCUS_INDEX)
	if not (readable(close) and close) then
		return nil
	end
	local mapID, x, y = Recorder.Where()
	if not mapID then
		return nil
	end
	reached[guid] = true
	record.map, record.x, record.y, record.at = mapID, round(x), round(y), time()
	if InCombatLockdown() then
		waiting[#waiting + 1] = record
		ns.RegisterEvent("PLAYER_REGEN_ENABLED", "RecorderFocus", tellWaiting)
	else
		Recorder.Tell("sighting", record)
	end
	return record
end

-- Checks only while the focus is a creature not reached yet
function Recorder.WatchFocus()
	local record, guid = Recorder.FocusCreature()
	local wanted = Recorder.IsRunning() and record ~= nil and not reached[guid]
	if wanted and not ticker then
		ticker = C_Timer.NewTicker(Recorder.FOCUS_EVERY, function()
			if Recorder.CheckFocus() or not Recorder.IsRunning() then
				Recorder.WatchFocus()
			end
		end)
	elseif not wanted and ticker then
		ticker:Cancel()
		ticker = nil
	end
	return ticker ~= nil
end

Recorder.Listen("NAME_PLATE_UNIT_ADDED", function(_, unit) Recorder.OnSeen(unit) end)
Recorder.Listen("PLAYER_TARGET_CHANGED", function() Recorder.OnSeen("target") end)
Recorder.Listen("UPDATE_MOUSEOVER_UNIT", function() Recorder.OnSeen("mouseover") end)
Recorder.Listen("PLAYER_FOCUS_CHANGED", function() Recorder.WatchFocus() end)
Recorder.OnStart(function()
	told, reached = {}, {}
	Recorder.WatchFocus()
end)

-- Keeping sightings (pure, for whoever stores them) -------------------------

-- Adds a "sighting" record to sightings: a new one when no record of the same
-- creature is within yards of it; otherwise only what the kept one lacked
-- (level, rank, reaction, a smaller radius). Returns the record kept, its key, whether it is a
-- new place, and whether a kept record learnt something.
function Recorder.AddSeen(sightings, record, yards)
	local key, entry = Recorder.FindKill(sightings, record, yards)
	if entry then
		local learnt = false
		for _, field in ipairs({ "level", "rank", "reaction" }) do
			if record[field] and not entry[field] then
				entry[field] = record[field]
				learnt = true
			end
		end
		if record.radius and not (entry.radius and entry.radius <= record.radius) then
			entry.radius = record.radius -- reached as the focus: closer than a nameplate's sighting
			learnt = true
		end
		return entry, key, false, learnt
	end
	entry = {}
	for field, value in pairs(record) do
		entry[field] = value
	end
	key = Recorder.KillKey(record)
	sightings[key] = entry
	return entry, key, true, false
end
