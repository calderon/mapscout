-- MapScout adapter: meeting stones from QuestieDB (#316).
-- A stopgap until our own data (recorded in the game, #315) covers the world:
-- QuestieDB's objects named "Meeting Stone" (in English or in the player's
-- language), read at runtime (nothing copied), handed to MapScout's Meeting
-- stones (Providers/MeetingStones.lua, MeetingStones.SetExtra), so one option
-- turns both sources on and off. Where our pack has a stone, QuestieDB's stone
-- there is left out: each stone recorded moves to our data by itself.
-- QuestieDB doesn't say which dungeon a stone is for: it is named after the
-- nearest dungeon entrance of our pack (within DUNGEON_YARDS).
-- Needs Adapters/QuestieDB.lua (loaded first): without QuestieDB it does
-- nothing. Built in small steps while Meeting stones is on.

local _, ns = ...
local L = ns.L

local Adapter = ns.QuestieAdapter
local Own = ns.MeetingStones
if not (Own and Adapter and Adapter.db and Adapter.db.Object and Adapter.db.Object.GetAllIds
	and Adapter.db.Object.name and Adapter.db.Object.spawns) then
	return -- no QuestieDB, or one we can't read
end
local DB = Adapter.db

local Stones = {}
ns.QuestieMeetingStones = Stones

Stones.STEP = 400 -- most objects checked per frame
Stones.DUNGEON_YARDS = 400 -- a dungeon entrance this close names the stone
Stones.DUNGEON_NEAR = 0.1 -- the same, in map units, when yards can't be known (same map)

-- What a meeting stone is called (lowercase): English, and the player's language
local function stoneNames()
	local names = { ["meeting stone"] = true }
	names[L.MEETING_STONE:lower()] = true
	return names
end

-- The entrance of our dungeons pack nearest to a point, within reach:
-- its names in the player's language and in English, or nil
function Stones.NearestDungeon(dungeons, mapID, x, y)
	if not (dungeons and dungeons.entrances and dungeons.names) then
		return nil
	end
	local best, bestInstance
	for instance, row in pairs(dungeons.entrances) do
		local entranceMap = row[2]
		if entranceMap and entranceMap ~= 0 then
			local ex, ey = row[3] / 10000, row[4] / 10000
			local score
			local yards = ns.Yards(mapID, x, y, entranceMap, ex, ey)
			if yards then
				score = yards <= Stones.DUNGEON_YARDS and yards / Stones.DUNGEON_YARDS or nil
			elseif entranceMap == mapID then
				local distance = math.sqrt((ex - x) ^ 2 + (ey - y) ^ 2)
				score = distance <= Stones.DUNGEON_NEAR and distance / Stones.DUNGEON_NEAR or nil
			end
			if score and (not best or score < best or (score == best and instance < bestInstance)) then
				best, bestInstance = score, instance
			end
		end
	end
	if not bestInstance then
		return nil
	end
	local names = dungeons.names[GetLocale()] or dungeons.names.enUS or {}
	local english = dungeons.names.enUS or {}
	return names[bestInstance] or english[bestInstance], english[bestInstance]
end

-- The entries of one object (one per spawn on a known map) added to into
function Stones.EntriesFor(objectID, who, into)
	into = into or {}
	local name = DB.Object.name(objectID)
	if type(name) ~= "string" or not who.names[name:lower()] then
		return into
	end
	local spawns = DB.Object.spawns(objectID)
	if type(spawns) ~= "table" then
		return into
	end
	local areas = {}
	for areaID in pairs(spawns) do
		areas[#areas + 1] = areaID
	end
	table.sort(areas) -- the same ids in every build
	for _, areaID in ipairs(areas) do
		local mapID = Adapter.MapOfArea(areaID)
		for i, point in ipairs(mapID and spawns[areaID] or {}) do
			local x, y = point[1], point[2]
			if x and y and x >= 0 and y >= 0 then
				x, y = x / 100, y / 100
				if not (who.covered and who.covered(mapID, x, y)) then
					local dungeon, english = Stones.NearestDungeon(who.dungeons, mapID, x, y)
					local entry = Own.Entry(("q:%d:%d:%d"):format(objectID, areaID, i), mapID, x, y,
						dungeon and { dungeon } or nil, who.keywords, english and english ~= dungeon and { english } or nil)
					entry.objectID = objectID
					into[#into + 1] = entry
				end
			end
		end
	end
	return into
end

local building
Stones.stats = {}

local function isOn()
	local record = ns.Registry.Get("meetingstones")
	return record ~= nil and record.enabled == true
end

local step
step = function(build)
	if build ~= building then
		return
	end
	local stop = math.min(build.index + Stones.STEP - 1, #build.ids)
	local budget = ns.FrameBudget() -- shared with the other builds
	if budget <= 0 then
		C_Timer.After(0, function()
			step(build)
		end)
		return
	end
	local started = debugprofilestop()
	local i = build.index
	while i <= stop do
		Stones.EntriesFor(build.ids[i], build.who, build.entries)
		i = i + 1
		if debugprofilestop() - started > budget then
			break
		end
	end
	ns.SpendFrameBudget(debugprofilestop() - started)
	build.index = i
	if build.index <= #build.ids then
		C_Timer.After(0, function()
			step(build)
		end)
		return
	end
	building = nil
	Stones.stats = { objects = #build.ids, stones = #build.entries, ms = debugprofilestop() - build.start }
	if isOn() then
		Own.SetExtra("questiedb", build.entries)
	end
end

function Stones.Build()
	local who = { names = stoneNames(), keywords = ns.Words("MEETING_STONE") } -- read once, not per spawn
	local data = ns.Packs.Get("meetingstones")
	if data then
		who.covered = function(mapID, x, y)
			return Own.Covers(data, mapID, x, y)
		end
	end
	-- the dungeons' entrances, for the names: kept here while building; the
	-- pack forgets them at once unless the Dungeons provider had them
	local borrowed = not ns.Packs.IsBuilt("dungeons")
	who.dungeons = ns.Packs.Get("dungeons")
	if borrowed and who.dungeons then
		ns.Packs.Release("dungeons")
	end
	local build = { ids = DB.Object.GetAllIds() or {}, index = 1, entries = {}, who = who, start = debugprofilestop() }
	building = build
	C_Timer.After(0, function()
		step(build)
	end)
end

-- Meeting stones turned on or off: build, or let go of what was built
local pending = false
ns.Registry.Listen(function(what, id)
	if what == "toggled" and id == "meetingstones" and not pending then
		pending = true
		C_Timer.After(0, function()
			pending = false
			if isOn() then
				Stones.Build()
			else
				building = nil
				Own.SetExtra("questiedb", nil)
			end
		end)
	end
end)
