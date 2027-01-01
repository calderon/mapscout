-- MapScout: "Show details" for any result that isn't a quest (#137; quests
-- have their own card, UI/QuestDetails.lua). A card in the side panel
-- (UI/SidePanel.lua), in the results' place; "Back", Esc or closing the map
-- close it and the list comes back as it was.
-- What it shows (only what it has), as Daniel laid it out:
--   * on top: its name, what it is ("Elite · Level 30–31", no zone) and, for
--     a creature, its 3D model
--   * where it is found: every zone it is in
--   * a creature: how many this character has killed (#372) and how many
--     times it killed this character (#458), as badges side by side
--   * the provider's details and live lines (a book: whether you have it)
--   * an item's sources: who drops it, who sells it
--   * a creature: the quests of the log that ask to kill it
--   * other addons' sections (MapScoutAPI:RegisterResultDetails, API/Details.lua)
--   * where its data comes from, at the bottom right
-- No distance: the card is about what it is. ResultDetails.Build is pure apart
-- from what the game tells (tested).

local _, ns = ...
local L = ns.L

local ResultDetails = {}
ns.ResultDetails = ResultDetails

ResultDetails.MAX_SOURCES = 10 -- source lines, then "Show N more"
-- Dropped items whose name was asked for this session (asked once each), and
-- those the game said it hasn't (not in Forever's client: QuestieDB knows
-- more items than it has); neither is shown until its name comes (#560)
ResultDetails.asked, ResultDetails.missing = {}, {}
-- The icon the game gives an item it doesn't know (the question mark)
ResultDetails.UNKNOWN_ICONS = { [134400] = true, ["Interface\\Icons\\INV_Misc_QuestionMark"] = true }
ResultDetails.MODEL_WAIT, ResultDetails.MODEL_TRIES = 0.3, 8 -- a model not loaded yet: asked again (2.4 s in all)
ResultDetails.MODEL_DISTANCE = 1.5 -- the model's camera, a bit farther than the game's own: one for all
-- (#599: the game's camera tells nothing that sets a centaur, which needs it
-- farther, apart from a boar of the same reading; 1.5 suits most)
-- The models that need another, by their model file (one file is every
-- look of a kind of creature): checked in the game one by one
ResultDetails.MODEL_DISTANCES = {
	[123170] = 2.4, -- centaurs (Vaquero Kolkar): long and tall, cut at 1.5
}

ResultDetails.LEVEL = 2 -- as the quest card: over the side panel, under the @ suggestions

-- Building the card ------------------------------------------------------------

-- A stand-in for a tooltip: keeps the lines a provider's live function writes
local function collector()
	local into = { lines = {}, card = true } -- card: a provider may write it otherwise there (#676)
	function into:AddLine(text)
		if type(text) == "string" and text ~= "" then
			self.lines[#self.lines + 1] = text
		end
	end
	function into:AddDoubleLine(left, right)
		self:AddLine(tostring(left or "") .. "  " .. tostring(right or ""))
	end
	into.SetText = into.AddLine
	return into
end

-- Every zone it is in, in order, each once: { { zone, zoneID, continent,
-- continentID }, ... } (a click on either opens that map)
function ResultDetails.Zones(entry)
	local maps, seen = {}, {}
	local function add(mapID)
		if mapID and not seen[mapID] then
			seen[mapID] = true
			maps[#maps + 1] = mapID
		end
	end
	for _, list in ipairs({ entry.areas or false, entry.spots or false }) do
		for _, each in ipairs(list or {}) do
			add(ns.AreaMap(each))
		end
	end
	if #maps == 0 then
		add(entry.mapID)
	end
	local lines, named = {}, {}
	for _, mapID in ipairs(maps) do
		local place = ns.MapPlace(mapID)
		local zone = place and (place.zoneName or place.name)
		local key = zone and ((place.zoneID or mapID) .. "")
		if key and not named[key] then
			named[key] = true
			lines[#lines + 1] = { zone = zone, zoneID = place.zoneID or mapID,
				continent = place.continentName, continentID = place.continentID }
		end
	end
	return lines
end

-- How to read its place: any of its spots, or a point (around its areas
-- needs no words: its zones say it)
local function zoneNote(entry)
	if entry.spots then
		return L.PREVIEW_SPOTS
	elseif entry.areas then
		return nil
	elseif entry.x and entry.y and not entry.points then
		return L.PREVIEW_COORDS:format(entry.x * 100, entry.y * 100)
	end
end

-- How often it drops (#625, Items.Rate) on a line: its own column on the
-- right (rate, softer when rateFew) and the counts in its tooltip (rateNote)
function ResultDetails.AddRate(line, rate)
	if type(rate) == "table" and rate.text then
		line.rate, line.rateNote, line.rateFew = rate.text, rate.note, rate.few
	end
	return line
end

-- Where to farm an item (#721): a line per spot (Items.Spots), its name,
-- its level below, its rate on the right; hovering it draws it on the map,
-- a click goes there (place)
function ResultDetails.SpotLines(spots)
	local lines = {}
	for _, spot in ipairs(spots or {}) do
		local line = { text = spot.name, sub = spot.subtitle, place = spot.mapID and spot or nil }
		lines[#lines + 1] = ResultDetails.AddRate(line, spot.rate)
	end
	return lines
end

local RANK_INK = "|cff8a6a4a" -- soft text beside a name: a spell's rank, when a price was seen (#768, #770)

-- A level range in its box, in the colour of its strongest's difficulty for
-- the character (#768): { text = "14-15", color }, or nil without levels
function ResultDetails.LevelRange(levels, difficulty)
	if type(levels) ~= "table" or type(levels[1]) ~= "number" then
		return nil
	end
	local low, high = levels[1], levels[2] or levels[1]
	return { text = high > low and ("%d-%d"):format(low, high) or tostring(low),
		color = ResultDetails.LEVEL_INK[difficulty and difficulty(high) or "difficult"] }
end

-- The item card's "Where to get it" (#768, Daniel's design
-- docs/design/cards/05, 06): its last auction price first ("Auction house",
-- when it was seen, the price in coins), then two groups that fold: the best
-- places to farm it (#721) and all its sources, each row its rate and its
-- level range in a box; "Show N more". sources: its sources (ns.SourcesOf),
-- spots: Items.Spots', auction: the "auctionPrice" answer, difficulty(level)
-- (pure: tested)
function ResultDetails.ItemWhereLines(sources, spots, auction, difficulty, all)
	local lines = {}
	local price = type(auction) == "table" and tonumber(auction.price)
	if price and price > 0 then
		local seen = ns.Items and ns.Items.AuctionSeen and ns.Items.AuctionSeen(auction.days)
		lines[#lines + 1] = { text = L.DETAILS_AUCTION .. (seen and ("  " .. RANK_INK .. seen .. "|r") or ""),
			rate = ResultDetails.Coins(price), rateWidth = ResultDetails.PRICE_WIDTH }
	end
	local function group(key, title, list, each)
		if #list == 0 then
			return
		end
		local folded = ResultDetails.IsFolded(key)
		lines[#lines + 1] = { text = title:format(#list), group = key, folded = folded }
		if folded then
			return
		end
		for i, item in ipairs(list) do
			if i > ResultDetails.MAX_SOURCES and not all then
				lines[#lines + 1] = { text = L.DETAILS_MORE:format(#list - ResultDetails.MAX_SOURCES), more = true,
					inGroup = true }
				break
			end
			local line = each(item)
			line.inGroup = true
			lines[#lines + 1] = line
		end
	end
	group("farm", L.DETAILS_FARM_GROUP, spots or {}, function(spot)
		local line = { text = spot.name, place = spot.mapID and spot or nil, sub = spot.skinned and L.ITEMS_KIND_SKIN or nil,
			level = ResultDetails.LevelRange(spot.levels, difficulty) }
		return ResultDetails.AddRate(line, spot.rate)
	end)
	group("sources", L.DETAILS_ALL_SOURCES, sources and ResultDetails.ByRate(sources) or {}, function(source)
		local level = ResultDetails.LevelRange(source.levels, difficulty)
		local line = { text = source.name or "?", search = source.name, level = level, source = source.id,
			sub = not level and source.subtitle ~= "" and source.subtitle or nil } -- what it is, when no level says it
		if source.kind == "vendor" and not source.extended and (source.price or 0) > 0 then
			-- a vendor: its price in coins on the right (as a vendor's card), its title below
			local coins = ResultDetails.Coins(source.price)
			line.rate = (source.quantity or 1) > 1 and L.ITEMS_PER:format(source.quantity, coins) or coins
			line.rateWidth = ResultDetails.PRICE_WIDTH
			line.sub = source.holiday and source.subtitle or source.title or L.ITEMS_KIND_VENDOR
			return line
		end
		return ResultDetails.AddRate(line, source.rate)
	end)
	return lines
end

-- The item card's "On your characters" (#768): each one with what it has in
-- its bags and in its bank, the current one first (pure: the "itemCount"
-- answer); bags take what is worn too, the bank its mail
-- Bags and bank on a character's row (drawn by the card): Daniel's icons, at
-- 45 % when it has none there, each number right-aligned in its column
ResultDetails.OWNER_WIDTH = 120
ResultDetails.OWNER_COLUMN = 56 -- one icon and its number
ResultDetails.OWNER_FADED = 0.45
ResultDetails.LEVEL_BOX = 44 -- a level box's width, whatever it says

function ResultDetails.ItemOwnerLines(owners)
	local list = {}
	for _, owner in ipairs(type(owners) == "table" and owners or {}) do
		if type(owner) == "table" and type(owner.name) == "string" then
			local function n(value)
				return type(value) == "number" and value > 0 and value or 0
			end
			local bags, bank = n(owner.bags) + n(owner.equipped), n(owner.bank) + n(owner.mail)
			if bags + bank > 0 then
				list[#list + 1] = { name = owner.name, current = owner.current and true or false, bags = bags, bank = bank }
			end
		end
	end
	table.sort(list, function(a, b)
		if a.current ~= b.current then
			return a.current
		elseif a.bags + a.bank ~= b.bags + b.bank then
			return a.bags + a.bank > b.bags + b.bank
		end
		return a.name < b.name
	end)
	local lines, total = {}, 0
	for _, owner in ipairs(list) do
		total = total + owner.bags + owner.bank
		lines[#lines + 1] = { text = owner.current and L.ITEMS_COUNT_ME:format(owner.name) or owner.name,
			owner = { bags = owner.bags, bank = owner.bank } }
	end
	return lines, total
end

-- A farming spot clicked (#721): the map opens its zone and keeps it drawn
function ResultDetails.GoToPlace(place)
	ResultDetails.OpenMap(place.mapID)
	if ns.Preview then
		ns.Preview.Pin(place)
	end
end

-- Sources that drop it most first (#625): those with a drop rate by it, the
-- highest first, then the rest in their order (a new list)
function ResultDetails.ByRate(sources)
	local out = {}
	for i, source in ipairs(sources) do
		out[i] = source
	end
	local function value(source)
		local rate = type(source) == "table" and source.rate
		return type(rate) == "table" and rate.value or -1
	end
	local order = {}
	for i, source in ipairs(out) do
		order[source] = i
	end
	table.sort(out, function(a, b)
		local va, vb = value(a), value(b)
		if va ~= vb then
			return va > vb
		end
		return order[a] < order[b]
	end)
	return out
end

-- An item's sources, each one searched for by a click; the first
-- MAX_SOURCES, then "Show N more" (all: every one)
local function sourceLines(entry, all)
	local lines, sources = {}, ns.SourcesOf and ns.SourcesOf(entry) or entry.sources
	if type(sources) ~= "table" then
		return lines
	end
	for i, source in ipairs(ResultDetails.ByRate(sources)) do
		if i > ResultDetails.MAX_SOURCES and not all then
			lines[#lines + 1] = { text = L.DETAILS_MORE:format(#sources - ResultDetails.MAX_SOURCES), more = true }
			break
		end
		local line = { text = source.name or "?", search = source.name }
		if source.subtitle and source.subtitle ~= "" then
			line.sub = source.subtitle -- below its name, small (#625)
		end
		ResultDetails.AddRate(line, source.rate)
		lines[#lines + 1] = line
	end
	return lines
end

-- What a creature drops (#560): { [itemID] = { quest = true|nil, row = the
-- pack's source row, with its loot counts (#625) } } and the
-- items in the order found: our pack's items that drop from it first, then
-- another source's (API/Lookups.lua "creatureDrops", a connector's), each
-- once. Worked out when the card opens; nothing kept per creature.
-- The NPC a result is: a creature's own ID, or the NPC a service or a
-- trainer is named after (entry.npcID, #594); nil for anything else
function ResultDetails.NpcOf(result)
	local item = result and result.item
	local entry = item and item.entry
	if not entry then
		return nil
	end
	if item.provider == "creatures" and type(entry.id) == "number" then
		return entry.id
	end
	return type(entry.npcID) == "number" and entry.npcID or nil
end

function ResultDetails.Drops(npcID)
	local found, order = {}, {}
	local function add(itemID, quest, row)
		if not found[itemID] then
			found[itemID] = {}
			order[#order + 1] = itemID
		end
		if quest then
			found[itemID].quest = true
		end
		found[itemID].row = found[itemID].row or row
	end
	local packs = ns.Packs
	local data = packs and packs.IsBuilt and packs.IsBuilt("items") and packs.Get("items")
	for itemID, item in pairs(data and data.items or {}) do
		for _, row in ipairs(item.sources or {}) do
			if row[1] == "npc" and row[2] == npcID then
				add(itemID, item.quests and #item.quests > 0, row)
				break
			end
		end
	end
	local other = ns.Lookups and ns.Lookups.Ask("creatureDrops", npcID)
	for _, itemID in ipairs(type(other) == "table" and other or {}) do
		if type(itemID) == "number" then
			add(itemID)
		end
	end
	return found, order, data
end

local function itemInfo(itemID, data)
	local item = data and data.items and data.items[itemID]
	local name = item and ns.LocalName(item.names, GetLocale())
	local C = C_Item
	local fromGame = false
	if not name and C and C.GetItemNameByID then
		name = C.GetItemNameByID(itemID)
		fromGame = name ~= nil
	end
	local quality = C and C.GetItemQualityByID and C.GetItemQualityByID(itemID) or nil
	local icon = C and C.GetItemIconByID and C.GetItemIconByID(itemID) or nil
	local class = C and C.GetItemInfoInstant and select(6, C.GetItemInfoInstant(itemID)) or nil
	-- the client's own list of items hasn't it: the question mark for an icon
	-- (checked 15/12/2026: QuestieDB's later phases' items), or nothing at all
	local unknown = ResultDetails.UNKNOWN_ICONS[icon or false] == true
		or (C and C.GetItemInfoInstant and C.GetItemInfoInstant(itemID) == nil) or false
	if not name and not unknown and C and C.RequestLoadItemDataByID and not ResultDetails.missing[itemID] then
		if not ResultDetails.asked[itemID] then
			ResultDetails.asked[itemID] = true
			C.RequestLoadItemDataByID(itemID) -- its name comes later: the card is drawn again then
		end
		ResultDetails.waiting = true
	end
	return name, quality, icon, class, fromGame, unknown
end

-- Items as card rows, in one pass over the search's items (not one per
-- item): { id, name, quality, icon, class, searched }. A click searches for
-- one only when the search finds it, by the name it has there; the game's
-- name in the player's language, shown here, becomes that name (QuestieDB's
-- may be English only, #560). While the game's name isn't here, the search's
-- (QuestieDB's) stands in; one the game said it hasn't, or doesn't know at
-- all (not in Forever yet), or nobody names, is left out.
local function namedItems(ids, data)
	local wanted, indexed = {}, {}
	for _, itemID in ipairs(ids) do
		wanted["items:" .. itemID] = true
	end
	for _, item in ipairs(ns.Index and ns.Index.Items and ns.Index.Items("items") or {}) do
		if wanted[item.key] then
			indexed[item.entry.id] = item.entry
		end
	end
	local rows = {}
	for _, itemID in ipairs(ids) do
		local name, quality, icon, class, fromGame, unknown = itemInfo(itemID, data)
		local entry = indexed[itemID]
		local searched = entry and entry.name
		if searched and fromGame and name ~= searched and ns.Items and ns.Items.Learn
			and ns.Items.Learn(itemID, name) then
			searched = name
		end
		if not name and not ResultDetails.missing[itemID] and not unknown then
			name = searched
		end
		if name then
			rows[#rows + 1] = { id = itemID, name = name, quality = quality or 1, icon = icon, class = class,
				searched = searched }
		end
	end
	return rows
end

-- An item's quality on the parchment (#767, Daniel's sheet
-- docs/design/cards/11): its icon's border, and its name in a darker shade
-- that reads on the parchment (the game's colours are for dark windows)
local function hexColor(value)
	return { tonumber(value:sub(1, 2), 16) / 255, tonumber(value:sub(3, 4), 16) / 255, tonumber(value:sub(5, 6), 16) / 255 }
end
ResultDetails.QUALITY = {
	[0] = { border = "9d9d9d", text = "4d4a46" }, -- poor
	[1] = { border = "ffffff", text = "241204" }, -- common
	[2] = { border = "1eff00", text = "14520f" }, -- uncommon
	[3] = { border = "0070dd", text = "0a3c8c" }, -- rare
	[4] = { border = "a335ee", text = "5a1a8a" }, -- epic
	[5] = { border = "ff8000", text = "7a3200" }, -- legendary
}

-- An item's name in its quality's colour on the parchment, and its icon's
-- border colour (pure)
function ResultDetails.QualityName(name, quality)
	local q = ResultDetails.QUALITY[quality] or ResultDetails.QUALITY[1]
	return "|cff" .. q.text .. name .. "|r", hexColor(q.border)
end

-- Card rows as lines: its icon on the left, with its quality's border, and
-- its name in its quality's colour (#767), then what suffix(row) adds (a
-- vendor's price), its tooltip and a click that searches for it, and how
-- often it drops when rate(row) says it (#625); the first MAX_SOURCES, then
-- "Show N more" (all: every one)
local function itemLines(rows, all, suffix, rate)
	local lines = { count = #rows > 0 and #rows or nil } -- how many, for the section's title ("5 items", #767)
	for i, row in ipairs(rows) do
		if i > ResultDetails.MAX_SOURCES and not all then
			lines[#lines + 1] = { text = L.DETAILS_MORE:format(#rows - ResultDetails.MAX_SOURCES), more = true }
			break
		end
		local name, border = ResultDetails.QualityName(row.name, row.quality)
		local more = suffix and suffix(row)
		local text = name .. (more and ("|cff5a4a3a · " .. more .. "|r") or "")
		lines[#lines + 1] = ResultDetails.AddRate({ text = text, search = row.searched, itemID = row.id, -- its tooltip, always
			item = row.icon and { icon = row.icon, border = border } or nil }, rate and rate(row))
	end
	return lines
end

-- The card's lines of what a creature drops: quest items first, then by name
-- (not by quality: it comes from the game bit by bit, the list would move),
-- each with how often it drops when counted (#625)
-- What drops inside a dungeon (#733): its items, those that drop most first
function ResultDetails.InsideLines(instanceID, all)
	local packs, Items = ns.Packs, ns.Items
	local data = packs and packs.IsBuilt and packs.IsBuilt("items") and packs.Get("items")
	if not (data and Items and Items.Inside) then
		return {}
	end
	local found = Items.Inside(data, instanceID)
	local ids = {}
	for itemID in pairs(found) do
		ids[#ids + 1] = itemID
	end
	local rows = namedItems(ids, data)
	local function rate(row)
		return Items.Rate(found[row.id])
	end
	table.sort(rows, function(a, b)
		local ra, rb = rate(a), rate(b)
		if (ra ~= nil) ~= (rb ~= nil) then
			return ra ~= nil
		end
		if ra and ra.value ~= rb.value then
			return ra.value > rb.value
		end
		return a.name < b.name
	end)
	return itemLines(rows, all, nil, rate)
end

-- A dungeon's quests on its card (#750, redesigned in #753 and #754 after
-- Daniel's design, docs/design/cards/01-04): what MapScoutAPI:DungeonQuests
-- knows (our data, the player's records, QuestieDB's) in groups that fold:
-- ready to turn in, in progress, to take, done (folded), not for your
-- character (folded), each row a status icon, its title, a line below by its
-- state and its level in a box in its difficulty's colour.
-- Quests with the same title (#754): one following another make one row
-- ("Part 1 of 2", the state of the part to do now: its chain from the pack's
-- next and ctx.prev); the other side's go to "not for your character"; the
-- rest that nothing tells apart, one row ("3 versions"). Each row's parts,
-- shown when it is unfolded.
-- ctx (pure: tested): { inLog(id), complete(id), done(id), objective(id)
-- (the first one left), faction, difficulty(level), giverZone(id),
-- enderZone(id), blocked(id) ({ reason, level }), before(id) (the quest
-- before's title), prev(id) (the quests before it: { questID, ... }) }.
-- name: the dungeon's (a door's "Name (Wing)" is tried without its wing).
-- Returns { done, total (rows for the character), groups = { { key, rows } }
-- }, rows { key, questID, title, level, difficulty, state, sub, parts,
-- current, versions }, parts { questID, state, sub, hint, group }.
ResultDetails.QUEST_GROUPS = { "ready", "progress", "take", "done", "other" }
ResultDetails.FOLDED = { done = true, other = true, teach_known = true } -- the groups that start folded

local SIDES = { Horde = "DETAILS_QUEST_ONLY_HORDE", Alliance = "DETAILS_QUEST_ONLY_ALLIANCE" }

-- One quest as a part: its group, state and line below
local function partOf(quest, ctx)
	local id = quest.questID
	local part = { questID = id, title = quest.title or ("#" .. id), level = quest.level, hint = quest.hint,
		next = quest.next, difficulty = quest.level and ctx.difficulty(quest.level) or nil }
	local why = ctx.blocked and ctx.blocked(id)
	if ctx.inLog(id) then
		if ctx.complete(id) then
			part.group, part.state = "ready", "ready"
			local zone = ctx.enderZone and ctx.enderZone(id)
			part.sub = zone and L.DETAILS_QUEST_READY_AT:format(zone) or L.DETAILS_QUEST_READY
		else
			part.group, part.state = "progress", "progress"
			part.sub = ctx.objective and ctx.objective(id) or L.DETAILS_QUEST_IN_LOG
		end
	elseif ctx.done(id) and quest.repeatable then
		part.group, part.state, part.sub = "take", "repeat", L.DETAILS_QUEST_REPEATABLE
	elseif ctx.done(id) then
		part.group, part.state = "done", "done"
	elseif quest.faction and quest.faction ~= ctx.faction then
		part.group, part.state = "other", "other"
		part.sub = SIDES[quest.faction] and L[SIDES[quest.faction]] or L.KNOWNQUESTS_RACE
	elseif why and (why.reason == "race" or why.reason == "class") then
		part.group, part.state = "other", "other"
		part.sub = why.reason == "race" and L.KNOWNQUESTS_RACE or L.KNOWNQUESTS_CLASS
	elseif why and (why.reason == "prerequisite" or why.reason == "level") then
		part.group, part.state = "take", "locked"
		local before = why.reason == "prerequisite" and ctx.before and ctx.before(id)
		part.sub = before and L.DETAILS_QUEST_BEFORE:format(before)
			or why.reason == "level" and type(why.level) == "number" and L.KNOWNQUESTS_NEEDS:format(why.level)
			or L.KNOWNQUESTS_PREREQUISITE
	elseif part.difficulty == "impossible" then
		part.group, part.state, part.sub = "take", "hard", L.DETAILS_QUEST_HARD
	else
		part.group, part.state = "take", "take"
		local zone = ctx.giverZone and ctx.giverZone(id)
		part.sub = zone and L.DETAILS_QUEST_TAKEN_IN:format(zone) or nil
	end
	return part
end

-- Which of two parts says a row's state: the one closest to being handed in
local RANK = { ready = 1, progress = 2, take = 3, ["repeat"] = 3, hard = 3, locked = 4, done = 5, other = 6 }

-- Of a group of joined parts, the one way through it to show: parallel
-- chains (Gnomeregan's Destellamatic: one per dirty item) are one row, the
-- way with the part closest to being handed in (in the log...), else the
-- first; each part's step its place in it
local function mainPath(members, before, byID)
	local after = {}
	for _, member in ipairs(members) do
		for _, first in ipairs(before[member.questID]) do
			after[first] = after[first] or {}
			table.insert(after[first], member.questID)
		end
	end
	local function better(a, b) -- a part closer to being handed in, else the smaller ID
		if RANK[a.state] ~= RANK[b.state] then
			return RANK[a.state] < RANK[b.state]
		end
		return a.questID < b.questID
	end
	local roots = {}
	for _, member in ipairs(members) do
		if member.step == 1 then
			roots[#roots + 1] = member
		end
	end
	table.sort(roots, function(a, b) return a.questID < b.questID end)
	local best, bestRank
	for _, root in ipairs(roots) do
		local path, id, seen = { root }, root.questID, { [root.questID] = true }
		while after[id] do
			local nextPart
			for _, other in ipairs(after[id]) do
				if not seen[other] and (not nextPart or better(byID[other], nextPart)) then
					nextPart = byID[other]
				end
			end
			if not nextPart then
				break
			end
			seen[nextPart.questID] = true
			path[#path + 1] = nextPart
			id = nextPart.questID
		end
		local rank = math.huge
		for _, part in ipairs(path) do
			rank = math.min(rank, RANK[part.state])
		end
		if not best or rank < bestRank then
			best, bestRank = path, rank
		end
	end
	for i, part in ipairs(best) do
		part.step = i
	end
	return best
end

-- The parts joined by "this one comes after that one" (the pack's next,
-- ctx.prev), whatever their titles (Daniel's design: when the quest before
-- is on the card, they go in one row): each group with each part's step
-- (1 for the first ones, then one more than the step before it); and the
-- parts nothing joins
local function chains(parts, ctx)
	local byID, before = {}, {} -- questID -> part; questID -> { the questIDs before it }
	for _, part in ipairs(parts) do
		byID[part.questID] = part
		before[part.questID] = {}
	end
	local linked = {}
	local function link(first, second)
		if byID[first] and byID[second] and first ~= second then
			table.insert(before[second], first)
			linked[first], linked[second] = true, true
		end
	end
	for _, part in ipairs(parts) do
		if part.next then
			link(part.questID, part.next)
		end
		for _, id in ipairs(ctx.prev and ctx.prev(part.questID) or {}) do
			link(id, part.questID)
		end
	end
	-- each part's step: the longest way to it (a loop in the data stops at its size)
	local step = {}
	local function stepOf(id, depth)
		if step[id] then
			return step[id]
		end
		if depth > #parts then
			return 1
		end
		local most = 0
		for _, first in ipairs(before[id]) do
			most = math.max(most, stepOf(first, depth + 1))
		end
		step[id] = most + 1
		return step[id]
	end
	-- the groups: parts joined either way
	local group, groups = {}, {}
	for _, part in ipairs(parts) do
		if linked[part.questID] and not group[part.questID] then
			local members, queue = {}, { part.questID }
			group[part.questID] = members
			while #queue > 0 do
				local id = table.remove(queue)
				members[#members + 1] = byID[id]
				local near = {}
				for _, first in ipairs(before[id]) do
					near[#near + 1] = first
				end
				for other, firsts in pairs(before) do
					for _, first in ipairs(firsts) do
						if first == id then
							near[#near + 1] = other
						end
					end
				end
				for _, other in ipairs(near) do
					if not group[other] then
						group[other] = members
						queue[#queue + 1] = other
					end
				end
			end
			for _, member in ipairs(members) do
				member.step = stepOf(member.questID, 0)
			end
			groups[#groups + 1] = mainPath(members, before, byID)
		end
	end
	local alone = {}
	for _, part in ipairs(parts) do
		if not linked[part.questID] then
			alone[#alone + 1] = part
		end
	end
	return groups, alone
end

-- A row of one or more parts. A chain (parts with their steps, in order):
-- the part to do now is the first step not done, the closest to being handed
-- in of that step; versions: the one closest to being handed in
local function rowOf(parts, kind)
	local current = 1
	if kind == "chain" then
		local now
		for i, part in ipairs(parts) do
			if part.state ~= "done" and (not now or part.step < parts[now].step
				or part.step == parts[now].step and RANK[part.state] < RANK[parts[now].state]) then
				now = i
			end
		end
		current = now or #parts
	else
		for i, part in ipairs(parts) do
			if RANK[part.state] < RANK[parts[current].state] then
				current = i
			end
		end
	end
	local now, first = parts[current], parts[1]
	local row = { key = "q" .. first.questID, questID = now.questID, title = first.title, level = now.level,
		difficulty = now.difficulty, state = now.state, group = now.group, parts = parts, current = current,
		versions = kind == "versions" or nil, chain = kind == "chain" or nil }
	local sub = now.state ~= "locked" and now.sub or nil -- what comes before is on the card: no "Before:"
	if kind == "chain" and now.state ~= "done" then
		local part = L.DETAILS_QUEST_PART:format(now.step, parts[#parts].step)
		row.sub = sub and (part .. " · " .. sub) or part
	elseif kind == "versions" then
		local versions = L.DETAILS_QUEST_VERSIONS:format(#parts)
		row.sub = now.sub and (versions .. " · " .. now.sub) or versions
	else
		row.sub = now.sub
	end
	return row
end

function ResultDetails.DungeonQuestGroups(name, ctx)
	local known = ns.KnownQuests and ns.KnownQuests.InZone
	if not (known and type(name) == "string") then
		return nil
	end
	local list = known(name) or known((name:gsub("%s*%b()%s*$", ""))) or {}
	local rows, mine = {}, {}
	for _, quest in ipairs(list) do
		local part = partOf(quest, ctx)
		if part.group == "other" then -- not for the character: each on its own, there
			rows[#rows + 1] = rowOf({ part })
		else
			mine[#mine + 1] = part
		end
	end
	local found, alone = chains(mine, ctx)
	for _, chain in ipairs(found) do
		rows[#rows + 1] = rowOf(chain, "chain")
	end
	-- those nothing joins: one row each, or one for those with the same title
	local byTitle, titles = {}, {}
	for _, part in ipairs(alone) do
		if not byTitle[part.title] then
			byTitle[part.title] = {}
			titles[#titles + 1] = part.title
		end
		table.insert(byTitle[part.title], part)
	end
	for _, title in ipairs(titles) do
		local parts = byTitle[title]
		rows[#rows + 1] = rowOf(parts, #parts > 1 and "versions" or nil)
	end
	local byKey, groups = {}, {}
	for _, key in ipairs(ResultDetails.QUEST_GROUPS) do
		byKey[key] = {}
		groups[#groups + 1] = { key = key, rows = byKey[key] }
	end
	local done, total = 0, 0
	for _, row in ipairs(rows) do
		table.insert(byKey[row.group], row)
		if row.group ~= "other" then
			total = total + 1
			done = done + (row.group == "done" and 1 or 0)
		end
	end
	for _, group in ipairs(groups) do
		table.sort(group.rows, function(a, b)
			if (a.level or 0) ~= (b.level or 0) then
				return (a.level or 0) < (b.level or 0)
			end
			if a.title ~= b.title then
				return a.title < b.title
			end
			return a.questID < b.questID
		end)
	end
	return { done = done, total = total, groups = groups }
end

-- What an unfolded chain's part says (pure): "Part 1: in progress", "Part 2:
-- after part 1"; anything else, nothing
local PART_STATES = { ready = "DETAILS_PART_READY", progress = "DETAILS_PART_PROGRESS", done = "DETAILS_PART_DONE" }

function ResultDetails.PartLabel(row, i)
	local part = row.parts[i]
	if not row.chain then
		return nil
	end
	local now = row.parts[row.current]
	if part.state == "done" or part.step <= now.step then
		return L.DETAILS_PART:format(part.step, L[PART_STATES[part.state] or "DETAILS_PART_TAKE"])
	end
	return L.DETAILS_PART:format(part.step, L.DETAILS_PART_AFTER:format(part.step - 1))
end

-- Each state's icon (Daniel's, Media/cards/, white: tinted as his notes say),
-- on its plate (placa)
local CARDS = "Interface\\AddOns\\MapScout\\Media\\cards\\"
local function rgb(value)
	return { tonumber(value:sub(1, 2), 16) / 255, tonumber(value:sub(3, 4), 16) / 255, tonumber(value:sub(5, 6), 16) / 255 }
end
local GOLD, GREY = rgb("ffd21f"), rgb("b9b4ab")
ResultDetails.QUEST_STATUS = {
	ready = { image = CARDS .. "mision-para-entregar", color = GOLD },
	progress = { image = CARDS .. "mision-en-curso", color = GREY },
	take = { image = CARDS .. "mision-disponible", color = GOLD },
	["repeat"] = { image = CARDS .. "mision-disponible", color = rgb("6cc4ff") },
	hard = { image = CARDS .. "mision-calavera", color = rgb("ff7a5c") },
	locked = { image = CARDS .. "mision-bloqueada", color = GREY },
	done = { image = CARDS .. "mision-completada", color = rgb("7fd64a") },
	other = { image = CARDS .. "mision-no-disponible", color = GREY },
}
ResultDetails.PLATE = CARDS .. "placa"
ResultDetails.PART_NOW, ResultDetails.PART_NEXT = CARDS .. "parte-actual", CARDS .. "parte-siguiente" -- #754
ResultDetails.FOLD = { folded = CARDS .. "grupo-desplegar", open = CARDS .. "grupo-plegar", color = rgb("5a1c08") }

-- The level's colour on its dark box, by difficulty (Daniel's design: brighter
-- than the game's, for the dark box)
ResultDetails.LEVEL_INK = { impossible = rgb("ff7a5c"), verydifficult = rgb("ff9d45"), difficult = rgb("ffe04a"),
	standard = rgb("7fd64a"), trivial = rgb("b9b4ab") }

-- Whether a group of the card is folded: the player's choice this session,
-- else whether it starts folded
ResultDetails.folded = {}

function ResultDetails.IsFolded(key)
	local chosen = ResultDetails.folded[key]
	if chosen == nil then
		return ResultDetails.FOLDED[key] == true
	end
	return chosen
end

-- The rows the player unfolded this session (#754), by row key
ResultDetails.unfolded = {}

-- The card's "Quests" section of a dungeon: { note = "2 of 8 done", progress,
-- lines }: a header line per group ("Ready to turn in (1)", folding), its rows
-- unless folded; an unfolded row, its parts ({ part, current }, each opening
-- its quest card) and its buttons ({ buttons = { { kind = "map" | "share",
-- questID } } }). Pure, with DungeonQuestGroups' ctx.
function ResultDetails.DungeonQuestSection(name, ctx)
	local found = ResultDetails.DungeonQuestGroups(name, ctx)
	if not found then
		return { lines = {} }
	end
	local lines = {}
	for _, group in ipairs(found.groups) do
		if #group.rows > 0 then
			local folded = ResultDetails.IsFolded(group.key)
			lines[#lines + 1] = { text = L["DETAILS_QUESTS_" .. group.key:upper()]:format(#group.rows), group = group.key,
				folded = folded }
			if not folded then
				for _, row in ipairs(group.rows) do
					local open = ResultDetails.unfolded[row.key] == true
					lines[#lines + 1] = { text = row.title, sub = row.sub, unfold = row.key, open = open,
						status = ResultDetails.QUEST_STATUS[row.state],
						level = row.level and { text = tostring(row.level), color = ResultDetails.LEVEL_INK[row.difficulty] } }
					if open then
						if not row.chain then -- one quest, or versions nothing tells apart: what the one now asks
							local now = row.parts[row.current]
							if now.hint then
								lines[#lines + 1] = { part = true, plain = true, questID = now.questID, text = now.hint }
							end
						end
						for i, part in ipairs(row.chain and row.parts or {}) do
							local label = ResultDetails.PartLabel(row, i)
							-- under its label, its title when it isn't the row's (a chain of other quests), and what it asks
							local about = part.title ~= row.title and part.title or nil
							local sub = about and part.hint and (about .. " · " .. part.hint) or about or part.hint
							lines[#lines + 1] = { part = true, current = i == row.current, questID = part.questID,
								text = label or part.hint or row.title, sub = label and sub or nil }
						end
						lines[#lines + 1] = { buttons = { { kind = "card", questID = row.questID },
							{ kind = "share", questID = row.questID } } }
					end
				end
			end
		end
	end
	if #lines == 0 then
		return { lines = {} }
	end
	return { lines = lines, note = L.DETAILS_QUESTS_DONE_OF:format(found.done, found.total),
		progress = found.total > 0 and found.done / found.total or 0 }
end

local function inLogNow(questID)
	local log = C_QuestLog
	return log ~= nil and log.GetLogIndexForQuestID ~= nil and log.GetLogIndexForQuestID(questID) ~= nil
end

local function doneNow(questID)
	local log = C_QuestLog
	return log ~= nil and log.IsQuestFlaggedCompleted ~= nil and log.IsQuestFlaggedCompleted(questID) == true
end

-- What the game and the data know of a dungeon's quests now, for
-- DungeonQuestGroups (#753)
local function logInfo(questID)
	local log = C_QuestLog
	local index = log and log.GetLogIndexForQuestID and log.GetLogIndexForQuestID(questID)
	return index and log.GetInfo and log.GetInfo(index) or nil
end

-- The zone of a quest's giver (or ender) NPC, when known: its spot's zone
local function whoZone(questID, field)
	local who = ns.Lookups and ns.Lookups.Ask("questWho", questID)
	for _, npc in ipairs(who and who[field] or {}) do
		if npc.kind == "npc" then
			local spot = ns.Lookups.Ask("npcSpot", npc.id)
			local place = type(spot) == "table" and type(spot[1]) == "number" and ns.MapPlace(spot[1])
			if place then
				return place.zoneName or place.name
			end
		end
	end
	return nil
end

function ResultDetails.DungeonQuestContext()
	local level = UnitLevel and UnitLevel("player") or 1
	local gap = ns.QuestTrivialGap and ns.QuestTrivialGap() or 0
	local api = rawget(_G, "MapScoutAPI")
	return {
		inLog = inLogNow, done = doneNow, faction = UnitFactionGroup and UnitFactionGroup("player"),
		complete = function(questID)
			local log = C_QuestLog
			if log and log.IsComplete then
				return log.IsComplete(questID) == true
			end
			local info = logInfo(questID)
			return info ~= nil and info.isComplete == true
		end,
		objective = function(questID) -- the first one left
			local log = C_QuestLog
			for _, objective in ipairs(log and log.GetQuestObjectives and log.GetQuestObjectives(questID) or {}) do
				if not objective.finished and objective.text and objective.text ~= "" then
					return objective.text
				end
			end
			return nil
		end,
		difficulty = function(questLevel)
			return ns.QuestDifficulty(questLevel, nil, level, gap)
		end,
		giverZone = function(questID)
			return whoZone(questID, "givers")
		end,
		enderZone = function(questID)
			return whoZone(questID, "enders")
		end,
		blocked = function(questID)
			local why = ns.Lookups and ns.Lookups.Ask("questBlocked", questID)
			return type(why) == "table" and why or nil
		end,
		before = function(questID)
			local how = api and api.QuestHowToGet and api:QuestHowToGet(questID)
			local after = type(how) == "table" and how.after and how.after[1]
			return after and after.title or nil
		end,
		prev = function(questID) -- the quests before it, to join a chain (#754)
			local how = api and api.QuestHowToGet and api:QuestHowToGet(questID)
			local ids = {}
			for _, before in ipairs(type(how) == "table" and how.after or {}) do
				ids[#ids + 1] = before.questID
			end
			return ids
		end,
	}
end

-- An unfolded quest row's buttons (#754, #768): "See", its quest's card, and
-- "Share", with the group, while it is in the log and can be shared
local function questResult(questID)
	local item = ns.Index and ns.Index.Find and ns.Index.Find("knownquests:" .. questID)
	return item and { item = item } or { item = { provider = "knownquests", entry = { questID = questID } } }
end

function ResultDetails.QuestButton(kind, questID)
	if kind == "card" then
		return L.DETAILS_SEE, ns.QuestOpen and function()
			ns.QuestOpen.ShowInMapScout(questID)
		end or nil
	end
	local result = questResult(questID)
	local actions = ns.QuestActions
	local can = actions and actions.CanShare(result) and actions.ShareNow(result)
	return L.CARD_SHARE, can and function()
		actions.Share(result)
	end or nil
end

function ResultDetails.DropLines(npcID, all)
	local found, order, data = ResultDetails.Drops(npcID)
	local rows = namedItems(order, data)
	for _, row in ipairs(rows) do
		row.quest = found[row.id].quest or row.class == 12
	end
	table.sort(rows, function(a, b)
		if a.quest ~= b.quest then
			return a.quest
		end
		return a.name < b.name
	end)
	local Items = ns.Items
	return itemLines(rows, all, nil, function(row)
		return Items and Items.Rate and Items.Rate(found[row.id].row) or nil
	end)
end

-- What a vendor sells (#594): our recorded stock first (the items pack's
-- "vendor" sources of that NPC, with price and marks, only when that
-- category is loaded), else what a connector says it sells ("npcSells").
-- { ids, rows by item ID, the pack's data }
function ResultDetails.Sells(npcID)
	local ids, byItem = {}, {}
	local packs = ns.Packs
	local data = packs and packs.IsBuilt and packs.IsBuilt("items") and packs.Get("items")
	for itemID, item in pairs(data and data.items or {}) do
		for _, row in ipairs(item.sources or {}) do
			if row[1] == "vendor" and row[2] == npcID then
				ids[#ids + 1] = itemID
				byItem[itemID] = row
				break
			end
		end
	end
	if #ids == 0 then -- ours win: another source only for a vendor we haven't recorded
		local other = ns.Lookups and ns.Lookups.Ask("npcSells", npcID)
		for _, itemID in ipairs(type(other) == "table" and other or {}) do
			if type(itemID) == "number" and not byItem[itemID] then
				ids[#ids + 1] = itemID
				byItem[itemID] = false
			end
		end
	end
	return ids, byItem, data
end

-- A price in Daniel's coins (#769, Media/cards/moneda-*): "2[silver] 50[copper]"
-- (pure)
ResultDetails.COINS = { { 10000, "moneda-oro" }, { 100, "moneda-plata" }, { 1, "moneda-cobre" } }

function ResultDetails.Coins(copper)
	local parts = {}
	copper = math.floor(tonumber(copper) or 0)
	for _, coin in ipairs(ResultDetails.COINS) do
		local n = math.floor(copper / coin[1])
		copper = copper - n * coin[1]
		if n > 0 then
			parts[#parts + 1] = ("%d |T%s%s:14:14:0:0|t"):format(n, "Interface\\AddOns\\MapScout\\Media\\cards\\", coin[2])
		end
	end
	return table.concat(parts, " ")
end

-- What a vendor sells on its card (#769, Daniel's design docs/design/cards/09,
-- 10): two groups that fold, always available and limited stock, each item
-- with its icon in its quality's border, its name in its quality's colour,
-- its price in coins on the right ("5 for 2[silver]") and below when it is
-- sold only during a holiday or for tokens; by name. Nothing known yet: the
-- "don't know yet" line ({ unknown }). Lines, or {} when it isn't a vendor
-- we know of.
function ResultDetails.SellLines(npcID) -- every item: they fold in groups
	local ids, byItem, data = ResultDetails.Sells(npcID)
	local rows = namedItems(ids, data)
	table.sort(rows, function(a, b) return a.name < b.name end)
	local Items = ns.Items
	local groups = { always = {}, limited = {} }
	for _, row in ipairs(rows) do
		local vendor = byItem[row.id]
		table.insert(groups[vendor and vendor.limited and "limited" or "always"], row)
	end
	local lines = {}
	for _, key in ipairs({ "always", "limited" }) do
		local list = groups[key]
		if #list > 0 then
			local group = "sell_" .. key
			local folded = ResultDetails.IsFolded(group)
			lines[#lines + 1] = { text = L["DETAILS_SELLS_" .. key:upper()]:format(#list), group = group, folded = folded }
			if not folded then
				for _, line in ipairs(itemLines(list, true)) do
					local vendor = byItem[line.itemID]
					if vendor then
						local price = vendor.extended and nil or (vendor.price or 0) > 0 and ResultDetails.Coins(
							ns.Standing and ns.Standing.Price(vendor.price, npcID) or vendor.price) or nil
						if price and (vendor.quantity or 1) > 1 then
							price = L.ITEMS_PER:format(vendor.quantity, price)
						end
						line.rate, line.rateWidth = price, ResultDetails.PRICE_WIDTH
						local season = Items and Items.HolidayText and Items.HolidayText(data, vendor.holiday, GetLocale())
						line.sub = season or vendor.extended and L.ITEMS_TOKENS or nil
					end
					lines[#lines + 1] = line
				end
			end
		end
	end
	return lines
end

-- What a card says of a vendor or trainer we know nothing of yet (#769,
-- #770): "We don't know what it sells yet", how to record it, and a button to
-- turn on contributing while it is off
function ResultDetails.UnknownLine(what)
	local contribute = ns.Contribute
	local off = contribute and contribute.IsOn and not contribute.IsOn()
	return { unknown = true, text = L["DETAILS_UNKNOWN_" .. what], sub = L["DETAILS_UNKNOWN_" .. what .. "_HOW"],
		button = off and L.DETAILS_CONTRIBUTE_ON or nil }
end

-- The character's professions (#666): Core/Util.lua's ns.Professions
function ResultDetails.Professions()
	return ns.Professions()
end

-- The highest rank of each profession's rank (Apprentice 75, Journeyman
-- 150...), by the rank its trainers ask to learn it
ResultDetails.TIER_MAX = { [0] = 75, [50] = 150, [125] = 225, [200] = 300 }

-- Whether a class's spell (its ClassMask, 1 Warrior, 16 Priest...) is for a
-- class (its ID, 1-11); a spell for any class (no mask) is
function ResultDetails.ForClass(classes, classID)
	if not classes or classes == 0 or not classID then
		return true
	end
	return math.floor(classes / 2 ^ (classID - 1)) % 2 == 1
end

-- Whether the character knows a row of Teaches: the game says so
-- (IsPlayerSpell, which knows recipes too), or it is one of the ranks of a
-- profession they have, up to the highest they have (IsPlayerSpell doesn't
-- know those: Apprentice when Tailoring is at 88/150). Pure but for isKnown.
function ResultDetails.Knows(row, professions, isKnown)
	if isKnown and isKnown(row.id) == true then
		return true
	end
	local mine = row.tier and row.skill and professions[row.skill]
	local top = mine and ResultDetails.TIER_MAX[row.skillRank]
	return top ~= nil and mine.maxRank >= top
end

-- Why the character can't learn a row of Teaches yet, or nil (#666): its
-- level, else the profession's rank, from what was recorded. Pure:
-- professions as ResultDetails.Professions(), level the character's.
function ResultDetails.NotYet(row, level, professions)
	if row.level > 0 and row.level > level then
		return L.DETAILS_TEACHES_LEVEL:format(row.level)
	end
	if row.skillRank > 0 and row.skill then
		local mine = professions[row.skill]
		if not mine then
			return L.DETAILS_TEACHES_RANK:format(row.skillRank)
		end
		if mine.rank < row.skillRank then
			return L.DETAILS_TEACHES_SKILL:format(mine.name or "?", row.skillRank)
		end
	end
	return nil
end

-- What a trainer teaches (#594, #541): the spells pack's trainers rows of that
-- NPC, { id, name, rank, icon, level, skillRank, skill, tier, classes, cost,
-- known }, what the character doesn't know yet first (#666), by the level
-- they need, then name
function ResultDetails.Teaches(npcID)
	local packs = ns.Packs
	local data = packs and packs.IsBuilt and packs.IsBuilt("spells") and packs.Get("spells")
	local spell = rawget(_G, "C_Spell")
	local isKnown = rawget(_G, "IsPlayerSpell")
	local professions = ResultDetails.Professions()
	local rows = {}
	for spellID, info in pairs(data and data.spells or {}) do
		for _, row in ipairs(info.trainers or {}) do
			if row[1] == npcID then
				local name = spell and spell.GetSpellName and spell.GetSpellName(spellID)
				if name then
					local rank = spell.GetSpellSubtext and spell.GetSpellSubtext(spellID)
					local each = { id = spellID, name = name, rank = rank ~= "" and rank or nil,
						icon = spell.GetSpellTexture and spell.GetSpellTexture(spellID), level = row[2] or 0,
						skillRank = row[3] or 0, skill = info.skill, tier = info.tier, classes = info.classes,
						cost = row[4] or 0 }
					each.known = ResultDetails.Knows(each, professions, isKnown)
					rows[#rows + 1] = each
				end
				break
			end
		end
	end
	table.sort(rows, function(a, b)
		if a.known ~= b.known then
			return b.known
		end
		if a.level ~= b.level then
			return a.level < b.level
		end
		if a.name ~= b.name then
			return a.name < b.name
		end
		return a.id < b.id
	end)
	return rows, professions
end

-- The class a trainer teaches when it isn't the character's (#666): its
-- name, or "" when the game doesn't give it; nil when it is theirs, or the
-- trainer teaches anyone
function ResultDetails.OtherClass(rows, classID)
	local mask
	for _, row in ipairs(rows) do
		if not row.classes or row.classes == 0 or ResultDetails.ForClass(row.classes, classID) then
			return nil
		end
		mask = mask or row.classes
	end
	if not mask then
		return nil
	end
	for id = 1, 13 do
		if ResultDetails.ForClass(mask, id) then
			local getInfo = rawget(_G, "GetClassInfo")
			local name = getInfo and getInfo(id)
			return type(name) == "string" and name or ""
		end
	end
	return ""
end

local NOT_YET_COLOR = "|cff9e140a" -- the parchment's red (#666)
ResultDetails.PRICE_WIDTH = 80 -- a spell's price, on the right (#666)

-- What a trainer teaches, as the card's lines (#666): each its icon, its
-- name and below, small, whether the character knows it (green), or its
-- rank, the level it needs and why they can't learn it yet (red); its price
-- on the right.
-- A trainer of another class says so first, and shows no prices.
-- What a trainer teaches on its card (#770, Daniel's design
-- docs/design/cards/07, 08): groups that fold — what the character can learn
-- now (with what all of it costs), one per level it can be learned at ("At
-- level 30"), what needs something else (a profession's rank: its reason
-- below), what it knows (folded) — each spell its icon, its name with its
-- rank beside it and its cost in coins on the right. Another class's
-- trainer: a line saying whose, then every spell. Returns the lines and how
-- many spells (its section's "163 spells").

function ResultDetails.TeachLines(npcID)
	local rows, professions = ResultDetails.Teaches(npcID)
	local level = UnitLevel and UnitLevel("player") or 1
	local classID = UnitClass and select(3, UnitClass("player"))
	local other = ResultDetails.OtherClass(rows, classID)
	local lines = { count = #rows > 0 and #rows or nil }
	if #rows == 0 then
		return lines
	end
	local function cost(row)
		return ns.Standing and ns.Standing.Price(row.cost, npcID) or row.cost -- with their standing (#618)
	end
	local function lineOf(row, why)
		local line = { text = row.name .. (row.rank and row.rank ~= "" and ("  " .. RANK_INK .. row.rank .. "|r") or ""),
			icon = row.icon, search = row.name, spellID = row.id, sub = why }
		if not other and not row.known and row.cost > 0 then
			line.rate, line.rateWidth = ResultDetails.Coins(cost(row)), ResultDetails.PRICE_WIDTH
		end
		return line
	end
	-- the groups, in order: now, by level, needing something else, known
	local order, byKey, total = {}, {}, 0
	local function into(key, title, row, why)
		if not byKey[key] then
			byKey[key] = { key = key, title = title, rows = {} }
			order[#order + 1] = byKey[key]
		end
		table.insert(byKey[key].rows, { row = row, why = why })
	end
	if other then
		lines[#lines + 1] = other ~= "" and L.DETAILS_TEACHES_CLASS:format(other) or L.DETAILS_TEACHES_NOT_YOURS
		for _, row in ipairs(rows) do
			into("teach_all", L.DETAILS_TEACHES_ALL, row)
		end
	else
		local now, later, needs, known = {}, {}, {}, {}
		for _, row in ipairs(rows) do
			local notYet = ResultDetails.NotYet(row, level, professions)
			if row.known then
				known[#known + 1] = row
			elseif notYet and row.level > level then
				later[#later + 1] = row
			elseif notYet then
				needs[#needs + 1] = { row, notYet }
			else
				now[#now + 1] = row
				total = total + cost(row)
			end
		end
		for _, row in ipairs(now) do
			into("teach_now", L.DETAILS_TEACHES_NOW, row)
		end
		table.sort(later, function(a, b) return a.level < b.level end) -- stable enough: by name within, as given
		for _, row in ipairs(later) do
			into("teach_" .. row.level, L.DETAILS_TEACHES_AT:format(row.level), row)
		end
		for _, pair in ipairs(needs) do
			into("teach_needs", L.DETAILS_TEACHES_NEEDS, pair[1], NOT_YET_COLOR .. pair[2] .. "|r")
		end
		for _, row in ipairs(known) do
			into("teach_known", L.DETAILS_TEACHES_KNOWN_ALL, row)
		end
	end
	for _, group in ipairs(order) do
		local folded = ResultDetails.IsFolded(group.key)
		lines[#lines + 1] = { text = group.title:format(#group.rows), group = group.key, folded = folded,
			note = group.key == "teach_now" and total > 0 and ResultDetails.Coins(total) or nil } -- what all of it costs
		if not folded then
			for _, each in ipairs(group.rows) do
				lines[#lines + 1] = lineOf(each.row, each.why)
			end
		end
	end
	return lines
end

-- The quests of the log that ask to kill this creature (by its name, as the
-- recorder links them)
local function questLines(result)
	local Recorder, entry = ns.Recorder, result.item.entry
	if result.item.provider ~= "creatures" or not (Recorder and Recorder.KillObjectives) then
		return {}
	end
	local lines, seen = {}, {}
	for _, pair in ipairs(Recorder.QuestsKilling(Recorder.KillObjectives(), entry.name) or {}) do
		local questID = tonumber(pair:match("^(%d+):"))
		if questID and not seen[questID] then
			seen[questID] = true
			local title = C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(questID)
			lines[#lines + 1] = title or ("#" .. questID)
		end
	end
	return lines
end

-- Whether a pack the card reads is still on its way: its provider is on,
-- and it isn't built yet (#620)
function ResultDetails.Loading(packName)
	local packs, registry = ns.Packs, ns.Registry
	return registry ~= nil and registry.IsWanted ~= nil and registry.IsWanted(packName)
		and not (packs and packs.IsBuilt and packs.IsBuilt(packName))
end

-- The card of a result: { title, icon, what, kills, zones, zoneNote, notes,
-- sections = { { title, lines } }, origin }; a line is a text, or { text,
-- search = what a click searches for } or { text, more = true } ("Show N
-- more"). opts.allSources: every source, not the first MAX_SOURCES
function ResultDetails.Build(result, opts)
	local entry, creature = result.item.entry, result.item.provider == "creatures"
	local card = { title = entry.name, what = ns.SubtitlePrefix(entry) or ns.Subtitle(entry), sections = {}, notes = {} }
	local sources = sourceLines(entry, opts and opts.allSources)
	if result.item.provider == "items" or result.item.provider == "spells" then
		card.icon = entry.icon -- no model for an item or a spell: its icon
	end
	if creature and ns.Kills then
		local mine = ns.Kills.Of(entry.id)
		card.kills = ns.Kills.Text(mine, time(), entry.category == "rares" or entry.category == "worldbosses")
		card.killedYou = ns.Kills.KilledYouText and ns.Kills.KilledYouText(mine) -- #458
	end
	if #sources == 0 then -- an item's sources say where it is: its first point would mislead
		card.zones, card.zoneNote = ResultDetails.Zones(entry), zoneNote(entry)
	else
		card.zones = {}
	end
	-- a vein or herb: the skill it needs, coloured by the character's (#670)
	card.notes[#card.notes + 1] = ns.Gathering and ns.Gathering.SkillText and ns.Gathering.SkillText(entry, true)
	for _, line in ipairs(type(entry.details) == "table" and entry.details or {}) do
		card.notes[#card.notes + 1] = line
	end
	-- a provider's live lines (a book: whether you have it); a creature's are
	-- its kills, shown above
	local itemCard = result.item.provider == "items" and ns.Items ~= nil
	if not creature and not itemCard and type(entry.moreTooltip) == "function" then -- an item's: in its sections
		local into = collector()
		ns.API.SafeCall(entry.moreTooltip, into, entry)
		for _, line in ipairs(into.lines) do
			card.notes[#card.notes + 1] = line
		end
	end
	local function add(title, lines, extra) -- extra: { note, progress } (#753)
		if #lines > 0 then
			card.sections[#card.sections + 1] = { title = title, lines = lines, note = extra and extra.note,
				progress = extra and extra.progress }
		end
	end
	if itemCard then -- #768: where to get it (auction, farming spots, sources), who has it
		local level, gap = UnitLevel and UnitLevel("player") or 1, ns.QuestTrivialGap and ns.QuestTrivialGap() or 0
		local function difficulty(l)
			return ns.QuestDifficulty(l, nil, level, gap)
		end
		local spots = ns.Items.SpotsOf and ns.Items.SpotsOf(entry) or {}
		local auction = ns.Items.Auction and ns.Items.Auction(entry.id)
		local srcs = ns.SourcesOf and ns.SourcesOf(entry) or entry.sources
		add(L.DETAILS_SOURCES, ResultDetails.ItemWhereLines(type(srcs) == "table" and srcs or {}, spots, auction,
			difficulty, opts and opts.allSources))
		local owned, total = ResultDetails.ItemOwnerLines(ns.Items.Count and ns.Items.Count(entry.id))
		add(L.DETAILS_OWNED, owned)
		if total > 0 then
			card.what = L.DETAILS_YOU_HAVE:format(total) -- "You have 57", under its name
		end
		local quality = C_Item and C_Item.GetItemQualityByID and type(entry.id) == "number" and C_Item.GetItemQualityByID(entry.id)
		card.iconBorder = select(2, ResultDetails.QualityName("", quality)) -- its icon in its quality's border
	else
		add(L.DETAILS_SOURCES, sources)
	end
	add(L.DETAILS_QUESTS, questLines(result))
	if creature and type(entry.id) == "number" then
		local drops = ResultDetails.DropLines(entry.id, opts and opts.allSources)
		add(L.DETAILS_DROPS, drops, { note = drops.count and L.DETAILS_ITEMS_COUNT:format(drops.count) or nil })
	end
	if result.item.provider == "dungeons" and type(entry.instance) == "number" then -- #733
		local inside = ResultDetails.InsideLines(entry.instance, opts and opts.allSources)
		add(L.DETAILS_INSIDE, inside, { note = inside.count and L.DETAILS_ITEMS_COUNT:format(inside.count) or nil })
	end
	if result.item.provider == "dungeons" then -- its quests, in groups (#750, #753)
		local section = ResultDetails.DungeonQuestSection(entry.name, ResultDetails.DungeonQuestContext())
		add(L.DETAILS_DUNGEON_QUESTS, section.lines, section)
	end
	-- a service's or trainer's NPC (#594): what it sells and what it teaches;
	-- while that data is still being built (right after login), it says so
	-- and is drawn again when it is there (#620)
	-- (only for what it is likely to have: a trainer teaches, anyone else
	-- sells; a vendor's card said "Teaches: loading" and then nothing)
	local npc = not creature and ResultDetails.NpcOf(result)
	if npc then
		local trainer = result.item.provider == "trainers"
		for _, part in ipairs({ { L.DETAILS_SELLS, ResultDetails.SellLines, "items", not trainer },
			{ L.DETAILS_TEACHES, ResultDetails.TeachLines, "spells", trainer } }) do
			local lines = part[2](npc, opts and opts.allSources)
			if #lines == 0 and part[4] and ResultDetails.Loading(part[3]) then
				lines = { L.RESULTS_LOADING }
				card.loading = true
			elseif #lines == 0 and not trainer and part[4] and (entry.category == "vendor" or entry.kind == "vendor") then
				lines = { ResultDetails.UnknownLine("SELLS") } -- a vendor we haven't recorded (#769)
			elseif #lines == 0 and trainer and part[4] then
				lines = { ResultDetails.UnknownLine("TEACHES") } -- a trainer we haven't recorded (#770)
			end
			add(part[1], lines, lines.count and trainer and { note = L.DETAILS_TEACHES_COUNT:format(lines.count) } or nil)
		end
	end
	for _, section in ipairs(ns.Details and ns.Details.For(result) or {}) do
		add(section.title, section.lines)
	end
	local origin = ns.OriginText(entry)
	if origin then
		card.origin = L.PREVIEW_ORIGIN:format(origin)
	end
	return card
end

-- The card on screen ---------------------------------------------------------------
-- Drawn as the quest card (UI/QuestWindow.lua): parchment, frame, the bar
-- with "Back", the title and headings in the quest fonts. A creature shows
-- its 3D model (PlayerModel:SetCreature: only one the client knows, such as
-- one seen or killed; else no model), turned by dragging it.

local INK = { 0.18, 0.12, 0.06 } -- text on the parchment
local HEADER_INK = { 0, 0, 0 }
local PLACE_INK = { 0.42, 0.2, 0.04 }
local NOTE_INK = { 0.35, 0.3, 0.25 }
local KILLS_INK = { 0.5, 0.08, 0.04 } -- the kill count's badge
local SKULL = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
local KILLED_YOU_INK = { 0.22, 0.2, 0.3 } -- how many times it killed you
local KILLED_YOU_ICON = "Interface\\Icons\\Ability_Rogue_FeignDeath"
local TEXT_WIDTH = 270 -- the least; as wide as the card's scroll lets it (#754: fitWidth)
local MIN_TEXT_WIDTH = TEXT_WIDTH

local RATE_WIDTH = 44 -- the drop rate's column on the right (#625)
local MODEL_HEIGHT = 170
local ART = {
	background = "QuestDetailsBackgrounds",
	border = "QuestLog-frame",
	filigree = "QuestLog-frame-filigree",
	topBar = "QuestLog-reward-top-frame",
}

local frame, open = nil, false
-- The text's width for the card's scroll: its whole width but the margins
local function fitWidth()
	local scroll = frame and frame.Scroll and frame.Scroll:GetWidth() or 0
	TEXT_WIDTH = math.max(MIN_TEXT_WIDTH, math.floor(scroll - 20))
end
local strings = {} -- reused font strings
local buttons = {} -- reused click areas over lines
local ICON_SIZE = 40

local function clickButton(i)
	local button = buttons[i]
	if not button then
		button = CreateFrame("Button", nil, frame.Content)
		local glow = button:CreateTexture(nil, "HIGHLIGHT")
		glow:SetAllPoints()
		glow:SetColorTexture(0.55, 0.35, 0.1, 0.18)
		button:SetScript("OnClick", function(self)
			if self.onClick then
				self.onClick()
			end
		end)
		button:SetScript("OnEnter", function(self)
			-- a dropped item: the game's own tooltip of it, no hint (a click
			-- searching for it needs no words)
			if self.itemID then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				if GameTooltip.SetItemByID then
					GameTooltip:SetItemByID(self.itemID)
				else
					GameTooltip:SetHyperlink("item:" .. self.itemID)
				end
				GameTooltip:Show()
			elseif self.spellID then -- a spell a trainer teaches: the game's tooltip of it (#594)
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				if GameTooltip.SetSpellByID then
					GameTooltip:SetSpellByID(self.spellID)
				else
					GameTooltip:SetHyperlink("spell:" .. self.spellID)
				end
				GameTooltip:Show()
			elseif self.hint then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText(self.hint, 1, 1, 1)
				GameTooltip:Show()
			end
			if self.place and ns.Preview then -- a farming spot (#721): drawn on the map
				ns.Preview.Show(self.place)
			end
			if self.note then -- how often it drops (#625): its counts, last
				if not (self.itemID or self.spellID or self.hint) then
					GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				end
				for each in self.note:gmatch("[^\n]+") do
					GameTooltip:AddLine(each, 1, 0.82, 0, true)
				end
				GameTooltip:Show()
			end
		end)
		button:SetScript("OnLeave", function(self)
			GameTooltip:Hide()
			if self.place and ns.Preview then
				ns.Preview.Hide()
			end
		end)
		buttons[i] = button
	end
	return button
end

local function hasAtlas(name)
	return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
end

local function art(parent, layer, atlas, sublevel)
	local texture = parent:CreateTexture(nil, layer, nil, sublevel or 0)
	if hasAtlas(atlas) then
		texture:SetAtlas(atlas)
	else
		texture:Hide()
	end
	return texture
end

local LINE_ICON = 30 -- a line's own icon, as tall as its two rows (#666)
local lineIcons = {} -- reused

local function lineIcon(i)
	local icon = lineIcons[i]
	if not icon then
		icon = frame.Content:CreateTexture(nil, "ARTWORK")
		icon:SetSize(LINE_ICON, LINE_ICON)
		icon:SetTexCoord(0.07, 0.93, 0.07, 0.93) -- without the icon's own border
		lineIcons[i] = icon
	end
	return icon
end

-- Boxes on the card (#753): a row's status icon (a glyph or an image on a
-- dark square) and its level (its number on a dark box); and a section's
-- progress bar
local boxes, bars = {}, {}
local BOX_INK = { 0x1a / 255, 0x0f / 255, 0x07 / 255 } -- Daniel's design: #1a0f07
local BOX_EDGE = { 0x7d / 255, 0x5a / 255, 0x26 / 255 } -- a status icon's border, #7d5a26

local function box(i)
	local b = boxes[i]
	if not b then
		b = CreateFrame("Frame", nil, frame.Content)
		b.back = b:CreateTexture(nil, "BACKGROUND")
		b.back:SetAllPoints()
		b.back:SetColorTexture(BOX_INK[1], BOX_INK[2], BOX_INK[3], 1)
		b.edge = b:CreateTexture(nil, "BACKGROUND", nil, -1) -- 2 px around it, for a status icon
		b.edge:SetPoint("TOPLEFT", -2, 2)
		b.edge:SetPoint("BOTTOMRIGHT", 2, -2)
		b.edge:SetColorTexture(BOX_EDGE[1], BOX_EDGE[2], BOX_EDGE[3], 1)
		b.text = b:CreateFontString(nil, "ARTWORK")
		b.text:SetPoint("CENTER")
		b.image = b:CreateTexture(nil, "ARTWORK")
		b.image:SetPoint("TOPLEFT", 3, -3)
		b.image:SetPoint("BOTTOMRIGHT", -3, 3)
		boxes[i] = b
	end
	return b
end

-- The band behind an unfolded quest row, its parts and its buttons (#754:
-- Daniel's design, darker than the parchment while it is open)
local bands = {}

local function band(i)
	local b = bands[i]
	if not b then
		b = frame.Content:CreateTexture(nil, "BACKGROUND")
		b:SetColorTexture(0.36, 0.22, 0.08, 0.16)
		bands[i] = b
	end
	return b
end

-- The red buttons inside the card (#754: an unfolded quest's "See on the map", "Share")
local redButtons = {}

local function redButton(i)
	local b = redButtons[i]
	if not b then
		b = CreateFrame("Button", nil, frame.Content, "UIPanelButtonTemplate")
		b:SetHeight(22)
		redButtons[i] = b
	end
	return b
end

-- A group's fold button (#753): Daniel's plus and minus
local folds = {}
local FOLD_SIZE = 16

local function foldButton(i)
	local t = folds[i]
	if not t then
		t = frame.Content:CreateTexture(nil, "ARTWORK")
		t:SetSize(FOLD_SIZE, FOLD_SIZE)
		folds[i] = t
	end
	return t
end

local function bar(i)
	local b = bars[i]
	if not b then
		b = { back = frame.Content:CreateTexture(nil, "ARTWORK"), fill = frame.Content:CreateTexture(nil, "OVERLAY") }
		b.back:SetColorTexture(BOX_INK[1], BOX_INK[2], BOX_INK[3], 0.9)
		b.fill:SetColorTexture(0.86, 0.62, 0.12, 1)
		bars[i] = b
	end
	return b
end

local function text(i)
	local fs = strings[i]
	if not fs then
		fs = frame.Content:CreateFontString(nil, "ARTWORK")
		fs:SetJustifyH("LEFT")
		fs:SetWordWrap(true)
		strings[i] = fs
	end
	return fs
end

-- A creature's model, first in the scrolling part: the game draws no model
-- inside a scrolling frame, so it hangs over the card on a slot of the
-- content (frame.ModelSlot), follows it as it scrolls, and is cut where it
-- goes out of the scroll's sight (ResultDetails.ClipModel). The content's
-- y under it, or y when there is none.
local function showModel(result, y)
	local model = frame.Model
	local npc = ResultDetails.NpcOf(result) -- a creature's, or a service's or trainer's NPC (#594)
	model:Hide()
	frame.wantsModel = false
	if frame.noModel or not (model.SetCreature and npc) then
		return y
	end
	-- a new creature: unseen (alpha 0) until its own model is there: the
	-- game's look (display) has changed from the last creature's and the
	-- model is loaded. A creature the client hasn't loaded (or one asked for
	-- while hidden) would leave the last one's model there, and the game also
	-- says "loaded" for that one when shown again. The same creature drawn
	-- again (the card redrawn) stays as it is.
	local fresh = model.readyFor ~= npc
	if fresh then
		model.staleDisplay = ResultDetails.Display(model)
		model.readyFor, model.waitingFor = nil, npc
		model:SetAlpha(0)
		if model.ClearModel then
			model:ClearModel()
		end
	end
	local slot = frame.ModelSlot
	slot:ClearAllPoints()
	-- the card's whole width, not the text's: the model in its middle
	local width = frame.Scroll and frame.Scroll:GetWidth() or 0
	width = width > TEXT_WIDTH and width or TEXT_WIDTH + 20
	slot:SetPoint("TOPLEFT", frame.Content, "TOPLEFT", 0, y - 6)
	slot:SetSize(width, MODEL_HEIGHT)
	model:ClearAllPoints()
	model:SetAllPoints(slot)
	model:SetFrameStrata(frame:GetFrameStrata() or "HIGH")
	model:SetFrameLevel((frame:GetFrameLevel() or 0) + 20)
	frame.wantsModel = true
	model:Show()
	if fresh then -- asked for once shown: a hidden model may ignore it
		if not pcall(model.SetCreature, model, npc) then
			model.waitingFor = nil
			model:Hide()
			frame.wantsModel = false
			return y
		end
		model:SetFacing(0.4)
		if model.SetCamDistanceScale then
			model:SetCamDistanceScale(ResultDetails.MODEL_DISTANCE) -- a bit farther: the head isn't cut
		end
	end
	-- a creature the client doesn't know loads nothing: its place goes back.
	-- One not cached yet (the first time it is seen) takes a while: asked
	-- again every MODEL_WAIT seconds, MODEL_TRIES times, before giving up
	local shown, tries = result, 0
	local function check()
		if frame.result ~= shown or not model:IsShown() or model.readyFor == npc then
			return -- another card, closed, or loaded
		end
		local file = model.GetModelFileID and model:GetModelFileID()
		if file and ResultDetails.ModelReady(model) then
			return
		end
		tries = tries + 1
		if tries < ResultDetails.MODEL_TRIES then
			pcall(model.SetCreature, model, npc)
			C_Timer.After(ResultDetails.MODEL_WAIT, check)
		elseif frame.card then
			model:Hide()
			model.waitingFor = nil
			frame.wantsModel = false
			frame.noModel = true
			ResultDetails.Render(frame.result)
		end
	end
	C_Timer.After(ResultDetails.MODEL_WAIT, check)
	C_Timer.After(0, ResultDetails.ClipModel) -- once laid out
	return y - MODEL_HEIGHT - 10
end

-- The model's look (the game's display ID), or nil
function ResultDetails.Display(model)
	local ok, display = pcall(function()
		return model.GetDisplayInfo and model:GetDisplayInfo()
	end)
	return ok and display ~= 0 and display or nil
end

-- Its camera at MODEL_DISTANCE: when the model loads (loading puts the
-- game's camera back) and each time it is shown again (scrolled back into
-- sight, the card back: the game puts its camera back then too, untold, #599)
function ResultDetails.FitCamera(model)
	if not model.SetCamDistanceScale then
		return nil
	end
	local ok, file = pcall(function()
		return model.GetModelFileID and model:GetModelFileID()
	end)
	local scale = ok and file and ResultDetails.MODEL_DISTANCES[file] or ResultDetails.MODEL_DISTANCE
	model:SetCamDistanceScale(scale)
	return scale
end

-- The creature asked for has its own model (its look isn't the last
-- creature's): it shows. true when it does.
function ResultDetails.ModelReady(model)
	if not model.waitingFor then
		return model.readyFor ~= nil
	end
	local display = ResultDetails.Display(model)
	if display == nil or display == model.staleDisplay then
		return false -- still the last one's
	end
	model.readyFor, model.waitingFor = model.waitingFor, nil
	model:SetAlpha(1)
	return true
end

-- The model's part out of the scroll's sight is cut (its view insets, in
-- the screen's pixels), and it hides once all of it is out. While cut it
-- takes no mouse: its frame still covers the cut part ("Back", the bar).
function ResultDetails.ClipModel()
	local model, slot, scroll = frame and frame.Model, frame and frame.ModelSlot, frame and frame.Scroll
	if not (model and slot and scroll and frame.wantsModel and frame:IsShown()) then
		return
	end
	local top, bottom = slot:GetTop(), slot:GetBottom()
	local viewTop, viewBottom = scroll:GetTop(), scroll:GetBottom()
	if not (top and bottom and viewTop and viewBottom) then
		return
	end
	local over, under = math.max(0, top - viewTop), math.max(0, viewBottom - bottom)
	if over + under >= top - bottom then
		model:Hide()
		return
	end
	model:Show()
	local cut = over + under > 0
	model:EnableMouse(not cut)
	if model.EnableMouseWheel then
		model:EnableMouseWheel(not cut)
	end
	if model.SetViewInsets then
		local _, height = (rawget(_G, "GetPhysicalScreenSize") or function() return 0, 768 end)()
		local scale = (slot:GetEffectiveScale() or 1) * ((height and height > 0) and height / 768 or 1)
		pcall(model.SetViewInsets, model, 0, 0, over * scale, under * scale)
	end
end

-- One line of the card: a font string in parent at y; the y under it
local function place(fs, parent, x, y, value, font, fallback, color, gap)
	fs:SetFontObject(rawget(_G, font) or fallback)
	fs:SetTextColor(color[1], color[2], color[3])
	fs:SetWidth(TEXT_WIDTH)
	fs:SetJustifyH("LEFT")
	fs:ClearAllPoints()
	y = y - (gap or 3)
	fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	fs:SetText(value)
	fs:Show()
	return y - (fs:GetStringHeight() or 12)
end

function ResultDetails.Render(result)
	ResultDetails.waiting = nil
	local card = ResultDetails.Build(result, { allSources = frame.allSources })
	frame.card, frame.result = card, result
	-- a dropped item's name not loaded yet: drawn again when it comes (#560)
	frame:UnregisterEvent("GET_ITEM_INFO_RECEIVED")
	if ResultDetails.waiting then
		frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
		frame:SetScript("OnEvent", function(self, _, itemID, success)
			if success == false and itemID then
				ResultDetails.missing[itemID] = true -- the game hasn't it: drawn again without it
			end
			if self.redraw then
				return
			end
			self.redraw = true
			C_Timer.After(0.2, function()
				self.redraw = nil
				if self:IsShown() and self.result then
					ResultDetails.Render(self.result)
				end
			end)
		end)
	end
	-- the header, fixed: (an item's icon) title, what it is, the model
	local x = 15
	frame.Icon:SetShown(card.icon ~= nil)
	if card.icon then
		frame.Icon:SetTexture(card.icon)
		x = 22 + ICON_SIZE + 12
	end
	-- an item's icon in its quality's border, a thin dark one around it (#768)
	local border = card.icon and card.iconBorder
	frame.IconBorder:SetShown(border ~= nil)
	frame.IconEdge:SetShown(border ~= nil)
	if border then
		frame.IconBorder:SetColorTexture(border[1], border[2], border[3], 1)
	end
	local top = place(frame.Title, frame, x, -48, card.title, "QuestTitleFont", "GameFontNormalLarge", HEADER_INK, 0)
	if card.what then
		top = place(frame.What, frame, x, top, card.what, "QuestFontNormalSmall", "GameFontNormalSmall", INK, 3)
	else
		frame.What:Hide()
	end
	if card.icon then
		top = math.min(top, -52 - ICON_SIZE - 4)
	end
	-- the result's actions at the bottom (UI/CardActions.lua)
	local actions = ns.CardActions and ns.CardActions.Layout(frame, result) or 0
	frame.Origin:Hide() -- where its data comes from: the text's last line (below)
	frame.Scroll:ClearAllPoints()
	frame.Scroll:SetPoint("TOPLEFT", 5, top - 4)
	frame.Scroll:SetPoint("BOTTOMRIGHT", -15, actions > 0 and actions or 8)
	fitWidth() -- the text as wide as the scroll is now
	-- the rest, scrolling: the model first (a creature's)
	local n, y, clicks, icons = 0, 0, 0, 0
	local function put(value, font, fallback, color, gap, indent)
		n = n + 1
		y = place(text(n), frame.Content, 10 + (indent or 0), y, value, font, fallback, color, gap)
		return strings[n]
	end
	-- a line a click acts on (a source searched for, "Show N more"), or a
	-- dropped item, with its tooltip (itemID)
	local function clickable(fs, onClick, hint, itemID, spellID, note, wider, bottom)
		clicks = clicks + 1
		local button = clickButton(clicks)
		button:ClearAllPoints()
		button:SetPoint("TOPLEFT", fs, "TOPLEFT", -4, 2)
		button:SetPoint("BOTTOMRIGHT", bottom or fs, "BOTTOMRIGHT", 4 + (wider or 0), -2)
		button.onClick, button.hint, button.itemID, button.spellID = onClick, hint, itemID, spellID
		button.note = note -- a drop rate's counts, below the rest (#625)
		button.place = nil
		button:Show()
		return button
	end
	-- a line's text narrower, leaving room for the drop rate's column and
	-- its icon (width: both)
	local function narrow(fs, width)
		local before = fs:GetStringHeight() or 12
		fs:SetWidth(TEXT_WIDTH - width)
		y = y + before - (fs:GetStringHeight() or 12)
	end
	-- a line's drop rate (#625): right-aligned in its own column, as wide as
	-- it needs up to its width; placed later in the middle of the line's
	-- rows. The column and its width.
	local function rateColumn(line)
		n = n + 1
		local column = text(n)
		column:SetFontObject(rawget(_G, "QuestFont") or "GameFontHighlight")
		local ink = line.rateFew and NOTE_INK or PLACE_INK
		column:SetTextColor(ink[1], ink[2], ink[3])
		local most = line.rateWidth or RATE_WIDTH
		column:SetWidth(most)
		column:SetJustifyH("RIGHT")
		column:SetText(line.rate)
		local width = math.min(most, math.ceil((column:GetStringWidth() or most) + 8))
		column:SetWidth(width)
		column:Show()
		return column, width
	end
	if #card.zones > 0 then
		-- "Continent › Zone", from the bigger to the smaller, right under what it is,
		-- with no heading (Daniel's design, #753): each opens its map
		for _, zone in ipairs(card.zones) do
			local parts = {}
			if zone.continent then
				parts[1] = { zone.continent, zone.continentID }
			end
			parts[#parts + 1] = { zone.zone, zone.zoneID }
			local last
			for i, part in ipairs(parts) do
				if last then
					local across = put(" › ", "QuestFont", "GameFontHighlight", NOTE_INK, 0)
					across:SetWidth((across:GetStringWidth() or 10) + 2)
					across:ClearAllPoints()
					across:SetPoint("TOPLEFT", last, "TOPRIGHT", 0, 0)
					y = y + (across:GetStringHeight() or 12) -- the same line: put went down
					last = across
				end
				local fs = put(part[1], "QuestFont", "GameFontHighlight", PLACE_INK, i == 1 and 4 or 0)
				fs:SetWidth(math.min(TEXT_WIDTH, (fs:GetStringWidth() or 0) + 2))
				if last then
					fs:ClearAllPoints()
					fs:SetPoint("TOPLEFT", last, "TOPRIGHT", 0, 0)
					y = y + (fs:GetStringHeight() or 12)
				end
				local mapID = part[2]
				if mapID then
					clickable(fs, function()
						ResultDetails.OpenMap(mapID)
					end, L.DETAILS_MAP_HINT)
				end
				last = fs
			end
		end
		if card.zoneNote then
			put(card.zoneNote, "QuestFontNormalSmall", "GameFontNormalSmall", NOTE_INK, 4)
		end
	end
	-- the creature's model, under where it is (Daniel's design, docs/design/cards/07, 09)
	y = showModel(result, y - (#card.zones > 0 and 6 or 0))
	-- the kill badges, side by side: how many you killed, how many times it killed you
	local left, row = 10, 0
	for _, pair in ipairs({ { frame.Kills, card.kills }, { frame.KilledYou, card.killedYou } }) do
		local badge, value = pair[1], pair[2]
		if value then
			badge:ClearAllPoints()
			badge:SetPoint("TOPLEFT", frame.Content, "TOPLEFT", left, y - 12)
			badge.Text:SetText(value)
			local width = math.min(TEXT_WIDTH, (badge.Text:GetStringWidth() or 100) + 44)
			badge:SetWidth(width)
			badge:Show()
			left, row = left + width + 6, badge:GetHeight()
		else
			badge:Hide()
		end
	end
	if row > 0 then
		y = y - 12 - row
	end
	for i, note in ipairs(card.notes) do
		put(note, "QuestFont", "GameFontHighlight", INK, i == 1 and 12 or 3)
	end
	local boxCount, barCount, foldCount, redCount, bandCount = 0, 0, 0, 0, 0
	local openTop -- the top of an unfolded row, for its band
	for _, section in ipairs(card.sections) do
		local heading = put(section.title, "QuestTitleFont", "GameFontNormalLarge", HEADER_INK, 18)
		if section.note then -- on the right of its title: "2 of 8 done" (#753)
			n = n + 1
			local note = text(n)
			note:SetFontObject(rawget(_G, "QuestFont") or "GameFontHighlight")
			note:SetTextColor(INK[1], INK[2], INK[3])
			note:SetWidth(TEXT_WIDTH)
			note:SetJustifyH("RIGHT")
			note:ClearAllPoints()
			note:SetPoint("BOTTOMRIGHT", heading, "BOTTOMRIGHT", 0, 2)
			note:SetText(section.note)
			note:Show()
		end
		if section.progress then -- and a bar under it
			barCount = barCount + 1
			local b = bar(barCount)
			y = y - 6
			b.back:ClearAllPoints()
			b.back:SetPoint("TOPLEFT", frame.Content, "TOPLEFT", 10, y)
			b.back:SetSize(TEXT_WIDTH, 8)
			b.back:Show()
			b.fill:ClearAllPoints()
			b.fill:SetPoint("TOPLEFT", b.back, "TOPLEFT", 1, -1)
			b.fill:SetSize(math.max(1, (TEXT_WIDTH - 2) * section.progress), 6)
			b.fill:SetShown(section.progress > 0)
			y = y - 8
		end
		for _, line in ipairs(section.lines) do
			if type(line) == "table" and line.group then -- a group that folds: [–] Ready to turn in (1) (#753)
				local lineTop = y - 8
				local fs = put(line.text, "QuestFont", "GameFontHighlight", PLACE_INK, 8, FOLD_SIZE + 6)
				foldCount = foldCount + 1
				local fold = foldButton(foldCount)
				fold:SetTexture(line.folded and ResultDetails.FOLD.folded or ResultDetails.FOLD.open)
				fold:SetAlpha(1)
				fold:SetVertexColor(ResultDetails.FOLD.color[1], ResultDetails.FOLD.color[2], ResultDetails.FOLD.color[3])
				fold:ClearAllPoints()
				fold:SetPoint("LEFT", frame.Content, "TOPLEFT", 10, (lineTop + y) / 2)
				fold:Show()
				if line.note then -- on the group's right: what all of it costs (#770)
					n = n + 1
					local note = text(n)
					note:SetFontObject(rawget(_G, "QuestFont") or "GameFontHighlight")
					note:SetTextColor(INK[1], INK[2], INK[3])
					note:SetWidth(TEXT_WIDTH)
					note:SetJustifyH("RIGHT")
					note:ClearAllPoints()
					note:SetPoint("RIGHT", frame.Content, "TOPLEFT", 10 + TEXT_WIDTH, (lineTop + y) / 2)
					note:SetText(line.note)
					note:Show()
					-- the group's title leaves it room
					fs:SetWidth(math.max(40, TEXT_WIDTH - FOLD_SIZE - 6 - (note:GetStringWidth() or 0) - 10))
				end
				local key = line.group
				clickable(fs, function()
					ResultDetails.folded[key] = not ResultDetails.IsFolded(key)
					ResultDetails.Render(frame.result)
				end)
			elseif type(line) == "table" and line.buttons then -- an unfolded quest's buttons, side by side (#754)
				local bx, btop = 10 + LINE_ICON + 6, y - 6
				for _, spec in ipairs(line.buttons) do
					local label, onClick = ResultDetails.QuestButton(spec.kind, spec.questID)
					redCount = redCount + 1
					local b = redButton(redCount)
					b:SetText(label)
					b:SetWidth((b:GetFontString() and b:GetFontString():GetStringWidth() or 80) + 28)
					b:ClearAllPoints()
					b:SetPoint("TOPLEFT", frame.Content, "TOPLEFT", bx, btop)
					b:SetEnabled(onClick ~= nil)
					b:SetScript("OnClick", onClick)
					b:Show()
					bx = bx + b:GetWidth() + 6
				end
				y = btop - 22 - 8
				if openTop then -- the unfolded row's band, from its top to under its buttons
					bandCount = bandCount + 1
					local b = band(bandCount)
					b:ClearAllPoints()
					b:SetPoint("TOPLEFT", frame.Content, "TOPLEFT", 4, openTop + 4)
					b:SetPoint("BOTTOMRIGHT", frame.Content, "TOPLEFT", 16 + TEXT_WIDTH, y + 2)
					b:Show()
					openTop = nil
				end
			elseif type(line) == "table" and line.unknown then -- nothing known yet: "?", how to record it, a button (#769)
				local lineTop = y - 6
				local indent = LINE_ICON + 6
				local fs = put(line.text, "QuestFont", "GameFontHighlight", INK, 6, indent)
				narrow(fs, indent)
				local last = put(line.sub, "QuestFontNormalSmall", "GameFontNormalSmall", NOTE_INK, 2, indent)
				narrow(last, indent)
				boxCount = boxCount + 1
				local b = box(boxCount)
				b.edge:Hide()
				b.text:Hide()
				b.back:SetTexture(ResultDetails.PLATE)
				b.back:SetVertexColor(1, 1, 1, 1)
				b.image:SetTexture(ResultDetails.QUEST_STATUS.progress.image) -- Daniel's "?", grey
				local c = ResultDetails.QUEST_STATUS.progress.color
				b.image:SetVertexColor(c[1], c[2], c[3])
				b.image:SetTexCoord(0, 1, 0, 1)
				b.image:ClearAllPoints()
				b.image:SetPoint("TOPLEFT", 3, -3)
				b.image:SetPoint("BOTTOMRIGHT", -3, 3)
				b.image:Show()
				b:SetSize(LINE_ICON - 6, LINE_ICON - 6)
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", frame.Content, "TOPLEFT", 12, lineTop)
				b:Show()
				if line.button then
					redCount = redCount + 1
					local button = redButton(redCount)
					button:SetText(line.button)
					button:SetWidth((button:GetFontString() and button:GetFontString():GetStringWidth() or 120) + 28)
					button:ClearAllPoints()
					button:SetPoint("TOPLEFT", frame.Content, "TOPLEFT", 10 + indent, y - 8)
					button:SetEnabled(true)
					button:SetScript("OnClick", function()
						if ns.Contribute and ns.Contribute.SetOn then
							ns.Contribute.SetOn(true)
						end
						ResultDetails.Render(frame.result)
					end)
					button:Show()
					y = y - 8 - 22
				end
				y = math.min(y, lineTop - LINE_ICON) - 4
			elseif type(line) == "table" and line.part then -- a part of an unfolded quest: its diamond (#754)
				local lineTop = y - 8 -- each part apart from the one before (Daniel's design)
				-- a chain's part after its diamond; one quest's text, plain, under its title
				local indent = LINE_ICON + 6 + (line.plain and 0 or FOLD_SIZE + 8)
				local fs = put(line.text, "QuestFont", "GameFontHighlight", line.plain and NOTE_INK or INK, 8, indent)
				narrow(fs, indent) -- as wide as there is room: its height, measured again
				local last = fs
				if line.sub then
					last = put(line.sub, "QuestFont", "GameFontHighlight", NOTE_INK, 1, indent)
					narrow(last, indent)
				end
				if not line.plain then
					foldCount = foldCount + 1
					local diamond = foldButton(foldCount)
					diamond:SetTexture(line.current and ResultDetails.PART_NOW or ResultDetails.PART_NEXT)
					diamond:SetAlpha(1)
					diamond:SetVertexColor(1, 1, 1)
					diamond:ClearAllPoints()
					diamond:SetPoint("TOPLEFT", frame.Content, "TOPLEFT", 10 + LINE_ICON + 6, lineTop - 1)
					diamond:Show()
				end
				local questID = line.questID
				if ns.QuestOpen then
					clickable(fs, function()
						ns.QuestOpen.ShowInMapScout(questID)
					end, L.DETAILS_QUEST_HINT, nil, nil, nil, nil, last)
				end
			elseif type(line) == "table" then
				local lineTop = y - 4
				local column, rateWidth
				if line.rate then
					column, rateWidth = rateColumn(line)
				end
				local levelBox -- its level on the right, in its difficulty's colour (#753)
				if line.level then
					boxCount = boxCount + 1
					levelBox = box(boxCount)
					levelBox.text:SetFontObject(rawget(_G, "QuestFont") or "GameFontHighlight")
					levelBox.text:SetText(line.level.text)
					local c = line.level.color or { 1, 0.82, 0 }
					levelBox.text:SetTextColor(c[1], c[2], c[3])
					levelBox.text:Show()
					levelBox.image:Hide()
					levelBox.edge:Hide() -- the level's box has none
					levelBox.back:SetColorTexture(BOX_INK[1], BOX_INK[2], BOX_INK[3], 1)
					levelBox:SetSize(ResultDetails.LEVEL_BOX, 22) -- always as wide: "9-11" or "26" (Daniel's design)
					rateWidth = (rateWidth or 0) + levelBox:GetWidth() + 6
				end
				if line.owner then -- its bags and bank on the right (#768): their room
					rateWidth = (rateWidth or 0) + ResultDetails.OWNER_WIDTH
				end
				-- a spell's icon, big on the left of its rows (#666); a quest's status (#753); an item's (#767)
				local indent = (line.icon or line.status or line.item) and LINE_ICON + 6 or 0
				if line.inGroup then -- a row of a group: under its title, past its fold button (#768)
					indent = indent + FOLD_SIZE + 6
				end
				local room = (rateWidth or 0) + indent
				local fs = put(line.text, "QuestFont", "GameFontHighlight", line.more and PLACE_INK or INK, 4, indent)
				if room > 0 then
					narrow(fs, room)
				end
				local last = fs
				if line.sub then -- what it is, small and soft below its name ("Level 5–7")
					last = put(line.sub, "QuestFontNormalSmall", "GameFontNormalSmall", NOTE_INK, 1, indent)
					if room > 0 then
						narrow(last, room)
					end
				end
				-- beside an icon, its text in the middle of it, one line or more (Daniel's design, #767);
				-- a row with a level box, as tall as it and a little apart; a character's, apart too (#768)
				local tall = (line.icon or line.status or line.item) and LINE_ICON or line.level and 28
					or line.owner and 24 or 0
				local high = lineTop - y
				if tall > high then
					local down = math.floor((tall - high) / 2 + 0.5)
					for _, each in ipairs(last ~= fs and { fs, last } or { fs }) do
						local point, relative, relativePoint, px, py = each:GetPoint(1)
						each:ClearAllPoints()
						each:SetPoint(point, relative, relativePoint, px, py - down)
					end
					y = lineTop - tall
				end
				if line.icon then
					y = math.min(y, lineTop - LINE_ICON)
					icons = icons + 1
					local icon = lineIcon(icons)
					icon:ClearAllPoints()
					icon:SetPoint("LEFT", frame.Content, "TOPLEFT", 10, (lineTop + y) / 2)
					icon:SetTexture(line.icon)
					icon:Show()
				end
				if line.item then -- its icon in a border of its quality's colour, a thin dark one around it (#767)
					y = math.min(y, lineTop - LINE_ICON)
					boxCount = boxCount + 1
					local b = box(boxCount)
					b.edge:SetColorTexture(BOX_INK[1], BOX_INK[2], BOX_INK[3], 1)
					b.edge:Show()
					b.text:Hide()
					local c = line.item.border
					b.back:SetColorTexture(c[1], c[2], c[3], 1)
					b.image:SetTexture(line.item.icon)
					b.image:SetTexCoord(0.07, 0.93, 0.07, 0.93)
					b.image:ClearAllPoints() -- its quality's border, thin: 2 px
					b.image:SetPoint("TOPLEFT", 2, -2)
					b.image:SetPoint("BOTTOMRIGHT", -2, 2)
					b.image:SetVertexColor(1, 1, 1)
					b.image:Show()
					b:SetSize(LINE_ICON - 4, LINE_ICON - 4)
					b:ClearAllPoints()
					b:SetPoint("LEFT", frame.Content, "TOPLEFT", 10, (lineTop + y) / 2)
					b:Show()
				end
				if line.status then -- a dark square with its glyph or image
					y = math.min(y, lineTop - LINE_ICON)
					boxCount = boxCount + 1
					local b = box(boxCount)
					b.edge:Hide()
					b.back:SetTexture(ResultDetails.PLATE) -- its plate, with its border
					b.image:SetTexCoord(0, 1, 0, 1) -- the whole image (a box may have shown an item's)
					b.image:ClearAllPoints()
					b.image:SetPoint("TOPLEFT", 3, -3)
					b.image:SetPoint("BOTTOMRIGHT", -3, 3)
					b.back:SetVertexColor(1, 1, 1, 1)
					b:SetSize(LINE_ICON - 6, LINE_ICON - 6)
					b:ClearAllPoints()
					b:SetPoint("LEFT", frame.Content, "TOPLEFT", 12, (lineTop + y) / 2)
					local status, c = line.status, line.status.color
					b.text:SetShown(status.glyph ~= nil)
					b.image:SetShown(status.image ~= nil)
					if status.glyph then
						b.text:SetFontObject(rawget(_G, "QuestTitleFont") or "GameFontNormalLarge")
						b.text:SetText(status.glyph)
						b.text:SetTextColor(c[1], c[2], c[3])
					else
						b.image:SetTexture(status.image)
						b.image:SetVertexColor(c and c[1] or 1, c and c[2] or 1, c and c[3] or 1)
					end
					b:Show()
				end
				if line.owner then -- [bags] n   [bank] n, each number at its column's right
					local middle = (lineTop + y) / 2
					for i, held in ipairs({ { "bolsas", line.owner.bags }, { "banco", line.owner.bank } }) do
						local right = 10 + TEXT_WIDTH - (2 - i) * ResultDetails.OWNER_COLUMN
						n = n + 1
						local count = text(n)
						count:SetFontObject(rawget(_G, "QuestFont") or "GameFontHighlight")
						count:SetTextColor(INK[1], INK[2], INK[3])
						count:SetWidth(30)
						count:SetJustifyH("RIGHT")
						count:ClearAllPoints()
						count:SetPoint("RIGHT", frame.Content, "TOPLEFT", right, middle)
						count:SetText(held[2])
						count:Show()
						foldCount = foldCount + 1
						local icon = foldButton(foldCount)
						icon:SetTexture("Interface\\AddOns\\MapScout\\Media\\cards\\" .. held[1])
						icon:SetVertexColor(1, 1, 1)
						icon:SetAlpha(held[2] > 0 and 1 or ResultDetails.OWNER_FADED)
						icon:ClearAllPoints()
						icon:SetPoint("RIGHT", frame.Content, "TOPLEFT", right - 34, middle)
						icon:Show()
					end
				end
				if levelBox then
					levelBox:ClearAllPoints()
					levelBox:SetPoint("RIGHT", frame.Content, "TOPLEFT", 10 + TEXT_WIDTH, (lineTop + y) / 2)
					levelBox:Show()
				end
				if column then
					column:ClearAllPoints()
					column:SetPoint("RIGHT", frame.Content, "TOPLEFT", 10 + TEXT_WIDTH - (levelBox and levelBox:GetWidth() + 6 or 0),
						(lineTop + y) / 2)
				end
				if line.more then
					clickable(fs, function()
						frame.allSources = true
						ResultDetails.Render(frame.result)
					end)
				elseif line.place then -- a farming spot (#721): drawn on hover, gone to on a click
					local spot = line.place
					local hit = clickable(fs, function()
						ResultDetails.GoToPlace(spot)
					end, L.DETAILS_FARM_HINT, nil, nil, line.rateNote, rateWidth, last)
					hit.place = spot
					if indent > 0 then -- a row of its group: the whole row lights up, as the sources' (#768)
						hit:ClearAllPoints()
						hit:SetPoint("TOPLEFT", frame.Content, "TOPLEFT", 6, lineTop + 3)
						hit:SetPoint("BOTTOMRIGHT", frame.Content, "TOPLEFT", 14 + TEXT_WIDTH, y - 3)
					end
				elseif line.unfold then -- a dungeon's quest row: unfolds its parts and buttons (#754)
					local key = line.unfold
					if line.open then
						openTop = lineTop
					end
					local whole = clickable(fs, function()
						ResultDetails.unfolded[key] = not ResultDetails.unfolded[key] or nil
						ResultDetails.Render(frame.result)
					end)
					-- the whole row lights up, its icon and its level too (Daniel's design)
					whole:ClearAllPoints()
					whole:SetPoint("TOPLEFT", frame.Content, "TOPLEFT", 6, lineTop + 3)
					whole:SetPoint("BOTTOMRIGHT", frame.Content, "TOPLEFT", 14 + TEXT_WIDTH, y - 3)
				elseif line.questID and ns.QuestOpen then -- a dungeon's quest: its card (#750)
					local questID = line.questID
					clickable(fs, function()
						ns.QuestOpen.ShowInMapScout(questID)
					end, L.DETAILS_QUEST_HINT, nil, nil, nil, nil, last)
				elseif line.search or line.itemID or line.spellID then
					local name, sourceID, itemID = line.search, line.source, line.itemID
					local hit = clickable(fs, name and function()
						-- an item's source, or an item: its own card when we have it (#768), else a search for it
						if not (sourceID and ResultDetails.OpenSource(sourceID) or itemID and ResultDetails.OpenItem(itemID)) then
							ResultDetails.Search(name)
						end
					end or nil, not (line.itemID or line.spellID) and L.DETAILS_SEARCH_HINT or nil, line.itemID,
						line.spellID, line.rateNote, rateWidth, last)
					if indent > 0 then -- a row with its icon: the whole row lights up, the icon too (#767)
						hit:ClearAllPoints()
						hit:SetPoint("TOPLEFT", frame.Content, "TOPLEFT", 6, lineTop + 3)
						hit:SetPoint("BOTTOMRIGHT", frame.Content, "TOPLEFT", 14 + TEXT_WIDTH, y - 3)
					end
				end
			else
				put(line, "QuestFont", "GameFontHighlight", INK, 4)
			end
		end
	end
	if card.origin then -- the last line, small and soft, as the quest card's
		put(card.origin, "QuestFontNormalSmall", "GameFontNormalSmall", NOTE_INK, 14)
	end
	for i = n + 1, #strings do
		strings[i]:Hide()
	end
	for i = clicks + 1, #buttons do
		buttons[i]:Hide()
	end
	for i = icons + 1, #lineIcons do
		lineIcons[i]:Hide()
	end
	for i = boxCount + 1, #boxes do
		boxes[i]:Hide()
	end
	for i = bandCount + 1, #bands do
		bands[i]:Hide()
	end
	for i = redCount + 1, #redButtons do
		redButtons[i]:Hide()
	end
	for i = foldCount + 1, #folds do
		folds[i]:Hide()
	end
	for i = barCount + 1, #bars do
		bars[i].back:Hide()
		bars[i].fill:Hide()
	end
	frame.Content:SetSize(TEXT_WIDTH + 20, math.max(1, -y + 10))
end

local function closed()
	if not open then
		return
	end
	open = false
	ns.SidePanel.DetailsClosed()
end

local function build()
	frame = CreateFrame("Frame", "MapScoutResultDetails", ns.SidePanel.Frame())
	ns.SearchBar.Raise(frame, ResultDetails.LEVEL)
	frame:EnableMouse(true)
	frame:Hide()
	tinsert(UISpecialFrames, "MapScoutResultDetails") -- Escape closes it

	local background = art(frame, "BACKGROUND", ART.background)
	background:SetAllPoints()
	background:SetTexCoord(0, 1, 0, 0.884)
	if not hasAtlas(ART.background) then
		background:SetColorTexture(0.87, 0.80, 0.64)
		background:Show()
	end
	local border = CreateFrame("Frame", nil, frame)
	border:SetPoint("TOPLEFT", -3, 4)
	border:SetPoint("BOTTOMRIGHT", 3, -3)
	border:SetFrameLevel(frame:GetFrameLevel() + 5)
	art(border, "BORDER", ART.border):SetAllPoints()
	local filigree = art(border, "ARTWORK", ART.filigree)
	filigree:SetSize(48, 19)
	filigree:SetPoint("TOP", 0, 1)
	local top = art(frame, "BORDER", ART.topBar)
	top:SetPoint("TOPLEFT")
	top:SetPoint("TOPRIGHT", -1, 0)
	top:SetHeight(51)

	local back = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	back:SetSize(90, 22)
	back:SetPoint("TOPLEFT", 11, -11)
	back:SetText(L.QUEST_WINDOW_BACK)
	back:SetScript("OnClick", ResultDetails.Close)

	local ok, scroll = pcall(CreateFrame, "ScrollFrame", nil, frame, "ScrollFrameTemplate")
	local thin = ok and scroll ~= nil
	if not thin then
		scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
	end
	scroll:SetPoint("TOPLEFT", 5, -43)
	scroll:SetPoint("BOTTOMRIGHT", -15, 8)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(TEXT_WIDTH + 20, 1)
	scroll:SetScrollChild(content)
	frame.Scroll, frame.Content = scroll, content
	frame.ModelSlot = CreateFrame("Frame", nil, content) -- where the model hangs (showModel)
	scroll:HookScript("OnVerticalScroll", function()
		ResultDetails.ClipModel()
	end)
	if scroll.ScrollBar then
		scroll.ScrollBar:ClearAllPoints()
		local x, y = thin and 6 or -4, thin and 0 or 16
		scroll.ScrollBar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", x, -y)
		scroll.ScrollBar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", x, y)
	end

	-- where its data comes from, at the bottom right
	local origin = frame:CreateFontString(nil, "ARTWORK")
	origin:SetFontObject("GameFontDisableSmall")
	origin:SetTextColor(NOTE_INK[1], NOTE_INK[2], NOTE_INK[3])
	origin:SetJustifyH("RIGHT")
	origin:SetPoint("BOTTOMRIGHT", -18, 12)
	frame.Origin = origin
	-- the kill counts: badges with their icon
	local function badgeOf(ink, texture)
		local badge = CreateFrame("Frame", nil, content)
		badge:SetSize(TEXT_WIDTH, 28)
		local fill = badge:CreateTexture(nil, "BACKGROUND")
		fill:SetAllPoints()
		fill:SetColorTexture(ink[1], ink[2], ink[3], 0.12)
		local edge = badge:CreateTexture(nil, "BORDER")
		edge:SetColorTexture(ink[1], ink[2], ink[3], 0.8)
		edge:SetPoint("TOPLEFT")
		edge:SetPoint("BOTTOMLEFT")
		edge:SetWidth(3)
		local mark = badge:CreateTexture(nil, "ARTWORK")
		mark:SetTexture(texture)
		mark:SetSize(18, 18)
		mark:SetPoint("LEFT", 10, 0)
		badge.Text = badge:CreateFontString(nil, "ARTWORK")
		badge.Text:SetFontObject(rawget(_G, "QuestFont") or "GameFontHighlight")
		badge.Text:SetTextColor(ink[1], ink[2], ink[3])
		badge.Text:SetPoint("LEFT", mark, "RIGHT", 8, 0)
		badge:Hide()
		return badge
	end
	frame.Kills = badgeOf(KILLS_INK, SKULL)
	frame.KilledYou = badgeOf(KILLED_YOU_INK, KILLED_YOU_ICON)
	local icon = frame:CreateTexture(nil, "ARTWORK")
	icon:SetSize(ICON_SIZE, ICON_SIZE)
	icon:SetPoint("TOPLEFT", 22, -52) -- a margin from the card's corner (Daniel's design, #768)
	icon:Hide()
	frame.Icon = icon
	frame.IconBorder = frame:CreateTexture(nil, "BORDER") -- its quality's (#768)
	frame.IconBorder:SetPoint("TOPLEFT", icon, "TOPLEFT", -2, 2)
	frame.IconBorder:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 2, -2)
	frame.IconEdge = frame:CreateTexture(nil, "BACKGROUND")
	frame.IconEdge:SetPoint("TOPLEFT", icon, "TOPLEFT", -4, 4)
	frame.IconEdge:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 4, -4)
	frame.IconEdge:SetColorTexture(0x1a / 255, 0x0f / 255, 0x07 / 255, 1)
	frame.Title = frame:CreateFontString(nil, "ARTWORK")
	frame.What = frame:CreateFontString(nil, "ARTWORK")
	for _, fs in ipairs({ frame.Title, frame.What }) do
		fs:SetJustifyH("LEFT")
		fs:SetWordWrap(true)
	end
	-- the creature's model, turned by dragging it. On the screen, not in the
	-- map: the game draws no 3D model inside the world map's frames. It is
	-- placed over the card and shown and hidden with it.
	local made, model = pcall(CreateFrame, "PlayerModel", nil, UIParent)
	if not (made and model) then
		model = CreateFrame("Frame", nil, UIParent) -- no models in this client: never shown
	end
	model:SetFrameStrata(frame:GetFrameStrata() or "HIGH")
	model:SetFrameLevel((frame:GetFrameLevel() or 0) + 20)
	model:Hide()
	model:EnableMouse(true)
	model:SetScript("OnMouseDown", function(self)
		self.dragX = GetCursorPosition()
	end)
	if model.SetCamDistanceScale then
		model:SetScript("OnModelLoaded", function(self)
			ResultDetails.FitCamera(self)
			ResultDetails.ModelReady(self)
		end)
		-- shown again (scrolled back into sight, the card back): the game puts
		-- its camera back without telling (no OnModelLoaded): now and once drawn (#599)
		model:HookScript("OnShow", function(self)
			ResultDetails.FitCamera(self)
			C_Timer.After(0, function()
				if self:IsShown() then
					ResultDetails.FitCamera(self)
				end
			end)
		end)
	end
	model:SetScript("OnMouseUp", function(self)
		self.dragX = nil
	end)
	model:SetScript("OnUpdate", function(self)
		if self.dragX and self.GetFacing then
			local x = GetCursorPosition()
			self:SetFacing(self:GetFacing() + (x - self.dragX) / 80)
			self.dragX = x
		end
	end)
	frame.Model = model
	-- the wheel over the model scrolls the card, as over the text
	if model.EnableMouseWheel then
		model:EnableMouseWheel(true)
		model:SetScript("OnMouseWheel", function(_, delta)
			local onWheel = scroll:GetScript("OnMouseWheel")
			if onWheel then
				onWheel(scroll, delta)
			else
				local range = scroll:GetVerticalScrollRange() or 0
				scroll:SetVerticalScroll(math.max(0, math.min(range, (scroll:GetVerticalScroll() or 0) - delta * 30)))
			end
		end)
	end

	frame:SetScript("OnShow", function()
		if frame.wantsModel then
			model:Show() -- its side panel came back
		end
	end)
	frame:SetScript("OnHide", function(self)
		model:Hide() -- with the card, also when only its side panel hides
		if not self:IsShown() then
			closed() -- Escape, "Back" (not its side panel hiding: then it is still open)
		end
	end)
	ns.Map.Listen(function(what)
		if what == "hidden" then
			ResultDetails.Close()
		end
	end)
end

-- A source row of an item that is a creature (Cabeza de Ivar: Ivar el
-- Hediondo) opens the creature's own card: its model, kills and zones.
-- One of a creature's points in the list ("42.6, 30.4") opens the
-- creature's card too: the point has no ID, no model nor drops (#561)
function ResultDetails.Resolve(result)
	local entry = result and result.item and result.item.entry
	local parent = result and result.parent
	if entry and parent and parent.item and parent.item.provider == "creatures" and entry.kind == nil then
		return parent
	end
	if not (entry and parent and (entry.kind == "npc" or entry.kind == "vendor")) then
		return result
	end
	-- a vendor's: its service's card (what it sells), else its creature's
	local npc = tonumber(tostring(entry.id or ""):match("(%d+)$"))
	local find = npc and ns.Index and ns.Index.Find
	local keys = entry.kind == "vendor" and { "services:vendor:", "creatures:" } or { "creatures:" }
	for _, key in ipairs(find and keys or {}) do
		local item = find(key .. npc)
		if item then
			return { item = item }
		end
	end
	return result
end

function ResultDetails.Open(result)
	result = ResultDetails.Resolve(result)
	if ns.QuestWindow and ns.QuestWindow.IsShown() then
		ns.QuestWindow.Close() -- one card at a time
	end
	local body = ns.SidePanel.ShowDetails()
	if not frame then
		build()
	end
	open = true
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", body, "TOPLEFT")
	frame:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT")
	frame:Show()
	frame.noModel, frame.allSources = nil, nil
	ResultDetails.Render(result)
	frame.Scroll:SetVerticalScroll(0)
	return true
end

-- A click on a source: the card closes and the search box looks for it
function ResultDetails.Search(name)
	ResultDetails.Close()
	if ns.Results and ns.Results.UseSuggestion then
		ns.Results.UseSuggestion({ text = name })
	end
end

-- A zone or continent of its "Locations": the world map opens it (the card
-- stays: it is beside the map, not over it)
function ResultDetails.OpenMap(mapID)
	if mapID and WorldMapFrame and WorldMapFrame.SetMapID and WorldMapFrame:GetMapID() ~= mapID then
		WorldMapFrame:SetMapID(mapID)
	end
end

-- An item's card (#768), when the index has it; false otherwise
function ResultDetails.OpenItem(itemID)
	local item = ns.Index and ns.Index.Find and ns.Index.Find("items:" .. tostring(itemID))
	if item then
		ResultDetails.Open({ item = item })
		return true
	end
	return false
end

-- An item's source's card (#768): its creature's, or its vendor's ("itemID:kind:id");
-- false when the index has neither
function ResultDetails.OpenSource(sourceID)
	local kind, id = tostring(sourceID):match("^%d+:(%a+):(%d+)$")
	local find = ns.Index and ns.Index.Find
	if not (kind and find) then
		return false
	end
	local keys = kind == "vendor" and { "services:vendor:" .. id, "creatures:" .. id }
		or kind == "npc" and { "creatures:" .. id } or {}
	for _, key in ipairs(keys) do
		local item = find(key)
		if item then
			ResultDetails.Open({ item = item })
			return true
		end
	end
	return false
end

function ResultDetails.Close()
	if frame then
		frame:Hide()
		closed()
	end
end

function ResultDetails.IsShown()
	return open
end

-- "Show details" in the menu of every result that isn't a quest
local function isQuest(result)
	local entry = result and result.item and result.item.entry
	return entry ~= nil and type(entry.questID) == "number"
end

ns.Menu.Add({
	id = "details",
	order = 15,
	text = L.MENU_QUEST_DETAILS,
	IsAvailable = function(result)
		return result ~= nil and result.item ~= nil and not isQuest(result)
	end,
	OnClick = ResultDetails.Open,
})

-- A card that said "Still loading…" is drawn again once the items or spells
-- it waited for are there (#620)
local function redrawLoading(what, id)
	if (what == "entries" or what == "toggled") and (id == "items" or id == "spells") and open and frame
		and frame.card and frame.card.loading and frame.result then
		C_Timer.After(0, function()
			if open and frame.card and frame.card.loading and frame.result then
				ResultDetails.Render(frame.result)
			end
		end)
	end
end
if ns.Registry and ns.Registry.Listen then
	ns.Registry.Listen(redrawLoading)
end
