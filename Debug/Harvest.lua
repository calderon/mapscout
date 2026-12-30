-- MapScout harvest mode, for development only: records in the game what the
-- client data does not have, for the data generator (dev/tools/datagen).
-- Not in the released zip (its .toc line is inside #@do-not-package@) and not
-- documented for players. The moments come from the recorder
-- (Core/Recorder.lua, see there what each one gives); this file keeps them
-- and says so in the chat.
--   /ms harvest          what has been recorded
--   /ms harvest on|off   start or stop recording (it remembers it)
--   /ms harvest clear    forget everything recorded
--   /ms harvest here anvil|forge   note one where the player stands
--                        (anvils and forges have no window to notice them by)
-- What it keeps, in MapScoutDB.harvest (account SavedVariables):
--   * entrances: every entry is kept ("instance:time"): the point depends on
--     where the player walked in, so the generator averages them, and an
--     instance with several doors (Dire Maul's wings) has several
--   * npcs: service NPCs by ID, their services added up, every place they
--     were talked to (seen)
--   * objects: mailboxes and guild banks opened, and what "here" notes
--   * directions: the places city guards mark, one record per place
--   * graveyards: on dying ("death:time") and spirit healers talked to as a
--     ghost ("healer:time"); the generator joins those of one graveyard
--   * quests: by quest ID, what is known of each (Recorder.AddQuest): texts,
--     rewards, who gives and takes it and where
--   * questitems: where items that quests ask for drop, one record per item,
--     source and place (Recorder.AddQuestItem)
--   * kills: where creatures are killed, one record per creature and place
--   * sightings: where rares and world bosses were seen, one per creature and
--     place
--   * opened: world objects opened (chests, books), one per object and place
--     (Recorder.AddKill)
--   * pools: fishing pools fished in (#462), one per pool name and place
--     (Recorder.AddPool)
--   * drops: where items drop, one record per item, source and place
--     (Recorder.AddDrop)
--   * stock: what vendors sell, by NPC ID, every item any look showed
--     (Recorder.AddStock)
--   * training: what trainers teach, by NPC ID, every spell any look showed
--     (Recorder.AddTraining, #541)
--   * loot: what creatures' corpses gave, added-up counts by NPC ID: corpses
--     looted, per quest corpses looted on it, per item times and units
--     (Recorder.AddLoot, #624); lootBatch, a random ID made with them, tells
--     the generator a later import of the same counts replaces the earlier
--     one (they are added up only across batches: /ms harvest clear starts one)
--   * skinning: what creatures' corpses gave when skinned (#719), counted as
--     loot (corpses skinned as "loots", per item times and units); its
--     batch, skinBatch, as lootBatch
--   * questtimes: the minutes played on each quest handed in (#677), one
--     record per hand-in under a random key
--   * deaths: where the player was killed by a creature (#677), one record
--     per death under a random key
--   * nothing: searches that found nothing, only of known words (#679), one
--     record per search under "nothing:locale:map:words"

local _, ns = ...

local Recorder = ns.Recorder
local round = Recorder.Round

local Harvest = {}
ns.Harvest = Harvest

-- What "/ms harvest here" can note
Harvest.HERE = { anvil = true, forge = true }

local function store()
	local db = ns.db
	db.harvest = db.harvest or {}
	local data = db.harvest
	data.entrances = data.entrances or {}
	data.npcs = data.npcs or {}
	data.objects = data.objects or {}
	data.graveyards = data.graveyards or {}
	return data
end

local function point(map, x, y)
	return ("%d, %.1f, %.1f"):format(map, x * 100, y * 100)
end

local keep = {}

function keep.npc(npc)
	Recorder.AddNPC(store().npcs, npc)
end

function keep.object(object)
	store().objects[Recorder.PlaceKey(object.service, object.map, object.x, object.y)] = {
		service = object.service, objectID = object.id, map = object.map, x = object.x, y = object.y, at = object.at,
		activities = object.activities, -- a meeting stone's group finder activities
	}
end

function keep.entrance(record, why)
	if not record then
		local from = why.place and "sí" or (why.age and ("de hace %.0f s"):format(why.age))
			or (why.noPosition and "el juego no da posición") or "ninguna"
		ns.Print(("harvest: entrada NO guardada (%s, tipo %s, id %s, posición de fuera: %s)"):format(
			tostring(why.name), tostring(why.kind), tostring(why.instance), from))
		return
	end
	store().entrances[("%d:%d"):format(record.instance, record.at)] = record
	ns.Print(("harvest: entrada de %s guardada (%s)"):format(tostring(record.name), point(record.map, record.x, record.y)))
end

function keep.death(record, why)
	if not record then
		ns.Print(("harvest: cementerio NO guardado (mapa %s, continente %s, el juego no da el punto)"):format(
			tostring(why.map), tostring(why.continent)))
		return
	end
	store().graveyards["death:" .. record.at] = {
		how = "death", map = record.map, x = record.x, y = record.y, continent = record.continent,
		cx = record.cx, cy = record.cy, died = record.died, at = record.at,
	}
	ns.Print(("harvest: cementerio guardado (%s)"):format(point(record.map, record.x, record.y)))
end

function keep.healer(record)
	store().graveyards["healer:" .. record.at] = {
		how = "healer", npc = record.npc, map = record.map, x = record.x, y = record.y, at = record.at,
	}
	ns.Print(("harvest: ángel guardado (%s)"):format(point(record.map, record.x, record.y)))
end

function keep.direction(direction)
	local data = store()
	data.directions = data.directions or {}
	if Recorder.AddDirection(data.directions, direction) then
		ns.Print(("harvest: dirección «%s» guardada (%s, %s)"):format(direction.asked, tostring(direction.name),
			point(direction.map, direction.x, direction.y)))
	end
end

local STEP_TEXT = { offer = "ofrecida", accept = "aceptada", progress = "progreso", complete = "entregada",
	provided = "da objetos al aceptarla" }

function keep.quest(record)
	local data = store()
	data.quests = data.quests or {}
	local _, new = Recorder.AddQuest(data.quests, record)
	if not new or record.scan then -- the quests of the log: kept without a line each
		return
	end
	local who = new.giver or new.ender
	local parts = { STEP_TEXT[record.step] or record.step }
	if new.quest then
		parts[#parts + 1] = "nueva"
	end
	if who then
		parts[#parts + 1] = ("%s %s"):format(new.giver and "da" or "recoge", tostring(who.name or (who.kind .. " " .. who.id)))
	elseif new.place then
		parts[#parts + 1] = "otro sitio"
	end
	ns.Print(("harvest: misión «%s» guardada (%s)"):format(tostring(record.title), table.concat(parts, ", ")))
end

function keep.questitem(record)
	local data = store()
	data.questitems = data.questitems or {}
	local _, _, new = Recorder.AddQuestItem(data.questitems, record, ns.PackCheck.YARDS.questitems)
	if new then
		ns.Print(("harvest: objeto de misión «%s» guardado (%s %s%s)"):format(tostring(record.name), record.source,
			tostring(record.sourceID), record.map and (", " .. point(record.map, record.x, record.y)) or ""))
	end
end

function keep.kill(record)
	local data = store()
	data.kills = data.kills or {}
	local _, _, new = Recorder.AddKill(data.kills, record, ns.PackCheck.YARDS.kills)
	if new then
		ns.Print(("harvest: enemigo «%s» guardado (npc %d, nivel %s, %s%s)"):format(tostring(record.name), record.npc,
			tostring(record.level or "?"), point(record.map, record.x, record.y),
			record.quests and (", misiones " .. table.concat(record.quests, " ")) or ""))
	end
end

function keep.sighting(record)
	local data = store()
	data.sightings = data.sightings or {}
	local _, _, new = Recorder.AddSeen(data.sightings, record, ns.PackCheck.YARDS.sightings)
	if new then
		ns.Print(("harvest: %s «%s» visto (npc %d, nivel %s, %s%s)"):format(record.rank or "foco", tostring(record.name),
			record.npc, tostring(record.level or "?"), point(record.map, record.x, record.y),
			record.radius and (", radio " .. record.radius) or ""))
	end
end

function keep.opened(record)
	local data = store()
	data.opened = data.opened or {}
	local _, _, new = Recorder.AddOpened(data.opened, record, ns.PackCheck.YARDS.opened)
	if new then
		ns.Print(("harvest: objeto «%s» abierto (objeto %d, %s)"):format(tostring(record.name or "?"), record.object,
			point(record.map, record.x, record.y)))
	end
end

function keep.pool(record)
	local data = store()
	data.pools = data.pools or {}
	local _, _, new = Recorder.AddPool(data.pools, record, ns.PackCheck.YARDS.pools)
	if new then
		ns.Print(("harvest: banco «%s» (%s)"):format(tostring(record.name), point(record.map, record.x, record.y)))
	end
end

function keep.drop(record)
	local data = store()
	data.drops = data.drops or {}
	local _, _, new = Recorder.AddDrop(data.drops, record, ns.PackCheck.YARDS.drops)
	if new then
		ns.Print(("harvest: botín «%s» guardado (%s %d, %s)"):format(tostring(record.name), record.source,
			record.sourceID, record.map and point(record.map, record.x, record.y) or "sin sitio"))
	end
end

function keep.training(record)
	local data = store()
	data.training = data.training or {}
	local entry, changed, new = Recorder.AddTraining(data.training, record)
	if changed > 0 then
		local n = 0
		for _ in pairs(entry.services) do
			n = n + 1
		end
		ns.Print(("harvest: instructor «%s» %s (npc %d, %d hechizos, %d nuevos o cambiados)"):format(
			tostring(record.name), new and "guardado" or "actualizado", record.npc, n, changed))
	end
end

function keep.stock(record)
	local data = store()
	data.stock = data.stock or {}
	local entry, changed, new = Recorder.AddStock(data.stock, record, true) -- with seasons (#595)
	if changed > 0 then
		local n = 0
		for _ in pairs(entry.items) do
			n = n + 1
		end
		ns.Print(("harvest: vendedor «%s» %s (npc %d, %d objetos, %d nuevos o con otro precio)"):format(
			tostring(record.name), new and "guardado" or "actualizado", record.npc, n, changed))
	end
end

-- Counts: no chat line (one per corpse would be too much)
function keep.loot(record)
	local data = store()
	data.loot = data.loot or {}
	data.lootBatch = data.lootBatch or ("%04x%04x%04x%04x"):format(math.random(0, 0xffff), math.random(0, 0xffff),
		math.random(0, 0xffff), math.random(0, 0xffff))
	Recorder.AddLoot(data.loot, record)
end

-- What a skinned corpse gave (#719): counted as loot, in its own batch
function keep.skin(record)
	local data = store()
	data.skinning = data.skinning or {}
	data.skinBatch = data.skinBatch or ("%04x%04x%04x%04x"):format(math.random(0, 0xffff), math.random(0, 0xffff),
		math.random(0, 0xffff), math.random(0, 0xffff))
	Recorder.AddLoot(data.skinning, { npc = record.npc, quests = {}, items = record.items })
end

-- Quest times and deaths (#677): one record each, under a random key
local function randomKey(prefix)
	return ("%s:%04x%04x%04x%04x"):format(prefix, math.random(0, 0xffff), math.random(0, 0xffff),
		math.random(0, 0xffff), math.random(0, 0xffff))
end

function keep.questtime(record)
	local data = store()
	data.questtimes = data.questtimes or {}
	data.questtimes[randomKey("questtime")] = record
	ns.Print(("harvest: misión %d entregada en %d min"):format(record.quest, record.minutes))
end

function keep.slain(record)
	local data = store()
	data.deaths = data.deaths or {}
	data.deaths[randomKey("slain")] = record
	ns.Print(("harvest: muerte por npc %d (%s)"):format(record.npc, point(record.map, record.x, record.y)))
end

-- A search that found nothing (#679): once, under its words, language and map
function keep.nothing(record)
	local data = store()
	data.nothing = data.nothing or {}
	local key = ("nothing:%s:%s:%s"):format(record.locale or "", tostring(record.map or ""), record.words or "")
	if data.nothing[key] then
		return
	end
	data.nothing[key] = record
	ns.Print(("harvest: búsqueda sin resultados «%s»"):format(record.words))
end

function Harvest.Keep(kind, record, why)
	if keep[kind] then
		keep[kind](record, why)
	end
end

-- "/ms harvest here anvil": an object noted where the player stands
function Harvest.NoteHere(what)
	local mapID, x, y = Recorder.Where()
	if not (Harvest.HERE[what] and mapID) then
		return nil
	end
	local data = store()
	x, y = round(x), round(y)
	local key = Recorder.PlaceKey(what, mapID, x, y)
	data.objects[key] = { service = what, map = mapID, x = x, y = y, at = time() }
	ns.Print(("harvest: %s guardado aquí (%s)"):format(what, point(mapID, x, y)))
	return data.objects[key]
end

local warned
function Harvest.SetOn(on)
	store().on = on and true or nil
	if on then
		if not (warned or Recorder.CanAskGuards()) then
			warned = true
			ns.Print("harvest: este cliente no tiene C_GossipInfo.GetPoiForUiMapID: no se pueden guardar direcciones")
		end
		Recorder.Start("Harvest", Harvest.Keep)
	else
		Recorder.Stop("Harvest")
	end
end

local function count(t)
	local n = 0
	for _ in pairs(t) do
		n = n + 1
	end
	return n
end

ns.RegisterCommand("harvest", function(args)
	args = (args or ""):lower()
	local here = args:match("^here%s*(%a*)$")
	if here then
		if not Harvest.NoteHere(here) then
			ns.Print("harvest: usa /ms harvest here anvil|forge (y que el juego dé tu posición)")
		end
		return
	end
	if args == "on" or args == "off" then
		Harvest.SetOn(args == "on")
	elseif args == "clear" then
		local on = store().on
		ns.db.harvest = nil
		store().on = on
	end
	local data = store()
	ns.Print(("harvest %s: %d entradas, %d PNJ, %d objetos, %d direcciones, %d cementerios, %d misiones, %d objetos de misión, %d enemigos, %d raros, %d objetos abiertos, %d botines, %d vendedores, %d instructores, %d criaturas despojadas, %d criaturas desolladas, %d misiones cronometradas, %d muertes, %d búsquedas sin resultados"):format(
		data.on and "|cff00ff00ON|r" or "OFF", count(data.entrances), count(data.npcs), count(data.objects),
		count(data.directions or {}), count(data.graveyards), count(data.quests or {}), count(data.questitems or {}),
		count(data.kills or {}), count(data.sightings or {}), count(data.opened or {}), count(data.drops or {}),
		count(data.stock or {}), count(data.training or {}), count(data.loot or {}), count(data.skinning or {}),
		count(data.questtimes or {}), count(data.deaths or {}), count(data.nothing or {})))
end)

ns.RegisterEvent("PLAYER_LOGIN", "Harvest", function()
	if ns.db and ns.db.harvest and ns.db.harvest.on then
		Harvest.SetOn(true)
	end
end)

-- /ms debug ask: shows the contribution mode's question now, as the first
-- time (Core/ContributeAsk.lua), whatever was answered before: to test it
ns.RegisterDebug("ask", function()
	local Ask = ns.Contribute and ns.Contribute.Ask
	if Ask and Ask.Show then
		Ask.Show()
	end
end, "show the question to help improve the data, as the first time")
