-- MapScout contribution mode: the player can help improve MapScout's data.
-- While it is on, what the recorder (Core/Recorder.lua) notices is kept on
-- this computer, to be sent by the player later.
-- Off by default. Once turned on, it starts by itself every session until it
-- is turned off; turned off, it stops listening at once (the recorder stops
-- when nobody else uses it).
--   /ms contribute          open the window to send what is new
--                           (UI/ContributeWindow.lua)
--   /ms contribute on|off   turn it on or off (account-wide)
--   /ms contribute status   whether it is on and how much is kept
--   /ms contribute clear    forget everything kept and the anonymous ID
--   /ms contribute messages on|off   whether the chat says when it saves
--   /ms contribute reminder on|off   whether the chat reminds to send
-- At login, one line says MapScout is loaded and, while contributing is on,
-- how many locations are new (not sent yet), with a chat link that opens the
-- window to send them, or thanks the player when none is; while it is off, it says how to turn it on. While it is on, the chat also says
-- each time a new location is saved (one kept already says nothing): those
-- can be silenced without turning it off (quiet = true); the login line can't.
-- Now and then, the chat also reminds the player to send what is new, with
-- the same link: after each REMIND.every of play (an hour, added up across
-- sessions; counted again from the last reminder or the last time something
-- was sent), when at least one location is not sent yet; with none, nothing
-- is said and the hour starts again. In combat it waits for the fight to end;
-- never at login (the login line has the link). It can be turned off
-- (noremind = true); the location lines' switch does not silence it.
-- What it keeps, in MapScoutDB.contribution (account SavedVariables):
--   on   true while it is on
--   id   a random anonymous ID for this installation, made the first time
--        something is kept (so the generator can count distinct contributors)
--   npcs, objects, entrances, directions, graveyards: as the harvest mode
--        keeps them, one record per place, without the time it was seen;
--        sent = true once the player has sent it (the export window)
--   quests  by quest ID, as the harvest mode keeps them (Recorder.AddQuest):
--        sent again when something new about it was added
--   questitems  where items that quests ask for drop: one record per item,
--        source and place (Recorder.AddQuestItem, within
--        PackCheck.YARDS.questitems); sent again when a quest was added to it
--   kills  where creatures are killed: one record per creature and place
--        (Recorder.AddKill, within PackCheck.YARDS.kills); sent again when a
--        quest was added to it
--   sightings  where rares and world bosses were seen, and creatures the
--        player reached as their focus: one record per creature and place
--        (Recorder.AddSeen, within PackCheck.YARDS.sightings), with a chat
--        line
--   opened  world objects opened (chests, books): one record per object and
--        place (Recorder.AddOpened, within PackCheck.YARDS.opened), with a
--        chat line
--   pools  fishing pools fished in (#462): one record per pool name and
--        place (Recorder.AddPool, within PackCheck.YARDS.pools), without a
--        chat line
--   drops  where items drop, whatever quests ask for: one record per item,
--        source and place (Recorder.AddDrop, within PackCheck.YARDS.drops)
--   stock  what vendors sell, by NPC ID: every item any look showed
--        (Recorder.AddStock); sent again when an item was added
--   training  what trainers teach, by NPC ID: every spell any look showed
--        (Recorder.AddTraining, #541); sent again when one was added or
--        changed
--   loot  what creatures' corpses gave (#624), by NPC ID: corpses looted,
--        per quest corpses looted on it, per item times and units
--        (Recorder.AddLoot). Counts are added up by whoever reads them, so
--        each text carries only what came after the last one sent: a sent
--        creature looted again starts from zero (a corpse looted between
--        copying the text and «I sent it» is lost, never counted twice)
--   skinning  what creatures' corpses gave when skinned (#719), by NPC ID,
--        counted and sent as loot: corpses skinned ("loots"), per item times
--        and units
--   questtimes  the minutes played on each quest handed in (#677): one
--        record per hand-in { quest, minutes, level }, under a random key
--   deaths  where the player was killed by a creature (#677): one record per
--        death { npc, level, quests, map, x, y }, under a random key
--   nothing  searches that found nothing (#679), only of known words: one
--        record per search { words, locale, map }, under "locale:map:words",
--        kept once (a search already kept, sent or not, is not kept again)
--   pack the data pack's version the records were last checked against
--   quiet true when the chat should not say each location saved
--   noremind  true when the chat should not remind to send
--   played    seconds played since the last reminder or sending
--   ask  the answer to the question asked the first time (Core/ContributeAsk.lua)
-- Only what the data pack lacks is kept (Core/PackCheck.lua): a service, a
-- mailbox, an entrance or a graveyard the pack has near that place is not;
-- quests, vendors' stock, trainers' spells, loot and skinning counts, quest times,
-- deaths and searches that found nothing are not in the pack, so all are kept.
-- When the pack changes version, what it has gained is dropped, sent or not.
-- Each kind holds at most MAX records (vendors apart from the other NPCs,
-- MAX.vendors); when full, a sent one makes room.
-- No player data: no player names, realm, guild nor times; from an NPC's GUID
-- only its spawn number (it tells apart NPCs that share an ID).
-- Nothing is checked or kept in combat: it waits until the fight is over.

local _, ns = ...
local L = ns.L

local Recorder = ns.Recorder
local PackCheck = ns.PackCheck

local Contribute = {}
ns.Contribute = Contribute

Contribute.KINDS = { "npcs", "objects", "entrances", "directions", "graveyards", "quests", "questitems", "kills",
	"sightings", "opened", "pools", "drops", "stock", "training", "loot", "skinning", "questtimes", "deaths", "nothing" }
Contribute.MAX = { npcs = 150, vendors = 150, objects = 100, entrances = 50, directions = 150, graveyards = 50,
	quests = 150, questitems = 150, kills = 150, sightings = 100, opened = 100, pools = 100, drops = 200, stock = 100,
	training = 100, loot = 200, skinning = 100, questtimes = 150, deaths = 100, nothing = 100 }
Contribute.PRUNE_DELAY = 15 -- seconds after logging in: the pack is checked once it changed version
Contribute.WAITING = 30 -- most moments kept while in combat
Contribute.REMIND = { every = 60 * 60, tick = 60 } -- the reminder: after this much play (seconds), counted each tick

local listeners = {} -- fn(on) when it is turned on or off
local clock -- the ticker that counts the time played while contributing

local function saved()
	local db = ns.db
	if not db then
		return nil
	end
	db.contribution = db.contribution or {}
	return db.contribution
end

-- A random ID ("3f9a0c1d7e2b4a65"), not tied to the player
function Contribute.NewID()
	local parts = {}
	for i = 1, 4 do
		parts[i] = ("%04x"):format(math.random(0, 0xffff))
	end
	return table.concat(parts)
end

local function store()
	local data = saved()
	data.id = data.id or Contribute.NewID()
	for _, kind in ipairs(Contribute.KINDS) do
		data[kind] = data[kind] or {}
	end
	return data
end

-- A copy of a record without the time it was seen
local function timeless(record)
	local copy = {}
	for field, value in pairs(record) do
		if field ~= "at" then
			copy[field] = value
		end
	end
	return copy
end

local function isVendor(entry)
	return entry.services and entry.services.vendor and true or false
end

-- Whether one more record of a kind fits (an NPC: as a vendor or not): when
-- it is full, a sent record makes room (the pack did not take it; what is not
-- sent yet stays)
local function fits(kind, vendor)
	local records, n, sent = store()[kind], 0, nil
	for key, entry in pairs(records) do
		if kind ~= "npcs" or isVendor(entry) == vendor then
			n = n + 1
			sent = sent or (entry.sent and key)
		end
	end
	if n < Contribute.MAX[vendor and "vendors" or kind] then
		return true
	end
	if sent then
		records[sent] = nil
		return true
	end
	return false
end

-- Keeps entry under key, if the pack lacks it and it fits. Returns true
-- when it was not kept yet.
local function put(kind, key, entry)
	if not PackCheck.Lacks(kind, entry) then
		return false
	end
	local records = store()[kind]
	local new = not records[key]
	if not new or fits(kind, false) then
		records[key] = entry
		return new
	end
	return false
end

-- What the chat calls each service
local SERVICE_TEXT = {
	bank = "SERVICE_bank", auction = "SERVICE_auction", vendor = "SERVICE_vendor", trainer = "SERVICE_trainer",
	stable = "SERVICE_stable", guild = "SERVICE_guild", tabard = "SERVICE_guild", battlemaster = "SERVICE_battle",
	innkeeper = "SERVICE_inn", transmog = "SERVICE_transmog", barber = "SERVICE_barber",
	guildbank = "CONTRIBUTE_GUILD_BANK", mailbox = "SERVICE_mailbox", meetingstone = "CONTRIBUTE_MEETING_STONE",
}

local function serviceText(service)
	local key = SERVICE_TEXT[service]
	return key and L[key] or nil
end

local function zoneName(mapID)
	local info = mapID and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
	return info and info.name or nil
end

-- Each keep.<kind> keeps what the recorder noticed; when it is a new
-- location, it returns how the chat names it and what it is (or nil)
local keep = {}

function keep.npc(npc)
	local services = { [npc.service] = true, repair = npc.repair }
	if not PackCheck.Lacks("npcs", { services = services, map = npc.map, x = npc.x, y = npc.y }) then
		return nil
	end
	local npcs = store().npcs
	local new = not npcs[npc.id]
	if not new or fits("npcs", npc.service == "vendor") then
		local entry = Recorder.AddNPC(npcs, timeless(npc))
		entry.at, entry.sent = nil, nil -- something new about it: not sent yet
		if new then
			return npc.name, serviceText(npc.service)
		end
	end
	return nil
end

function keep.object(object)
	if put("objects", Recorder.PlaceKey(object.service, object.map, object.x, object.y), {
		service = object.service, objectID = object.id, map = object.map, x = object.x, y = object.y,
		activities = object.activities, -- a meeting stone's group finder activities
	}) then
		return serviceText(object.service) or object.service, zoneName(object.map)
	end
	return nil
end

-- Entering a dungeon again by another spot keeps that spot too, but it is not
-- a new location
local function hasInstance(instance)
	for _, entry in pairs(store().entrances) do
		if entry.instance == instance then
			return true
		end
	end
	return false
end

function keep.entrance(record)
	if not record then
		return nil
	end
	local first = not hasInstance(record.instance)
	local key = Recorder.PlaceKey(tostring(record.instance), record.map, record.x, record.y)
	if put("entrances", key, timeless(record)) and first then
		return record.name, record.kind == "raid" and L.DUNGEONS_RAID or L.DUNGEONS_DUNGEON
	end
	return nil
end

local function graveyard(record, how)
	local entry = timeless(record)
	entry.how = how
	if put("graveyards", Recorder.PlaceKey(how, record.map, record.x, record.y), entry) then
		return L.CONTRIBUTE_GRAVEYARD, zoneName(record.map)
	end
	return nil
end

function keep.death(record)
	return record and graveyard(record, "death") or nil
end

function keep.healer(record)
	return graveyard(record, "healer")
end

function keep.direction(direction)
	local entry = timeless(direction)
	if not PackCheck.Lacks("directions", entry) then
		return nil
	end
	local directions = store().directions
	local new = not directions[Recorder.PlaceKey(nil, entry.map, entry.x, entry.y)]
	if not new or fits("directions", false) then
		Recorder.AddDirection(directions, entry)
		if new then
			return entry.name or L.CONTRIBUTE_PLACE, entry.asked ~= "" and entry.asked or zoneName(entry.map)
		end
	end
	return nil
end

-- A quest: a new giver or ender somewhere is a new location ("Harlan Bagley",
-- "quest: Harlan needs a resupply"); one of the bags has no place
-- ("Pergamino viejo", "quest: …, from your bags")
function keep.quest(record)
	local quests = store().quests
	if not quests[record.id] and not fits("quests", false) then
		return nil
	end
	local entry, new = Recorder.AddQuest(quests, record)
	if not new then
		return nil
	end
	entry.sent = nil -- something new about it: not sent yet
	local who = new.giver or new.ender
	local title = record.title or entry.title or "?"
	if who and who.name and who.kind == "item" then
		return who.name, L.CONTRIBUTE_QUEST_BAGS:format(title)
	elseif who and who.map and who.name then
		return who.name, L.CONTRIBUTE_QUEST:format(title)
	end
	return nil
end

-- An item a quest asks for, looted: a new place of that item and source is a
-- new location ("Fardo de madera", "from Merodeador")
local function fromText(record)
	if record.source == "item" then
		return L.CONTRIBUTE_FROM_CONTAINER
	elseif record.sourceName then
		return L.CONTRIBUTE_FROM:format(record.sourceName)
	end
	local zone = zoneName(record.map) or record.instanceName or "?" -- inside an instance, its name (#432)
	return (record.source == "object" and L.CONTRIBUTE_FROM_OBJECT or L.CONTRIBUTE_FROM_CREATURE):format(zone)
end
Contribute.FromText = fromText

function keep.questitem(record)
	local drops = store().questitems
	local entry = timeless(record)
	local _, found = Recorder.FindQuestItem(drops, entry, PackCheck.YARDS.questitems)
	if found then
		if Recorder.AddItemQuests(found, entry) then
			found.sent = nil -- something new about it: not sent yet
		end
		return nil
	end
	if not (PackCheck.Lacks("questitems", entry) and fits("questitems", false)) then
		return nil
	end
	Recorder.AddQuestItem(drops, entry, PackCheck.YARDS.questitems)
	return record.name or "?", fromText(record)
end

-- What a kept kill is called in the saved view ("enemy, level 8")
local function killText(record)
	return record.level and L.CONTRIBUTE_KILL:format(record.level) or L.CONTRIBUTE_KILL_PLAIN
end
Contribute.KillText = killText

function keep.kill(record)
	local kills = store().kills
	local entry = timeless(record)
	local _, found = Recorder.FindKill(kills, entry, PackCheck.YARDS.kills)
	if found then
		local _, _, _, learnt = Recorder.AddKill(kills, entry, PackCheck.YARDS.kills)
		if learnt then
			found.sent = nil -- something new about it (quests, reaction): not sent yet
		end
		return nil
	end
	if not (PackCheck.Lacks("kills", entry) and fits("kills", false)) then
		return nil
	end
	Recorder.AddKill(kills, entry, PackCheck.YARDS.kills)
	return nil -- kept without a chat line: one per kill was too much (Daniel, 30/11/2026)
end

-- A rare is worth a chat line, unlike each kill: few are ever seen; and a
-- creature reached as the focus was marked on purpose
function keep.sighting(record)
	local sightings = store().sightings
	local entry = timeless(record)
	local _, found = Recorder.FindKill(sightings, entry, PackCheck.YARDS.sightings)
	if found then
		local _, _, _, learnt = Recorder.AddSeen(sightings, entry, PackCheck.YARDS.sightings)
		if learnt then
			found.sent = nil -- something new about it: not sent yet
		end
		return nil
	end
	if not (PackCheck.Lacks("sightings", entry) and fits("sightings", false)) then
		return nil
	end
	Recorder.AddSeen(sightings, entry, PackCheck.YARDS.sightings)
	return record.name, record.rank and L["CONTRIBUTE_RANK_" .. record.rank] or L.CONTRIBUTE_FOCUSED
end

function keep.opened(record)
	local list = store().opened
	local entry = timeless(record)
	local _, found = Recorder.FindOpened(list, entry, PackCheck.YARDS.opened)
	if found then
		local _, _, _, learnt = Recorder.AddOpened(list, entry, PackCheck.YARDS.opened)
		if learnt then
			found.sent = nil -- something new about it: not sent yet
		end
		return nil
	end
	if not (PackCheck.Lacks("opened", entry) and fits("opened", false)) then
		return nil
	end
	Recorder.AddOpened(list, entry, PackCheck.YARDS.opened)
	return record.name or L.CONTRIBUTE_OPENED_PLAIN, L.CONTRIBUTE_OPENED
end

-- A fishing pool: kept without a chat line, as drops (one per cast would be too much)
function keep.pool(record)
	local list = store().pools
	local entry = timeless(record)
	if Recorder.FindPool(list, entry, PackCheck.YARDS.pools) then
		return nil
	end
	if not (PackCheck.Lacks("pools", entry) and fits("pools", false)) then
		return nil
	end
	Recorder.AddPool(list, entry, PackCheck.YARDS.pools)
	return nil
end

function keep.drop(record)
	local drops = store().drops
	local entry = timeless(record)
	if Recorder.FindDrop(drops, entry, PackCheck.YARDS.drops) then
		return nil
	end
	if not (PackCheck.Lacks("drops", entry) and fits("drops", false)) then
		return nil
	end
	Recorder.AddDrop(drops, entry, PackCheck.YARDS.drops)
	return nil -- kept without a chat line, as kills: one per loot would be too much
end

-- What a vendor sells: a new item makes it new again (not sent yet). Kept
-- without a chat line: the vendor's own line ("saved: … (Vendor)") says it.
function keep.stock(record)
	local stock = store().stock
	if not stock[record.npc] and not fits("stock", false) then
		return nil
	end
	local entry, changed = Recorder.AddStock(stock, timeless(record))
	if changed > 0 then
		entry.sent = nil
	end
	return nil
end

-- What a trainer teaches: a new or changed spell makes it new again (not
-- sent yet). Kept without a chat line, like a vendor's stock.
function keep.training(record)
	local training = store().training
	if not training[record.npc] and not fits("training", false) then
		return nil
	end
	local entry, changed = Recorder.AddTraining(training, timeless(record))
	if changed > 0 then
		entry.sent = nil
	end
	return nil
end

-- What a creature's corpse gave, added to its counts. Once sent, it starts
-- again from zero: what is sent is added up by whoever reads it. Kept
-- without a chat line (one per corpse would be too much).
local function addCount(kind, record)
	local counts = store()[kind]
	local entry = counts[record.npc]
	if entry and entry.sent then
		counts[record.npc] = nil
	elseif not entry and not fits(kind, false) then
		return nil
	end
	Recorder.AddLoot(counts, record)
	return nil
end

function keep.loot(record)
	return addCount("loot", record)
end

-- What a corpse gave when skinned (#719): counted as loot, apart
function keep.skin(record)
	return addCount("skinning", { npc = record.npc, quests = {}, items = record.items })
end

-- How long a quest took and where the player died (#677): every one, under
-- a random key (each is one more sample), without a chat line
function keep.questtime(record)
	put("questtimes", Contribute.NewID(), timeless(record))
	return nil
end

function keep.slain(record)
	put("deaths", Contribute.NewID(), timeless(record))
	return nil
end

-- A search that found nothing (#679): once, under its words, language and map
function keep.nothing(record)
	local key = ("%s:%s:%s"):format(record.locale or "", tostring(record.map or ""), record.words or "")
	if not store().nothing[key] then
		put("nothing", key, timeless(record))
	end
	return nil
end

-- In combat nothing is checked nor kept: the moments wait for the fight to end
local waiting = {}

local function afterCombat(fn)
	if not InCombatLockdown() then
		fn()
		return
	end
	if #waiting < Contribute.WAITING then
		waiting[#waiting + 1] = fn
	end
	ns.RegisterEvent("PLAYER_REGEN_ENABLED", "Contribute", function()
		ns.UnregisterEvent("PLAYER_REGEN_ENABLED", "Contribute")
		local list = waiting
		waiting = {}
		for _, wait in ipairs(list) do
			xpcall(wait, geterrorhandler())
		end
	end)
end

function Contribute.Keep(kind, record, why)
	if not keep[kind] then
		return
	end
	afterCombat(function()
		local name, what = keep[kind](record, why)
		PackCheck.Done()
		Contribute.Changed()
		if name and Contribute.IsOn() and Contribute.Tells() then
			ns.Print(what and L.CONTRIBUTE_SAVED:format(name, what) or L.CONTRIBUTE_SAVED_PLAIN:format(name))
		end
	end)
end

-- Drops what the pack has now (sent or not) and notes the pack's version.
-- Returns how many records were dropped, or nil when the pack can't be read.
function Contribute.Prune()
	local data = saved()
	if not data then
		return nil
	end
	if Contribute.Count() == 0 then -- nothing to check: the pack is not loaded for nothing
		data.pack = ns.Packs.Version()
		return 0
	end
	if not PackCheck.HasPack() then
		return nil
	end
	local dropped = 0
	for _, kind in ipairs(Contribute.KINDS) do
		for key, entry in pairs(data[kind] or {}) do
			if not PackCheck.Lacks(kind, entry) then
				data[kind][key] = nil
				dropped = dropped + 1
			end
		end
	end
	PackCheck.Done()
	data.pack = ns.Packs.Version()
	if dropped > 0 then
		Contribute.Changed()
	end
	return dropped
end

-- Once per pack version, a while after logging in and never in combat
local function pruneIfNewPack()
	local data = saved()
	local version = ns.Packs.Version()
	if not (data and version and data.pack ~= version) then
		return
	end
	C_Timer.After(Contribute.PRUNE_DELAY, function()
		afterCombat(Contribute.Prune)
	end)
end

function Contribute.IsOn()
	local data = saved()
	return data and data.on == true or false
end

function Contribute.SetOn(on)
	local data = saved()
	if not data then
		return
	end
	on = on and true or false
	data.on = on or nil
	if on then
		Recorder.Start("Contribute", Contribute.Keep)
		Contribute.StartClock()
	else
		Recorder.Stop("Contribute")
		Contribute.StopClock()
	end
	for _, fn in ipairs(listeners) do
		xpcall(fn, geterrorhandler(), on)
	end
end

-- The player's own choice (the command, the options, the question): it is
-- also their answer to the question (Core/ContributeAsk.lua), so turned on
-- or off by hand they are not asked
function Contribute.Choose(on)
	Contribute.SetOn(on)
	if Contribute.Ask then
		Contribute.Ask.Note(on and "yes" or "no")
	end
end

-- Whether the chat says each new location saved
function Contribute.Tells()
	local data = saved()
	return not (data and data.quiet)
end

function Contribute.SetTells(on)
	local data = saved()
	if not data then
		return
	end
	data.quiet = not on or nil
	for _, fn in ipairs(listeners) do
		xpcall(fn, geterrorhandler(), Contribute.IsOn())
	end
end

-- Whether the chat reminds now and then to send what is new
function Contribute.Reminds()
	local data = saved()
	return not (data and data.noremind)
end

function Contribute.SetReminds(on)
	local data = saved()
	if not data then
		return
	end
	data.noremind = not on or nil
	for _, fn in ipairs(listeners) do
		xpcall(fn, geterrorhandler(), Contribute.IsOn())
	end
end

-- Notes that something was sent: the hour starts again
function Contribute.NoteSent()
	local data = saved()
	if data then
		data.played = nil
	end
	Contribute.Changed() -- what is sent says so in the search's tooltips (#412)
end

-- Reminds to send what is new, with the link to the window, and starts the
-- hour again; with nothing new, it only starts the hour again. Returns true
-- when it said something.
function Contribute.Remind()
	local data = saved()
	if not data then
		return false
	end
	data.played = nil
	local n = Contribute.CountNew()
	if n == 0 or not (Contribute.Reminds() and Contribute.ShareLink) then
		return false
	end
	local text = n == 1 and L.CONTRIBUTE_REMIND_ONE or L.CONTRIBUTE_REMIND:format(n)
	ns.Print(text .. " " .. Contribute.ShareLink(n))
	return true
end

-- Each tick adds to the time played; once it is an hour, the reminder (after
-- the fight, in combat)
local due = false -- waiting for a fight to end

local function tick()
	local data = saved()
	if not data or due then
		return
	end
	data.played = (data.played or 0) + Contribute.REMIND.tick
	if data.played >= Contribute.REMIND.every then
		due = true
		afterCombat(function()
			due = false
			Contribute.Remind()
		end)
	end
end
Contribute.Tick = tick

function Contribute.StartClock()
	if not clock then
		clock = C_Timer.NewTicker(Contribute.REMIND.tick, tick)
	end
end

function Contribute.StopClock()
	if clock then
		clock:Cancel()
		clock = nil
	end
end

-- fn(on) when contributing is turned on or off, or its messages (the options)
function Contribute.Listen(fn)
	listeners[#listeners + 1] = fn
end

-- fn() when the records kept may have changed: one kept, the pack's dropped,
-- everything forgotten (Adapters/Learned.lua shows them in the search, #212)
local changeListeners = {}
function Contribute.OnChange(fn)
	changeListeners[#changeListeners + 1] = fn
end

function Contribute.Changed()
	for _, fn in ipairs(changeListeners) do
		xpcall(fn, geterrorhandler())
	end
end

-- Forgets everything kept and the anonymous ID; on or off, whether the chat
-- tells and reminds, and the answer to the question stay as they were
function Contribute.Clear()
	local data = saved()
	if data then
		ns.db.contribution = { on = data.on, quiet = data.quiet, noremind = data.noremind, ask = data.ask }
	end
	Contribute.Changed()
end

-- How many records are kept, in all
function Contribute.Count()
	local data, n = saved(), 0
	for _, kind in ipairs(Contribute.KINDS) do
		for _ in pairs(data and data[kind] or {}) do
			n = n + 1
		end
	end
	return n
end

-- How many records are new: not sent yet
function Contribute.CountNew()
	local data, n = saved(), 0
	for _, kind in ipairs(Contribute.KINDS) do
		for _, entry in pairs(data and data[kind] or {}) do
			if not entry.sent then
				n = n + 1
			end
		end
	end
	return n
end

-- "one location is saved", "3 locations are saved"...
function Contribute.PlacesText(n)
	if n == 0 then
		return L.CONTRIBUTE_PLACES_NONE
	elseif n == 1 then
		return L.CONTRIBUTE_PLACES_ONE
	end
	return L.CONTRIBUTE_PLACES:format(n)
end

-- "You have 2 new locations."; thanks when none is new
function Contribute.NewText(n)
	if n == 0 then
		return L.CONTRIBUTE_NEW_NONE
	elseif n == 1 then
		return L.CONTRIBUTE_NEW_ONE
	end
	return L.CONTRIBUTE_NEW:format(n)
end

-- Whether it is on and how much is kept; with something kept, a link to see it
-- (UI/ContributeView.lua), the link to share when something is not sent yet,
-- and how many of each group, sent or not
-- The player's anonymous ID, to look up on the website's impact page (#681)
local function idLine()
	local data = saved()
	if data and data.id then
		DEFAULT_CHAT_FRAME:AddMessage("  " .. L.CONTRIBUTE_YOUR_ID:format(data.id))
	end
end

local function status()
	local text = Contribute.IsOn() and L.CONTRIBUTE_STATUS_ON or L.CONTRIBUTE_STATUS_OFF
	local n = Contribute.Count()
	text = text:format(Contribute.PlacesText(n))
	if n == 0 or not Contribute.View then
		ns.Print(text)
		idLine()
		return
	end
	text = text .. " " .. Contribute.SavedLink()
	local new = Contribute.CountNew()
	if new > 0 and Contribute.ShareLink then
		text = text .. " · " .. Contribute.ShareLink(new)
	end
	ns.Print(text)
	for _, line in ipairs(Contribute.View.CountLines()) do
		DEFAULT_CHAT_FRAME:AddMessage("  " .. line)
	end
	idLine()
end

ns.RegisterCommand("contribute", function(args)
	args = strtrim(args or ""):lower()
	if args == "on" or args == "off" then
		Contribute.Choose(args == "on")
		ns.Print(args == "on" and L.CONTRIBUTE_TURNED_ON or L.CONTRIBUTE_TURNED_OFF)
	elseif args == "clear" then
		Contribute.Clear()
		ns.Print(Contribute.IsOn() and L.CONTRIBUTE_CLEARED_ON or L.CONTRIBUTE_CLEARED_OFF)
	elseif args == "messages on" or args == "messages off" then
		Contribute.SetTells(args == "messages on")
		ns.Print(args == "messages on" and L.CONTRIBUTE_MESSAGES_ON or L.CONTRIBUTE_MESSAGES_OFF)
	elseif args == "reminder on" or args == "reminder off" then
		Contribute.SetReminds(args == "reminder on")
		ns.Print(args == "reminder on" and L.CONTRIBUTE_REMINDER_ON or L.CONTRIBUTE_REMINDER_OFF)
	elseif args == "" then
		Contribute.Share()
	elseif args == "status" then
		status()
	else
		ns.Print(L.CONTRIBUTE_USAGE)
	end
end, L.HELP_CONTRIBUTE)

ns.RegisterEvent("PLAYER_LOGIN", "Contribute", function()
	ns.UnregisterEvent("PLAYER_LOGIN", "Contribute")
	if Contribute.IsOn() then
		Contribute.SetOn(true)
		local n = Contribute.CountNew()
		local text = Contribute.NewText(n)
		if n > 0 and Contribute.ShareLink then
			text = text .. " " .. Contribute.ShareLink(n)
		end
		ns.Print(L.CONTRIBUTE_LOGIN_ON:format(ns.VERSION, text))
		pruneIfNewPack()
	else
		ns.Print(L.CONTRIBUTE_LOGIN_OFF:format(ns.VERSION))
	end
end)
