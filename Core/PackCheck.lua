-- MapScout: whether the data pack already has what the contribution mode
-- recorded, so only what it lacks is kept (and what it has since gained is
-- dropped). A record is lacking when it has something the generator turns
-- into pack data and the pack has nothing of that kind within YARDS of it.
-- Without the pack (another game, disabled, missing) everything is lacking.
-- The pack's categories are built only for the check: the ones nobody else
-- had built are released again with PackCheck.Done().
--   PackCheck.Lacks(kind, entry)   kind as Contribute.KINDS, entry as kept

local _, ns = ...

local PackCheck = {}
ns.PackCheck = PackCheck

-- Closer than this (yards) to a point of the pack of the same kind: the pack
-- has it. A player talks to an NPC within a few steps; an entrance's point is
-- where the player stood up to 3 s before the loading screen.
PackCheck.YARDS = { npcs = 10, objects = 10, directions = 10, entrances = 20, graveyards = 20, questitems = 10,
	kills = 10, drops = 10, sightings = 10, opened = 10, pools = 20 } -- a pool: within casting range

-- A service NPC's service as kept -> the pack's service kind. Vendors (with
-- their title, which tells quartermasters apart) are not in the pack yet: so
-- that one day its data needs no other addon, every one is lacking. The others
-- (flight masters, which the game gives while playing, tabard vendors,
-- gossip) are never kept.
PackCheck.NPC_KINDS = {
	bank = "bank", auction = "auction", innkeeper = "inn", stable = "stable", repair = "repair",
	guild = "guild", battlemaster = "battle", transmog = "transmog", barber = "barber", vendor = "vendor",
}
PackCheck.OBJECT_KINDS = { mailbox = "mailbox" }

local borrowed = {} -- categories built for a check, released by Done

local function category(name)
	if not ns.Packs.IsBuilt(name) then
		local data = ns.Packs.Get(name)
		if data then
			borrowed[name] = true
		end
		return data
	end
	return (ns.Packs.Get(name))
end

-- Releases the categories built only for the checks
function PackCheck.Done()
	for name in pairs(borrowed) do
		ns.Packs.Release(name)
	end
	borrowed = {}
end

-- Whether the pack can be read at all
function PackCheck.HasPack()
	return ns.Packs.Load() ~= nil
end

local function near(mapID, x, y, packMap, px, py, yards)
	local distance = ns.Yards(mapID, x, y, packMap, px / 10000, py / 10000)
	return distance ~= nil and distance <= yards
end

-- Whether a list of rows ({ kind, x, y, ... } on mapID) has one of kind near
local function rowNear(rows, kind, mapID, x, y, yards)
	for _, row in ipairs(rows or {}) do
		if (kind == nil or row[1] == kind) and near(mapID, x, y, mapID, row[2], row[3], yards) then
			return true
		end
	end
	return false
end

local function trainerNear(mapID, x, y, yards)
	local data = category("trainers")
	for _, row in ipairs(data and data.maps and data.maps[mapID] or {}) do
		if near(mapID, x, y, mapID, row[3], row[4], yards) then
			return true
		end
	end
	return false
end

local lacks = {}

-- Lacking when one of its services is not in the pack near it
function lacks.npcs(entry)
	local yards = PackCheck.YARDS.npcs
	local services = entry.services or {}
	local data
	for service in pairs(services) do
		local kind = PackCheck.NPC_KINDS[service]
		if service == "trainer" then
			if not trainerNear(entry.map, entry.x, entry.y, yards) then
				return true
			end
		elseif kind then
			data = data or category("services")
			local rows = data and data.maps and data.maps[entry.map]
			if not rowNear(rows, kind, entry.map, entry.x, entry.y, yards) then
				return true
			end
		end
	end
	return false
end

