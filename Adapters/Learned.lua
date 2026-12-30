-- MapScout adapter: what the contribution mode saves, in the player's own
-- searches (#212). The records it keeps on the player's computer
-- (MapScoutDB.contribution, Core/Contribute.lua) are what our data pack
-- lacks; until a pack has them they show as results too, sent or not, through
-- each provider's SetExtra, as QuestieDB's do. No store and no option of its
-- own: what a player saves helps them at once.
-- Done for: city services (from NPCs and mailboxes), meeting stones and
-- spirit healers (graveyards); since #401, trainers (named after the NPC, as
-- services), chests and books opened (a new place of an object the pack
-- knows joins that object's result: Gathering.SetOpened) and dungeon
-- entrances (where the pack has no checked point: Dungeons.SetExtra);
-- since #519, quests seen (KnownQuests.SetOwn: found by their title).
-- Later: creatures and items.
-- It listens to nothing of its own: the contribution mode tells when it is
-- turned on or off and when its records change. Off, it shows nothing.

local _, ns = ...

local Contribute = ns.Contribute
if not Contribute then
	return
end

local Learned = {}
ns.Learned = Learned

Learned.SOURCE = "learned"
Learned.DELAY = 1 -- seconds: many records change in a row (a loot window, a pack update)

-- A service NPC's service as recorded -> the Services kind (as the generator's
-- services.py NPC_SERVICES); the others (vendor, flight, tabard, gossip,
-- trainer) are not city services
Learned.NPC_SERVICES = { bank = "bank", auction = "auction", innkeeper = "inn", stable = "stable", repair = "repair",
	guild = "guild", battlemaster = "battle", transmog = "transmog", barber = "barber" }
local FACTIONS = { Alliance = true, Horde = true }

local function rowOf(...)
	return { ... }
end

-- The Services pack's shape ({ maps = { [mapID] = { { kind, x, y, side, "", 0 } } } },
-- x and y 0-10000) of the kept NPCs and mailboxes
function Learned.ServicesData(data)
	local maps = {}
	local function add(mapID, kind, x, y, side)
		if mapID and x and y then
			maps[mapID] = maps[mapID] or {}
			table.insert(maps[mapID], rowOf(kind, math.floor(x * 10000 + 0.5), math.floor(y * 10000 + 0.5), side, "", 0))
		end
	end
	for _, npc in pairs(data.npcs or {}) do
		local side = FACTIONS[npc.faction] and npc.faction or ""
		for service in pairs(npc.services or {}) do
			local kind = Learned.NPC_SERVICES[service]
			if kind then
				add(npc.map, kind, npc.x, npc.y, side)
			end
		end
	end
	for _, object in pairs(data.objects or {}) do
		if object.service == "mailbox" then
			add(object.map, "mailbox", object.x, object.y, "")
		end
	end
	return { maps = maps }
end

