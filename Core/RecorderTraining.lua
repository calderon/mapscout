-- MapScout recorder, trainers (#541): notices what a trainer teaches when its
-- window opens, and tells it as a moment (see Core/Recorder.lua). It stores
-- nothing, like the rest of the recorder.
--   "training"  the services a trainer shows, told once per window
--               (TRAINER_SHOW), next to that trainer's "npc" moment (which
--               has its place)
-- What fn gets:
--   { npc, name, locale, skill, services, at }
--   npc       the trainer's NPC ID
--   name      its name, as the game wrote it (the client's language)
--   skill     the skill line it teaches ("Minería"), or nil (a class trainer)
--   services  spell ID -> { level, rank, cost, item, state }
--     level  the character level it needs (0: none, or the player already
--            has it: Forever gives 0 then, seen 15/12/2026)
--     rank   the skill rank it needs (a profession's; 0: none or already had)
--     cost   in copper, without the character's reputation discount (#618)
--     item   what a recipe makes (its item ID), or nil
--     state  "available", "unavailable" or "used" (already known) for this
--            player: sent, never what decides whether it is taught
-- Every service is read, whatever the window's filter: the three states are
-- turned on while reading and put back as the player had them, in the same
-- frame. Known services are part of what the trainer teaches, like the rest.
-- What a trainer shows depends on the player's class, faction and race: a
-- record is what was seen, never the full list. Whoever keeps it adds up
-- what every look showed (Recorder.AddTraining).
-- No spell names (the client gives them from the ID) and nothing about the
-- player.
-- Forever's client (checked in the game, 15/12/2026): no
-- GetTrainerServiceSpellID nor GetTrainerServiceLink; the spell ID comes from
-- the service's tooltip (GameTooltip:SetTrainerService, then GetSpell). The
-- list comes after TRAINER_SHOW: an empty window, or a service whose tooltip
-- has no spell yet, is read again once (Recorder.RecordTraining), and
-- nothing is listened to after the window closes; what never came is left
-- out.

local _, ns = ...

local Recorder = ns.Recorder

Recorder.TRAINING_AGAIN = 0.3 -- seconds after the list comes (TRAINER_UPDATE): it is read again
Recorder.TRAINING_WAIT = 2 -- seconds after the window opened: read again if the list never came
Recorder.TRAINING_STATES = { "available", "unavailable", "used" }

local function call(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	return fn(...)
end

local function number(value)
	return type(value) == "number" and value or 0
end

local tip -- a tooltip of our own, to read each service's spell

local function spellOf(index)
	tip = tip or CreateFrame("GameTooltip", "MapScoutRecorderTrainerTip", nil, "GameTooltipTemplate")
	tip:SetOwner(WorldFrame, "ANCHOR_NONE")
	local ok = pcall(tip.SetTrainerService, tip, index)
	local id
	if ok and tip.GetSpell then
		local _, spellID = tip:GetSpell()
		id = type(spellID) == "number" and spellID > 0 and spellID or nil
	end
	tip:Hide()
	return id
end

-- Turns every state of the window's filter on; returns how they were (nil
-- when the client has no filter, or refuses it: then only what it shows is
-- read). Forever's filter takes true or false (checked in the game, not 1/0).
local function showAll()
	if type(GetTrainerServiceTypeFilter) ~= "function" or type(SetTrainerServiceTypeFilter) ~= "function" then
		return nil
	end
	local was = {}
	for _, state in ipairs(Recorder.TRAINING_STATES) do
		local ok, on = pcall(GetTrainerServiceTypeFilter, state)
		if not ok then
			return nil
		end
		was[state] = (on and on ~= 0) and true or false
	end
	for _, state in ipairs(Recorder.TRAINING_STATES) do
		if not was[state] then
			pcall(SetTrainerServiceTypeFilter, state, true)
		end
	end
	return was
end

local function putBack(was)
	if not was then
		return
	end
	for _, state in ipairs(Recorder.TRAINING_STATES) do
		if not was[state] then
			pcall(SetTrainerServiceTypeFilter, state, false)
		end
	end
end

-- What the open window teaches: spell ID -> { level, rank, cost, item,
-- state }, the skill line, and how many services have no spell yet
function Recorder.ReadTraining()
	local selected = call(GetTrainerSelectionIndex)
	local was = showAll()
	local services, missing, skill = {}, 0, nil
	-- costs without this character's reputation discount (#618)
	local Standing = ns.Standing
	local standing = Standing and Standing.Read("npc")
	local function base(cost)
		return Standing and Standing.Base(cost, standing) or cost
	end
	local ok, err = pcall(function()
		for index = 1, call(GetNumTrainerServices) or 0 do
			local _, state = call(GetTrainerServiceInfo, index)
			if state and state ~= "header" then
				local spell = spellOf(index)
				if spell then
					local _, rank = call(GetTrainerServiceSkillReq, index)
					local link = call(GetTrainerServiceItemLink, index)
					services[spell] = {
						level = number(call(GetTrainerServiceLevelReq, index)),
						rank = number(rank),
						cost = base(number((call(GetTrainerServiceCost, index)))),
						item = link and tonumber(link:match("|Hitem:(%d+)")) or nil,
						state = state,
					}
				else
					missing = missing + 1
				end
				local line = call(GetTrainerServiceSkillLine, index)
				if not skill and type(line) == "string" and line ~= "" then
					skill = line
				end
			end
		end
	end)
	putBack(was) -- whatever happened, the player's filter as it was
	if selected and selected > 0 and type(SelectTrainerService) == "function" then
		pcall(SelectTrainerService, selected)
	end
	if not ok then
		error(err, 0)
	end
	return services, skill, missing
end

local trainer -- the open window's trainer: { npc, name, services, skill }, while waiting
local againTimer
local armed -- the short wait after the list came has started

local function stopWaiting()
	trainer, armed = nil, nil
	if againTimer then
		againTimer:Cancel()
		againTimer = nil
	end
	ns.UnregisterEvent("TRAINER_UPDATE", "RecorderTraining")
	ns.UnregisterEvent("TRAINER_CLOSED", "RecorderTraining")
end

-- Tells what the window teaches for that trainer (nothing when it shows
-- nothing with a spell)
local function tellTraining(who, services, skill)
	if not next(services) then
		return nil
	end
	return Recorder.Tell("training", { npc = who.npc, name = who.name, locale = GetLocale(), skill = skill,
		services = services, at = time() })
end

-- The last read: what the window shows now, with what an earlier read had
local function readLast()
	local waiting = trainer
	stopWaiting()
	if waiting and Recorder.IsRunning() then
		local again, skill = Recorder.ReadTraining()
		for spell, service in pairs(waiting.services) do
			again[spell] = again[spell] or service
		end
		tellTraining(waiting, again, skill or waiting.skill)
	end
end

-- The window opened: told at once when it lists services and every one has
-- its spell. Otherwise (Forever sends the list after TRAINER_SHOW, checked
-- 15/12/2026) read once more: a moment after the list comes (TRAINER_UPDATE;
-- our own filter changes fire it too, but only the first one counts), or
-- after TRAINING_WAIT if it never does; if the window closes first, what it
-- had. Nothing is listened to after that.
function Recorder.RecordTraining()
	stopWaiting()
	local kind, npc = Recorder.ParseGUID(UnitGUID("npc"))
	if kind ~= "Creature" or not npc then
		return nil
	end
	local services, skill, missing = Recorder.ReadTraining()
	local who = { npc = npc, name = UnitName("npc"), services = services, skill = skill }
	if missing == 0 and next(services) then
		return tellTraining(who, services, skill)
	end
	trainer = who
	againTimer = C_Timer.NewTimer(Recorder.TRAINING_WAIT, readLast)
	ns.RegisterEvent("TRAINER_UPDATE", "RecorderTraining", function()
		if armed or not trainer then
			return
		end
		armed = true
		if againTimer then
			againTimer:Cancel()
		end
		againTimer = C_Timer.NewTimer(Recorder.TRAINING_AGAIN, readLast)
	end)
	ns.RegisterEvent("TRAINER_CLOSED", "RecorderTraining", function()
		local waiting = trainer
		stopWaiting()
		if waiting and Recorder.IsRunning() then
			tellTraining(waiting, waiting.services, waiting.skill)
		end
	end)
	return nil
end

Recorder.Listen("TRAINER_SHOW", function() Recorder.RecordTraining() end)

-- Keeping training (pure, for whoever stores it) ---------------------------

-- Adds a "training" record to training (NPC ID -> what is known it
-- teaches): the services it did not have, and for one it had the newest
-- cost, item and state, and the highest level and rank seen (the game gives
-- 0 for what the player already meets). Returns the entry, how many services were
-- new or changed (the state apart: it only says what this player knows), and
-- whether the trainer is new.
function Recorder.AddTraining(training, record)
	local entry = training[record.npc]
	local new = entry == nil
	if new then
		entry = { npc = record.npc, services = {} }
		training[record.npc] = entry
	end
	entry.name, entry.locale = record.name or entry.name, record.locale or entry.locale
	entry.skill = record.skill or entry.skill
	local changed = 0
	for spell, service in pairs(record.services or {}) do
		local old = entry.services[spell] or {}
		local kept = {
			level = math.max(service.level or 0, old.level or 0),
			rank = math.max(service.rank or 0, old.rank or 0),
			cost = service.cost,
			item = service.item or old.item,
			state = service.state,
		}
		if kept.level ~= old.level or kept.rank ~= old.rank or kept.cost ~= old.cost or kept.item ~= old.item then
			changed = changed + 1
		end
		entry.services[spell] = kept
	end
	return entry, changed, new
end
