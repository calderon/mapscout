-- MapScout recorder, quest time (#677): how long each quest takes, in
-- minutes played between accepting it and handing it in, and tells it as a
-- "questtime" moment (see Core/Recorder.lua) on the hand-in:
--   { quest, minutes, level, at }
--   quest    the quest's ID
--   minutes  played between accepting and handing it in, rounded
--   level    the player's level on handing it in
-- Only time played counts: time logged out doesn't, and sessions add up.
-- That needs a clock that outlives the session, so unlike the rest of the
-- recorder this file keeps something: per character, the seconds each quest
-- of the log has taken so far (MapScoutCharDB.questClock, never sent; what
-- is sent is only the minutes on the hand-in). Never a clock time nor a date.
-- A quest is timed only when it was accepted while the recorder ran (one
-- already in the log has no start). Stopping the recorder drops the clocks
-- of the quests on the go: the time while it is off would be missing.
-- Abandoning a quest drops its clock; accepting it again starts from zero.

local _, ns = ...

local Recorder = ns.Recorder

local Clock = {}
Recorder.QuestClock = Clock

Clock.REMOVED_DELAY = 1 -- seconds: a quest removed and not handed in by then was abandoned

-- Pure, on a clock (quest ID -> seconds so far, saved) and running (quest ID
-- -> GetTime() when its seconds were last added, this session only) ---------

-- A quest accepted now: from zero
function Clock.Start(clock, running, quest, now)
	clock[quest] = 0
	running[quest] = now
end

-- The clocks saved, running again from now (a new session)
function Clock.Resume(clock, running, now)
	for quest in pairs(clock) do
		running[quest] = now
	end
end

-- Adds the time run so far to each clock (before logging out or reloading)
function Clock.Flush(clock, running, now)
	for quest, since in pairs(running) do
		clock[quest] = (clock[quest] or 0) + math.max(now - since, 0)
		running[quest] = now
	end
end

-- A quest handed in: its seconds in all, or nil when it had no clock
function Clock.Finish(clock, running, quest, now)
	local seconds = clock[quest]
	if not seconds then
		return nil
	end
	local since = running[quest]
	if since then
		seconds = seconds + math.max(now - since, 0)
	end
	clock[quest], running[quest] = nil, nil
	return seconds
end

function Clock.Drop(clock, running, quest)
	clock[quest], running[quest] = nil, nil
end

-- The clocks running this session are dropped (the recorder stopped)
function Clock.DropRunning(clock, running)
	for quest in pairs(running) do
		clock[quest] = nil
		running[quest] = nil
	end
end

-- Whole minutes, rounded
function Clock.Minutes(seconds)
	return math.floor(seconds / 60 + 0.5)
end

-- In the game --------------------------------------------------------------

local running = {}

local function saved()
	local char = ns.charDB
	if not char then
		return nil
	end
	char.questClock = char.questClock or {}
	return char.questClock
end

local function positive(value)
	return type(value) == "number" and value > 0 and not (issecretvalue and issecretvalue(value))
end

function Recorder.StartQuestClock(quest)
	local clock = saved()
	if clock and positive(quest) then
		Clock.Start(clock, running, quest, GetTime())
	end
end

-- Tells the quest's time, when it had a clock. Returns the record told.
function Recorder.FinishQuestClock(quest)
	local clock = saved()
	if not (clock and positive(quest)) then
		return nil
	end
	local seconds = Clock.Finish(clock, running, quest, GetTime())
	if not seconds then
		return nil
	end
	local level = UnitLevel("player")
	local record = {
		quest = quest, minutes = Clock.Minutes(seconds), level = positive(level) and level or nil, at = time(),
	}
	Recorder.Tell("questtime", record)
	return record
end

-- A quest removed from the log: abandoned, unless it is handed in
-- (QUEST_TURNED_IN may come just after QUEST_REMOVED)
function Recorder.QuestRemoved(quest)
	if not positive(quest) then
		return
	end
	C_Timer.After(Clock.REMOVED_DELAY, function()
		local clock = saved()
		if clock then
			Clock.Drop(clock, running, quest)
		end
	end)
end

-- Clocks of quests no longer in the log (abandoned while the recorder was
-- off) are dropped once the log has loaded
local pruneWanted
function Recorder.PruneQuestClock()
	local clock = saved()
	if not (pruneWanted and clock) then
		return
	end
	local inLog = {}
	for _, quest in ipairs(Recorder.LogQuests()) do
		inLog[quest] = true
	end
	if next(inLog) == nil then
		return -- maybe not loaded yet
	end
	pruneWanted = nil
	for quest in pairs(clock) do
		if not inLog[quest] then
			Clock.Drop(clock, running, quest)
		end
	end
end

Recorder.Listen("QUEST_ACCEPTED", function(_, a, b) Recorder.StartQuestClock(b or a) end)
Recorder.Listen("QUEST_TURNED_IN", function(_, quest) Recorder.FinishQuestClock(quest) end)
Recorder.Listen("QUEST_REMOVED", function(_, quest) Recorder.QuestRemoved(quest) end)
Recorder.Listen("QUEST_LOG_UPDATE", function() Recorder.PruneQuestClock() end)
Recorder.Listen("PLAYER_LOGOUT", function()
	local clock = saved()
	if clock then
		Clock.Flush(clock, running, GetTime())
	end
end)
Recorder.OnStart(function()
	local clock = saved()
	if clock and next(running) == nil then
		Clock.Resume(clock, running, GetTime())
		pruneWanted = true
	end
end)
Recorder.OnStop(function()
	local clock = saved()
	if clock then
		Clock.DropRunning(clock, running)
	end
end)