function lacks.objects(entry)
	if entry.service == "meetingstone" then -- #315: a category of its own (none yet: every one lacking)
		local data = category("meetingstones")
		return not rowNear(data and data.maps and data.maps[entry.map], "meetingstone", entry.map, entry.x, entry.y,
			PackCheck.YARDS.objects)
	end
	local kind = PackCheck.OBJECT_KINDS[entry.service]
	if not kind then
		return false
	end
	local data = category("services")
	return not rowNear(data and data.maps and data.maps[entry.map], kind, entry.map, entry.x, entry.y,
		PackCheck.YARDS.objects)
end

-- A guard's answer: the pack has a service or trainer of that name near it
-- (names as the game wrote them, in the record's language)
local function namedNear(data, first, entry, yards)
	local names = data and data.names and data.names[entry.locale]
	for _, row in ipairs(data and data.maps and data.maps[entry.map] or {}) do
		local name = names and names[row[first + 5]]
		if name == entry.name and near(entry.map, entry.x, entry.y, entry.map, row[first + 1], row[first + 2], yards) then
			return true
		end
	end
	return false
end

function lacks.directions(entry)
	if not entry.name or entry.name == "" then
		return true
	end
	local yards = PackCheck.YARDS.directions
	return not (namedNear(category("services"), 1, entry, yards) or namedNear(category("trainers"), 2, entry, yards))
end

-- Its entrance (or one of its doors) near it; an entrance not confirmed yet
-- (uiMapID 0) is lacking
function lacks.entrances(entry)
	local data = category("dungeons")
	if not data then
		return true
	end
	local yards = PackCheck.YARDS.entrances
	local entrance = data.entrances and data.entrances[entry.instance]
	if entrance and entrance[2] ~= 0 and near(entry.map, entry.x, entry.y, entrance[2], entrance[3], entrance[4], yards) then
		return false
	end
	for _, door in ipairs(data.doors and data.doors[entry.instance] or {}) do
		if near(entry.map, entry.x, entry.y, door[2], door[3], door[4], yards) then
			return false
		end
	end
	return true
end

-- A spirit healer near it, on any map of the same continent
function lacks.graveyards(entry)
	local data = category("spirithealers")
	local yards = PackCheck.YARDS.graveyards
	for mapID, points in pairs(data and data.maps or {}) do
		for _, point in ipairs(points) do
			if near(entry.map, entry.x, entry.y, mapID, point[1], point[2], yards) then
				return false
			end
		end
	end
	return true
end

-- Whether x, y (0-1) is inside an outline of the pack: { uiMapID, x1, y1,
-- x2, y2, ... } with 0-10000 coordinates (even-odd rule)
function PackCheck.Inside(outline, x, y)
	local inside = false
	local n = #outline
	local jx, jy = outline[n - 1], outline[n]
	for i = 2, n - 1, 2 do
		local ix, iy = outline[i] / 10000, outline[i + 1] / 10000
		local px, py = jx / 10000, jy / 10000
		if (iy > y) ~= (py > y) and x < (px - ix) * (y - iy) / (py - iy) + ix then
			inside = not inside
		end
		jx, jy = outline[i], outline[i + 1]
	end
	return inside
end

-- Whether a place is inside one of these areas on its map, or near one of
-- their points or the corners of an area (on any map). areas and points:
-- pack rows { uiMapID, x1, y1, ... }.
local function covered(entry, areas, points, yards)
	for _, area in ipairs(areas or {}) do
		if area[1] == entry.map and PackCheck.Inside(area, entry.x, entry.y) then
			return true
		end
		for i = 2, #area - 1, 2 do
			if near(entry.map, entry.x, entry.y, area[1], area[i], area[i + 1], yards) then
				return true
			end
		end
	end
	for _, point in ipairs(points or {}) do
		if near(entry.map, entry.x, entry.y, point[1], point[2], point[3], yards) then
			return true
		end
	end
	return false
end

-- The same creature inside one of its areas on that map, or near one of its
-- points or the corners of an area (on any map)
function lacks.kills(entry)
	local data = category("creatures")
	local creature = data and data.creatures and data.creatures[entry.npc]
	if not creature then
		return true
	end
	return not covered(entry, creature.areas, creature.points, PackCheck.YARDS.kills)
end

-- A creature the pack has near that place, as kills; a rare or world boss
-- also needs the pack to know it as one (its rank)
function lacks.sightings(entry)
	local data = category("creatures")
	local creature = data and data.creatures and data.creatures[entry.npc]
	if not creature or (entry.rank and not creature.rank) then
		return true
	end
	return not covered(entry, creature.areas, creature.points, PackCheck.YARDS.sightings)
end

-- An object opened: the same object near one of its points in the pack's
-- gathering data (any kind: what it is comes from a list by hand)
function lacks.opened(entry)
	local data = category("gathering")
	local map = data and data.maps and data.maps[entry.map]
	for _, objects in pairs(map or {}) do
		local row = type(objects) == "table" and objects[entry.object]
		if type(row) == "table" then
			for i = 1, #row - 1, 2 do
				if near(entry.map, entry.x, entry.y, entry.map, row[i], row[i + 1], PackCheck.YARDS.opened) then
					return false
				end
			end
		end
	end
	return true
end

-- A fishing pool: one of the same name near one of the pack's pool spots
function lacks.pools(entry)
	local data = category("gathering")
	local fishing = data and data.maps and data.maps[entry.map] and data.maps[entry.map].fishing
	for objectID, row in pairs(fishing or {}) do
		local names = data.names and data.names[objectID] or {}
		if names[entry.locale] == entry.name and type(row) == "table" then
			for i = 1, #row - 1, 2 do
				if near(entry.map, entry.x, entry.y, entry.map, row[i], row[i + 1], PackCheck.YARDS.pools) then
					return false
				end
			end
		end
	end
	return true
end

-- The same item from the same source: inside one of that source's areas or
-- near one of its points, as kills; a container from the bags (no place)
-- only needs the source; a drop inside an instance (#432), the source in that
-- instance (its instances). A quest item also needs the pack to know every
-- quest it was looted for.
local function lacksItem(entry, yards)
	local data = category("items")
	local item = data and data.items and data.items[entry.item]
	if not item then
		return true
	end
	local quests = {}
	for _, questID in ipairs(item.quests or {}) do
		quests[questID] = true
	end
	for _, questID in ipairs(entry.quests or {}) do
		if not quests[questID] then
			return true
		end
	end
	for _, source in ipairs(item.sources or {}) do
		if source[1] == entry.source and source[2] == entry.sourceID then
			if entry.instance then
				for _, instance in ipairs(source.instances or {}) do
					if instance == entry.instance then
						return false
					end
				end
				return true
			end
			if not entry.map then
				return false
			end
			return not covered(entry, source.areas, source.points, yards)
		end
	end
	return true
end

function lacks.questitems(entry)
	return lacksItem(entry, PackCheck.YARDS.questitems)
end

function lacks.drops(entry)
	return lacksItem(entry, PackCheck.YARDS.drops)
end

-- Kinds checked even without a place: a container opened from the bags, a
-- drop inside an instance
PackCheck.PLACELESS = { questitems = true, drops = true }

-- Kinds the pack has nothing of yet: every one is lacking
PackCheck.NOT_IN_PACK = { quests = true, stock = true, training = true, loot = true, skinning = true, questtimes = true, deaths = true, nothing = true }

-- Whether an entry has something the pack lacks (kind: "npcs", "objects",
-- "entrances", "directions", "graveyards", "quests", "questitems", "kills",
-- "sightings", "opened", "drops", "stock", "training", "loot" or "skinning")
function PackCheck.Lacks(kind, entry)
	if PackCheck.NOT_IN_PACK[kind] then
		return entry ~= nil
	end
	local check = lacks[kind]
	if not (check and entry) then
		return false
	end
	if not (entry.map and entry.x and entry.y) and not (PackCheck.PLACELESS[kind] and not entry.map) then
		return false
	end
	return check(entry)
end
