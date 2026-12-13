-- MapScout adapter: where creatures are found, from QuestieDB (#301).
-- Our creature data comes from kills recorded in the game (#241), so it covers
-- few zones yet. QuestieDB's NPC spawns, read at runtime (nothing copied nor
-- packed), fill the gaps while it is installed.
-- Needs Adapters/QuestieDB.lua (loaded first): without QuestieDB it does nothing.
--
-- Not a provider of its own: its creatures go into MapScout's Creatures
-- (Providers/Creatures.lua, Creatures.SetExtra), so @creature's option turns
-- both sources on and off. Only creatures that can be fought: not friendly
-- to the player's faction. Their spawns are grouped into areas as our
-- generator does (dev/tools/datagen/questitems.py), with a longer reach
-- (QuestieDB's spawns are few and spread out): spawns closer than
-- AREA_YARDS to each other (also through others) make a group; a group of at
-- least MIN_POINTS is an area, its outline the convex hull of its points
-- widened by MARGIN_YARDS; a smaller group stays as points. Spawns closer
-- than SAME_YARDS count as one, and an outline keeps fewer corners
-- (MIN_EDGE_YARDS), to save memory. Named in the
-- player's language, also found by the English name. Creatures leaves out a
-- creature's spawns on a map where the pack has it.
-- Built in small steps once Creatures is turned on (at login, or later);
-- dropped when it is turned off.

local _, ns = ...
local L = ns.L

local Adapter = ns.QuestieAdapter
if not (Adapter and Adapter.db and Adapter.db.Npc and Adapter.db.Npc.GetAllIds and Adapter.db.Npc.spawns) then
	return -- no QuestieDB, or one we can't read
end
local DB = Adapter.db

local QCreatures = {}
ns.QuestieCreatures = QCreatures

QCreatures.STEP = 200 -- most NPCs looked at per frame
QCreatures.AREA_YARDS = 100 -- QuestieDB's spawns are ~45 yards apart and never grow: 100 splits Diseased Wolf's 63 spawns in Western Plaguelands into 4 areas and 3 dots, the road between them (400 made one area across it; Daniel, 05/12/2026)
QCreatures.MARGIN_YARDS = 5
QCreatures.MIN_POINTS = 3
QCreatures.CIRCLE = 8 -- points around each spawn to widen an outline
QCreatures.SAME_YARDS = 5 -- spawns closer than this count as one
QCreatures.MIN_EDGE_YARDS = 6 -- an outline's corners closer than this to the last one kept are dropped (memory)

-- Shapes --------------------------------------------------------------------------

-- The points ({ { x, y }, ... }, 0-1) split into groups: two points closer
-- than near(a, b) says are in one group, also through others. Each group
-- keeps the points' order; groups in the order of their first point.
function QCreatures.Groups(points, near)
	local parent = {}
	for i = 1, #points do
		parent[i] = i
	end
	local function root(i)
		while parent[i] ~= i do
			parent[i] = parent[parent[i]]
			i = parent[i]
		end
		return i
	end
	for i = 1, #points do
		for j = i + 1, #points do
			if near(points[i], points[j]) then
				local a, b = root(i), root(j)
				if a ~= b then
					parent[math.max(a, b)] = math.min(a, b)
				end
			end
		end
	end
	local groups, byRoot = {}, {}
	for i, point in ipairs(points) do
		local r = root(i)
		if not byRoot[r] then
			byRoot[r] = {}
			groups[#groups + 1] = byRoot[r]
		end
		table.insert(byRoot[r], point)
	end
	return groups
end

-- Points ({ x, y }, 0-1, on a map width x height yards) by the cell of a grid
-- of `cell` yards they fall in: two points closer than `cell` are in the same
-- or neighbouring cells, so each point is compared only with those (#420)
local function cellKey(cx, cy)
	return cx * 65536 + cy
end

local function cellOf(point, width, height, cell)
	return math.floor(point[1] * width / cell), math.floor(point[2] * height / cell)
end

-- QCreatures.Groups for points closer than `limit` yards, through a grid:
-- the same groups, in the same order, without comparing every pair
function QCreatures.GroupsNear(points, width, height, limit)
	local parent, grid, limit2 = {}, {}, limit * limit
	local function root(i)
		while parent[i] ~= i do
			parent[i] = parent[parent[i]]
			i = parent[i]
		end
		return i
	end
	for i, point in ipairs(points) do
		parent[i] = i
		local cx, cy = cellOf(point, width, height, limit)
		for dx = -1, 1 do
			for dy = -1, 1 do
				for _, j in ipairs(grid[cellKey(cx + dx, cy + dy)] or {}) do
					local other = points[j]
					local ex, ey = (point[1] - other[1]) * width, (point[2] - other[2]) * height
					if ex * ex + ey * ey < limit2 then
						local a, b = root(i), root(j)
						if a ~= b then
							parent[math.max(a, b)] = math.min(a, b)
						end
					end
				end
			end
		end
		local key = cellKey(cx, cy)
		grid[key] = grid[key] or {}
		table.insert(grid[key], i)
	end
	local groups, byRoot = {}, {}
	for i, point in ipairs(points) do
		local r = root(i)
		if not byRoot[r] then
			byRoot[r] = {}
			groups[#groups + 1] = byRoot[r]
		end
		table.insert(byRoot[r], point)
	end
	return groups
end

local function cross(o, a, b)
	return (a[1] - o[1]) * (b[2] - o[2]) - (a[2] - o[2]) * (b[1] - o[1])
end

-- The convex hull of { x, y } points, counter-clockwise from the lowest
function QCreatures.Hull(points)
	local sorted = {}
	for i, point in ipairs(points) do
		sorted[i] = point
	end
	table.sort(sorted, function(a, b)
		if a[1] ~= b[1] then
			return a[1] < b[1]
		end
		return a[2] < b[2]
	end)
	if #sorted < 3 then
		return sorted
	end
	local hull = {}
	for _, point in ipairs(sorted) do -- lower half
		while #hull >= 2 and cross(hull[#hull - 1], hull[#hull], point) <= 0 do
			hull[#hull] = nil
		end
		hull[#hull + 1] = point
	end
	local lower = #hull + 1
	for i = #sorted - 1, 1, -1 do -- upper half
		local point = sorted[i]
		while #hull >= lower and cross(hull[#hull - 1], hull[#hull], point) <= 0 do
			hull[#hull] = nil
		end
		hull[#hull + 1] = point
	end
	hull[#hull] = nil -- the first point again
	return hull
end

local function clamp(value)
	return math.min(1, math.max(0, value))
end

-- The hull of the points widened by margin yards (a map width x height yards
-- across): the hull of CIRCLE points around each one. Only the corners of the
-- points' own hull can be on it, so the circles go around those (#420: the
-- same outline from a few dozen points instead of thousands)
function QCreatures.Outline(points, width, height, margin)
	local around = {}
	for _, point in ipairs(QCreatures.Hull(points)) do
		for k = 0, QCreatures.CIRCLE - 1 do
			local angle = 2 * math.pi * k / QCreatures.CIRCLE
			around[#around + 1] = { clamp(point[1] + math.cos(angle) * margin / width),
				clamp(point[2] + math.sin(angle) * margin / height) }
		end
	end
	return QCreatures.Hull(around)
end

-- The outline's corners without those closer than MIN_EDGE_YARDS to the last
-- one kept (an outline is drawn from many short sides around each spawn; a
-- few fewer don't change its look and save memory). Flat: x1, y1, x2, y2...
function QCreatures.Simplify(corners, width, height)
	local flat, lastX, lastY = {}, nil, nil
	local limit = QCreatures.MIN_EDGE_YARDS * QCreatures.MIN_EDGE_YARDS
	for i, point in ipairs(corners) do
		local keep = i == 1
		if not keep then
			local dx, dy = (point[1] - lastX) * width, (point[2] - lastY) * height
			keep = dx * dx + dy * dy >= limit
		end
		if keep then
			flat[#flat + 1], flat[#flat + 2] = point[1], point[2]
			lastX, lastY = point[1], point[2]
		end
	end
	if #flat < 6 then -- too small to drop any: all of them
		flat = {}
		for _, point in ipairs(corners) do
			flat[#flat + 1], flat[#flat + 2] = point[1], point[2]
		end
	end
	return flat
end

-- The spawns without those closer than SAME_YARDS to one already kept
-- (through a grid of SAME_YARDS: only the kept ones in neighbouring cells)
local function distinct(spawns, width, height)
	local kept, grid, cell = {}, {}, QCreatures.SAME_YARDS
	local limit = cell * cell
	for _, spawn in ipairs(spawns) do
		local cx, cy = cellOf(spawn, width, height, cell)
		local same = false
		for dx = -1, 1 do
			for dy = -1, 1 do
				for _, other in ipairs(grid[cellKey(cx + dx, cy + dy)] or {}) do
					local ex, ey = (spawn[1] - other[1]) * width, (spawn[2] - other[2]) * height
					if ex * ex + ey * ey < limit then
						same = true
						break
					end
				end
			end
		end
		if not same then
			kept[#kept + 1] = spawn
			local key = cellKey(cx, cy)
			grid[key] = grid[key] or {}
			table.insert(grid[key], spawn)
		end
	end
	return kept
end

-- The areas of a creature's spawns on one map, as result entries carry them
-- ({ mapID, points = { x1, y1, ... } }, 0-1; one point: a dot), added to
-- areas. width and height: the map's size in yards (nil: unknown, every spawn
-- a dot).
function QCreatures.Shapes(mapID, spawns, width, height, areas)
	local groups
	if width and height and width > 0 and height > 0 then
		spawns = distinct(spawns, width, height)
		groups = QCreatures.GroupsNear(spawns, width, height, QCreatures.AREA_YARDS)
	else
		groups = {}
		for i, spawn in ipairs(spawns) do
			groups[i] = { spawn }
		end
	end
	for _, group in ipairs(groups) do
		if #group >= QCreatures.MIN_POINTS then
			local corners = QCreatures.Outline(group, width, height, QCreatures.MARGIN_YARDS)
			areas[#areas + 1] = ns.Area(mapID, QCreatures.Simplify(corners, width, height)) -- a string (#418)
		else
			for _, point in ipairs(group) do
				areas[#areas + 1] = ns.Area(mapID, { point[1], point[2] })
			end
		end
	end
end

-- One NPC ------------------------------------------------------------------------

local sizes = {} -- uiMapID -> { width, height } in yards, or false

local function sizeOf(mapID)
	if sizes[mapID] == nil then
		local width, height = ns.Yards(mapID, 0, 0, mapID, 1, 0), ns.Yards(mapID, 0, 0, mapID, 0, 1)
		sizes[mapID] = width and height and { width, height } or false
	end
	return sizes[mapID]
end

-- The spawns of an NPC by map: { [uiMapID] = { { x, y }, ... } } (0-1), the
-- maps in a list in order; areas with no map and points off it left out
local function spawnsByMap(spawns)
	local areaIDs = {}
	for areaID in pairs(spawns) do
		areaIDs[#areaIDs + 1] = areaID
	end
	table.sort(areaIDs) -- the same result on every build
	local byMap, maps = {}, {}
	for _, areaID in ipairs(areaIDs) do
		local mapID = Adapter.MapOfArea(areaID)
		for _, point in ipairs(mapID and type(spawns[areaID]) == "table" and spawns[areaID] or {}) do
			local x, y = type(point) == "table" and point[1], type(point) == "table" and point[2]
			if type(x) == "number" and type(y) == "number" and x >= 0 and x <= 100 and y >= 0 and y <= 100 then
				if not byMap[mapID] then
					byMap[mapID] = {}
					maps[#maps + 1] = mapID
				end
				table.insert(byMap[mapID], { x / 100, y / 100 })
			end
		end
	end
	return byMap, maps
end

QCreatures.SpawnsByMap, QCreatures.SizeOf = spawnsByMap, sizeOf -- /ms debug perf creatures

-- Names QuestieDB gives an NPC it has no name for ("Unknown", or the game's
-- own word for it in the player's language; "Unknown Entity", #477, in the
-- languages MapScout speaks): not a creature anyone searches
Adapter.NO_NAMES = { unknown = true, ["unknown entity"] = true, ["entidad desconocida"] = true }

-- Whether a name is a real one
function Adapter.RealName(name)
	if type(name) ~= "string" or name == "" then
		return false
	end
	local lower = name:lower()
	local unknown = rawget(_G, "UNKNOWN")
	return not (Adapter.NO_NAMES[lower] or (type(unknown) == "string" and lower == unknown:lower()))
end

-- QuestieDB NPCs that are not creatures anyone meets, left out by hand (#380).
-- Checked in Forever's client on 2026-12-06; a rule by ID or by missing
-- translation would have left out real Forever creatures (Soboz, Jorul).
QCreatures.SKIP = {
	[165189] = "a hunter pet template: the client calls it Generic Hunter Pet; QuestieDB names it Carrion Bird and Cat",
	[277968] = "Adventurer's Tent: unknown to the client, spawned in 59 zones",
}

-- What QuestieDB knows of one NPC as a creature ({ names, shaped }: its areas
-- already as result entries carry them, shared with the entry, not copied),
-- or nil when it is friendly to the player (who: Adapter.Player()), has no
-- spawn on a known map or is in QCreatures.SKIP
-- QuestieDB's NPC rank -> the pack's (#383; checked in Forever on 2026-12-08:
-- Narg the Taskmaster 4, Mother Fang 1, Azuregos 3, as the game classifies
-- them; 3 is also the capital cities' leaders, as the game's skull)
QCreatures.RANKS = { [1] = "elite", [2] = "rareelite", [3] = "worldboss", [4] = "rare" }

-- Whether an NPC is a creature for the player: not skipped, not friendly
-- (who: Adapter.Player()), with spawns and a real name. Returns its spawns
-- and name.
function QCreatures.Fightable(npcID, who)
	if QCreatures.SKIP[npcID] then
		return nil
	end
	local friendly = DB.Npc.friendlyToFaction(npcID)
	if friendly and who.faction and friendly:find(who.faction, 1, true) then
		return nil -- can't be fought
	end
	local spawns = DB.Npc.spawns(npcID)
	if type(spawns) ~= "table" then
		return nil
	end
	local name = DB.Npc.name(npcID)
	if not Adapter.RealName(name) then
		return nil -- no name, or QuestieDB's placeholder for one it doesn't know
	end
	return spawns, name
end

-- The maps a creature is found on (Adapter.SpawnMaps), without working out
-- its areas; nil when it is no creature for the player
function QCreatures.Zones(npcID, who)
	local spawns = QCreatures.Fightable(npcID, who)
	local maps = spawns and Adapter.SpawnMaps(spawns)
	return maps and #maps > 0 and maps or nil
end

function QCreatures.Creature(npcID, who)
	local spawns, name = QCreatures.Fightable(npcID, who)
	if not spawns then
		return nil
	end
	local byMap, maps = spawnsByMap(spawns)
	if #maps == 0 then
		return nil
	end
	local areas = {}
	for _, mapID in ipairs(maps) do
		local size = sizeOf(mapID)
		QCreatures.Shapes(mapID, byMap[mapID], size and size[1], size and size[2], areas)
	end
	local names = { [who.locale] = name }
	local english = DB.Npc.GetRaw and DB.Npc.GetRaw(npcID, "name")
	if type(english) == "string" and english ~= "" and english ~= name then
		names.enUS = english
	end
	local low, high = DB.Npc.minLevel and DB.Npc.minLevel(npcID), DB.Npc.maxLevel and DB.Npc.maxLevel(npcID)
	local levels = type(low) == "number" and low > 0 and { low, type(high) == "number" and high >= low and high or low }
		or nil
	return { names = names, shaped = areas, rank = QCreatures.RANKS[DB.Npc.rank and DB.Npc.rank(npcID) or 0],
		levels = levels }
end

-- One table per NPC, shared by Creatures and Items (#384: where an item drops
-- is the areas of the creatures that drop it): npcID -> creature, or false
local shared = {}

-- QCreatures.Creature, worked out once per NPC while Creatures or Items is on
function QCreatures.Get(npcID, who)
	local creature = shared[npcID]
	if creature == nil then
		creature = QCreatures.Creature(npcID, who) or false
		shared[npcID] = creature
	end
	return creature or nil
end

-- The shared tables themselves (development: /ms debug perf memory counts
-- them once, apart from Creatures and Items)
function QCreatures.Shared()
	return shared
end

-- Lets the shared tables go (Creatures and Items both off)
function QCreatures.Forget()
	shared = {}
end

-- Building in steps ----------------------------------------------------------------

local building
QCreatures.stats = {}

local function isOn()
	local record = ns.Registry.Get("creatures")
	return record ~= nil and record.enabled == true
end

local step
step = function(build)
	if build ~= building then
		return
	end
	local budget = ns.FrameBudget() -- shared with the other builds
	if budget <= 0 then
		C_Timer.After(0, function()
			step(build)
		end)
		return
	end
	local stop = math.min(build.index + QCreatures.STEP - 1, #build.ids)
	local started = debugprofilestop()
	local i = build.index
	while i <= stop do
		local npcID = build.ids[i]
		local creature = QCreatures.Get(npcID, build.who)
		if creature then
			build.creatures[npcID] = creature
			build.count = build.count + 1
			for _, area in ipairs(creature.shaped) do
				local size = ns.AreaSize(area)
				if size > 1 then
					build.outlines, build.corners = build.outlines + 1, build.corners + size
				else
					build.dots = build.dots + 1
				end
			end
		end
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
	QCreatures.stats = { npcs = #build.ids, creatures = build.count, outlines = build.outlines,
		corners = build.corners, dots = build.dots, ms = debugprofilestop() - build.start }
	if ns.Creatures and isOn() then
		ns.Creatures.SetExtra("questiedb", build.creatures)
	end
end

function QCreatures.Build()
	local who = Adapter.Player()
	who.locale = GetLocale()
	local build = {
		ids = DB.Npc.GetAllIds() or {}, index = 1, creatures = {}, count = 0, who = who,
		outlines = 0, corners = 0, dots = 0,
		start = debugprofilestop(),
	}
	building = build
	C_Timer.After(0, function()
		step(build)
	end)
end

ns.Registry.Listen(function(what, id)
	if what ~= "toggled" or id ~= "creatures" then
		return
	end
	if isOn() then
		QCreatures.Build()
	else
		building = nil
		if ns.Creatures then
			ns.Creatures.SetExtra("questiedb", nil)
		end
		local items = ns.Registry.Get("items")
		if not (items and items.enabled) then
			QCreatures.Forget()
		end
	end
end)

ns.RegisterDebug("questiecreatures", function()
	local s = QCreatures.stats
	ns.Print(L.DEBUG_QUESTIE_CREATURES_RESULT:format(s.npcs or 0, s.creatures or 0, s.outlines or 0, s.corners or 0,
		s.dots or 0, s.ms or 0))
end, L.DEBUG_QUESTIE_CREATURES)
