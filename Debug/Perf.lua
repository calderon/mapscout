-- MapScout: performance measurement, for development only (#86).
-- Not in the released zip: its .toc line is inside #@do-not-package@ and the
-- Debug folder is ignored in .pkgmeta.
--   /ms debug perf on <name>   start measuring a scenario (idle, map, typing…)
--   /ms debug perf off         stop, print a summary and keep it
--   /ms debug perf login       measure the next login (until 30 s after it)
--   /ms debug perf memory      memory each provider costs (turns them off one by
--                              one, then back on; a short freeze is normal)
--   /ms debug perf clear       forget every scenario kept, and old probes' data
-- Kept in MapScoutDB.perf[<name>] (written to the SavedVariables file on
-- /reload or logout), so the numbers can be read outside the game.
--
-- What it measures, split by map closed / map open:
--   * each event handler of MapScout (owner and event): calls, total and worst ms
--   * each provider's SetEntries: calls, entries, total and worst ms
--   * each search: text, ms, candidates, results and Lua memory it created
--   * MapScout's memory at the start and the end; every few seconds, the Lua
--     memory of all addons and, where the
--     client has the addon profiler, MapScout's and the whole game's CPU time
--     per frame (the numbers of the game's addon list)

local _, ns = ...

-- The connectors' modules (#426, #427: addons of their own; each leaves its
-- namespace in a global for these development checks only)
local function connector(name)
	for _, global in ipairs({ "MapScoutQuestieDB", "MapScoutGatherMate2" }) do
		local space = rawget(_G, global)
		if type(space) == "table" and space[name] ~= nil then
			return space[name]
		end
	end
	return nil
end

local Perf = {}
ns.Perf = Perf

Perf.SAMPLE_EVERY = 5 -- seconds
-- The stall budget (#415): no frame of MapScout's over this many ms. Each
-- piece of work over it (an event handler, a SetEntries, a search, a step of
-- background work) is kept in session.stalls with when and what it was.
Perf.STALL_MS = 16
-- Functions timed apart while measuring (module in ns, or "ns" itself)
Perf.PIECES = {
	{ "ns", "JoinSources" }, { "ns", "DropNear" }, { "ns", "ExpandByNPC" },
	{ "Creatures", "Joined" }, { "Creatures", "Order" }, { "Creatures", "Wanted" }, { "Creatures", "Entries" },
	{ "Items", "Wanted" }, { "Items", "Job" }, { "Items", "PackVendors" }, { "Items", "Entries" },
	{ "Services", "Expand" }, { "Trainers", "Expand" },
	{ "Packs", "Get" }, { "Geography", "Entries" }, { "Geography", "PackEntries" },
	{ "Learned", "Push" }, { "Learned", "Split" }, { "Services", "SetNames" }, { "Trainers", "SetNames" },
	{ "Services", "Entries" }, { "Trainers", "Entries" }, { "Gathering", "SetOpened" },
}
Perf.MAX_STALLS = 100

local session, ticker, originalSetEntries

local function state()
	return ns.Map and ns.Map.IsShown() and "open" or "closed"
end

local function add(bucket, key, ms, extra)
	local stats = bucket[key]
	if not stats then
		stats = { calls = 0, ms = 0, worst = 0 }
		bucket[key] = stats
	end
	stats.calls = stats.calls + 1
	stats.ms = stats.ms + ms
	if ms > stats.worst then
		stats.worst = ms
	end
	if extra then
		stats.entries = (stats.entries or 0) + extra
	end
end

local function part(name)
	return session[name][state()]
end

local function stall(what, ms)
	if ms <= Perf.STALL_MS or #session.stalls >= Perf.MAX_STALLS then
		return
	end
	session.stalls[#session.stalls + 1] = { t = math.floor(GetTime() - session.started + 0.5), map = state(),
		what = what, ms = ms }
end

-- Where a step of background work comes from ("Adapters/QuestieDB.lua:570"):
-- the code that called ns.SpendFrameBudget
local function caller()
	local stack = debugstack and debugstack(3, 1, 0) or ""
	-- "[Interface/AddOns/MapScout/Adapters/QuestieDB.lua]:570: in …", or with
	-- [string "@…"] around the path: the path inside MapScout and the line
	local path, line = stack:match('AddOns[/\\]MapScout[/\\]([^%]:"]+)["%]]*:(%d+)')
	return path and (path .. ":" .. line) or "?"
end

-- The addon profiler (the CPU column of the game's addon list), if any:
-- every metric it has, by name, for MapScout, all addons and the whole game
local function profiler()
	local P = C_AddOnProfiler
	local metrics = Enum and Enum.AddOnProfilerMetric
	if not (P and metrics and P.GetAddOnMetric) then
		return nil
	end
	local out = { enabled = P.IsEnabled and P.IsEnabled() or nil, addon = {}, connector = {}, overall = {}, app = {} }
	for name, metric in pairs(metrics) do
		local ok, value = pcall(P.GetAddOnMetric, "MapScout", metric)
		out.addon[name] = ok and value or nil
		for _, connectorName in ipairs({ "MapScout_QuestieDB", "MapScout_GatherMate2" }) do -- addons of their own (#426)
			ok, value = pcall(P.GetAddOnMetric, connectorName, metric)
			out.connector[name] = (out.connector[name] or 0) + (ok and type(value) == "number" and value or 0)
		end
		if P.GetOverallMetric then
			ok, value = pcall(P.GetOverallMetric, metric)
			out.overall[name] = ok and value or nil
		end
		if P.GetApplicationMetric then
			ok, value = pcall(P.GetApplicationMetric, metric)
			out.app[name] = ok and value or nil
		end
	end
	return out
end

local function memory()
	local update = (C_AddOns and C_AddOns.UpdateAddOnMemoryUsage) or UpdateAddOnMemoryUsage
	local get = (C_AddOns and C_AddOns.GetAddOnMemoryUsage) or GetAddOnMemoryUsage
	if update then
		pcall(update)
	end
	local out = { lua = collectgarbage("count") }
	if get then
		for _, addon in ipairs({ "MapScout", "MapScout_Data_Forever", "MapScout_QuestieDB", "MapScout_GatherMate2" }) do
			local ok, kb = pcall(get, addon)
			out[addon] = ok and kb or nil
		end
	end
	return out
end

-- The addon memory (UpdateAddOnMemoryUsage) is read only at the start and the
-- end: it walks every addon and takes over 50 ms, charged to MapScout. Each
-- sample keeps the whole Lua memory instead, which costs nothing.
local function sample()
	local prof = profiler()
	local peak = prof and prof.addon.PeakTime
	if peak and peak > (session.peak or 0) then
		if session.peak then -- the first reading is what came before measuring
			session.peaks[#session.peaks + 1] = { t = math.floor(GetTime() - session.started + 0.5), map = state(),
				ms = peak, stalls = #session.stalls }
		end
		session.peak = peak
	end
	session.samples[#session.samples + 1] = {
		t = math.floor(GetTime() - session.started + 0.5),
		map = state(),
		lua = collectgarbage("count"),
		cpu = prof and prof.addon.RecentAverageTime,
		all = prof and prof.overall.RecentAverageTime,
		app = prof and prof.app.RecentAverageTime,
		peak = prof and prof.addon.PeakTime,
		over5 = prof and prof.addon.CountTimeOver5Ms,
	}
end

local function newSession(name)
	return {
		name = name,
		date = date("%Y-%m-%d %H:%M"),
		version = ns.VERSION,
		started = GetTime(),
		events = { closed = {}, open = {} },
		entries = { closed = {}, open = {} },
		searches = { closed = {}, open = {} },
		list = {}, -- each search
		samples = {},
		stalls = {}, -- work over Perf.STALL_MS, in order (see stall)
		peaks = {}, -- when the profiler's worst frame of MapScout grew
	}
end

local function handleClass()
	for _, record in ipairs(ns.Registry.List()) do
		local mt = record.handle and getmetatable(record.handle)
		if mt and type(mt.__index) == "table" and mt.__index.SetEntries then
			return mt.__index
		end
	end
	return nil
end

function Perf.Start(name, every)
	if session then
		Perf.Stop()
	end
	session = newSession(name)
	session.every = every
	session.before = { profiler = profiler(), memory = memory() }
	ns.SetEventProbe(function(owner, event, ms)
		local key = tostring(owner) .. " " .. event
		add(part("events"), key, ms)
		stall("event " .. key, ms)
	end)
	-- steps of background work (adapters, warming the index) tell what they
	-- spent: one step over the stall budget is a stall
	session.spend = ns.SpendFrameBudget
	ns.SpendFrameBudget = function(ms)
		if session and ms > Perf.STALL_MS then
			stall("step " .. caller(), ms)
		end
		return session.spend(ms)
	end
	local Handle = handleClass()
	if Handle then
		originalSetEntries = Handle.SetEntries
		Handle.SetEntries = function(self, list)
			local kb = collectgarbage("count")
			local start = debugprofilestop()
			self.record.timing = nil
			originalSetEntries(self, list)
			local ms = debugprofilestop() - start
			add(part("entries"), self.record.id, ms, type(list) == "table" and #list or 0)
			-- where the time went: checking, telling the listeners (index,
			-- search bar...), and the Lua memory it left
			local timing = self.record.timing
			stall(("SetEntries %s (%d entries; check %s ms, listeners %s ms, %+.0f KB)"):format(self.record.id,
				type(list) == "table" and #list or 0, timing and ("%.1f"):format(timing.check) or "?",
				timing and ("%.1f"):format(timing.notify) or "?", collectgarbage("count") - kb), ms)
		end
		session.handle = Handle
	end
	-- An adapter handing its data to a provider (SetExtra): the provider
	-- builds its entries again then, outside SetEntries
	session.extras = {}
	for key, module in pairs(ns) do
		if type(module) == "table" and type(rawget(module, "SetExtra")) == "function" then
			local original = module.SetExtra
			session.extras[module] = original
			module.SetExtra = function(...)
				local start = debugprofilestop()
				local a, b, c = original(...)
				local ms = debugprofilestop() - start
				add(part("events"), key .. ".SetExtra", ms)
				stall(("%s.SetExtra %s"):format(key, tostring((...))), ms)
				return a, b, c
			end
		end
	end
	-- The pieces a provider's SetExtra does (#492), timed apart
	session.pieces = {}
	for _, piece in ipairs(Perf.PIECES) do
		local module = piece[1] == "ns" and ns or ns[piece[1]]
		local original = type(module) == "table" and rawget(module, piece[2])
		if type(original) == "function" then
			local label = piece[1] .. "." .. piece[2]
			session.pieces[#session.pieces + 1] = { module, piece[2], original }
			module[piece[2]] = function(...)
				local start = debugprofilestop()
				local a, b, c = original(...)
				local ms = debugprofilestop() - start
				local first = ...
				local what = type(first) == "string" and (label .. " " .. first) or label -- Packs.Get "items"
				if coroutine.running() then
					-- inside work in steps (ns.RunInSteps): it may have paused across
					-- frames, so its time is not one frame's; each slice is measured
					-- by what it spends of the frame budget
					what = what .. " (in steps)"
				else
					stall(what, ms)
				end
				add(part("events"), what, ms)
				return a, b, c
			end
		end
	end
	local search = ns.Engine.Search
	session.search = search
	ns.Engine.Search = function(query, opts)
		if opts and opts.noWiden then
			return search(query, opts) -- inside another search: counted there
		end
		local kb = collectgarbage("count")
		opts = opts or {}
		opts.timing = true -- each step's time (stats.steps), kept for the slow ones
		local start = debugprofilestop()
		local results, stats = search(query, opts)
		local ms = debugprofilestop() - start
		local made = collectgarbage("count") - kb
		add(part("searches"), "bar", ms)
		stall("search " .. tostring(query and query.raw), ms)
		if #session.list < 200 then
			session.list[#session.list + 1] = {
				text = query and query.raw, ms = ms, kb = made >= 0 and made or nil,
				candidates = stats and stats.candidates, results = stats and stats.results,
				narrowed = stats and stats.narrowed or nil, fuzzy = stats and stats.fuzzy or nil,
				partial = stats and stats.partial or nil,
				steps = ms > Perf.STALL_MS and stats and stats.steps or nil,
			}
		end
		return results, stats
	end
	sample()
	ticker = C_Timer.NewTicker(session.every or Perf.SAMPLE_EVERY, sample)
	ns.Print(("perf: midiendo «%s». Para parar: /ms debug perf off"):format(name))
end

local function total(bucket)
	local calls, ms = 0, 0
	for _, stats in pairs(bucket) do
		calls, ms = calls + stats.calls, ms + stats.ms
	end
	return calls, ms
end

local function worst(bucket)
	local key, stats
	for k, s in pairs(bucket) do
		if not stats or s.ms > stats.ms then
			key, stats = k, s
		end
	end
	return key, stats
end

function Perf.Stop()
	if not session then
		ns.Print("perf: no se está midiendo nada")
		return
	end
	ns.SetEventProbe(nil)
	if session.spend then
		ns.SpendFrameBudget = session.spend
		session.spend = nil
	end
	if ticker then
		ticker:Cancel()
		ticker = nil
	end
	if session.handle then
		session.handle.SetEntries = originalSetEntries
		session.handle, originalSetEntries = nil, nil
	end
	for module, original in pairs(session.extras or {}) do
		module.SetExtra = original
	end
	for _, piece in ipairs(session.pieces or {}) do
		piece[1][piece[2]] = piece[3]
	end
	session.pieces = nil
	session.extras = nil
	if session.search then
		ns.Engine.Search = session.search
		session.search = nil
	end
	session.enables = {} -- how long turning each provider on took, the last time
	for _, record in ipairs(ns.Registry.List()) do
		session.enables[record.id] = record.enableMs
	end
	local built, items = ns.Index.Stats()
	local words, letters = ns.Index.WordStats()
	session.index = { built = built, items = items, words = words, letters = letters }
	session.adapters = {}
	for _, name in ipairs({ "QuestieAdapter", "QuestieServices", "QuestieSpiritHealers", "QuestieCreatures",
		"QuestieVendors", "QuestieMeetingStones", "GatherMateAdapter" }) do
		local module = ns[name] or connector(name)
		if module and module.stats then
			session.adapters[name] = ns.CopyTable(module.stats)
		end
	end
	sample()
	session.seconds = math.floor(GetTime() - session.started + 0.5)
	session.started = nil
	session.after = { profiler = profiler(), memory = memory() }
	MapScoutDB.perf = MapScoutDB.perf or {}
	MapScoutDB.perf[session.name] = session
	ns.Print(("perf: «%s» guardado (%d s). Haz /reload para escribirlo en el archivo."):format(session.name,
		session.seconds))
	for _, map in ipairs({ "closed", "open" }) do
		local calls, ms = total(session.events[map])
		local key, stats = worst(session.events[map])
		DEFAULT_CHAT_FRAME:AddMessage(("  mapa %s: %d eventos, %.1f ms%s"):format(map == "open" and "abierto" or "cerrado",
			calls, ms, key and (" (el que más: %s, %.1f ms)"):format(key, stats.ms) or ""))
		local scalls, sms = total(session.searches[map])
		if scalls > 0 then
			DEFAULT_CHAT_FRAME:AddMessage(("  búsquedas: %d, media %.2f ms, peor %.2f ms"):format(scalls, sms / scalls,
				session.searches[map].bar.worst))
		end
	end
	local last = session.samples[#session.samples]
	local kb = session.after.memory.MapScout
	if last then
		DEFAULT_CHAT_FRAME:AddMessage(("  memoria: %s KB; CPU por fotograma: %s ms de %s ms del juego"):format(
			kb and ("%.0f"):format(kb) or "?", last.cpu and ("%.3f"):format(last.cpu) or "?",
			last.app and ("%.2f"):format(last.app) or "?"))
	end
	local worstStall
	for _, s in ipairs(session.stalls) do
		if not worstStall or s.ms > worstStall.ms then
			worstStall = s
		end
	end
	DEFAULT_CHAT_FRAME:AddMessage(("  tirones de más de %d ms: %d%s"):format(Perf.STALL_MS, #session.stalls,
		worstStall and (" (el peor: %s, %.1f ms, segundo %d)"):format(worstStall.what, worstStall.ms, worstStall.t) or ""))
	local jump = session.peaks[#session.peaks]
	if jump then
		DEFAULT_CHAT_FRAME:AddMessage(("  el peor fotograma de MapScout subió a %.1f ms en el segundo %d"):format(jump.ms,
			jump.t))
	end
	session = nil
end

-- Memory each provider costs: turned off one after another (each one's
-- memory goes away with it), with a full collection before each reading;
-- what is left at the end is MapScout without providers. Then the ones that
-- were on are turned on again (their saved choice stays the same). The
-- connectors (addons of their own since #426, #427) count as MapScout, as before.
local function used()
	collectgarbage("collect")
	local update = (C_AddOns and C_AddOns.UpdateAddOnMemoryUsage) or UpdateAddOnMemoryUsage
	local get = (C_AddOns and C_AddOns.GetAddOnMemoryUsage) or GetAddOnMemoryUsage
	update()
	local own = get("MapScout")
	for _, connectorName in ipairs({ "MapScout_QuestieDB", "MapScout_GatherMate2" }) do
		local ok, kb = pcall(get, connectorName)
		own = own + (ok and type(kb) == "number" and kb or 0)
	end
	return own, get("MapScout_Data_Forever")
end

-- Rough size of a table and all it holds, in KB (Lua 5.1, 64 bits: a table
-- ~56 bytes, 16 per array slot and 40 per key, a string 25 + its length; each
-- table and string counted once)
local function pow2(n)
	local p = 1
	while p < n do
		p = p * 2
	end
	return n > 0 and p or 0
end

function Perf.Size(root, skip, seen)
	local bytes = 0
	seen = seen or {} -- given: what it holds is counted apart, and what is counted here is added to it
	for _, t in ipairs(skip or {}) do -- counted apart (a provider's words point at its items)
		seen[t] = true
	end
	local stack = { root }
	while #stack > 0 do
		local t = table.remove(stack)
		if not seen[t] then
			seen[t] = true
			local array, hash = #t, 0
			for k, v in pairs(t) do
				if not (type(k) == "number" and k >= 1 and k <= array and k % 1 == 0) then
					hash = hash + 1
				end
				for _, x in ipairs({ k, v }) do
					if type(x) == "table" and not seen[x] and type(rawget(x, 0)) ~= "userdata" then
						stack[#stack + 1] = x
					elseif type(x) == "string" and not seen[x] then
						seen[x] = true
						bytes = bytes + 25 + #x
					end
				end
			end
			bytes = bytes + 56 + 16 * pow2(array) + 40 * pow2(hash)
		end
	end
	return bytes / 1024
end

-- What Creatures, Items and the QuestieDB vendors adapter hold, each table
-- counted only for what the ones before it didn't (#489): { { name, kb }, ... }
function Perf.Breakdown()
	local seen, out = {}, {}
	local function measure(name, root)
		if type(root) == "table" then
			out[#out + 1] = { name = name, kb = Perf.Size(root, nil, seen) }
		end
	end
	for _, id in ipairs({ "creatures", "items" }) do
		local record = ns.Registry.Get(id)
		measure(id .. " entries", record and record.entries)
		measure(id .. " index", ns.Index.Items(id))
		measure(id .. " words", ns.Index.WordsOf(id))
	end
	local QC = connector("QuestieCreatures")
	measure("QuestieDB creatures (shared)", QC and QC.Shared and QC.Shared())
	local held = ns.Items and ns.Items.Held and ns.Items.Held() or {}
	for _, key in ipairs({ "pack", "extra", "made", "job" }) do
		measure("Items " .. key, held[key])
	end
	local QV = connector("QuestieVendors")
	local vendors = QV and QV.Held and QV.Held() or {}
	for _, kind in ipairs({ "npc", "object", "item", "vendor" }) do
		measure("vendors sources." .. kind, vendors.sources and vendors.sources[kind])
	end
	measure("vendors building", vendors.building)
	return out
end

-- Adapters let go of their data a frame after their provider is turned off:
-- each reading waits this long
Perf.MEMORY_WAIT = 0.5

-- With every provider off: each category of the data pack built alone, what
-- it adds to MapScout and to the pack addon (the quests only while a quest's
-- details show, the others while their provider is on)
local function packCategories(result)
	local pack = ns.Packs.Load()
	if not pack then
		return
	end
	result.packCategories = {}
	local names = {}
	for name in pairs(pack.categories) do
		names[#names + 1] = name
	end
	table.sort(names)
	for _, name in ipairs(names) do
		if not ns.Packs.IsBuilt(name) then
			local before, packBefore = used()
			local data = ns.Packs.Get(name)
			local after, packAfter = used()
			result.packCategories[name] = { kb = after - before, pack = packAfter - packBefore,
				size = data and Perf.Size(data) or nil }
			ns.Packs.Release(name)
		end
	end
end

-- The contribution mode's records, kind by kind: how many, how many not sent
-- yet, and their rough size
local function contribution()
	local data = MapScoutDB.contribution
	if type(data) ~= "table" then
		return nil
	end
	local out = {}
	for _, kind in ipairs(ns.Contribute and ns.Contribute.KINDS or {}) do
		local n, unsent = 0, 0
		for _, entry in pairs(data[kind] or {}) do
			n = n + 1
			if type(entry) == "table" and not entry.sent then
				unsent = unsent + 1
			end
		end
		out[kind] = { n = n, unsent = unsent, kb = Perf.Size(data[kind] or {}),
			max = ns.Contribute.MAX and ns.Contribute.MAX[kind] or nil }
	end
	return out
end

local function finishMemory(result, on)
	packCategories(result)
	result.contribution = contribution()
	result.saved = {}
	for key, value in pairs(MapScoutDB) do
		if type(value) == "table" and key ~= "perf" then
			result.saved[key] = Perf.Size(value)
		end
	end
	result.savedChar = type(MapScoutCharDB) == "table" and Perf.Size(MapScoutCharDB) or nil
	-- with every provider off: what each module of MapScout still holds
	-- (rough; a table shared by two modules counts in both)
	result.modules = {}
	for key, value in pairs(ns) do
		if type(value) == "table" and type(rawget(value, 0)) ~= "userdata" and key ~= "db" and key ~= "Perf" then
			result.modules[key] = Perf.Size(value)
		end
	end
	for _, id in ipairs(on) do
		ns.Registry.SetEnabled(id, true)
	end
	MapScoutDB.perf = MapScoutDB.perf or {}
	MapScoutDB.perf.memory = result
	local sorted = {}
	for i, p in ipairs(result.providers) do
		sorted[i] = p
	end
	table.sort(sorted, function(a, b) return a.kb > b.kb end)
	ns.Print(("perf: memoria %.0f KB; sin proveedores %.0f KB. Los que más:"):format(result.total, result.core))
	for i = 1, math.min(5, #sorted) do
		DEFAULT_CHAT_FRAME:AddMessage(("  %s: %.0f KB (palabras del índice: %s KB)"):format(sorted[i].id, sorted[i].kb,
			sorted[i].words and ("%.0f"):format(sorted[i].words) or "?"))
	end
	for _, piece in ipairs(result.breakdown or {}) do
		if piece.kb >= 100 then
			DEFAULT_CHAT_FRAME:AddMessage(("  · %s: %.0f KB"):format(piece.name, piece.kb))
		end
	end
	if result.sharedKB then
		DEFAULT_CHAT_FRAME:AddMessage(("  criaturas compartidas de QuestieDB: ~%.0f KB (van en «items»)"):format(
			result.sharedKB))
	end
	local quests = result.packCategories and result.packCategories.quests
	if quests then
		DEFAULT_CHAT_FRAME:AddMessage(("  misiones del paquete, con una ficha abierta: %.0f KB"):format(
			quests.kb + quests.pack))
	end
	ns.Print("perf: guardado. Haz /reload para escribirlo en el archivo.")
end

function Perf.Memory()
	if InCombatLockdown() then
		ns.Print("perf: en combate no")
		return
	end
	-- Creatures and Items go last, Creatures first: they share QuestieDB's
	-- creature tables (QuestieCreatures.Shared), which only go away with the
	-- second one. Creatures' reading is then its own; Items' takes the shared
	-- tables too, measured apart (sharedKB) to tell them from it.
	local on, last = {}, {}
	for _, record in ipairs(ns.Registry.List()) do
		if record.enabled then
			if record.id == "creatures" or record.id == "items" then
				last[record.id] = true
			else
				on[#on + 1] = record.id
			end
		end
	end
	on[#on + 1] = last.creatures and "creatures" or nil
	on[#on + 1] = last.items and "items" or nil
	ns.Print(("perf: midiendo %d proveedores, espera unos segundos…"):format(#on))
	local result = { date = date("%Y-%m-%d %H:%M"), version = ns.VERSION, providers = {} }
	local QC = connector("QuestieCreatures")
	if QC and QC.Shared and last.creatures and last.items then
		result.sharedKB = Perf.Size(QC.Shared())
	end
	result.breakdown = Perf.Breakdown()
	-- the search's caches (kept lists, an item's sources) go first: else the
	-- first provider turned off is charged with them (flights 8 MB, #415)
	ns.Engine.Reset()
	ns.ClearPlaces()
	local before, pack = used()
	result.total, result.pack = before, pack
	local i = 0
	local function nextOne()
		i = i + 1
		local id = on[i]
		if not id then
			result.core, result.packLeft = before, pack
			finishMemory(result, on)
			return
		end
		-- what its results and its part of the search index hold (rough, see
		-- Perf.Size), to tell which of the two weighs
		local record = ns.Registry.Get(id)
		local entriesKB = record and Perf.Size(record.entries or {}) or nil
		local indexKB = Perf.Size(ns.Index.Items(id))
		local wordsKB = ns.Index.WordsOf(id) and Perf.Size(ns.Index.WordsOf(id), ns.Index.Items(id)) or nil
		ns.Registry.SetEnabled(id, false)
		C_Timer.After(Perf.MEMORY_WAIT, function()
			local now, packNow = used()
			result.providers[#result.providers + 1] = { id = id, kb = before - now, pack = pack - packNow,
				entries = entriesKB, index = indexKB, words = wordsKB }
			before, pack = now, packNow
			nextOne()
		end)
	end
	nextOne()
end

-- How long checking a provider's entries takes here, again, on the entries
-- it has now: the quick and the full check, each with the garbage collector
-- running and stopped (to tell the check's own cost from the collector's)
function Perf.Check(id)
	local record = ns.Registry.Get(id)
	if not (record and record.entries and #record.entries > 0) then
		ns.Print(("perf: %s no tiene entradas"):format(tostring(id)))
		return
	end
	local entries, out = record.entries, { id = id, n = #record.entries, date = date("%Y-%m-%d %H:%M") }
	local function time(check)
		local kb, start = collectgarbage("count"), debugprofilestop()
		for i = 1, #entries do
			check(record, entries[i])
		end
		return debugprofilestop() - start, collectgarbage("count") - kb
	end
	local quick = ns.Registry.QuickProblem
	local full = function(r, e) return ns.Registry.EntryProblem(r, e) end
	out.quick, out.quickKB = time(quick)
	out.full, out.fullKB = time(full)
	collectgarbage("stop")
	out.quickNoGC, out.quickNoGCKB = time(quick)
	out.fullNoGC, out.fullNoGCKB = time(full)
	collectgarbage("restart")
	MapScoutDB.perf = MapScoutDB.perf or {}
	MapScoutDB.perf.check = MapScoutDB.perf.check or {}
	MapScoutDB.perf.check[id] = out
	ns.Print(("perf: %s, %d entradas. Rápida %.1f ms (sin recolector %.1f), completa %.1f ms (sin recolector %.1f)")
		:format(id, out.n, out.quick, out.quickNoGC, out.full, out.fullNoGC))
end

-- Every QuestieDB NPC as the creatures build looks at it, timed in parts:
-- reading it from QuestieDB (Fightable), its spawns by map, and working out
-- its areas (Shapes). In steps; keeps the totals and the slowest NPCs.
Perf.SLOW_NPC_MS = 4

function Perf.Creatures()
	local QC, Adapter = connector("QuestieCreatures"), connector("QuestieAdapter")
	local DB = Adapter and Adapter.db
	if not (QC and QC.SpawnsByMap and DB and DB.Npc and DB.Npc.GetAllIds) then
		ns.Print("perf: sin QuestieDB")
		return
	end
	local who = Adapter.Player()
	who.locale = GetLocale()
	local ids = DB.Npc.GetAllIds() or {}
	local out = { date = date("%Y-%m-%d %H:%M"), npcs = #ids, creatures = 0, read = 0, byMap = 0, shapes = 0,
		slow = {} }
	ns.Print(("perf: midiendo %d PNJ de QuestieDB, unos segundos…"):format(#ids))
	local i = 1
	local function step()
		local started = debugprofilestop()
		while i <= #ids and debugprofilestop() - started < 8 do
			local npcID = ids[i]
			i = i + 1
			local t0 = debugprofilestop()
			local spawns, name = QC.Fightable(npcID, who)
			local t1 = debugprofilestop()
			local t2, t3, count, maps = t1, t1, 0, 0
			if spawns then
				local byMap, list = QC.SpawnsByMap(spawns)
				t2 = debugprofilestop()
				local areas = {}
				for _, mapID in ipairs(list) do
					local size = QC.SizeOf(mapID)
					count = count + #byMap[mapID]
					QC.Shapes(mapID, byMap[mapID], size and size[1], size and size[2], areas)
				end
				t3 = debugprofilestop()
				maps = #list
				out.creatures = out.creatures + (#list > 0 and 1 or 0)
			end
			out.read, out.byMap, out.shapes = out.read + (t1 - t0), out.byMap + (t2 - t1), out.shapes + (t3 - t2)
			if t3 - t0 >= Perf.SLOW_NPC_MS and #out.slow < 200 then
				out.slow[#out.slow + 1] = { id = npcID, name = name, spawns = count, maps = maps, read = t1 - t0,
					byMap = t2 - t1, shapes = t3 - t2 }
			end
		end
		if i <= #ids then
			C_Timer.After(0, step)
			return
		end
		MapScoutDB.perf = MapScoutDB.perf or {}
		MapScoutDB.perf.creatures = out
		ns.Print(("perf: %d criaturas; leer %.0f ms, por mapa %.0f ms, áreas %.0f ms; %d PNJ de más de %d ms")
			:format(out.creatures, out.read, out.byMap, out.shapes, #out.slow, Perf.SLOW_NPC_MS))
	end
	step()
end

-- Formats for areas (#418): every area of today's results (creatures, items
-- and their sources worked out so far, gathering, QuestieDB's shared creature
-- shapes), each kept once, built again in each format; the game's own memory
-- count says what each one costs. Saved in MapScoutDB.perf.areas.
local function allAreas()
	local found, list, points = {}, {}, 0
	local function keep(areas)
		for _, area in ipairs(type(areas) == "table" and areas or {}) do
			if type(area) == "table" and type(area.points) == "table" and not found[area] then
				found[area] = true
				list[#list + 1] = area
				points = points + #area.points / 2
			end
		end
	end
	for _, id in ipairs({ "creatures", "items", "gathering" }) do
		local record = ns.Registry.Get(id)
		for _, entry in ipairs(record and record.entries or {}) do
			keep(entry.areas)
			keep(entry.spots)
			for _, source in ipairs(type(entry.sources) == "table" and entry.sources or {}) do
				keep(source.areas)
			end
		end
	end
	local QC = connector("QuestieCreatures")
	for _, creature in pairs(QC and QC.Shared and QC.Shared() or {}) do
		if creature then
			keep(creature.shaped)
		end
	end
	return list, points
end

local function q16(value)
	return math.floor(math.max(0, math.min(1, value)) * 65535 + 0.5)
end

Perf.AREA_FORMATS = {
	-- today: { mapID, points = { x1, y1, ... } }
	{ "today", function(area)
		local points = {}
		for i, value in ipairs(area.points) do
			points[i] = value
		end
		return { mapID = area.mapID, points = points }
	end },
	-- one table: { mapID, x1, y1, ... }
	{ "one table", function(area)
		local flat = { area.mapID }
		for i, value in ipairs(area.points) do
			flat[i + 1] = value
		end
		return flat
	end },
	-- packed: { mapID, x1 * 65536 + y1, ... } (16 bits each)
	{ "packed", function(area)
		local flat, p = { area.mapID }, area.points
		for i = 1, #p - 1, 2 do
			flat[#flat + 1] = q16(p[i]) * 65536 + q16(p[i + 1])
		end
		return flat
	end },
	-- a string: mapID and each coordinate in 2 bytes
	{ "string", function(area)
		local bytes, p = { math.floor(area.mapID / 256), area.mapID % 256 }, area.points
		for i = 1, #p do
			local v = q16(p[i])
			bytes[#bytes + 1] = math.floor(v / 256)
			bytes[#bytes + 1] = v % 256
		end
		local parts = {}
		for i = 1, #bytes, 4000 do -- string.char takes a limited number of arguments
			parts[#parts + 1] = string.char(unpack(bytes, i, math.min(i + 3999, #bytes)))
		end
		return table.concat(parts)
	end },
}

function Perf.Areas()
	local list, points = allAreas()
	local out = { date = date("%Y-%m-%d %H:%M"), areas = #list, points = points, formats = {} }
	for _, format in ipairs(Perf.AREA_FORMATS) do
		collectgarbage("collect")
		local before = collectgarbage("count")
		local built = {}
		for i, area in ipairs(list) do
			built[i] = format[2](area)
		end
		collectgarbage("collect")
		-- (built is still held here, so all of it is counted)
		out.formats[#out.formats + 1] = { name = format[1], kb = collectgarbage("count") - before, n = #built }
	end
	MapScoutDB.perf = MapScoutDB.perf or {}
	MapScoutDB.perf.areas = out
	ns.Print(("perf: %d áreas, %d puntos:"):format(out.areas, out.points))
	for _, format in ipairs(out.formats) do
		DEFAULT_CHAT_FRAME:AddMessage(("  %s: %.0f KB"):format(format.name, format.kb))
	end
end

-- The next login: from MapScout's ADDON_LOADED until 30 s after entering the
-- world, sampled every second
Perf.LOGIN_FOR = 30

ns.RegisterEvent("ADDON_LOADED", "Perf", function(_, name)
	if name ~= "MapScout" then
		return
	end
	ns.UnregisterEvent("ADDON_LOADED", "Perf")
	if not (MapScoutDB and MapScoutDB.perfLogin) then
		return
	end
	MapScoutDB.perfLogin = nil
	session = nil
	Perf.Start("login", 1)
	ns.RegisterEvent("PLAYER_ENTERING_WORLD", "Perf", function()
		ns.UnregisterEvent("PLAYER_ENTERING_WORLD", "Perf")
		C_Timer.After(Perf.LOGIN_FOR, Perf.Stop)
	end)
end)

ns.RegisterDebug("perf", function(args)
	local action, rest = ns.ParseCommand(args or "")
	if action == "on" or action == "start" then
		Perf.Start(rest ~= "" and rest or "test")
	elseif action == "off" or action == "stop" then
		Perf.Stop()
	elseif action == "login" then
		MapScoutDB.perfLogin = true
		ns.Print("perf: se medirá la próxima entrada. Sal del juego y vuelve a entrar (o /reload).")
	elseif action == "memory" then
		Perf.Memory()
	elseif action == "check" then
		Perf.Check(rest)
	elseif action == "creatures" then
		Perf.Creatures()
	elseif action == "areas" then
		Perf.Areas()
	elseif action == "clear" then
		MapScoutDB.perf, MapScoutDB.perfLogin = nil, nil
		MapScoutDB.probe = nil -- what old probes of the game left (development only)
		ns.Print("perf: borradas las mediciones y los sondeos antiguos")
	else
		ns.Print("perf: /ms debug perf on <nombre> | off | login | memory | check <proveedor> | creatures | areas | clear")
	end
end, "medir memoria y CPU (on <nombre> | off | login | memory | clear)")

-- Results of different providers at the same place (#99): how many and
-- which, to decide what merging them needs. Points only (an entry's own
-- mapID, x, y); "the same": the same map, within DUP_YARDS, and one
-- normalized name inside the other. /ms debug duplicates [yards]
-- Kept in MapScoutDB.perf.duplicates.
Perf.DUP_YARDS = 30
ns.RegisterDebug("duplicates", function(args)
	local yards = tonumber(args) or Perf.DUP_YARDS
	local cells = {} -- "mapID:cx:cy" -> { { provider, entry, name }, ... }
	local CELL = 0.02 -- about a few dozen yards on a zone map
	local function cellKey(mapID, cx, cy)
		return mapID .. ":" .. cx .. ":" .. cy
	end
	local count = 0
	for _, record in ipairs(ns.Registry.List()) do
		if record.enabled then
			for _, item in ipairs(ns.Index.Items(record.id)) do
				local e = item.entry
				if e and e.mapID and e.x and e.y and not e.isMap then
					local key = cellKey(e.mapID, math.floor(e.x / CELL), math.floor(e.y / CELL))
					local list = cells[key] or {}
					cells[key] = list
					list[#list + 1] = { provider = record.id, entry = e, name = item.name or "" }
					count = count + 1
				end
			end
		end
	end
	local pairs_, examples, seen = {}, {}, {}
	for key, list in pairs(cells) do
		local mapID, cx, cy = key:match("^(%d+):(-?%d+):(-?%d+)$")
		cx, cy = tonumber(cx), tonumber(cy)
		local near = {}
		for dx = -1, 1 do
			for dy = -1, 1 do
				for _, other in ipairs(cells[cellKey(mapID, cx + dx, cy + dy)] or {}) do
					near[#near + 1] = other
				end
			end
		end
		for _, a in ipairs(list) do
			for _, b in ipairs(near) do
				if a.provider < b.provider and a.name ~= "" and b.name ~= ""
					and (a.name:find(b.name, 1, true) or b.name:find(a.name, 1, true)) then
					local d = ns.Yards(a.entry.mapID, a.entry.x, a.entry.y, b.entry.mapID, b.entry.x, b.entry.y)
					local id = tostring(a.entry) .. tostring(b.entry)
					if d and d <= yards and not seen[id] then
						seen[id] = true
						local pair = a.provider .. " + " .. b.provider
						pairs_[pair] = (pairs_[pair] or 0) + 1
						if #examples < 40 then
							examples[#examples + 1] = ("%s: %s | %s: %s (%d yd, map %s)"):format(a.provider, a.entry.name,
								b.provider, b.entry.name, d, tostring(a.entry.mapID))
						end
					end
				end
			end
		end
	end
	local list = {}
	for pair, n in pairs(pairs_) do
		list[#list + 1] = { pair = pair, n = n }
	end
	table.sort(list, function(a, b) return a.n > b.n end)
	ns.Print(("duplicates: %d results with a point; same name within %d yd:"):format(count, yards))
	for i, each in ipairs(list) do
		if i <= 10 then
			ns.Print(("  %s: %d"):format(each.pair, each.n))
		end
	end
	MapScoutDB.perf = MapScoutDB.perf or {}
	MapScoutDB.perf.duplicates = { yards = yards, pairs = list, examples = examples, date = date("%Y-%m-%d %H:%M") }
	ns.Print("duplicates: kept in MapScoutDB.perf.duplicates (/reload to write it)")
end, "results of different providers at the same place (#99)")
