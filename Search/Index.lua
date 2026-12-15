-- MapScout: the search index.
-- Keeps, for each enabled provider, its pushed entries with their texts already
-- normalized, so that searching never normalizes an entry again.
-- A provider's part (bucket) is built the first time a search needs it and
-- thrown away when its entries change, when it is turned off or removed.
-- Each part also has its words (#347): every different word of its names and
-- keywords with the items that have it, and all of them in one text
-- (" banco de forjaz ..."), where the game finds the typed letters at C
-- speed: " v" finds the words starting with "v", "ven" those containing it.
-- A search from scratch only checks the items of the words that can match
-- (Index.Lookup), not all of them. Words repeat a lot (zone names, "de"), so
-- this costs far less memory than anything kept per item.

local _, ns = ...

local Index = {}
ns.Index = Index

local buckets = {} -- providerID -> list of items (nil: not built yet)
-- providerID -> { text = " word word ", first = { word -> item }, more = { word -> { item, ... } } }
-- (most words belong to one item: it is kept as is, without a list)
local vocabs = {}
Index.version = 0 -- goes up on every change: cached searches compare it

-- Searching only what is built (#490): while on (Index.ReadyOnly), a big part
-- not built yet is left out and warmed instead of built at once (a search right
-- after login built 9,000 items in one frame: 420 ms). Index.Missed() says
-- whether something was left out; when its part is built, Index.version goes
-- up and the listeners hear "built" (the search bar searches again).
local readyOnly, missed, missedSince = false, false, false
Index.READY_BUILD = 500 -- a part of up to this many entries is still built at once (a few ms)
local listeners = {}

function Index.ReadyOnly(on)
	readyOnly, missed = on == true, false
end

function Index.Missed()
	return missed
end

function Index.Listen(fn)
	listeners[#listeners + 1] = fn
end

-- An indexed entry. The entry itself is the provider's copy kept by the
-- registry; MapScout never changes it.
-- Eight fields (#417): a table of up to 8 keeps room for 8, of 9 to 16 for 16
-- (40 bytes each). Its category and weight are read from the entry
-- (Index.Category, Index.Weight); the words of its name and of its keywords
-- are one list, the name's first (words[1..nameCount]).
local function makeItem(providerID, entry)
	local name = ns.Normalize(entry.name)
	local words = ns.SplitWords(name)
	local nameCount = #words
	if type(entry.keywords) == "table" then
		for _, keyword in ipairs(entry.keywords) do
			local normalized = ns.Normalize(keyword)
			if normalized ~= "" then
				for _, word in ipairs(ns.SplitWords(normalized)) do
					words[#words + 1] = word
				end
			end
		end
	end
	return {
		key = providerID .. ":" .. tostring(entry.id),
		provider = providerID,
		entry = entry,
		name = name,
		words = words,
		nameCount = nameCount,
		seen = 0, -- the last Index.Lookup that took it (made here: no table grows later)
		-- Every word in one text, each after a space: a typed word that isn't
		-- inside it can't match any word (words have no spaces), so most items
		-- are passed over with one find; " v" finds the words that start with "v"
		haystack = " " .. table.concat(words, " "),
	}
end

-- An item's category and weight, from its entry
function Index.Category(item)
	return item.entry.category
end

-- What the quest log wants (#416): a provider says which of its entries a
-- quest asks for (fn(entry): the quest's name, or true; nil else), and they
-- score with its weight. When that changes nothing is built again: the
-- provider calls Index.WantedChanged and searches score anew.
local wanted = {} -- providerID -> { fn = fn, weight = weight }

function Index.SetWanted(providerID, fn, weight)
	wanted[providerID] = fn and { fn = fn, weight = weight } or nil
end

-- The quest that wants an item (its name, or true), or nil
function Index.Wanted(item)
	local by = wanted[item.provider]
	return by and by.fn(item.entry) or nil
end

function Index.WantedChanged(providerID)
	for _, fn in ipairs(listeners) do
		fn("wanted", providerID)
	end
end

function Index.Weight(item)
	local by = wanted[item.provider]
	if by and by.fn(item.entry) then
		return by.weight
	end
	local weight = item.entry.weight
	return type(weight) == "number" and weight or 0.5
end

-- Adds an item's words to its part's words. Items come one after another, so
-- an item already in a word's list is its last one.
local function addWords(vocab, item, words)
	local first, more, list = vocab.first, vocab.more, vocab.list
	for i = 1, #words do
		local word = words[i]
		local owner = first[word]
		if not owner then
			first[word] = item
			list[#list + 1] = word
		elseif owner ~= item then
			local others = more[word]
			if not others then
				more[word] = { item }
			elseif others[#others] ~= item then
				others[#others + 1] = item
			end
		end
	end
end

local function newVocab()
	return { first = {}, more = {}, list = {} }
end

local function addItem(items, vocab, item)
	items[#items + 1] = item
	addWords(vocab, item, item.words)
end

-- All the words in one text, each between spaces; the list isn't needed after
local function finish(vocab)
	vocab.text = " " .. table.concat(vocab.list, " ") .. " "
	vocab.list = nil
	return vocab
end

local function build(record)
	local items, vocab = {}, newVocab()
	for _, entry in ipairs(record.entries) do
		addItem(items, vocab, makeItem(record.id, entry))
	end
	buckets[record.id], vocabs[record.id] = items, finish(vocab)
	return items
end

-- The items of a provider (built now if needed), or an empty list if it is off.
function Index.Items(providerID)
	local record = ns.Registry.Get(providerID)
	if not (record and record.enabled) then
		return {}
	end
	local items = buckets[providerID]
	if not items and readyOnly and #record.entries > Index.READY_BUILD then
		missed, missedSince = true, true
		Index.Warm()
		return {}
	end
	return items or build(record)
end

-- Each item of these providers with a word that can match the typed word
-- (starts with it when short, else contains it), once each, for keep(item)
-- to take or leave. Their parts are built now if needed. Items of other
-- words still need checking against the rest of the text.
-- An item seen in this lookup is marked with its number (item.seen): no
-- table of seen items is made (and thrown away) on each search.
local lookups = 0
function Index.Lookup(word, short, providerIDs, keep)
	lookups = lookups + 1
	local mark = lookups
	local find, byte, sub = string.find, string.byte, string.sub
	local SPACE = 32
	local needle = short and " " .. word or word
	for _, id in ipairs(providerIDs) do
		Index.Items(id)
		local vocab = vocabs[id]
		if vocab then
			local text, first, more = vocab.text, vocab.first, vocab.more
			local at = 1
			while true do
				local from, to = find(text, needle, at, true)
				if not from then
					break
				end
				local start = from -- back to the space before the word
				while byte(text, start) ~= SPACE do
					start = start - 1
				end
				local stop = find(text, " ", to + 1, true) -- the space after it
				local found = sub(text, start + 1, stop - 1)
				local item = first[found]
				if item.seen ~= mark then
					item.seen = mark
					keep(item)
				end
				local others = more[found]
				if others then
					for j = 1, #others do
						item = others[j]
						if item.seen ~= mark then
							item.seen = mark
							keep(item)
						end
					end
				end
				at = stop -- the next word (its space starts a " v" too)
			end
		end
	end
end

-- Each item of these providers with a word that starts with `first` and for
-- which test(word) is true, once each, for keep(item): the typo pass (#502)
-- looks at every different word starting so once (found in the words' text
-- at C speed), not at every item
function Index.LookupClose(first, test, providerIDs, keep)
	lookups = lookups + 1
	local mark = lookups
	local find, sub = string.find, string.sub
	local needle = " " .. first
	for _, id in ipairs(providerIDs) do
		Index.Items(id)
		local vocab = vocabs[id]
		if vocab then
			local text, more = vocab.text, vocab.more
			local at = 1
			while true do
				local from, to = find(text, needle, at, true)
				if not from then
					break
				end
				local stop = find(text, " ", to + 1, true)
				local word = sub(text, from + 1, stop - 1)
				at = stop
				local item = vocab.first[word]
				if test(word) then
					if item.seen ~= mark then
						item.seen = mark
						keep(item)
					end
					local others = more[word]
					if others then
						for j = 1, #others do
							local other = others[j]
							if other.seen ~= mark then
								other.seen = mark
								keep(other)
							end
						end
					end
				end
			end
		end
	end
end

-- The item with this key ("provider:id", as the history keeps it), or nil
-- when its provider is off or no longer has it
function Index.Find(key)
	local providerID = type(key) == "string" and key:match("^([^:]+):")
	if not providerID then
		return nil
	end
	for _, item in ipairs(Index.Items(providerID)) do
		if item.key == key then
			return item
		end
	end
	return nil
end

-- A new name for an indexed entry, its old one kept as a keyword (both find
-- it), without building its part again (#560: an item's name in the player's
-- language, known only once the game sends it). Only for a provider's own
-- entries (Providers/Items.lua: frozen, its tables). false when it isn't
-- indexed or already has that name.
function Index.Rename(key, name)
	local item = Index.Find(key)
	local entry = item and item.entry
	if not entry or type(name) ~= "string" or name == "" or entry.name == name then
		return false
	end
	local keywords = type(entry.keywords) == "table" and entry.keywords or {}
	keywords[#keywords + 1] = entry.name
	entry.keywords, entry.name = keywords, name
	local made = makeItem(item.provider, entry)
	item.name, item.words, item.nameCount, item.haystack = made.name, made.words, made.nameCount, made.haystack
	local vocab = vocabs[item.provider]
	if vocab then
		local first, more, added = vocab.first, vocab.more, {}
		for _, word in ipairs(item.words) do
			local owner = first[word]
			if not owner then
				first[word] = item
				added[#added + 1] = word
			elseif owner ~= item then
				local others = more[word] or {}
				more[word] = others
				local already = false
				for _, other in ipairs(others) do
					already = already or other == item
				end
				if not already then
					others[#others + 1] = item
				end
			end
		end
		if #added > 0 then
			vocab.text = vocab.text .. table.concat(added, " ") .. " "
		end
	end
	Index.version = Index.version + 1
	return true
end

-- Warming: builds the parts not built yet in small steps (sharing the frame
-- budget with other background work), so neither opening the map nor the
-- first letter typed pays for a whole part at once. A part whose entries
-- change meanwhile is started again; Index.Items still builds at once
-- whatever a search needs before warming gets to it.
Index.WARM_STEP = 50 -- entries made between two looks at the clock
local warming -- { queue = { ids }, record, items, at } while warming

local warmStep
warmStep = function(job)
	if warming ~= job then
		return -- stopped, or replaced by a newer one
	end
	local budget = ns.FrameBudget()
	if budget > 0 then
		local started = debugprofilestop()
		while debugprofilestop() - started < budget do
			local record = job.record
			if not record then
				local id = table.remove(job.queue, 1)
				if not id then
					warming = nil
					ns.SpendFrameBudget(debugprofilestop() - started)
					return
				end
				record = ns.Registry.Get(id)
				if record and record.enabled and not buckets[id] then
					job.record, job.entries, job.items, job.vocab, job.at = record, record.entries, {}, newVocab(), 1
				end
			elseif buckets[record.id] or not record.enabled or record.entries ~= job.entries then
				job.record = nil -- built by a search, turned off or changed: the listener queues it again
			else
				local entries, items, vocab = job.entries, job.items, job.vocab
				local stop = math.min(job.at + Index.WARM_STEP - 1, #entries)
				for i = job.at, stop do
					addItem(items, vocab, makeItem(record.id, entries[i]))
				end
				job.at = stop + 1
				if job.at > #entries then
					buckets[record.id], vocabs[record.id] = items, finish(vocab)
					job.record = nil
					if missedSince then -- a search went without it: it can find more now
						missedSince = false
						Index.version = Index.version + 1
						for _, fn in ipairs(listeners) do
							fn("built", record.id)
						end
					end
				end
			end
		end
		ns.SpendFrameBudget(debugprofilestop() - started)
	end
	C_Timer.After(0, function()
		warmStep(job)
	end)
end

function Index.Warm()
	local queue = {}
	for _, record in ipairs(ns.Registry.List()) do
		if record.enabled and not buckets[record.id] then
			queue[#queue + 1] = record.id
		end
	end
	if #queue == 0 then
		return
	end
	if warming then
		for _, id in ipairs(queue) do -- add what the running one doesn't have yet
			local known = warming.record and warming.record.id == id
			for _, queued in ipairs(warming.queue) do
				known = known or queued == id
			end
			if not known then
				warming.queue[#warming.queue + 1] = id
			end
		end
		return
	end
	warming = { queue = queue }
	local job = warming
	C_Timer.After(0, function()
		warmStep(job)
	end)
end

function Index.StopWarming()
	warming = nil
end

-- Number of providers whose part is built, and of items in them
function Index.Stats()
	local built, items = 0, 0
	for _, list in pairs(buckets) do
		built = built + 1
		items = items + #list
	end
	return built, items
end

-- Number of different words in the built parts, and of the letters of their
-- texts (what their memory grows with)
function Index.WordStats()
	local words, letters = 0, 0
	for _, vocab in pairs(vocabs) do
		for _ in pairs(vocab.first) do
			words = words + 1
		end
		letters = letters + #vocab.text
	end
	return words, letters
end

-- A provider's words (for /ms debug perf memory), or nil
function Index.WordsOf(providerID)
	return vocabs[providerID]
end

ns.Registry.Listen(function(what, providerID)
	if what == "entries" or what == "toggled" or what == "removed" then
		buckets[providerID], vocabs[providerID] = nil, nil -- rebuilt on the next search (or gone if off)
		Index.version = Index.version + 1
		if ns.Map and ns.Map.IsShown() then
			Index.Warm() -- the map is open: a search may come soon
		end
	elseif what == "categories" then
		Index.version = Index.version + 1 -- same entries, but searches must not reuse earlier matches
	end
end)
