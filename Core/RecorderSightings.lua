-- MapScout recorder, sightings: notices rare creatures and world bosses when
-- the game shows them (a nameplate, the target, the mouseover), and tells it
-- as a "sighting" moment (see Core/Recorder.lua). It stores nothing.
-- What fn gets, once per creature spawn while the recorder runs:
--   { npc, name, level, rank, reaction, locale, map, x, y, at }
--   npc        the creature's NPC ID (from its GUID)
--   name       its name, as the game wrote it (the client's language)
--   level      its level, when the game tells it (not for a "??" one)
--   rank       "rare", "rareelite" or "worldboss" (UnitClassification)
--   reaction   "hostile" or "neutral" (Recorder.Reaction), when told
--   map, x, y  where the player stood when it was seen (the game gives no
--              creature's position: a nameplate shows up to ~40 yards away)
-- Checked in Forever's client (#78, a probe on 2026-12-06): it shows no
-- vignettes for rares (no minimap skull), but UnitClassification tells them
-- on the nameplate, the target and the mouseover (Narg the Taskmaster:
-- "rare"). Mother Fang, a rare on fan sites, is "elite" in Forever: only what
-- the game says counts.
-- #265 will tell sightings too, of any creature set as the focus, closer.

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

Recorder.Listen("NAME_PLATE_UNIT_ADDED", function(_, unit) Recorder.OnSeen(unit) end)
Recorder.Listen("PLAYER_TARGET_CHANGED", function() Recorder.OnSeen("target") end)
Recorder.Listen("UPDATE_MOUSEOVER_UNIT", function() Recorder.OnSeen("mouseover") end)
Recorder.OnStart(function()
	told = {}
end)

-- Keeping sightings (pure, for whoever stores them) -------------------------

-- Adds a "sighting" record to sightings: a new one when no record of the same
-- creature is within yards of it; otherwise only what the kept one lacked
-- (level, rank, reaction). Returns the record kept, its key, whether it is a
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
