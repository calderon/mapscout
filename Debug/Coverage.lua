-- MapScout: how much of each connector our data pack covers, for development
-- only (#672). Not in the released zip: its .toc line is inside
-- #@do-not-package@ and the Debug folder is ignored in .pkgmeta.
--   /ms debug coverage   count, for each connector loaded (QuestieDB,
--                        GatherMate2, AllTheThings) and each kind of data it
--                        gives us, how many entries it has, how many our pack
--                        also has, and how many only it has, by map
-- Kept in MapScoutDB.coverage (written to the SavedVariables file on /reload
-- or logout), read outside the game by dev/tools/coverage/report.py (#673).
-- Nothing is shared or sent.
--
-- Each connector's data is read the way its connector reads it (their
-- namespaces, left in globals for these development checks, and the addons'
-- own functions), all of it: what a connector leaves out because our pack
-- already has it is counted here as covered. Matching is by ID (creatures,
-- quests, items, vendors), or by place where there is no shared ID: spirit
-- healers, meeting stones and nodes of the same kind within Coverage.NEAR
-- yards on the same map (spirit healers and meeting stones, kept where the
-- player stood: Coverage.STOOD_NEAR). Worked in steps (ns.RunInSteps): no stall.

local _, ns = ...

local Coverage = {}
ns.Coverage = Coverage

Coverage.NEAR = 10 -- yards: a connector's point this close to one of ours is the same thing
Coverage.STOOD_NEAR = 20 -- yards, for what we keep where the player stood: spirit healers, meeting stones
Coverage.NO_MAP = 0 -- "only" counts of what has no place (quests, items)

-- Comparing (pure) -----------------------------------------------------------------

-- A set of the keys of a pack table ({ [id] = ... }), or an empty one
function Coverage.Keys(tbl)
	local set = {}
	for id in pairs(type(tbl) == "table" and tbl or {}) do
		set[id] = true
	end
	return set
end

-- The points of a pack table by map, 0-1: rows ({ [mapID] = { row, ... } })
-- read with xAt (the index of x in a row; y follows it), x, y 0-10000
function Coverage.Points(maps, xAt)
	local out = {}
	for mapID, rows in pairs(type(maps) == "table" and maps or {}) do
		local list = {}
		for _, row in ipairs(rows) do
			if type(row) == "table" and row[xAt] and row[xAt + 1] then
				list[#list + 1] = row[xAt] / 10000
				list[#list + 1] = row[xAt + 1] / 10000
			end
		end
		out[mapID] = list
	end
	return out
end

-- The points of the pack's gathering nodes of one kind by map, 0-1
function Coverage.NodePoints(gathering, kind)
	local out = {}
	for mapID, kinds in pairs(gathering and gathering.maps or {}) do
		local list = {}
		for _, row in pairs(kinds[kind] or {}) do
			for i = 1, #row - 1, 2 do
				list[#list + 1] = row[i] / 10000
				list[#list + 1] = row[i + 1] / 10000
			end
		end
		out[mapID] = list
	end
	return out
end

-- How much of a connector's list our pack covers: { total, covered, only =
-- { [mapID] = n } }. list: { { id, mapID, x, y }, ... } (0-1; no place:
-- mapID nil, counted under Coverage.NO_MAP). ours: { ids = set } (by ID) or
-- { points = { [mapID] = { x1, y1, ... } }, yards } (by place: within yards,
-- else Coverage.NEAR; near(mapA, xa, ya, mapB, xb, yb) as ns.Yards). Pauses
-- in steps.
function Coverage.Compare(list, ours, near)
	local result = { total = 0, covered = 0, only = {} }
	local limit = ours.yards or Coverage.NEAR
	for _, item in ipairs(list) do
		local covered = false
		if ours.ids then
			covered = ours.ids[item.id] == true
		elseif item.mapID and item.x and item.y then
			local points = ours.points[item.mapID] or {}
			for i = 1, #points - 1, 2 do
				local yards = near(item.mapID, item.x, item.y, item.mapID, points[i], points[i + 1])
				if yards and yards <= limit then
					covered = true
					break
				end
			end
		end
		result.total = result.total + 1
		if covered then
			result.covered = result.covered + 1
		else
			local mapID = item.mapID or Coverage.NO_MAP
			result.only[mapID] = (result.only[mapID] or 0) + 1
		end
		ns.StepPause()
	end
	return result
end

-- Reading the connectors (in the game) --------------------------------------------

local function space(global)
	local found = rawget(_G, global)
	return type(found) == "table" and found or nil
end

-- What QuestieDB gives us: { kind = function() return list, ours end }
local function questie()
	local q = space("MapScoutQuestieDB")
	local adapter = q and q.QuestieAdapter
	local DB = adapter and adapter.db
	if not DB then
		return nil
	end
	local who = adapter.Player and adapter.Player() or {}
	local function placed(id, spawns)
		local mapID, x, y = adapter.FirstSpawn(spawns)
		return { id = id, mapID = mapID, x = x, y = y }
	end
	local kinds = {}
	kinds.creatures = function()
		local list, fightable = {}, q.QuestieCreatures and q.QuestieCreatures.Fightable
		for _, npcID in ipairs(DB.Npc.GetAllIds() or {}) do
			local spawns = fightable and fightable(npcID, who)
			if spawns then
				list[#list + 1] = placed(npcID, spawns)
			end
			ns.StepPause()
		end
		local pack = ns.Packs.Get("creatures")
		return list, { ids = Coverage.Keys(pack and pack.creatures) }
	end
	kinds.quests = function()
		local list = {}
		for _, questID in ipairs(DB.Quest.GetAllIds() or {}) do
			list[#list + 1] = { id = questID }
			ns.StepPause()
		end
		local pack = ns.Packs.Get("quests")
		return list, { ids = Coverage.Keys(pack and pack.quests) }
	end
	kinds.items = function()
		local list, sellers = {}, {}
		for _, itemID in ipairs(DB.Item.GetAllIds() or {}) do
			list[#list + 1] = { id = itemID }
			local sold = DB.Item.vendors and DB.Item.vendors(itemID)
			for _, npcID in ipairs(type(sold) == "table" and sold or {}) do
				if type(npcID) == "number" then
					sellers[npcID] = true
				end
			end
			ns.StepPause()
		end
		kinds.sellers = sellers -- for vendors, read once
		local pack = ns.Packs.Get("items")
		return list, { ids = Coverage.Keys(pack and pack.items) }
	end
	kinds.vendors = function()
		local list, ids = {}, {}
		for npcID in pairs(kinds.sellers or {}) do
			ids[#ids + 1] = npcID
		end
		table.sort(ids)
		for _, npcID in ipairs(ids) do
			list[#list + 1] = placed(npcID, DB.Npc.spawns(npcID))
			ns.StepPause()
		end
		local ours = {} -- the vendors of our pack: the NPCs of items' "vendor" sources
		local pack = ns.Packs.Get("items")
		for _, item in pairs(pack and pack.items or {}) do
			for _, source in ipairs(item.sources or {}) do
				if source[1] == "vendor" then
					ours[source[2]] = true
				end
			end
		end
		return list, { ids = ours }
	end
	kinds.spirithealers = function()
		local list, healers = {}, q.QuestieSpiritHealers
		local each = { keywords = {} } -- every faction's, none left out as covered
		for _, npcID in ipairs(healers and DB.Npc.GetAllIds() or {}) do
			for _, entry in ipairs(healers.EntriesFor(npcID, each)) do
				list[#list + 1] = { id = npcID, mapID = entry.mapID, x = entry.x, y = entry.y }
			end
			ns.StepPause()
		end
		local pack = ns.Packs.Get("spirithealers")
		-- our point is where the player stood talking to it, or where dying
		-- sent them: as the recorder, 20 yards (PackCheck.YARDS.graveyards)
		return list, { points = Coverage.Points(pack and pack.maps, 1), yards = Coverage.STOOD_NEAR }
	end
	kinds.meetingstones = function()
		local list, stones = {}, q.QuestieMeetingStones
		local each = { keywords = {}, names = { ["meeting stone"] = true, [ns.L.MEETING_STONE:lower()] = true } }
		for _, objectID in ipairs(stones and DB.Object.GetAllIds() or {}) do
			for _, entry in ipairs(stones.EntriesFor(objectID, each)) do
				list[#list + 1] = { id = objectID, mapID = entry.mapID, x = entry.x, y = entry.y }
			end
			ns.StepPause()
		end
		local pack = ns.Packs.Get("meetingstones")
		-- our point is where the player stood clicking it, a few yards off the stone
		return list, { points = Coverage.Points(pack and pack.maps, 2), yards = Coverage.STOOD_NEAR }
	end
	return kinds, { "creatures", "quests", "items", "vendors", "spirithealers", "meetingstones" }
end

-- What GatherMate2 gives us: veins and herbs, every point of each
local function gathermate()
	local g = space("MapScoutGatherMate2")
	local adapter = g and g.GatherMateAdapter
	local gm = adapter and adapter.Addon()
	if not gm then
		return nil
	end
	local kinds = {}
	for _, kind in ipairs({ "ore", "herb" }) do
		local dbType = kind == "ore" and "Mining" or "Herb Gathering"
		kinds[kind] = function()
			local list = {}
			for _, mapID in ipairs(adapter.Maps(gm, dbType)) do
				for coord, nodeID in gm:GetNodesForZone(mapID, dbType, true) do
					if type(coord) == "number" and nodeID then
						-- GatherMate2's coordinate: XXXXYYYY00 (0-9999 each)
						list[#list + 1] = { id = nodeID, mapID = mapID, x = math.floor(coord / 1000000) / 10000,
							y = math.floor(coord % 1000000 / 100) / 10000 }
					end
				end
				ns.StepPause()
			end
			return list, { points = Coverage.NodePoints(ns.Packs.Get("gathering"), kind) }
		end
	end
	return kinds, { "ore", "herb" }
end

-- What AllTheThings gives us: the quests it knows
local function att()
	local all = space("MapScoutATT") and rawget(_G, "AllTheThings")
	if not (type(all) == "table" and type(all.SearchForFieldContainer) == "function") then
		return nil
	end
	return {
		quests = function()
			local list = {}
			local ok, found = pcall(all.SearchForFieldContainer, "questID")
			for questID in pairs(ok and type(found) == "table" and found or {}) do
				if type(questID) == "number" then
					list[#list + 1] = { id = questID }
				end
			end
			table.sort(list, function(a, b) return a.id < b.id end)
			local pack = ns.Packs.Get("quests")
			return list, { ids = Coverage.Keys(pack and pack.quests) }
		end,
	}, { "quests" }
end

Coverage.CONNECTORS = { { "questiedb", questie }, { "gathermate2", gathermate }, { "att", att } }
Coverage.PACKS = { "creatures", "quests", "items", "spirithealers", "meetingstones", "gathering" }

local job

-- Counts everything and keeps it in MapScoutDB.coverage; says in the chat
-- which connectors were skipped and, at the end, a line per connector
function Coverage.Run()
	if job and not job.done and not job.stopped then
		ns.Print("coverage: ya se está midiendo")
		return
	end
	local built = {}
	for _, name in ipairs(Coverage.PACKS) do
		built[name] = ns.Packs.IsBuilt(name)
	end
	job = ns.RunInSteps(function()
		local saved = { at = time(), near = Coverage.NEAR, connectors = {}, skipped = {} }
		for _, pair in ipairs(Coverage.CONNECTORS) do
			local name, read = pair[1], pair[2]
			local kinds, order = read()
			if not kinds then
				saved.skipped[#saved.skipped + 1] = name
				ns.Print(("coverage: %s no está cargado, me lo salto"):format(name))
			else
				local counts = {}
				for _, kind in ipairs(order) do
					local list, ours = kinds[kind]()
					counts[kind] = Coverage.Compare(list, ours, ns.Yards)
				end
				saved.connectors[name] = counts
				local parts = {}
				for _, kind in ipairs(order) do
					local c = counts[kind]
					parts[#parts + 1] = ("%s %d/%d"):format(kind, c.covered, c.total)
				end
				ns.Print(("coverage: %s: %s"):format(name, table.concat(parts, ", ")))
			end
		end
		-- the packs it built go back to how they were
		for _, name in ipairs(Coverage.PACKS) do
			if not built[name] and ns.Packs.IsBuilt(name) then
				ns.Packs.Release(name)
			end
		end
		MapScoutDB.coverage = saved
		ns.Print("coverage: guardado; haz /reload para escribirlo en el archivo")
	end)
end

ns.RegisterDebug("coverage", function()
	Coverage.Run()
end, "cuánto de cada conector cubre nuestro paquete (se guarda en MapScoutDB.coverage)")
