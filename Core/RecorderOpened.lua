-- MapScout recorder, opened objects: notices a world object the player opens
-- (a treasure chest, a book...) and tells it as an "opened" moment (see
-- Core/Recorder.lua). It stores nothing. What each object is (a chest, a
-- book) is not known here: the generator's manual/objects.csv says (#252).
-- What fn gets, once per object spawn looted while the recorder runs:
--   { object, name, locale, map, x, y, at }
--   object     the object's ID (from the loot window's GUID)
--   name       its name, from the last world object's tooltip shown up to
--              Recorder.OPENED_NAME_AGE seconds before (nil when none was)
--   map, x, y  where the player stood when looting it (next to it: an object
--              is opened from a few steps away)
-- Checked in Forever's client (#252, a probe on 2026-12-07): the loot window
-- of a chest or a book gives its GameObject GUID with the object's ID
-- (Battered Chest 106319, opened with "Opening"); its tooltip, shown before
-- opening it, has its name (type Object) but no ID nor GUID. Fishing loot
-- comes from the bobber (object 35591), not from the water: left out.
-- A fishing pool (#462): its loot also comes from the bobber (checked on
-- 2026-12-13, Loch Modan), but the pool is named in the object tooltip
-- shown before casting. Fishing loot with a pool's name (Recorder.IsPoolName)
-- in that tooltip, up to OPENED_NAME_AGE seconds before, is told as a "pool"
-- moment: { name, locale, map, x, y, at }, where the player stood (within
-- casting range of the pool, about 20 yards: approximate).

local _, ns = ...

local Recorder = ns.Recorder
local round = Recorder.Round

Recorder.OPENED_NAME_AGE = 30 -- seconds: a tooltip older than this names nothing
Recorder.FISHING_BOBBER = 35591
Recorder.TOOLTIP_OBJECT = 4 -- Enum.TooltipDataType.Object, when the client has no enum

