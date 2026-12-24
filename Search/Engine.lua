-- MapScout: the search engine.
-- Engine.Search(query) scores the indexed entries of the enabled providers
-- against a parsed query (Search/Query.lua) and returns the best ones.
--
-- Each typed word must match a word of the entry's name or keywords:
--   exact word > word starts with it > word contains it   (name beats keywords)
-- A typed word of 1 or 2 letters only matches words that start with it ("v"
-- finds "Ventormenta", not "Cueva"): almost everything contains a letter, and
-- the best results start with it anyway.
-- plus bonuses when the whole name is the text or starts with it, and the
-- entry's weight. A text that is one of the player's aliases puts its result first,
-- and the player's favorites go before everything else that matches (not a typo
-- match, though: a favorite must match the text for real).
-- Typos: only when the normal match finds few results, words of 4+ letters
-- may have a missing, extra or swapped letter (from 8 letters, up to two, also
-- a wrong one); the first letter must always be right.
-- A search from scratch only checks the items with a word that can match its
-- longest typed word (Index.Lookup), not every item (#347).
-- Narrowing: when the text only grows ("ven" -> "vent") and nothing changed in
-- the index, only the previous matches are checked again; the matches of the
-- last few texts are kept, so deleting letters ("vent" -> "ven") narrows too.
-- Ties keep a stable order: shorter name, then alphabetical, then key.
-- In the open map, results go nearest first instead, whatever their score:
-- favorites first and typo matches last (Engine.NearestFirst, #447).

local _, ns = ...
local L = ns.L

local Engine = {}
ns.Engine = Engine

Engine.DEFAULT_MAX = 50
Engine.FUZZY_WHEN_FEWER_THAN = 5 -- typo pass only when the normal one finds fewer
Engine.SHORT_WORD = 2 -- typed words this long or shorter: only words starting with them
Engine.NEAREST_TIES = 500 -- open map: how many more tied results are measured to keep the nearest
Engine.FULL_SCAN = false -- true: as before #347, every item checked and scored (tests compare both ways)

local LEVEL = { exact = 40, prefix = 30, contains = 15 }
local KEYWORD_PENALTY = 5
local FUZZY_LEVEL = 8
local BONUS_SAME_NAME, BONUS_NAME_PREFIX, BONUS_NAME_CONTAINS = 200, 100, 30
local WEIGHT_POINTS = 20
local ALIAS_SCORE = 100000
local FAVORITE_SCORE = 1000000 -- above an alias (favorites > aliases > text)
Engine.FAVORITE_SCORE = FAVORITE_SCORE

-- Typo distance ----------------------------------------------------------------

-- Edit distance between two words (insert, delete, change, swap two letters),
-- giving up as soon as it is over max. Returns the distance or max + 1.
-- noChange: a letter changed into another counts as two (a missing one plus
-- an extra one), so with max 1 only missing, extra or swapped letters fit.
function Engine.Distance(a, b, max, noChange)
	local la, lb = #a, #b
	if math.abs(la - lb) > max then
		return max + 1
	end
	local previous, current, beforePrevious = {}, {}, {}
	for j = 0, lb do
		previous[j] = j
	end
	for i = 1, la do
		current[0] = i
		local rowMin = i
		local ca = a:byte(i)
		for j = 1, lb do
			local cb = b:byte(j)
			local cost = (ca == cb) and 0 or (noChange and 2 or 1)
			local value = math.min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
			if i > 1 and j > 1 and ca == b:byte(j - 1) and a:byte(i - 1) == cb then
				value = math.min(value, beforePrevious[j - 2] + 1)
			end
			current[j] = value
			if value < rowMin then
				rowMin = value
			end
		end
		if rowMin > max then
			return max + 1
		end
		beforePrevious, previous, current = previous, current, beforePrevious
	end
	return previous[lb]
end

local function allowedTypos(word)
	if word:find("^%d+$") then
		return 0 -- a typo in a number means nothing (and numbers rarely repeat)
	elseif #word >= 8 then
		return 2
	elseif #word >= 4 then
		return 1
	end
	return 0
end

-- Matching -------------------------------------------------------------------

-- Best level of one typed word against a list of words (0: no match).
-- Hot path: plain loops and one find per word, no new strings.
local EXACT, PREFIX, CONTAINS = LEVEL.exact, LEVEL.prefix, LEVEL.contains
local find, byte = string.find, string.byte

-- (words[from..to]: an item's name words or its keyword words, #417)
local function wordLevel(word, words, prefixOnly, from, to)
	local best = 0
	-- a word of 1 or 2 letters that must start a word: compared letter by
	-- letter, without looking through the whole word (#347)
	local short = prefixOnly and #word <= 2
	local b1, b2 = byte(word, 1, 2)
	for i = from, to do
		local candidate = words[i]
		if candidate == word then
			return EXACT
		end
		if best < PREFIX then
			if short then
				local c1, c2 = byte(candidate, 1, 2)
				if c1 == b1 and (b2 == nil or c2 == b2) then
					best = PREFIX
				end
			else
				local at = find(candidate, word, 1, true)
				if at == 1 then
					best = PREFIX
				elseif at and not prefixOnly then
					best = CONTAINS
				end
			end
		end
	end
	return best
end

-- Whether a list of words has this very word
local function hasWord(words, word, from, to)
	for i = from, to do
		if words[i] == word then
			return true
		end
	end
	return false
end

-- Words repeat a lot across entries ("de", "banco"...): during one search,
-- each pair of words is compared only once. Reset by Engine.Search.
local closeCache = {}

-- Typos accepted: the first letter always right; short words (4 to 7 letters)
-- only a missing, extra or swapped letter ("posda", "psoada" -> "posada", but
-- not "posada" -> "pesadas"); from 8 letters, up to two of any kind.
Engine.SHORT_TYPO_WORD = 8 -- shorter words: no letter changed into another

local function isClose(word, candidate, max)
	if word:byte(1) ~= candidate:byte(1) then
		return false -- also: a word with letters is never a typo of a number
	end
	local known = closeCache[word]
	if not known then
		known = {}
		closeCache[word] = known
	end
	local close = known[candidate]
	if close == nil then
		-- the whole word, or its start (a typo while still typing it)
		local noChange = #word < Engine.SHORT_TYPO_WORD
		close = Engine.Distance(word, candidate, max, noChange) <= max
			or (#candidate > #word and Engine.Distance(word, candidate:sub(1, #word), max, noChange) <= max)
		known[candidate] = close
	end
	return close
end

local function fuzzyLevel(word, words, from, to)
	local max = allowedTypos(word)
	if max == 0 then
		return 0
	end
	for i = from, to do
		if isClose(word, words[i], max) then
			return FUZZY_LEVEL
		end
	end
	return 0
end

-- Score of an item for the typed words, or nil if some word doesn't match.
local function score(item, query, fuzzy)
	local total = 0
	local words = query.words
	local all, names = item.words, item.nameCount -- name words, then keyword words (#417)
	local count = #all
	local hasKeywords = count > names
	local short = Engine.SHORT_WORD
	for w = 1, #words do
		local word = words[w]
		local prefixOnly = #word <= short
		local level = wordLevel(word, all, prefixOnly, 1, names)
		if level >= PREFIX and level < EXACT and hasKeywords then
			-- the name starts with it: only an exact keyword is better (#347)
			if hasWord(all, word, names + 1, count) then
				level = EXACT - KEYWORD_PENALTY
			end
		elseif level < EXACT and hasKeywords then
			local keywordLevel = wordLevel(word, all, prefixOnly, names + 1, count) - KEYWORD_PENALTY
			if keywordLevel > level then
				level = keywordLevel
			end
		end
		if level == 0 and fuzzy then
			level = fuzzyLevel(word, all, 1, count)
		end
		if level == 0 then
			return nil
		end
		total = total + level
	end
	local text = query.text
	if item.name == text then
		total = total + BONUS_SAME_NAME
	elseif find(item.name, text, 1, true) == 1 then
		total = total + BONUS_NAME_PREFIX
	elseif #query.words > 1 and item.name:find(text, 1, true) then
		total = total + BONUS_NAME_CONTAINS
	end
	return total + ns.Index.Weight(item) * WEIGHT_POINTS
end

-- An NPC found both as a creature and as a service or trainer is listed
-- once, as the latter (#99: "Coira Riflelargo" as a vendor and as a
-- creature). The same: the very same name (normalized) and within NPC_YARDS
-- of the creature's places. A search of creatures alone keeps it.
Engine.NPC_YARDS = 30
local NPC_PROVIDERS = { services = true, trainers = true }

function Engine.DropTwiceListedNPCs(results)
	local npcs -- normalized name -> { entry, ... } of the services and trainers found
	for _, result in ipairs(results) do
		local item = result.item
		if item and NPC_PROVIDERS[item.provider] and item.name and item.entry.mapID then
			npcs = npcs or {}
			local list = npcs[item.name] or {}
			npcs[item.name] = list
			list[#list + 1] = item.entry
		end
	end
	if not npcs then
		return
	end
	local kept = 0
	for i = 1, #results do
		local result = results[i]
		local item = result.item
		local drop = false
		if item and item.provider == "creatures" and npcs[item.name] then
			local places = ns.PlacesOf(item.entry) or ns.PointsAsSpots(item.entry.points)
			for _, npc in ipairs(npcs[item.name]) do
				local yards
				if places then
					yards = select(4, ns.NearestSpot(places, npc.mapID, npc.x, npc.y))
				end
				if not yards and item.entry.mapID then
					yards = ns.Yards(item.entry.mapID, item.entry.x, item.entry.y, npc.mapID, npc.x, npc.y)
				end
				if yards and yards <= Engine.NPC_YARDS then
					drop = true
					break
				end
			end
		end
		if not drop then
			kept = kept + 1
			results[kept] = result
		end
	end
	for i = kept + 1, #results do
		results[i] = nil
	end
end

-- Candidates -----------------------------------------------------------------

local candidates -- below

-- Items of the enabled providers, limited by the query's @ filters, without
-- the categories the player turned off.
-- The list is kept for the next search with the same @ filters until the index
-- changes (Index.version also goes up when categories are turned on or off):
-- typing never builds it again, and builds no garbage. Callers must not change it.
local candidatesCache = {} -- filtersKey -> list (for one Index.version)
local candidatesVersion

-- What the query's @ filters ask for: nil (everything), or providerID -> true
-- (whole provider) or { categoryID = true }
local function wantedBy(query)
	local wanted
	if #query.filters > 0 then
		wanted = {}
		for _, filter in ipairs(query.filters) do
			if not filter.category then
				wanted[filter.provider] = true
			elseif wanted[filter.provider] ~= true then
				wanted[filter.provider] = wanted[filter.provider] or {}
				wanted[filter.provider][filter.category] = true
			end
		end
	end
	return wanted
end

-- Whether an item of a provider the filters want (want) is a candidate: in a
-- wanted category, and not in one the player turned off
local function allowed(item, want)
	local category = item.entry.category
	return (want == true or category and want[category])
		and (not category or ns.Registry.IsCategoryEnabled(item.provider, category)) and true or false
end

local function buildCandidates(query)
	local wanted = wantedBy(query)
	local items = {}
	for _, record in ipairs(ns.Registry.List()) do
		local want = not wanted or wanted[record.id]
		if want and record.enabled then
			for _, item in ipairs(ns.Index.Items(record.id)) do
				if allowed(item, want) then
					items[#items + 1] = item
				end
			end
		end
	end
	return items
end

-- The items found through the index (lookup(ids, keep): Index.Lookup or
-- Index.LookupClose), of the providers and categories the query wants
local function filtered(query, lookup)
	local wanted, ids, wants = wantedBy(query), {}, {}
	for _, record in ipairs(ns.Registry.List()) do
		local want = not wanted or wanted[record.id]
		if want and record.enabled then
			ids[#ids + 1] = record.id
			wants[record.id] = want
		end
	end
	local items, checked = {}, {} -- checked: provider -> category -> allowed, once per search
	lookup(ids, function(item)
		local provider, category = item.provider, item.entry.category or false
		local known = checked[provider]
		if not known then
			known = {}
			checked[provider] = known
		end
		local ok = known[category]
		if ok == nil then
			ok = allowed(item, wants[provider])
			known[category] = ok
		end
		if ok then
			items[#items + 1] = item
		end
	end)
	return items
end

-- The candidates of a search from scratch: only those with a word that can
-- match the longest typed word (the fewest items), from the index's words.
-- The same items as candidates(query) whose text has that word, in another
-- order (the results don't depend on it: ties have a fixed order).
local function lookedUp(query)
	local word
	for _, each in ipairs(query.words) do
		if not word or #each > #word then
			word = each
		end
	end
	if not word or Engine.FULL_SCAN then
		return candidates(query)
	end
	return filtered(query, function(ids, keep)
		ns.Index.Lookup(word, #word <= Engine.SHORT_WORD, ids, keep)
	end)
end

-- What the typo pass looks at (#502): an item it can find has, for the
-- longest typed word that allows typos, a word that matches it (as the
-- normal pass) or one close to it, so only those are looked at (from the
-- index's different words), not every item. nil: every item (no such word).
local function typoPool(query)
	local word
	for _, each in ipairs(query.words) do
		if allowedTypos(each) > 0 and (not word or #each > #word) then
			word = each
		end
	end
	if not word or Engine.FULL_SCAN then
		return nil
	end
	local max = allowedTypos(word)
	return filtered(query, function(ids, keep)
		local seen = {}
		local function once(item)
			if not seen[item] then
				seen[item] = true
				keep(item)
			end
		end
		-- the word inside one of its words (4+ letters: anywhere, as wordLevel)
		ns.Index.Lookup(word, false, ids, once)
		-- or one close to it: a typo keeps the first letter (isClose)
		ns.Index.LookupClose(word:sub(1, 1), function(candidate)
			return isClose(word, candidate, max)
		end, ids, once)
	end)
end

local filtersKey

function candidates(query)
	if candidatesVersion ~= ns.Index.version then
		candidatesCache, candidatesVersion = {}, ns.Index.version
	end
	local key = filtersKey(query)
	local items = candidatesCache[key]
	if not items then
		items = buildCandidates(query)
		if not ns.Index.Missed() then -- a list without the parts not built yet is not kept
			candidatesCache[key] = items
		end
	end
	return items
end

-- Words that name sources (#384) ----------------------------------------------

Engine.SOURCE_ITEMS = 100 -- most items whose sources one search works out
Engine.SOURCE_NAME_WORD = 3 -- the words that name the item: one at least this long

-- Whether every word is the start of a word of the source's name or of the
-- zones it is in
-- A source's name and zones as searched, made once per source (#509: a
-- creature that drops hundreds of items is one source table shared by all
-- of them, and a source never changes; each zone once, not per area)
local sourceTexts = setmetatable({}, { __mode = "k" })

local function sourceText(source)
	local text = sourceTexts[source]
	if text then
		return text
	end
	local parts, seen = { "", ns.Normalize(source.name or "") }, {}
	for _, place in ipairs(ns.SourcePlaces(source)) do
		local where = ns.MapPlace(ns.AreaMap(place))
		local zone = where and where.zoneName
		if zone and not seen[zone] then
			seen[zone] = true
			parts[#parts + 1] = ns.Normalize(zone)
		end
	end
	text = table.concat(parts, " ")
	sourceTexts[source] = text
	return text
end

local function sourceHas(source, words)
	local text = sourceText(source)
	for _, word in ipairs(words) do
		if not text:find(" " .. word, 1, true) then
			return false
		end
	end
	return true
end
Engine.SourceHas = sourceHas

-- Items with sources (an item's: what it drops from) the main pass left out
-- because some typed words are not in them: kept when the other words find
-- the item (one of them long enough: not "de") and these name one of its
-- sources or its zone ("madeja de lino die": a creature "Diente..." drops
-- it). Returns { [item] = { the words for its sources } }, or nil; the list
-- shows only the sources they name (UI/Results.lua).
-- Where each item of a list of candidates is (for one list: weak keys), so a
-- smaller pool can keep their order
local positions = setmetatable({}, { __mode = "k" })

local function positionsOf(list)
	local known = positions[list]
	if not known then
		known = {}
		for i = 1, #list do
			known[list[i]] = i
		end
		positions[list] = known
	end
	return known
end

-- What the source pass looks at (#509): an item it can find has a typed word
-- of SOURCE_NAME_WORD letters or more in its words, so only those are taken
-- from the index (Index.Lookup), not every candidate; in the candidates'
-- order, as the pass works out the sources of at most SOURCE_ITEMS of them.
function Engine.SourcePool(query)
	if Engine.FULL_SCAN then
		return candidates(query)
	end
	local long = {}
	for _, word in ipairs(query.words) do
		if #word >= Engine.SOURCE_NAME_WORD then
			long[#long + 1] = word
		end
	end
	if #long == 0 then
		return {}
	end
	local pool = filtered(query, function(ids, keep)
		local seen = {}
		for _, word in ipairs(long) do
			ns.Index.Lookup(word, #word <= Engine.SHORT_WORD, ids, function(item)
				if not seen[item] then
					seen[item] = true
					keep(item)
				end
			end)
		end
	end)
	local at = positionsOf(candidates(query))
	table.sort(pool, function(a, b)
		return (at[a] or 0) < (at[b] or 0)
	end)
	return pool
end

function Engine.SourcePass(query, needles, pool, top)
	local found, loads = nil, 0
	local words, nwords = query.words, #needles
	for i = 1, #pool do
		local item = pool[i]
		local entry = item.entry
		if entry.loadSources or entry.sources then
			local haystack = item.haystack
			local named, others, long = {}, {}, false
			for w = 1, nwords do
				if find(haystack, needles[w], 1, true) then
					named[#named + 1] = words[w]
					long = long or #words[w] >= Engine.SOURCE_NAME_WORD
				else
					others[#others + 1] = words[w]
				end
			end
			if long and #others > 0 and loads < Engine.SOURCE_ITEMS then
				local points = score(item, { words = named, text = table.concat(named, " ") }, false)
				if points then
					loads = loads + 1
					for _, source in ipairs(ns.SourcesOf(entry) or {}) do
						if sourceHas(source, others) then
							found = found or {}
							found[item] = others
							top:add(item, points)
							break
						end
					end
				end
			end
		end
	end
	return found
end

-- Search ---------------------------------------------------------------------

-- The matches of the last searches with text, newest last:
-- { text, filters, version, matched }
local recent = {}
Engine.RECENT = 20

-- The kept search whose text the new one starts with (the longest), if any.
-- One with short words (only words starting with them) is used only for the
-- same text: "ven" may match words that "ve" didn't ("Aventura").
local function narrowFrom(text, key)
	local best
	for i = #recent, 1, -1 do
		local done = recent[i]
		if done.version == ns.Index.version and done.filters == key and find(text, done.text, 1, true) == 1
			and (not done.short or done.text == text) and (not best or #done.text > #best.text) then
			best = done
		end
	end
	return best
end

local function remember(text, key, matched, short)
	if ns.Index.Missed() then
		return -- without the parts not built yet: not one to narrow from
	end
	for i = #recent, 1, -1 do
		if recent[i].text == text and recent[i].filters == key then
			table.remove(recent, i)
		end
	end
	recent[#recent + 1] = { text = text, filters = key, version = ns.Index.version, matched = matched, short = short }
	if #recent > Engine.RECENT then
		table.remove(recent, 1)
	end
end

function filtersKey(query)
	local parts = {}
	for _, filter in ipairs(query.filters) do
		parts[#parts + 1] = filter.provider .. "." .. tostring(filter.category)
	end
	return table.concat(parts, ",")
end

-- Best results so far -----------------------------------------------------------
-- Only the best `max` results are kept while scoring, in a heap whose root is
-- the worst of them: most entries are rejected with one comparison, and no
-- table is created per match. Only those few are sorted at the end.

-- true if result a goes before result b
local function better(scoreA, itemA, scoreB, itemB)
	if scoreA ~= scoreB then
		return scoreA > scoreB
	end
	local nameA, nameB = itemA.name, itemB.name
	if #nameA ~= #nameB then
		return #nameA < #nameB
	end
	if nameA ~= nameB then
		return nameA < nameB
	end
	return itemA.key < itemB.key
end

local Top = {}
Top.__index = Top

local function newTop(max)
	return setmetatable({ max = max, n = 0, scores = {}, items = {}, fuzzy = {} }, Top)
end

-- Is slot i worse than slot j (the heap keeps the worst on top)?
function Top:worse(i, j)
	return better(self.scores[j], self.items[j], self.scores[i], self.items[i])
end

function Top:swap(i, j)
	local scores, items, fuzzy = self.scores, self.items, self.fuzzy
	scores[i], scores[j] = scores[j], scores[i]
	items[i], items[j] = items[j], items[i]
	fuzzy[i], fuzzy[j] = fuzzy[j], fuzzy[i]
end

function Top:siftDown(i)
	local n = self.n
	while true do
		local left, worst = i * 2, i
		if left <= n and self:worse(left, worst) then
			worst = left
		end
		if left + 1 <= n and self:worse(left + 1, worst) then
			worst = left + 1
		end
		if worst == i then
			return
		end
		self:swap(i, worst)
		i = worst
	end
end

function Top:add(item, points, fuzzy)
	if self.max <= 0 then
		return
	end
	if self.n < self.max then
		local i = self.n + 1
		self.n = i
		self.scores[i], self.items[i], self.fuzzy[i] = points, item, fuzzy
		while i > 1 do
			local parent = math.floor(i / 2)
			if not self:worse(i, parent) then
				break
			end
			self:swap(i, parent)
			i = parent
		end
	elseif better(points, item, self.scores[1], self.items[1]) then
		self.scores[1], self.items[1], self.fuzzy[1] = points, item, fuzzy
		self:siftDown(1)
	end
end

-- Raises the score of an item already kept; false if it isn't there
function Top:boost(item, points)
	for i = 1, self.n do
		if self.items[i] == item then
			self.scores[i] = self.scores[i] + points
			return true
		end
	end
	return false
end

-- Favorites, real matches and typo matches kept apart, the best max of each
-- (#502): Engine.NearestFirst puts them in that order and cuts there, so
-- keeping more of a kind is never needed. Only where no score changes after
-- it is kept (Top:boost could move a result to another kind).
local KindTop = {}
KindTop.__index = KindTop

local function newKindTop(max)
	return setmetatable({ kinds = { newTop(max), newTop(max), newTop(max) } }, KindTop)
end

function KindTop:add(item, points, fuzzy)
	local kind = points >= FAVORITE_SCORE and 1 or (fuzzy and points < ALIAS_SCORE) and 3 or 2
	self.kinds[kind]:add(item, points, fuzzy)
end

function KindTop:boost(item, points)
	for _, top in ipairs(self.kinds) do
		if top:boost(item, points) then
			return true
		end
	end
	return false
end

-- Favorites, then real matches, then typos; each best first
function KindTop:results()
	local results = {}
	for _, top in ipairs(self.kinds) do
		for _, result in ipairs(top:results()) do
			results[#results + 1] = result
		end
	end
	return results
end

-- The kept results as { item, score, fuzzy }, best first
function Top:results()
	local results = {}
	for i = 1, self.n do
		results[i] = { item = self.items[i], score = self.scores[i], fuzzy = self.fuzzy[i] or nil }
	end
	table.sort(results, function(a, b)
		return better(a.score, a.item, b.score, b.item)
	end)
	return results
end

-- The results in the open map, in place, by distance alone (#447): favorites
-- first, then real matches, then typo matches (an alias counts as real); in
-- each, the nearest first, whatever the score (a weight, how well the text
-- matches): a result with spots or areas by its nearest one, as the row
-- shows. Those whose distance can't be known (a whole map, the player on
-- another continent) go after the rest of their kind, in score order. Each
-- result keeps its distance in result.yards, worked out once here: the order
-- doesn't follow the player while the list is open.
-- With max, results come in plain order (Top:results(), all the matches in
-- the open map) and the cut keeps the nearest max of them; only the best
-- max + Engine.NEAREST_TIES are measured, so a huge list (@quest in a whole
-- zone) doesn't measure everything.
local function isTypo(result)
	return result.fuzzy and result.score < ALIAS_SCORE or false
end

-- 1 a favorite, 2 a real match, 3 a typo match
local function kindRank(result)
	if result.score >= FAVORITE_SCORE then
		return 1
	end
	return isTypo(result) and 3 or 2
end

function Engine.NearestFirst(results, max)
	-- favorites, real matches, typo matches; otherwise as they came (three
	-- groups in order: no sort of what may be thousands, #496)
	local groups = { {}, {}, {} }
	for _, result in ipairs(results) do
		local group = groups[kindRank(result)]
		group[#group + 1] = result
	end
	local n = 0
	for _, group in ipairs(groups) do
		for _, result in ipairs(group) do
			n = n + 1
			results[n] = result
		end
	end
	local order = {}
	if max and max < 1 then
		for i = #results, 1, -1 do
			results[i] = nil
		end
		return results
	end
	if max then
		for i = #results, max + Engine.NEAREST_TIES + 1, -1 do -- never measured: too far down
			results[i] = nil
		end
	end
	local mapID, x, y = ns.PlayerMapPosition() -- asked once for every result (#496)
	for i, result in ipairs(results) do
		local entry = result.item.entry
		result.yards = not entry.isMap and ns.EntryDistance(entry, mapID, x, y) or nil
		order[result] = i
	end
	table.sort(results, function(a, b)
		local rankA, rankB = kindRank(a), kindRank(b)
		if rankA ~= rankB then
			return rankA < rankB
		end
		if (a.yards ~= nil) ~= (b.yards ~= nil) then
			return a.yards ~= nil
		end
		if a.yards and a.yards ~= b.yards then
			return a.yards < b.yards
		end
		return order[a] < order[b]
	end)
	if max then
		for i = #results, max + 1, -1 do
			results[i] = nil
		end
	end
	return results
end

-- Searches the index.
--   opts.max: how many results (default: the player's option, or 50).
--   opts.zoneMapID: the open map. Results in it (or inside it) are kept apart
--     and come first, so they are never pushed out of the list by the rest.
-- When @ categories find nothing, their whole providers are searched instead
-- and stats.widened lists the categories that were widened.
-- Returns the results (best first; this zone's first) and some numbers for
-- /ms debug bench. Each result: { item, score, fuzzy, inZone }; result.item.entry
-- is the provider's entry (copy it before handing it to another addon).
-- opts.ready (#490): only the parts of the index already built are searched;
-- the rest are built in steps, stats.partial says so, and the search bar
-- searches again when they are (Index.Listen "built")
-- Levels (#671): what a level range in the query ("level:20-25") keeps.
-- Only creatures and quests have a level to filter by; the rest is left out.
Engine.LEVELED = ns.LEVELED

-- An item's lowest and highest level, or nil (not a creature or a quest, or
-- no level known)
function Engine.LevelsOf(item)
	if not Engine.LEVELED[item.provider] then
		return nil
	end
	local entry = item.entry
	local levels = entry.levels
	if type(levels) == "table" and type(levels[1]) == "number" then
		return levels[1], type(levels[2]) == "number" and levels[2] or levels[1]
	end
	local level = entry.level
	if type(level) ~= "number" and entry.questID and ns.Lookups then
		local info = ns.Lookups.Ask("questInfo", entry.questID) -- a connector's quest (#556)
		level = info and info.level
	end
	if type(level) == "number" and level > 0 then
		return level, level
	end
	return nil
end

-- Whether an item's levels touch a range { lowest, highest }
function Engine.InLevels(item, range)
	local low, high = Engine.LevelsOf(item)
	return low ~= nil and low <= range[2] and high >= range[1]
end

function Engine.Search(query, opts)
	ns.KeepPlaces(ns.Index.version) -- an item's places: kept while the index is the same (#384, #496)
	if ns.Query.TooShort(query) then -- one letter: no search (#503)
		return {}, { candidates = 0, results = 0, tooShort = true }
	end
	opts = opts or {}
	ns.Index.ReadyOnly(opts.ready)
	local max = opts.max or (ns.db and ns.db.options.maxResults) or Engine.DEFAULT_MAX
	local stats = { candidates = 0, narrowed = false, fuzzy = false, inZone = 0 }
	local zoneMapID = opts.zoneMapID
	-- opts.timing (/ms debug bench): how long each step took, in stats.steps
	local clock = opts.timing and debugprofilestop
	local mark = clock and clock()
	local function step(name)
		if clock then
			local now = clock()
			stats.steps = stats.steps or {}
			stats.steps[#stats.steps + 1] = { name, now - mark }
			mark = now
		end
	end

	-- Typing exactly a kind that is turned off ("posada" with Inn off) is
	-- searching that kind: no results, and stats.disabledByText says which
	if #query.filters == 0 and query.text ~= "" then
		local matches = ns.Registry.FindByFilter(query.text, true) -- query.text is normalized
		local allOff = #matches > 0
		for _, match in ipairs(matches) do
			local record = ns.Registry.Get(match.provider)
			if record and record.enabled and (not match.category or ns.Registry.IsCategoryEnabled(match.provider, match.category)) then
				allOff = false
			end
		end
		if allOff then
			stats.disabledByText = matches
			stats.results = 0
			ns.Index.ReadyOnly(false)
			return {}, stats
		end
	end

	-- the open map keeps all its matches: NearestFirst cuts them by distance.
	-- With only @ words there are no typos, so NearestFirst would keep the best
	-- max + NEAREST_TIES by score: only those are kept (#496: @objetos kept
	-- and sorted thousands)
	-- With one word and no alias for the text, no score changes after it is
	-- kept, so each kind keeps only its best too (#502: "m" kept thousands)
	local keep = max + Engine.NEAREST_TIES
	local zoneTop
	if query.text == "" then
		zoneTop = newTop(keep)
	elseif #query.words < 2 and not Engine.FULL_SCAN
		and not (ns.db and ns.db.aliases and ns.db.aliases[query.text]) then
		zoneTop = newKindTop(keep)
	else
		zoneTop = newTop(math.huge)
	end
	local otherTop = newTop(max)
	local inZone = {} -- mapID -> true/false, worked out once per search (few maps, many items)
	local function isInside(mapID)
		local inside = inZone[mapID]
		if inside == nil then
			inside = ns.IsMapNear(mapID, zoneMapID) -- a capital and its zone count as one (#691)
			inZone[mapID] = inside
		end
		return inside
	end
	-- a result at many places (an item's vendors, a creature) is in the open
	-- map when any of them is (#361), as a click stays on it then
	local function topFor(item)
		local entry = item.entry
		local mapID = entry.mapID
		if not (zoneMapID and mapID) then
			return otherTop
		end
		if isInside(mapID) then
			return zoneTop
		end
		local zones = entry.zones -- an item: the maps of its sources, without working them out (#384)
		if zones then
			for i = 1, #zones do
				if isInside(zones[i]) then
					return zoneTop
				end
			end
			return otherTop
		end
		for _, list in ipairs(ns.PlacesOf(entry) or {}) do
			local listMap = ns.AreaMap(list)
			if listMap and isInside(listMap) then
				return zoneTop
			end
		end
		return otherTop
	end
	local favorites = ns.db and ns.db.favorites
	local range = query.level
	local top = {
		add = function(_, item, points, fuzzy)
			if range and not Engine.InLevels(item, range) then
				return
			end
			if not fuzzy and favorites and favorites[item.key] then
				points = points + FAVORITE_SCORE
			end
			topFor(item):add(item, points, fuzzy)
		end,
		boost = function(_, item, points)
			return topFor(item):boost(item, points)
		end,
	}

	if query.text == "" then
		-- Only @ filters (or a level range): everything they select, best weight first
		if #query.filters > 0 or range then
			local pool = candidates(query)
			for i = 1, #pool do
				top:add(pool[i], ns.Index.Weight(pool[i]) * WEIGHT_POINTS)
			end
			stats.candidates = #pool
		end
	else
		local key = filtersKey(query)
		local pool
		local from = narrowFrom(query.text, key)
		if from then
			pool = from.matched
			stats.narrowed = true
		else
			pool = lookedUp(query)
		end
		stats.candidates = #pool
		step("pool")

		-- what to look for in each item's haystack: a short word only at a
		-- word's start (after the space that begins every word there)
		local needles, short = {}, false
		for w, word in ipairs(query.words) do
			if #word <= Engine.SHORT_WORD then
				needles[w], short = " " .. word, true
			else
				needles[w] = word
			end
		end
		local nwords = #needles
		local matched = {}
		-- The most an item can score (#347): every word exact, the name's
		-- bonus only if it starts with the text's first letter, and its
		-- weight. Once the best `max` are kept, an item whose most is below
		-- the worst of them is left out without working out its score: with
		-- 1 or 2 letters, most items only have the letters in another word.
		local wordsMost = EXACT * nwords
		local otherBonus = nwords > 1 and BONUS_NAME_CONTAINS or 0
		local firstByte = byte(query.text, 1)
		local anyFavorite = favorites and next(favorites) ~= nil
		local otherScores = otherTop.scores
		for i = 1, #pool do
			local item = pool[i]
			local haystack, inside = item.haystack, true
			for w = 1, nwords do
				if not find(haystack, needles[w], 1, true) then
					inside = false
					break
				end
			end
			if inside then
				matched[#matched + 1] = item
				local skip = false
				if not Engine.FULL_SCAN and otherTop.n >= otherTop.max and not (anyFavorite and favorites[item.key])
					and topFor(item) == otherTop then
					local most = wordsMost + ns.Index.Weight(item) * WEIGHT_POINTS
						+ (byte(item.name, 1) == firstByte and BONUS_SAME_NAME or otherBonus)
					skip = most < otherScores[1]
				end
				if not skip then
					local points = score(item, query, false)
					if points then
						top:add(item, points)
					end
				end
			end
		end
		remember(query.text, key, matched, short)
		step("score")

		-- "linen cloth die": an item named by some words, the others naming
		-- some of its sources (#384)
		if nwords >= 2 then
			stats.sourceWords = Engine.SourcePass(query, needles, Engine.SourcePool(query), top)
			step("sources")
		end

		-- typos only in words of 4+ letters: with none, the pass would find nothing
		local typos = false
		for _, word in ipairs(query.words) do
			typos = typos or allowedTypos(word) > 0
		end
		if #matched < Engine.FUZZY_WHEN_FEWER_THAN and typos then
			stats.fuzzy = true
			closeCache = {}
			local already = {}
			for i = 1, #matched do
				already[matched[i]] = true
			end
			-- the items with a word that matches or is close to a typed one, not
			-- every item (#502); every one when no typed word allows typos here
			local all = typoPool(query) or candidates(query)
			for i = 1, #all do
				local item = all[i]
				if not already[item] then
					local points = score(item, query, true)
					if points then
						top:add(item, points, true)
					end
				end
			end
		end

		-- The player's alias for this exact text goes first, even if its name
		-- doesn't match the text ("ah" -> an auction house)
		local alias = ns.db and ns.db.aliases[query.text]
		if alias then
			local item
			for _, candidate in ipairs(candidates(query)) do
				if candidate.key == alias then
					item = candidate
					break
				end
			end
			if item and not top:boost(item, ALIAS_SCORE) then
				top:add(item, ALIAS_SCORE)
			end
		end
	end

	step("rest")
	local results = zoneTop:results()
	-- Nothing in the chosen categories ("@zone eastern kingdoms", a continent):
	-- search their whole providers instead, and say so (stats.widened)
	if #results == 0 and otherTop.n == 0 and query.text ~= "" and not opts.noWiden then
		local narrowed, providers, whole = {}, {}, {}
		for _, filter in ipairs(query.filters) do
			if filter.category then
				narrowed[#narrowed + 1] = filter
			end
			if not providers[filter.provider] then
				providers[filter.provider] = true
				whole[#whole + 1] = { provider = filter.provider }
			end
		end
		if #narrowed > 0 then
			local wider = {}
			for k, v in pairs(query) do
				wider[k] = v
			end
			wider.filters = whole
			local widerResults, widerStats = Engine.Search(wider, {
				max = opts.max, zoneMapID = opts.zoneMapID, noWiden = true,
			})
			widerStats.widened = narrowed
			return widerResults, widerStats
		end
	end
	Engine.NearestFirst(results, max)
	step("nearest")
	for _, result in ipairs(results) do
		result.inZone = true
	end
	stats.inZone = #results
	for _, result in ipairs(otherTop:results()) do
		if #results >= max then
			break
		end
		results[#results + 1] = result
	end
	Engine.DropTwiceListedNPCs(results)
	local stillInZone = 0
	for _, result in ipairs(results) do
		stillInZone = stillInZone + (result.inZone and 1 or 0)
	end
	stats.inZone = stillInZone -- some may have gone
	-- A result whose place is worked out only when found (other known
	-- quests, #556) gets it now, before the list groups the results by place
	for _, result in ipairs(results) do
		local entry = result.item and result.item.entry
		if entry and type(entry.locate) == "function" then
			entry.locate(entry)
		end
	end
	-- Coordinates typed: going to that point comes first
	local point = ns.Coordinates and ns.Coordinates.Result(query, zoneMapID)
	if point then
		table.insert(results, 1, point)
		results[max + 1] = nil
		stats.coordinates = true
	end
	if #results == 0 and query.text ~= "" and not query.coords and not opts.noSuggest then
		stats.didYouMean = Engine.DidYouMean(query, opts)
	end
	step("end")
	stats.results = #results
	stats.partial = ns.Index.Missed() or nil
	ns.Index.ReadyOnly(false)
	return results, stats
end

-- "Did you mean…?" ----------------------------------------------------------------
-- Only when a search finds nothing. More tolerant than the typo pass: the
-- first letter may be wrong and a letter changed counts as one (up to one
-- difference in words of 3 or 4 letters, two from 5). The words come from
-- what can be searched with the same @ filters (names and keywords), gathered
-- once per index change. A typed word found inside some word is kept; each
-- other one is swapped for a close word, and only a text that finds something
-- is suggested.

Engine.DID_YOU_MEAN_PER_WORD = 3 -- close words tried for each unknown word
Engine.DID_YOU_MEAN_WORDS = 3 -- more unknown words than this: no suggestion
Engine.DID_YOU_MEAN_TRIES = 6 -- texts searched at most to check a suggestion

local DidYouMean = { words = {}, texts = {} } -- filtersKey -> words; text -> suggestion

-- The words of what can be searched with these @ filters:
-- { list = { word, ... }, count = { word = items }, text = " word word" }
local function vocabulary(query)
	if DidYouMean.version ~= ns.Index.version then
		DidYouMean.words, DidYouMean.texts, DidYouMean.version = {}, {}, ns.Index.version
	end
	local key = filtersKey(query)
	local vocab = DidYouMean.words[key]
	if vocab then
		return vocab
	end
	local list, count = {}, {}
	local pool = candidates(query)
	for i = 1, #pool do
		local item = pool[i]
		local words = item.words
		for w = 1, #words do
			local word = words[w]
			local n = count[word]
			if not n then
				list[#list + 1] = word
				n = 0
			end
			count[word] = n + 1
		end
	end
	vocab = { list = list, count = count, text = " " .. table.concat(list, " ") }
	DidYouMean.words[key] = vocab
	return vocab
end

-- Is a typed word inside some word, as the search would find it?
local function known(vocab, word)
	if #word <= Engine.SHORT_WORD then
		return find(vocab.text, " " .. word, 1, true) ~= nil
	end
	return find(vocab.text, word, 1, true) ~= nil
end

-- The closest words to an unknown one, best first (fewer differences, then
-- the word more things have), or nil when there is none
local function closeWords(vocab, word)
	local max = #word >= 5 and 2 or 1
	local found = {}
	for _, candidate in ipairs(vocab.list) do
		if math.abs(#candidate - #word) <= max and not candidate:find("^%d+$") then
			local d = Engine.Distance(word, candidate, max)
			if d <= max then
				found[#found + 1] = { word = candidate, d = d, n = vocab.count[candidate] }
			end
		end
	end
	if #found == 0 then
		return nil
	end
	table.sort(found, function(a, b)
		if a.d ~= b.d then
			return a.d < b.d
		end
		if a.n ~= b.n then
			return a.n > b.n
		end
		return a.word < b.word
	end)
	for i = #found, Engine.DID_YOU_MEAN_PER_WORD + 1, -1 do
		found[i] = nil
	end
	return found
end

-- How a word is written in a name that has it ("buzon" -> "buzón"), lowercase
local function written(query, word)
	for _, item in ipairs(candidates(query)) do
		for i = 1, item.nameCount do
			if item.words[i] == word then
				for token in item.entry.name:gmatch("[^%s%p]+") do
					if ns.Normalize(token) == word then
						return token:lower()
					end
				end
			end
		end
	end
	return word
end

-- The box's text with the unknown words swapped ("@banco ventormneta" ->
-- "@banco ventormenta"); a word not found as it was typed goes at the end
local function swapWords(raw, swaps)
	local done = {}
	local text = raw:gsub("[^%s]+", function(token)
		if token:sub(1, 1) == "@" then
			return nil
		end
		local word = ns.Normalize(token)
		if swaps[word] and not done[word] then
			done[word] = true
			return swaps[word]
		end
	end)
	for word, swap in pairs(swaps) do
		if not done[word] then
			text = text .. " " .. swap
		end
	end
	return text
end

-- What to suggest for a search that found nothing: { text, words } (text for
-- the box, words: the swapped words as written), or nil
function Engine.DidYouMean(query, opts)
	local vocab = vocabulary(query)
	local cacheKey = filtersKey(query) .. "|" .. query.text
	local cached = DidYouMean.texts[cacheKey]
	if cached ~= nil then
		return cached or nil
	end
	local unknown, options = {}, {}
	for _, word in ipairs(query.words) do
		if not known(vocab, word) then
			if #word < 3 or word:find("^%d+$") or #unknown >= Engine.DID_YOU_MEAN_WORDS then
				DidYouMean.texts[cacheKey] = false
				return nil
			end
			local close = closeWords(vocab, word)
			if not close then
				DidYouMean.texts[cacheKey] = false
				return nil
			end
			unknown[#unknown + 1] = word
			options[#options + 1] = close
		end
	end
	-- every pick of one close word per unknown word, fewest differences first
	local picks = { { d = 0, rank = 0 } }
	for u, close in ipairs(options) do
		local more = {}
		for _, pick in ipairs(picks) do
			for rank, option in ipairs(close) do
				local nextPick = { d = pick.d + option.d, rank = pick.rank + rank }
				for k = 1, u - 1 do
					nextPick[k] = pick[k]
				end
				nextPick[u] = option.word
				more[#more + 1] = nextPick
			end
		end
		picks = more
	end
	table.sort(picks, function(a, b)
		if a.d ~= b.d then
			return a.d < b.d
		end
		return a.rank < b.rank
	end)
	local suggestion = false
	for t = 1, math.min(#picks, Engine.DID_YOU_MEAN_TRIES) do
		local pick = picks[t]
		local swapped = {}
		for k, word in ipairs(unknown) do
			swapped[word] = pick[k]
		end
		local tryQuery = {}
		for k, v in pairs(query) do
			tryQuery[k] = v
		end
		tryQuery.words = {}
		for w, word in ipairs(query.words) do
			tryQuery.words[w] = swapped[word] or word
		end
		tryQuery.text = table.concat(tryQuery.words, " ")
		local found = Engine.Search(tryQuery, { max = 1, zoneMapID = opts.zoneMapID, noSuggest = true })
		if #found > 0 then
			local swaps, words = {}, {}
			for k, word in ipairs(unknown) do
				swaps[word] = written(query, pick[k])
				words[k] = swaps[word]
			end
			suggestion = { text = swapWords(query.raw, swaps), words = words }
			break
		end
	end
	DidYouMean.texts[cacheKey] = suggestion
	return suggestion or nil
end

-- Forgets the previous searches (no narrowing on the next one)
function Engine.Reset()
	recent = {}
	candidatesCache, candidatesVersion = {}, nil
	DidYouMean.words, DidYouMean.texts, DidYouMean.version = {}, {}, nil
end

-- Whatever changes the index also lets go of the kept lists at once, so they
-- never hold entries a provider has dropped (memory) until the next search
ns.Registry.Listen(function(what)
	if what == "entries" or what == "toggled" or what == "removed" or what == "categories" then
		Engine.Reset()
		ns.ClearPlaces() -- an item's sources kept between searches hold its entry (#489)
	end
end)

-- /ms debug search and bench ----------------------------------------------------

ns.RegisterDebug("search", function(text)
	local results = Engine.Search(ns.Query.Parse(text), { max = 10 })
	ns.Print(L.DEBUG_SEARCH_TITLE:format(text, #results))
	for i, result in ipairs(results) do
		local entry = result.item.entry
		DEFAULT_CHAT_FRAME:AddMessage(L.DEBUG_SEARCH_LINE:format(i, entry.name, result.item.provider,
			result.score, result.fuzzy and " ~" or ""))
	end
end, L.DEBUG_SEARCH)

ns.RegisterDebug("bench", function(text)
	local query = ns.Query.Parse(text)
	-- build the index first, so it is measured on its own
	local start = debugprofilestop()
	for _, record in ipairs(ns.Registry.List()) do
		ns.Index.Items(record.id)
	end
	local build = debugprofilestop() - start
	-- before each measure, the garbage of the one before is collected: it
	-- measures the search, not the collector catching up
	local function clean()
		Engine.Reset()
		collectgarbage("collect")
	end
	clean()
	start = debugprofilestop()
	local results, stats = Engine.Search(query, { timing = true })
	local full = debugprofilestop() - start
	-- the same search checking every item, as before the index's words (#347)
	clean()
	Engine.FULL_SCAN = true
	start = debugprofilestop()
	Engine.Search(query)
	local scan = debugprofilestop() - start
	Engine.FULL_SCAN = false
	-- the same text again, one letter at a time, as when typing
	clean()
	local typing, slowest = 0, 0
	for i = 1, #query.raw do
		local partial = ns.Query.Parse(query.raw:sub(1, i))
		local t = debugprofilestop()
		Engine.Search(partial)
		t = debugprofilestop() - t
		typing = typing + t
		if t > slowest then
			slowest = t
		end
	end
	local built, items = ns.Index.Stats()
	local words = ns.Index.WordStats()
	local steps = {}
	for _, each in ipairs(stats.steps or {}) do
		steps[#steps + 1] = ("%s %.2f"):format(each[1], each[2])
	end
	DEFAULT_CHAT_FRAME:AddMessage("ms: " .. table.concat(steps, " · "))
	ns.Print(L.DEBUG_BENCH_RESULT:format(text, full, scan, stats.candidates, #results, stats.fuzzy and L.YES or L.NO,
		#query.raw, typing, slowest, built, items, words, build))
end, L.DEBUG_BENCH)
