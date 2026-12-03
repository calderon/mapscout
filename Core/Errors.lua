-- MapScout: the last MapScout errors of the session, for the problem report
-- (Core/Report.lua). Kept even when the game hides Lua errors: the game calls
-- the error handler whatever its "Show Lua errors" option says, so MapScout
-- puts its own in front of it (and still calls the one that was there, which
-- shows the error or not as before). Only errors whose message or stack goes
-- through MapScout's files are kept, at most Errors.MAX, repeated ones counted.
-- With BugGrabber (BugSack) installed, it keeps the handler to itself: then
-- the report also reads the errors of this session from it.
-- An action the game blocked to MapScout (ADDON_ACTION_BLOCKED/FORBIDDEN) is
-- kept too. Nothing is saved: only this session.
-- Loaded right after Core/Init.lua, so errors while loading count too.

local ADDON_NAME, ns = ...

local Errors = {}
ns.Errors = Errors

Errors.MAX = 10 -- different errors kept (the oldest goes)
Errors.MAX_LENGTH = 400 -- characters of a message
Errors.STACK_LINES = 4 -- lines of the stack kept, MapScout's first

local list = {} -- oldest first: { message = text, stack = { lines }, count = n }

-- Shorter paths: '[string "@Interface/AddOns/MapScout/UI/Results.lua"]:12:'
-- and 'Interface\AddOns\MapScout\UI\Results.lua:12:' become 'MapScout/UI/Results.lua:12:'
function Errors.Clean(text)
	text = tostring(text or "")
	text = text:gsub('%[string "@?([^"]*)"%]', "%1")
	text = text:gsub("\\", "/")
	text = text:gsub("[^%s:]*Interface/AddOns/", "")
	return text
end

-- Whether a text names one of MapScout's files (or its data pack's)
function Errors.IsOurs(text)
	return text ~= nil and tostring(text):find("AddOns[/\\]" .. ADDON_NAME) ~= nil
end

-- The lines of a stack worth keeping: those of addons (MapScout's first),
-- cleaned, at most STACK_LINES
local function stackLines(stack)
	local ours, others = {}, {}
	for line in tostring(stack or ""):gmatch("[^\n]+") do
		if line:find("AddOns[/\\]") then
			local target = Errors.IsOurs(line) and ours or others
			target[#target + 1] = strtrim(Errors.Clean(line))
		end
	end
	local lines = {}
	for _, group in ipairs({ ours, others }) do
		for _, line in ipairs(group) do
			if #lines < Errors.STACK_LINES then
				lines[#lines + 1] = line
			end
		end
	end
	return lines
end

-- Keeps an error if it is MapScout's (or ours is true). Returns true when kept.
function Errors.Add(message, stack, ours)
	message = tostring(message or "?")
	if not ours and not Errors.IsOurs(message) and not Errors.IsOurs(stack) then
		return false
	end
	local text = Errors.Clean(message)
	if #text > Errors.MAX_LENGTH then
		text = text:sub(1, Errors.MAX_LENGTH) .. "..."
	end
	for i, err in ipairs(list) do
		if err.message == text then -- the same again: counted, and now the newest
			err.count = err.count + 1
			table.remove(list, i)
			list[#list + 1] = err
			return true
		end
	end
	list[#list + 1] = { message = text, stack = stackLines(stack), count = 1 }
	if #list > Errors.MAX then
		table.remove(list, 1)
	end
	return true
end

-- The errors kept, oldest first (copies)
function Errors.List()
	local copy = {}
	for i, err in ipairs(list) do
		copy[i] = { message = err.message, stack = err.stack, count = err.count }
	end
	return copy
end

-- The errors of this session that BugGrabber caught and MapScout doesn't have
-- (when BugGrabber keeps the error handler to itself), oldest first
function Errors.FromBugGrabber()
	local grabber = rawget(_G, "BugGrabber")
	if type(grabber) ~= "table" or type(grabber.GetDB) ~= "function" then
		return {}
	end
	local ok, db = pcall(grabber.GetDB, grabber)
	if not ok or type(db) ~= "table" then
		return {}
	end
	local session = type(grabber.GetSessionId) == "function" and select(2, pcall(grabber.GetSessionId, grabber))
	local known = {}
	for _, err in ipairs(list) do
		known[err.message] = true
	end
	local found = {}
	for _, err in ipairs(db) do
		if type(err) == "table" and (not session or err.session == session)
			and (Errors.IsOurs(err.message) or Errors.IsOurs(err.stack)) then
			local text = Errors.Clean(err.message)
			if #text > Errors.MAX_LENGTH then
				text = text:sub(1, Errors.MAX_LENGTH) .. "..."
			end
			if not known[text] then
				known[text] = true
				found[#found + 1] = { message = text, stack = stackLines(err.stack), count = tonumber(err.counter) or 1 }
			end
		end
	end
	while #found > Errors.MAX do
		table.remove(found, 1)
	end
	return found
end

-- For the tests
function Errors.Reset()
	list = {}
end

-- The error handler in front of the game's -------------------------------------

local previous = geterrorhandler and geterrorhandler()

local function handler(message, ...)
	local stack = debugstack and debugstack(2)
	pcall(Errors.Add, message, stack)
	if previous then
		return previous(message, ...)
	end
end

if seterrorhandler and previous then
	seterrorhandler(handler)
end

-- Actions the game blocked to MapScout
local function blocked(event, addon, action)
	if addon == ADDON_NAME then
		Errors.Add(("%s: %s"):format(event, tostring(action)), nil, true)
	end
end
ns.RegisterEvent("ADDON_ACTION_BLOCKED", "Errors", blocked)
ns.RegisterEvent("ADDON_ACTION_FORBIDDEN", "Errors", blocked)