-- Who gives each service, from the kept NPCs: { { category, mapID, x, y,
-- name }, ... } (Services.SetNames)
function Learned.ServiceNames(data)
	local list = {}
	for _, npc in pairs(data.npcs or {}) do
		for service in pairs(npc.services or {}) do
			local kind = Learned.NPC_SERVICES[service]
			if kind and npc.name and npc.map and npc.x and npc.y then
				list[#list + 1] = { category = kind, mapID = npc.map, x = npc.x, y = npc.y, name = npc.name }
			end
		end
	end
	table.sort(list, function(a, b) return a.name < b.name end)
	return list
end

-- The trainers' pack shape ({ maps = { [mapID] = { { kind, what, x, y, side,
-- "", 0 } } } }, x and y 0-10000) of the kept NPCs who train, by their title
-- (Trainers.WhatOf: one whose title doesn't say what it teaches is left out)
function Learned.TrainersData(data)
	local maps = {}
	for _, npc in pairs(data.npcs or {}) do
		local kind, what = nil, nil
		if npc.services and npc.services.trainer and npc.map and npc.x and npc.y and ns.Trainers then
			kind, what = ns.Trainers.WhatOf(npc.title)
		end
		if kind then
			maps[npc.map] = maps[npc.map] or {}
			table.insert(maps[npc.map], rowOf(kind, what, math.floor(npc.x * 10000 + 0.5), math.floor(npc.y * 10000 + 0.5),
				FACTIONS[npc.faction] and npc.faction or "", "", 0))
		end
	end
	return { maps = maps }
end

-- Who trains what where, from the kept NPCs: { { kind, what, mapID, x, y,
-- name }, ... } (Trainers.SetNames)
function Learned.TrainerNames(data)
	local list = {}
	for _, npc in pairs(data.npcs or {}) do
		if npc.services and npc.services.trainer and npc.name and npc.map and npc.x and npc.y and ns.Trainers then
			local kind, what = ns.Trainers.WhatOf(npc.title)
			if kind then
				list[#list + 1] = { kind = kind, what = what, mapID = npc.map, x = npc.x, y = npc.y, name = npc.name }
			end
		end
	end
	table.sort(list, function(a, b) return a.name < b.name end)
	return list
end

-- Where a record stands (#412): "learned" once the player has sent it (it
-- waits for a pack), "pending" until then
function Learned.OriginOf(record)
	return record.sent and "learned" or "pending"
end

-- The records split by where they stand (Learned.OriginOf): { pending =
-- data, learned = data }, each with only its records of every kind
Learned.KINDS = { "npcs", "objects", "graveyards", "opened", "entrances", "quests" }
function Learned.Split(data)
	local parts = { pending = {}, learned = {} }
	for _, kind in ipairs(Learned.KINDS) do
		parts.pending[kind], parts.learned[kind] = {}, {}
		for key, record in pairs(data[kind] or {}) do
			parts[Learned.OriginOf(record)][kind][key] = record
		end
	end
	return parts
end

-- The objects opened (chests, books): { { object, map, x, y, origin }, ... }
-- The quests the player saw (their records: offered, accepted, handed in,
-- read from the log), for any other known quest found by its title (#519):
-- { { questID, title, locale, level, mapID, x, y, origin }, ... }, placed
-- where their giver was talked to, when it was
-- The one faction that had a quest, or nil (both, or not known)
function Learned.FactionOf(factions)
	local alliance, horde = factions and factions.Alliance, factions and factions.Horde
	if alliance and not horde then
		return "Alliance"
	elseif horde and not alliance then
		return "Horde"
	end
	return nil
end

function Learned.Quests(data)
	local list = {}
	for questID, record in pairs(data.quests or {}) do
		if record.title and record.title ~= "" then
			local quest = { questID = tonumber(record.id) or questID, title = record.title, locale = record.locale,
				level = record.level, origin = Learned.OriginOf(record),
				header = record.header, faction = Learned.FactionOf(record.factions), -- (#744)
				hint = record.objective, repeatable = record.repeatable } -- what tells it apart (#750)
			for _, who in pairs(record.givers or {}) do
				local spot = who.seen and who.seen[1]
				if spot and spot[1] and spot[2] and spot[3] then
					quest.mapID, quest.x, quest.y = spot[1], spot[2], spot[3]
					break
				end
			end
			list[#list + 1] = quest
		end
	end
	table.sort(list, function(a, b) return a.questID < b.questID end)
	return list
end

function Learned.Opened(data)
	local list = {}
	for _, record in pairs(data.opened or {}) do
		if record.object and record.map and record.x and record.y then
			list[#list + 1] = { object = record.object, map = record.map, x = record.x, y = record.y,
				origin = Learned.OriginOf(record) }
		end
	end
	table.sort(list, function(a, b)
		return a.object < b.object or (a.object == b.object and (a.map < b.map or (a.map == b.map and a.x < b.x)))
	end)
	return list
end

-- The dungeon entrances walked through: { [instance] = { map, x, y, origin } }
-- (the first kept of each instance, in a fixed order)
function Learned.Entrances(data)
	local keys = {}
	for key in pairs(data.entrances or {}) do
		keys[#keys + 1] = key
	end
	table.sort(keys)
	local list = {}
	for _, key in ipairs(keys) do
		local record = data.entrances[key]
		if record.instance and record.map and record.x and record.y and not list[record.instance] then
			list[record.instance] = { map = record.map, x = record.x, y = record.y, origin = Learned.OriginOf(record) }
		end
	end
	return list
end

-- The meeting stones' pack shape of the kept stones; activities: the pack's
-- activity names, when loaded
function Learned.MeetingStonesData(data, activities)
	local maps = {}
	for _, object in pairs(data.objects or {}) do
		if object.service == "meetingstone" and object.map and object.x and object.y then
			maps[object.map] = maps[object.map] or {}
			table.insert(maps[object.map], rowOf("meetingstone", math.floor(object.x * 10000 + 0.5),
				math.floor(object.y * 10000 + 0.5), object.activities or {}))
		end
	end
	return { maps = maps, activities = activities or {} }
end

-- The spirit healers' pack shape of the kept graveyards
function Learned.GraveyardsData(data)
	local maps = {}
	for _, graveyard in pairs(data.graveyards or {}) do
		if graveyard.map and graveyard.x and graveyard.y then
			maps[graveyard.map] = maps[graveyard.map] or {}
			table.insert(maps[graveyard.map], rowOf(math.floor(graveyard.x * 10000 + 0.5),
				math.floor(graveyard.y * 10000 + 0.5)))
		end
	end
	return { maps = maps }
end

-- Entries of another provider's builder (build(data) -> entries), once for
-- the records not sent and once for those sent, each marked with where it
-- stands (#412) and with ids of their own: a learned "bank:1453:1" is not the
-- pack's "bank:1453:1" (favorites, history), nor a sent one
local function own(parts, build)
	local list = {}
	for _, origin in ipairs({ "pending", "learned" }) do
		local prefix = Learned.SOURCE .. ":" .. (origin == "learned" and "sent:" or "")
		for _, entry in ipairs(build(parts[origin])) do
			entry.id = prefix .. tostring(entry.id)
			entry.origin = origin
			list[#list + 1] = entry
		end
	end
	return list
end

local function enabled(id)
	local record = ns.Registry.Get(id)
	return record ~= nil and record.enabled == true
end

-- Hands every provider what the records give, or nothing (off: nil)
function Learned.Push(data)
	local on = data ~= nil
	local parts = on and Learned.Split(data)
	if ns.Services then
		ns.Services.SetExtra(Learned.SOURCE, on and own(parts, function(part)
			return ns.Services.Entries(Learned.ServicesData(part))
		end) or nil)
		if ns.Services.SetNames then -- who gives each service: our places are named after them (#392)
			ns.Services.SetNames(Learned.SOURCE, on and Learned.ServiceNames(data) or nil)
		end
	end
	if ns.MeetingStones then
		local stones = on and enabled("meetingstones") and ns.Packs.Get("meetingstones")
		ns.MeetingStones.SetExtra(Learned.SOURCE, on and own(parts, function(part)
			return ns.MeetingStones.Entries(Learned.MeetingStonesData(part, stones and stones.activities))
		end) or nil)
	end
	if ns.SpiritHealers then
		ns.SpiritHealers.SetExtra(Learned.SOURCE, on and own(parts, function(part)
			return ns.SpiritHealers.Entries(Learned.GraveyardsData(part))
		end) or nil)
	end
	if ns.Trainers then -- as services: our places named after them, and theirs where we have none
		ns.Trainers.SetExtra(Learned.SOURCE, on and own(parts, function(part)
			return ns.Trainers.Entries(Learned.TrainersData(part))
		end) or nil)
		ns.Trainers.SetNames(Learned.SOURCE, on and Learned.TrainerNames(data) or nil)
	end
	if ns.Gathering and ns.Gathering.SetOpened then -- chests, and books through it
		ns.Gathering.SetOpened(Learned.SOURCE, on and Learned.Opened(data) or nil)
	end
	if ns.Dungeons and ns.Dungeons.SetExtra then
		ns.Dungeons.SetExtra(Learned.SOURCE, on and Learned.Entrances(data) or nil)
	end
	if ns.KnownQuests and ns.KnownQuests.SetOwn then -- a quest just seen is found by its title at once (#519)
		ns.KnownQuests.SetOwn(Learned.SOURCE, on and Learned.Quests(data) or nil)
	end
end

-- How many records the results come from, and how many of them are sent (a
-- record sent changes its tooltip, #412): a kill or a loot changes nothing here
local function signature(data)
	local n, sent = 0, 0
	for _, kind in ipairs(Learned.KINDS) do
		for _, record in pairs(data[kind] or {}) do
			n = n + 1
			sent = sent + (record.sent and 1 or 0)
		end
	end
	return n .. ":" .. sent
end

local last, waiting
local function rebuild(force)
	local data = Contribute.IsOn() and ns.db and ns.db.contribution or nil
	local sign = data and signature(data) or -1
	if force or sign ~= last then
		last = sign
		Learned.Push(data)
	end
end

local function soon()
	if not waiting then
		waiting = true
		C_Timer.After(Learned.DELAY, function()
			waiting = false
			rebuild()
		end)
	end
end

Contribute.Listen(function()
	rebuild(true)
end)
Contribute.OnChange(soon)
-- A provider turned on: it asks again (its pack may be loaded now)
ns.Registry.Listen(function(what)
	if what == "toggled" and Contribute.IsOn() then
		last = nil
		soon()
	end
end)
