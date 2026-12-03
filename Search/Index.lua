-- MapScout: the search index.
-- Keeps, for each enabled provider, its pushed entries with their texts already
-- normalized, so that searching never normalizes an entry again.
-- A provider's part (bucket) is built the first time a search needs it and
-- thrown away when its entries change, when it is turned off or removed.

local _, ns = ...

local Index = {}
ns.Index = Index

local buckets = {} -- providerID -> list of items (nil: not built yet)
Index.version = 0 -- goes up on every change: cached searches compare it

-- An indexed entry. The entry itself is the provider's copy kept by the
-- registry; MapScout never changes it.
local function makeItem(providerID, entry)
	local name = ns.Normalize(entry.name)
	local item = {
		key = providerID .. ":" .. tostring(entry.id),
		provider = providerID,
		category = entry.category,
		entry = entry,
		name = name,
		nameWords = ns.SplitWords(name),
		keywords = {}, -- normalized keywords
		keywordWords = {},
		weight = type(entry.weight) == "number" and entry.weight or 0.5,
	}
	if type(entry.keywords) == "table" then
		for _, keyword in ipairs(entry.keywords) do
			local normalized = ns.Normalize(keyword)
			if normalized ~= "" then
				item.keywords[#item.keywords + 1] = normalized
				for _, word in ipairs(ns.SplitWords(normalized)) do
					item.keywordWords[#item.keywordWords + 1] = word
				end
			end
		end
	end
	-- Every word in one text, each after a space: a typed word that isn't
	-- inside it can't match any word (words have no spaces), so most items are
	-- passed over with one find; " v" finds the words that start with "v"
	item.haystack = " " .. table.concat(item.nameWords, " ") .. " " .. table.concat(item.keywordWords, " ")
	return item
end

local function build(record)
	local items = {}
	for _, entry in ipairs(record.entries) do
		items[#items + 1] = makeItem(record.id, entry)
	end
	buckets[record.id] = items
	return items
end

-- The items of a provider (built now if needed), or an empty list if it is off.
function Index.Items(providerID)
	local record = ns.Registry.Get(providerID)
	if not (record and record.enabled) then
		return {}
	end
	return buckets[providerID] or build(record)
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
					job.record, job.entries, job.items, job.at = record, record.entries, {}, 1
				end
			elseif buckets[record.id] or not record.enabled or record.entries ~= job.entries then
				job.record = nil -- built by a search, turned off or changed: the listener queues it again
			else
				local entries, items = job.entries, job.items
				local stop = math.min(job.at + Index.WARM_STEP - 1, #entries)
				for i = job.at, stop do
					items[#items + 1] = makeItem(record.id, entries[i])
				end
				job.at = stop + 1
				if job.at > #entries then
					buckets[record.id] = items
					job.record = nil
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

ns.Registry.Listen(function(what, providerID)
	if what == "entries" or what == "toggled" or what == "removed" then
		buckets[providerID] = nil -- rebuilt on the next search (or gone if off)
		Index.version = Index.version + 1
		if ns.Map and ns.Map.IsShown() then
			Index.Warm() -- the map is open: a search may come soon
		end
	elseif what == "categories" then
		Index.version = Index.version + 1 -- same entries, but searches must not reuse earlier matches
	end
end)