local lastObject -- { name, at }: the last world object a tooltip named
local lastPool -- { name, at }: the last fishing pool a tooltip named (the bobber's, hovered to catch, comes after it)
local told = {} -- object GUIDs already told while the recorder runs

-- A name without the game's colour codes ("|cffff00ffCofre maltrecho|r").
-- nil for a secret value: the game hides some tooltip texts from addons (seen
-- on 2026-12-10 while queued for a dungeon), and touching one is an error.
function Recorder.PlainName(text)
	if type(text) ~= "string" or (issecretvalue and issecretvalue(text)) then
		return nil
	end
	text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	text = text:match("^%s*(.-)%s*$")
	return text ~= "" and text or nil
end

-- The tooltip shown: when it is a world object's, its name is kept
local function onTooltip(tip)
	if not Recorder.IsRunning() or not tip.GetTooltipData then
		return
	end
	local data = tip:GetTooltipData()
	local objectType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Object or Recorder.TOOLTIP_OBJECT
	if not (data and data.type == objectType) then
		return
	end
	local left = _G.GameTooltipTextLeft1
	local name = Recorder.PlainName(left and left:GetText())
	if name then
		Recorder.NoteObjectName(name)
	end
end

-- Notes a tooltip name now (also for the tests)
function Recorder.NoteObjectName(name, at)
	lastObject = { name = name, at = at or GetTime() }
	if Recorder.IsPoolName(name) then
		lastPool = lastObject
	end
end

local hooked = false
Recorder.OnStart(function()
	told = {}
	if not hooked and GameTooltip and GameTooltip.HookScript then
		hooked = true
		GameTooltip:HookScript("OnShow", onTooltip) -- a hook on the game's frame: nothing of it changes
	end
end)

-- Tells the world objects of the loot window, once per spawn. Returns how
-- many were told.
function Recorder.RecordOpened()
	local count = GetNumLootItems and GetNumLootItems() or 0
	if count == 0 or (IsFishingLoot and IsFishingLoot()) or not GetLootSourceInfo then
		return 0
	end
	local mapID, x, y = Recorder.Where()
	if not mapID then
		return 0
	end
	local name = lastObject and GetTime() - lastObject.at <= Recorder.OPENED_NAME_AGE and lastObject.name or nil
	local n = 0
	for slot = 1, count do
		local info = { GetLootSourceInfo(slot) }
		for i = 1, #info, 2 do
			local guid = info[i]
			local kind, objectID = Recorder.ParseGUID(guid)
			if kind == "GameObject" and objectID and objectID > 0 and objectID ~= Recorder.FISHING_BOBBER
				and not told[guid] then
				told[guid] = true
				Recorder.Tell("opened", { object = objectID, name = name, locale = GetLocale(), map = mapID,
					x = round(x), y = round(y), at = time() })
				n = n + 1
			end
		end
	end
	return n
end

-- Whether an object's name is a fishing pool's: a school, floating wreckage
-- or debris, an oil spill, a swarm (words in the client's language and in
-- English, ns.Words("POOL_NAMES"))
function Recorder.IsPoolName(name)
	if type(name) ~= "string" then
		return false
	end
	local text = ns.Normalize(name)
	for _, word in ipairs(ns.Words("POOL_NAMES")) do
		if text:find(ns.Normalize(word), 1, true) then
			return true
		end
	end
	return false
end

-- Tells the pool fished in (#462), if the last object tooltip named one.
-- Returns the record told, or nil.
function Recorder.RecordPool()
	if not (IsFishingLoot and IsFishingLoot()) then
		return nil
	end
	local name = lastPool and GetTime() - lastPool.at <= Recorder.OPENED_NAME_AGE and lastPool.name or nil
	if not name then
		return nil
	end
	local mapID, x, y = Recorder.Where()
	if not mapID then
		return nil
	end
	return Recorder.Tell("pool", { name = name, locale = GetLocale(), map = mapID, x = round(x), y = round(y),
		at = time() })
end

-- The kept record of the same pool (by name) within yards of record's
-- place, or nil: its key and the record
function Recorder.FindPool(list, record, yards)
	for key, entry in pairs(list) do
		if entry.name == record.name and Recorder.SamePlace(entry, record, yards) then
			return key, entry
		end
	end
	return nil
end

-- Adds a "pool" record to list: a new one when no record of the same pool
-- is within yards of it. Returns the record kept, its key and whether it is
-- a new place.
function Recorder.AddPool(list, record, yards)
	local key, entry = Recorder.FindPool(list, record, yards)
	if entry then
		return entry, key, false
	end
	entry = {}
	for field, value in pairs(record) do
		entry[field] = value
	end
	key = ("pool:%s:%s"):format(record.name, Recorder.PlaceKey(nil, record.map, record.x, record.y))
	list[key] = entry
	return entry, key, true
end

-- Keeping opened objects (pure, for whoever stores them) --------------------

-- The kept record of the same object within yards of record's place, or nil:
-- its key and the record
function Recorder.FindOpened(list, record, yards)
	for key, entry in pairs(list) do
		if entry.object == record.object and Recorder.SamePlace(entry, record, yards) then
			return key, entry
		end
	end
	return nil
end

-- Adds an "opened" record to list: a new one when no record of the same
-- object is within yards of it; otherwise only the name the kept one lacked.
-- Returns the record kept, its key, whether it is a new place, and whether a
-- kept record learnt something.
function Recorder.AddOpened(list, record, yards)
	local key, entry = Recorder.FindOpened(list, record, yards)
	if entry then
		if record.name and not entry.name then
			entry.name, entry.locale = record.name, record.locale
			return entry, key, false, true
		end
		return entry, key, false, false
	end
	entry = {}
	for field, value in pairs(record) do
		entry[field] = value
	end
	key = record.object .. ":" .. Recorder.PlaceKey(nil, record.map, record.x, record.y)
	list[key] = entry
	return entry, key, true, false
end
