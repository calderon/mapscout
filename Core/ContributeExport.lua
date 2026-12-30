-- MapScout contribution mode: what is sent, as text. The format is fixed from
-- the first release (the generator of 2.0 reads it): a later change is a new
-- FORMAT number, and the generator keeps reading the old ones.
--
-- Format 1: one line per row, fields separated by a tab. A text field has its
-- tabs and line breaks turned into spaces; a missing value is empty; numbers
-- as written (positions 0-1, 4 decimals). The first line says what it is:
--   contribution  format  id  locale  pack  build
--     format 1; id the anonymous ID; locale the client's language ("esES");
--     pack the data pack's version ("" without one); build the client's
--     ("1.60.1.71139")
-- Then one line per record not sent yet, by kind in this order, sorted:
--   npc        npc  locale  name  faction  title  services  skill  uiMap  x  y  seen
--     services space-separated ("bank repair vendor"); seen the places it was
--     talked to, space-separated, each "uiMap:x:y:spawn" (spawn: the last
--     part of its GUID, tells apart NPCs that share an ID)
--   object     service  object  uiMap  x  y
--     a meeting stone (service meetingstone, no object) is followed by:
--   objectactivities  activities
--     the group finder activities it opens, space-separated IDs (came after
--     1.0, #315)
--   entrance   instance  name  kind  uiMap  x  y
--   direction  locale  asked  name  poi  texture  guard  uiMap  x  y
--   graveyard  how  npc  uiMap  x  y  continent  cx  cy  died
--   quest      quest  locale  title  level  group  frequency  repeatable  tag
--              elite  dungeon  raid  timed  money  xp  requiredMoney  rewards
--              choices  spells  required  next  provided  header  factions
--     flags (repeatable, elite, dungeon, raid, timed) 1 or empty; rewards,
--     choices, required and provided space-separated "item:count"; spells
--     space-separated IDs; next the quest offered right after it; provided
--     the items received on accepting it; header the quest log's heading it
--     was under (its zone or dungeon); factions "Alliance", "Horde" or both,
--     of the characters who had it (#743). Each quest
--     line is followed by its own lines, in this order:
--   questtext       quest  field  sex  text
--     field text, objective, progress or completion; sex of the character
--     who saw it (2 male, 3 female, empty unknown); a second line of the same
--     field is that text as a character of the other sex saw it. A text keeps
--     its line breaks as \n and its backslashes as \\ (the only text field
--     that does)
--   questobjective  quest  index  type  amount  text
--   questwho        quest  role  kind  id  name  seen
--     role giver or ender; kind npc, object or item; seen as an npc's (an
--     item has none)
--   questitem  item  locale  name  quests  source  sourceID  sourceName  uiMap  x  y  instance
--     an item that quests ask for, where it dropped: quests space-separated
--     IDs; source npc, object or item (a container from the bags: no place);
--     inside a dungeon or raid no place but instance, "instanceID:difficulty"
--     (#432; added at the end, so older readers skip it)
--   kill  npc  locale  name  level  quests  uiMap  x  y  reaction
--     a creature killed there: quests space-separated "quest:objective" of the
--     kill objectives that name it; reaction hostile or neutral (empty when
--     not known; added at the end, so older readers skip it)
--   sighting  npc  locale  name  level  rank  reaction  uiMap  x  y  radius
--     a rare (rank rare or rareelite) or a world boss (worldboss) seen there,
--     or any creature the player reached as their focus (radius: the yards
--     it may be off; empty for one only seen); where the player stood;
--     reaction as in kill
--   opened  object  locale  name  uiMap  x  y
--     a world object opened there (a chest, a book): its ID and its name
--     from its tooltip (empty when not known)
--   pool  locale  name  uiMap  x  y
--     a fishing pool fished in (#462), by its name, where the player stood
--     (within casting range of it)
--   drop  item  locale  name  source  sourceID  uiMap  x  y  instance
--     an item looted there, whatever quests ask for: source and instance as
--     in questitem
--   stock  npc  locale  name  items
--     what a vendor sells, as far as seen: items space-separated
--     "item:price:quantity:limited:extended" (price in copper, the highest
--     seen, without the reputation discount since 2.6, #618; older texts
--     may carry it; limited and extended 1 or empty)
--   training  npc  locale  name  skill  spells
--     what a trainer teaches, as far as seen (#541): spells space-separated
--     "spell:level:rank:cost:item:state" (level and rank needed, 0 none;
--     cost in copper, without the reputation discount since 2.6, #618;
--     item what a recipe makes, empty for none; state
--     available, unavailable or used, for the player who saw it); skill the
--     skill line it teaches (empty for a class trainer)
--   loot  npc  loots  quests  items
--     what a creature's corpses gave since the last text sent (#624): loots
--     the corpses looted; quests space-separated "quest:loots", corpses
--     looted with that quest needing an item (a quest item's rate counts
--     only those); items space-separated "item:quest:times:units", how many
--     corpses gave the item and how many units in all (quest empty for one
--     that isn't a quest item). Counts: a reader adds them up
--   skin  npc  skins  items
--     what a creature's corpses gave when skinned, since the last text sent
--     (#719): skins the corpses skinned; items space-separated
--     "item:times:units", how many corpses gave the item and how many units
--     in all. Counts: a reader adds them up
--   questtime  quest  minutes  level
--     a quest handed in (#677): the minutes played since accepting it
--     (sessions added up), and the player's level on handing it in
--   death  npc  level  uiMap  x  y  quests
--     the player killed by a creature there (#677): its NPC ID, the
--     player's level, and the quests in the log, space-separated IDs
--   nothing  words  locale  uiMap
--     a search that found nothing (#679): its words, normalized and
--     space-separated (only words of the game's own names), the game's
--     language and the player's map (empty when not known)
-- A reader skips the kinds of lines it does not know: a new kind of line
-- (stock came after 1.0) is not a new format.
-- What is copied (Export.Wrap) has marks around it, so a cut copy is noticed:
--   -----BEGIN MAPSCOUT 1 PLAIN-----     the text as it is, or
--   -----BEGIN MAPSCOUT 1 DEFLATE-----   compressed (Deflate) and in Base64,
--                                        in lines of 76 letters
--   ...
--   -----END MAPSCOUT-----
-- (1 is the version of the marks; the text inside says its own format). It
-- is compressed when the client can (C_EncodingUtil) and it is shorter.

local _, ns = ...

local Contribute = ns.Contribute

local Export = {}
Contribute.Export = Export

Export.FORMAT = 1

local function field(value)
	if value == nil then
		return ""
	end
	return (tostring(value):gsub("[\t\r\n]", " "))
end

local function line(fields, n)
	local out = {}
	for i = 1, n do
		out[i] = field(fields[i])
	end
	return table.concat(out, "\t")
end

local function sortedKeys(set)
	local list = {}
	for key, on in pairs(set or {}) do
		if on then
			list[#list + 1] = tostring(key)
		end
	end
	table.sort(list)
	return list
end

-- Where a drop inside an instance was (#432): "instanceID:difficulty", or nil
local function instanceText(e)
	return e.instance and ("%d:%d"):format(e.instance, e.difficulty or 0) or nil
end

local function seenText(seen)
	local spots = {}
	for i, spot in ipairs(seen or {}) do
		spots[i] = ("%s:%s:%s:%s"):format(field(spot[1]), field(spot[2]), field(spot[3]), field(spot[4]))
	end
	return table.concat(spots, " ")
end

local function flag(value)
	return value and 1 or nil
end

-- A vendor's items, by item ID: "item:price:quantity:limited:extended"
local function stockText(items)
	local ids = {}
	for id in pairs(items or {}) do
		ids[#ids + 1] = id
	end
	table.sort(ids)
	local list = {}
	for i, id in ipairs(ids) do
		local item = items[id]
		list[i] = ("%s:%s:%s:%s:%s"):format(field(id), field(item.price), field(item.quantity), field(flag(item.limited)),
			field(flag(item.extended)))
	end
	return table.concat(list, " ")
end

-- A trainer's spells, by spell ID: "spell:level:rank:cost:item:state"
local function trainingText(services)
	local ids = {}
	for id in pairs(services or {}) do
		ids[#ids + 1] = id
	end
	table.sort(ids)
	local list = {}
	for i, id in ipairs(ids) do
		local s = services[id]
		list[i] = ("%s:%s:%s:%s:%s:%s"):format(field(id), field(s.level), field(s.rank), field(s.cost), field(s.item),
			field(s.state))
	end
	return table.concat(list, " ")
end

-- A creature's counts per quest: "quest:loots", by quest ID
local function lootQuestsText(quests)
	local ids = {}
	for id in pairs(quests or {}) do
		ids[#ids + 1] = id
	end
	table.sort(ids)
	local list = {}
	for i, id in ipairs(ids) do
		list[i] = ("%s:%s"):format(field(id), field(quests[id]))
	end
	return table.concat(list, " ")
end

-- A creature's counts per item: "item:quest:times:units", by item and quest
local function lootItemsText(items)
	local list = {}
	for _, item in pairs(items or {}) do
		list[#list + 1] = item
	end
	table.sort(list, function(a, b)
		if a.item ~= b.item then
			return a.item < b.item
		end
		return (a.quest or 0) < (b.quest or 0)
	end)
	local out = {}
	for i, item in ipairs(list) do
		out[i] = ("%s:%s:%s:%s"):format(field(item.item), field(item.quest), field(item.times), field(item.units))
	end
	return table.concat(out, " ")
end

-- A creature's skinning counts per item: "item:times:units", by item
local function skinItemsText(items)
	local list = {}
	for _, item in pairs(items or {}) do
		list[#list + 1] = item
	end
	table.sort(list, function(a, b)
		return a.item < b.item
	end)
	local out = {}
	for i, item in ipairs(list) do
		out[i] = ("%s:%s:%s"):format(field(item.item), field(item.times), field(item.units))
	end
	return table.concat(out, " ")
end

local function itemsText(items)
	local list = {}
	for i, item in ipairs(items or {}) do
		list[i] = ("%s:%s"):format(field(item.id), field(item.count))
	end
	return table.concat(list, " ")
end

-- The factions that had a quest, "Alliance Horde" (#743)
local function factionsText(factions)
	local list = {}
	for _, faction in ipairs({ "Alliance", "Horde" }) do
		if factions and factions[faction] then
			list[#list + 1] = faction
		end
	end
	return table.concat(list, " ")
end

-- A quest's text: line breaks and backslashes kept as \n and \\
local function textField(text)
	return (tostring(text):gsub("\\", "\\\\"):gsub("\r", ""):gsub("\n", "\\n"):gsub("\t", " "))
end

local TEXTS = { "text", "objective", "progress", "completion" }

-- The lines after a quest's own (see the format above)
local function questLines(e)
	local lines = {}
	for _, name in ipairs(TEXTS) do
		if e[name] then
			lines[#lines + 1] = "questtext\t" .. line({ e.id, name, e.sexes and e.sexes[name] }, 3) .. "\t" .. textField(e[name])
			if e.other and e.other[name] then
				local sex = e.sexes and e.sexes[name]
				lines[#lines + 1] = "questtext\t" .. line({ e.id, name, sex and (5 - sex) }, 3) .. "\t"
					.. textField(e.other[name])
			end
		end
	end
	for i, objective in ipairs(e.objectives or {}) do
		lines[#lines + 1] = "questobjective\t" .. line({ e.id, i, objective.type, objective.amount }, 4) .. "\t"
			.. (objective.text and textField(objective.text) or "")
	end
	for _, role in ipairs({ "givers", "enders" }) do
		local keys = {}
		for key in pairs(e[role] or {}) do
			keys[#keys + 1] = key
		end
		table.sort(keys)
		for _, key in ipairs(keys) do
			local who = e[role][key]
			lines[#lines + 1] = "questwho\t" .. line({ e.id, role == "givers" and "giver" or "ender", who.kind, who.id,
				who.name, seenText(who.seen) }, 6)
		end
	end
	return lines
end

-- kind -> { tag, row(entry), more(entry) }: the row's fields and how many,
-- and the lines that follow it, if any
local ROWS = {
	{ "npcs", "npc", function(e)
		return { e.id, e.locale, e.name, e.faction, e.title, table.concat(sortedKeys(e.services), " "), e.skill,
			e.map, e.x, e.y, seenText(e.seen) }, 11
	end },
	{ "objects", "object", function(e)
		return { e.service, e.objectID, e.map, e.x, e.y }, 5
	end, function(e)
		if e.activities and #e.activities > 0 then
			return { "objectactivities\t" .. table.concat(e.activities, " ") }
		end
		return {}
	end },
	{ "entrances", "entrance", function(e)
		return { e.instance, e.name, e.kind, e.map, e.x, e.y }, 6
	end },
	{ "directions", "direction", function(e)
		return { e.locale, e.asked, e.name, e.poi, e.texture, e.guard, e.map, e.x, e.y }, 9
	end },
	{ "graveyards", "graveyard", function(e)
		return { e.how, e.npc, e.map, e.x, e.y, e.continent, e.cx, e.cy, e.died }, 9
	end },
	{ "quests", "quest", function(e)
		return { e.id, e.locale, e.title, e.level, e.group, e.frequency, flag(e.repeatable), e.tag, flag(e.elite),
			flag(e.dungeon), flag(e.raid), flag(e.timed), e.money, e.xp, e.requiredMoney, itemsText(e.rewards),
			itemsText(e.choices), table.concat(e.spells or {}, " "), itemsText(e.required), e.next,
			itemsText(e.provided), e.header, factionsText(e.factions) }, 23
	end, questLines },
	{ "questitems", "questitem", function(e)
		return { e.item, e.locale, e.name, table.concat(e.quests or {}, " "), e.source, e.sourceID, e.sourceName,
			e.map, e.x, e.y, instanceText(e) }, 11
	end },
	{ "kills", "kill", function(e)
		return { e.npc, e.locale, e.name, e.level, table.concat(e.quests or {}, " "), e.map, e.x, e.y, e.reaction }, 9
	end },
	{ "sightings", "sighting", function(e)
		return { e.npc, e.locale, e.name, e.level, e.rank, e.reaction, e.map, e.x, e.y, e.radius }, 10
	end },
	{ "opened", "opened", function(e)
		return { e.object, e.locale, e.name, e.map, e.x, e.y }, 6
	end },
	{ "pools", "pool", function(e)
		return { e.locale, e.name, e.map, e.x, e.y }, 5
	end },
	{ "drops", "drop", function(e)
		return { e.item, e.locale, e.name, e.source, e.sourceID, e.map, e.x, e.y, instanceText(e) }, 9
	end },
	{ "stock", "stock", function(e)
		return { e.npc, e.locale, e.name, stockText(e.items) }, 4
	end },
	{ "training", "training", function(e)
		return { e.npc, e.locale, e.name, e.skill, trainingText(e.services) }, 5
	end },
	{ "loot", "loot", function(e)
		return { e.npc, e.loots, lootQuestsText(e.quests), lootItemsText(e.items) }, 4
	end },
	{ "skinning", "skin", function(e)
		return { e.npc, e.loots, skinItemsText(e.items) }, 3
	end },
	{ "questtimes", "questtime", function(e)
		return { e.quest, e.minutes, e.level }, 3
	end },
	{ "deaths", "death", function(e)
		return { e.npc, e.level, e.map, e.x, e.y, table.concat(e.quests or {}, " ") }, 6
	end },
	{ "nothing", "nothing", function(e)
		return { e.words, e.locale, e.map }, 3
	end },
}

function Export.Header(id)
	local version, build = GetBuildInfo()
	return line({ "contribution", Export.FORMAT, id, GetLocale(), ns.Packs.Version() or "",
		build and (version .. "." .. build) or version }, 6)
end

-- What has not been sent yet: the text (nil when nothing is new), how many
-- records it has, how many of each kind ({ npcs = 3, ... }), the records
-- themselves (to mark them as sent: Export.MarkSent) and how many are left
-- for a later part. With a limit, the text holds the first records whose
-- copy (Export.Wrap) fits in that many letters (at least one): the form that
-- receives it takes a limited answer.
function Export.Collect(limit)
	local data = ns.db and ns.db.contribution
	local counts, picked = {}, {}
	if not (data and data.id) then
		return nil, 0, counts, picked, 0
	end
	local rows = {}
	for _, spec in ipairs(ROWS) do
		local kind, tag, row, more = spec[1], spec[2], spec[3], spec[4]
		local list = {}
		for key, entry in pairs(data[kind] or {}) do
			if not entry.sent then
				local fields, count = row(entry)
				local text = tag .. "\t" .. line(fields, count)
				if more then
					local lines = more(entry)
					if #lines > 0 then
						text = text .. "\n" .. table.concat(lines, "\n")
					end
				end
				list[#list + 1] = { text, kind, key, entry }
			end
		end
		table.sort(list, function(a, b)
			return a[1] < b[1]
		end)
		for _, item in ipairs(list) do
			rows[#rows + 1] = item
		end
	end
	if #rows == 0 then
		return nil, 0, counts, picked, 0
	end
	local header = Export.Header(data.id)
	local function textOf(n)
		local lines = { header }
		for i = 1, n do
			lines[i + 1] = rows[i][1]
		end
		return table.concat(lines, "\n")
	end
	local n = #rows
	if limit and #Export.Wrap(textOf(n)) > limit then
		-- the most records that fit: fits(low) and not fits(high)
		local low, high = 1, n
		while high - low > 1 do
			local mid = math.floor((low + high) / 2)
			if #Export.Wrap(textOf(mid)) <= limit then
				low = mid
			else
				high = mid
			end
		end
		n = low
	end
	for _, spec in ipairs(ROWS) do
		counts[spec[1]] = 0
	end
	for i = 1, n do
		local kind = rows[i][2]
		counts[kind] = counts[kind] + 1
		picked[i] = { kind, rows[i][3], rows[i][4] }
	end
	return textOf(n), n, counts, picked, #rows - n
end

-- The text of what has not been sent yet, and how many records it has
-- (nil and 0 when there is nothing to send)
function Export.Text()
	local text, n = Export.Collect()
	return text, n
end

-- Marks those records as sent (the ones still kept: clear may have forgotten
-- them while the window was open). Returns how many.
function Export.MarkSent(picked)
	local data = ns.db and ns.db.contribution
	local n = 0
	for _, record in ipairs(picked or {}) do
		local kind, key, entry = record[1], record[2], record[3]
		if data and data[kind] and data[kind][key] == entry then
			entry.sent = true
			n = n + 1
		end
	end
	if n > 0 then
		Contribute.NoteSent()
	end
	return n
end

Export.MARKS = 1 -- version of the marks around the copied text
-- Most letters per copied text: our page and its Worker take far more (#642;
-- the Google Form took about 32000), but the game's copy box is kept small
-- enough to copy at once. A usual text, compressed, is about 37000 letters
Export.LIMIT = 100000
Export.WIDTH = 76 -- letters per line of the compressed text

-- The text compressed and in Base64, or nil when the client can't
local function compress(text)
	local util = C_EncodingUtil
	if not (util and util.CompressString and util.EncodeBase64) then
		return nil
	end
	local deflate = Enum and Enum.CompressionMethod and Enum.CompressionMethod.Deflate or 0
	local ok, packed = pcall(util.CompressString, text, deflate)
	if not (ok and type(packed) == "string") then
		return nil
	end
	local encoded
	ok, encoded = pcall(util.EncodeBase64, packed)
	if not (ok and type(encoded) == "string" and encoded ~= "") then
		return nil
	end
	local lines = {}
	for i = 1, #encoded, Export.WIDTH do
		lines[#lines + 1] = encoded:sub(i, i + Export.WIDTH - 1)
	end
	return table.concat(lines, "\n")
end

-- What the player copies: the text between its marks, compressed when it can
-- be and it is shorter
function Export.Wrap(text)
	local how, body = "PLAIN", text
	local packed = compress(text)
	if packed and #packed < #text then
		how, body = "DEFLATE", packed
	end
	return ("-----BEGIN MAPSCOUT %d %s-----\n%s\n-----END MAPSCOUT-----"):format(Export.MARKS, how, body)
end
