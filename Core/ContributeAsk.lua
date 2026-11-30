-- MapScout contribution mode: asking the player, the first time, whether they
-- want to help improve MapScout's data (UI/ContributeAsk.lua is the window).
-- It asks a few seconds (DELAY) after entering the world, never in combat
-- (it waits for the fight to end, then DELAY again) nor across a loading
-- screen (leaving the world calls it off until the next arrival), and at most
-- once per session.
-- The answer is account-wide, in MapScoutDB.contribution.ask:
--   consent  what was asked about (CONSENT when it was asked)
--   answer   "yes", "later" or "no"
--   later    how many times in a row it was «Not now»
--   version  MapScout's version when it was «Not now»
-- «Yes, help» turns contributing on; «Not now» asks again with the next
-- version of MapScout, only once (after LATER «Not now», it is not asked
-- again). Closing the window is «Not now». There is no «No» button: turning
-- contributing on or off with /ms contribute on|off or the options is an
-- answer too ("yes" or "no", Contribute.Choose), and "no" is never asked
-- again; someone who turned it on before the question existed is not asked.
-- When what is kept changes, CONSENT goes up and everyone is asked again:
-- someone contributing who says «Not now» to the new question stops (they
-- did not accept what is kept now).

local _, ns = ...
local L = ns.L

local Contribute = ns.Contribute

local Ask = {}
Contribute.Ask = Ask

Ask.CONSENT = 3 -- raise it when what is kept changes: everyone is asked again
Ask.DELAY = 6 -- seconds after entering the world (or after a fight)
Ask.LATER = 2 -- «Not now» this many times in a row: not asked again

local function saved()
	local db = ns.db
	if not db then
		return nil
	end
	db.contribution = db.contribution or {}
	return db.contribution
end

-- Notes the player's answer ("yes", "later" or "no") to what is asked now
function Ask.Note(answer)
	local data = saved()
	if not data then
		return
	end
	local ask = data.ask
	local later
	if answer == "later" then
		later = (ask and ask.consent == Ask.CONSENT and ask.answer == "later" and ask.later or 0) + 1
	end
	data.ask = {
		consent = Ask.CONSENT, answer = answer, later = later, version = later and ns.VERSION or nil,
	}
end

-- Whether the player should be asked now. Someone contributing who was never
-- asked (they turned it on before the question existed) counts as «Yes».
function Ask.Due()
	local data = saved()
	if not data then
		return false
	end
	local ask = data.ask
	if not ask then
		if Contribute.IsOn() then
			Ask.Note("yes")
			return false
		end
		return true
	end
	local consent = tonumber(ask.consent) or 0
	if consent ~= Ask.CONSENT then
		return consent < Ask.CONSENT -- a newer MapScout's answer (going back a version) is kept
	end
	if ask.answer == "later" then
		return (ask.later or 1) < Ask.LATER and ask.version ~= ns.VERSION
	end
	return false
end

-- What the player chose in the window
function Ask.Answer(answer)
	if answer == "yes" then
		Contribute.Choose(true)
		ns.Print(L.CONTRIBUTE_TURNED_ON)
	else
		if Contribute.IsOn() then -- asked again: what is kept now was not accepted
			Contribute.SetOn(false)
		end
		Ask.Note("later")
		ns.Print(L.CONTRIBUTE_ASK_LATER)
	end
end

-- When to ask: DELAY after entering the world, not in combat nor while
-- leaving it; once per session
local timer, done

local function stop()
	done = true
	if timer then
		timer:Cancel()
		timer = nil
	end
	ns.UnregisterEvent("PLAYER_ENTERING_WORLD", "ContributeAsk")
	ns.UnregisterEvent("PLAYER_LEAVING_WORLD", "ContributeAsk")
	ns.UnregisterEvent("PLAYER_REGEN_ENABLED", "ContributeAsk")
end

local wait

local function show()
	timer = nil
	if done then
		return
	end
	if not (Ask.Due() and Ask.Show) then
		stop()
		return
	end
	if InCombatLockdown() then
		ns.RegisterEvent("PLAYER_REGEN_ENABLED", "ContributeAsk", function()
			ns.UnregisterEvent("PLAYER_REGEN_ENABLED", "ContributeAsk")
			wait()
		end)
		return
	end
	stop()
	Ask.Show()
end

wait = function()
	if not done and not timer then
		timer = C_Timer.NewTimer(Ask.DELAY, show)
	end
end

ns.RegisterEvent("PLAYER_ENTERING_WORLD", "ContributeAsk", function()
	if Ask.Due() then
		wait()
	else
		stop()
	end
end)

ns.RegisterEvent("PLAYER_LEAVING_WORLD", "ContributeAsk", function()
	if timer then
		timer:Cancel()
		timer = nil
	end
	ns.UnregisterEvent("PLAYER_REGEN_ENABLED", "ContributeAsk")
end)
