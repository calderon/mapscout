-- MapScout recorder, where players die (#677): on each death to a creature,
-- tells a "slain" moment (see Core/Recorder.lua):
--   { npc, level, quests, map, x, y, at }
--   npc     the creature that dealt the killing blow (the death recap,
--           Kills.LastDeath, as #458 reads it)
--   level   the player's level
--   quests  the IDs of the quests in the player's log, sorted
--   map, x, y  where the player died
-- Nothing when the killer isn't a creature (a player, a fall, drowning) nor
-- where the game gives no place (inside instances). Each death once: the
-- recap is read a moment after PLAYER_DEAD (Kills.RECAP_DELAY), and a recap
-- already there when the recorder starts (a death before a reload) is not
-- told: its place is not known any more.
-- Not the "death" moment (Core/Recorder.lua), which tells the graveyard the
-- ghost will appear at.

local _, ns = ...

local Recorder = ns.Recorder
local round = Recorder.Round

local told = {} -- recap keys already told (or there before the recorder started)

-- The record of a death: place, level and quests read on dying, npc from
-- the recap read a moment later; nil when it is not one to tell
function Recorder.DescribeDeath(death, place)
	if not (death and death.npc and place and place.map) or told[death.key] then
		return nil
	end
	told[death.key] = true
	return {
		npc = death.npc, level = place.level, quests = place.quests, map = place.map, x = place.x, y = place.y,
		at = time(),
	}
end

function Recorder.NoteDeath()
	local mapID, x, y = Recorder.Where()
	if not mapID then
		return nil
	end
	local level = UnitLevel("player")
	local place = {
		map = mapID, x = round(x), y = round(y), quests = Recorder.LogQuests(),
		level = type(level) == "number" and level > 0 and not (issecretvalue and issecretvalue(level)) and level or nil,
	}
	C_Timer.After(ns.Kills and ns.Kills.RECAP_DELAY or 1, function()
		local record = Recorder.DescribeDeath(ns.Kills and ns.Kills.LastDeath(), place)
		if record then
			Recorder.Tell("slain", record)
		end
	end)
	return place
end

Recorder.Listen("PLAYER_DEAD", function() Recorder.NoteDeath() end)
Recorder.OnStart(function()
	local death = ns.Kills and ns.Kills.LastDeath()
	if death then
		told[death.key] = true
	end
end)
