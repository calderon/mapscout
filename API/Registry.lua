-- MapScout: the registry of search providers.
-- Every source of results is a provider, MapScout's own and other addons'
-- alike, and all of them register through MapScoutAPI:RegisterProvider.
--
--   local provider = MapScoutAPI:RegisterProvider("myaddon", {
--       name = "My Addon",                 -- required, shown in the options
--       description = "...", icon = "Interface\\...",
--       filter = "myaddon",                -- "@myaddon" in the search
--       filterAliases = { "mine" },        -- more @ words
--       categories = { { id = "shops", name = "Shops", filter = "shops" } }, -- sub-toggles, own @ words
--       defaultEnabled = true,
--       group = "quests", groupName = "Quests", -- optional: one checkbox for several providers
--       parent = "services",               -- optional: shown inside that provider, found by its @ word
--       OnEnable = function() provider:SetEntries(...) end, -- on, at login too
--       OnDisable = function() end,        -- off: stop events, drop data
--   })
-- (No live results asked per search: a "Collect" the search never called
-- was dropped from the contract, #30. A provider pushes its entries with
-- SetEntries whenever they change.)
--   provider:SetEntries(list)  provider:Invalidate([mapID])  provider:IsEnabled()
--
-- SetEntries keeps a copy of each entry, so a provider may change its own
-- tables afterwards. provider:SetEntries(list, { frozen = true }) keeps the
-- entries themselves instead (no copy: half the memory, and no pause copying
-- thousands of entries): the provider promises never to change that list or
-- its entries again; to change anything, it calls SetEntries with a new list.
--
-- Each entry is checked (Registry.EntryProblem); a bad one is skipped with one
-- warning. A long list (over Registry.STEP_ABOVE entries) is checked in steps
-- within the frame budget: its entries replace the old
-- ones a few frames later, and until then the provider must not change them.
-- MapScout's own providers (Registry.Trust) only get the quick checks in the
-- game; their points, areas and sources are checked by the tests.
--
-- A disabled provider keeps nothing: its entries are dropped and SetEntries
-- is ignored until it is enabled again (then OnEnable is called, and pushes
-- them again). A provider whose code fails 3 times is turned off for the
-- session. See ARCHITECTURE.md (Providers) for the whole contract.

local _, ns = ...
local L = ns.L
local API = ns.API

local Registry = {}
ns.Registry = Registry

local MAX_ERRORS = 3

local providers = {} -- id -> record
local order = {} -- ids in registration order
local listeners = {} -- fn(what, id, ...) called on "entries", "toggled", "invalidate", "removed"

-- Internal modules (index, cache, options) follow the registry with this.
function Registry.Listen(fn)
	listeners[#listeners + 1] = fn
end

local function notify(what, id, ...)
	for _, fn in ipairs(listeners) do
		API.SafeCall(fn, what, id, ...)
	end
end

-- Validation ----------------------------------------------------------------

local function fail(id, message)
	error(("MapScoutAPI:RegisterProvider(%q): %s"):format(tostring(id), message), 0)
end

local function optional(id, spec, field, kind)
	if spec[field] ~= nil and type(spec[field]) ~= kind then
		fail(id, field .. " must be a " .. kind)
	end
end

local function validateSpec(id, spec)
	if type(id) ~= "string" or not id:match("^[%w_%-]+$") then
		fail(id, "the id must be a word (letters, digits, _ or -)")
	end
	if type(spec) ~= "table" then
		fail(id, "the second argument must be a table")
	end
	if type(spec.name) ~= "string" or spec.name == "" then
		fail(id, "name is required")
	end
	optional(id, spec, "description", "string")
	optional(id, spec, "icon", "string")
	optional(id, spec, "group", "string") -- providers of one group share a checkbox in the options
	optional(id, spec, "groupName", "string")
	optional(id, spec, "parent", "string") -- shown inside that provider in the options, found by its @ word
	optional(id, spec, "filter", "string")
	optional(id, spec, "filterAliases", "table")
	optional(id, spec, "categories", "table")
	optional(id, spec, "defaultEnabled", "boolean")
	for _, field in ipairs({ "OnEnable", "OnDisable" }) do
		optional(id, spec, field, "function")
	end
	for i, category in ipairs(spec.categories or {}) do
		if type(category) ~= "table" or type(category.id) ~= "string" or type(category.name) ~= "string" then
			fail(id, ("categories[%d] needs an id and a name"):format(i))
		end
		if (category.filter ~= nil and type(category.filter) ~= "string")
			or (category.filterAliases ~= nil and type(category.filterAliases) ~= "table") then
			fail(id, ("categories[%d]: filter must be a string and filterAliases a list"):format(i))
		end
	end
end

local function isCoord(value)
	return type(value) == "number" and value >= 0 and value <= 1
end

-- What is wrong with a route, or nil: a list of paths, each one on a map,
-- with its points as x1, y1, x2, y2... (0-1): { { mapID = 1429, points = { … } } }
local function routeProblem(route)
	if type(route) ~= "table" then
		return "route must be a list of paths"
	end
	for i, path in ipairs(route) do
		local mapID, points = type(path) == "table" and path.mapID, type(path) == "table" and path.points
		if type(mapID) ~= "number" or type(points) ~= "table" or #points < 4 or #points % 2 ~= 0 then
			return ("route[%d] needs a mapID and at least two points (x1, y1, x2, y2...)"):format(i)
		end
		for _, value in ipairs(points) do
			if not isCoord(value) then
				return ("route[%d]: points must be numbers from 0 to 1"):format(i)
			end
		end
	end
	return nil
end
Registry.RouteProblem = routeProblem

-- What is wrong with spots, or nil: the points where something may be (a
-- mining vein, an herb), any of them, as a list of { mapID, points = { x1,
-- y1, x2, y2... } } (0-1), at least one point each, or of the same as a
-- string (ns.Area, #418: a seventh of the memory)
-- (areas: the same shape, each an outline or a single point)
local function spotsProblem(spots, field)
	field = field or "spots"
	if type(spots) ~= "table" or #spots == 0 then
		return field .. " must be a list of points on maps"
	end
	for i, list in ipairs(spots) do
		if type(list) == "string" then
			if #list < 6 or (#list - 2) % 4 ~= 0 or not ns.AreaMap(list) or ns.AreaMap(list) == 0 then
				return ("%s[%d]: not a place made by MapScoutAPI:Area"):format(field, i)
			end
		end
		local mapID, points = type(list) == "table" and list.mapID, type(list) == "table" and list.points
		if type(list) == "string" then
			mapID, points = ns.AreaMap(list), { 0, 0 } -- its points are 0-1 by how it is made
		end
		if type(mapID) ~= "number" or type(points) ~= "table" or #points < 2 or #points % 2 ~= 0 then
			return ("%s[%d] needs a mapID and at least one point (x1, y1, x2, y2...)"):format(field, i)
		end
		for _, value in ipairs(points) do
			if not isCoord(value) then
				return ("%s[%d]: points must be numbers from 0 to 1"):format(field, i)
			end
		end
	end
	return nil
end
Registry.SpotsProblem = spotsProblem

-- What is wrong with named points, or nil: places that belong to a result (the
-- stops of a route), a list of { id, name, subtitle, icon, mapID, x, y },
-- each with a name and a place (the id, optional, is the provider's own: other
-- addons get it with the point's row). Shown folded under the result, in this
-- order, or unfolded when the entry says unfolded = true.
local function pointsProblem(points)
	if type(points) ~= "table" or #points == 0 then
		return "points must be a list of named places"
	end
	for i, point in ipairs(points) do
		if type(point) ~= "table" or type(point.name) ~= "string" or point.name == "" then
			return ("points[%d] needs a name"):format(i)
		end
		if type(point.mapID) ~= "number" or not (isCoord(point.x) and isCoord(point.y)) then
			return ("points[%d]: mapID must be a number, x and y from 0 to 1"):format(i)
		end
		if point.id ~= nil and type(point.id) ~= "string" and type(point.id) ~= "number" then
			return ("points[%d]: id must be a string or a number"):format(i)
		end
		if point.subtitle ~= nil and type(point.subtitle) ~= "string" then
			return ("points[%d]: subtitle must be a string"):format(i)
		end
	end
	return nil
end
Registry.PointsProblem = pointsProblem

-- What is wrong with sources, or nil: where to get something (an item: what
-- it drops from), a list of { name, subtitle, icon, mapID, x, y, areas }, a
-- name each; the place and areas as an entry's, and optional (a container
-- from the bags has none)
local function sourcesProblem(sources)
	if type(sources) ~= "table" then
		return "sources must be a list"
	end
	for i, source in ipairs(sources) do
		if type(source) ~= "table" or type(source.name) ~= "string" or source.name == "" then
			return ("sources[%d] needs a name"):format(i)
		end
		if source.mapID ~= nil and not (type(source.mapID) == "number" and isCoord(source.x) and isCoord(source.y)) then
			return ("sources[%d]: mapID must be a number, x and y from 0 to 1"):format(i)
		end
		if source.areas ~= nil then
			local problem = spotsProblem(source.areas, ("sources[%d].areas"):format(i))
			if problem then
				return problem
			end
		end
	end
	return nil
end
Registry.SourcesProblem = sourcesProblem

-- What is quick to check of an entry (id, name, place, category, flags), or
-- nil when it is fine
local function quickProblem(record, entry)
	if type(entry) ~= "table" then
		return "not a table"
	end
	if type(entry.id) ~= "string" and type(entry.id) ~= "number" then
		return "id is required"
	end
	if type(entry.name) ~= "string" or entry.name == "" then
		return "name is required"
	end
	if entry.mapID ~= nil or entry.x ~= nil or entry.y ~= nil then
		if type(entry.mapID) ~= "number" then
			return "mapID must be a number"
		end
		if not (isCoord(entry.x) and isCoord(entry.y)) then
			return "x and y must be numbers from 0 to 1"
		end
	end
	if entry.category ~= nil and not record.categoryIDs[entry.category] then
		return "unknown category " .. tostring(entry.category)
	end
	if entry.roams ~= nil and type(entry.roams) ~= "boolean" then
		return "roams must be true or false"
	end
	if entry.unfolded ~= nil and type(entry.unfolded) ~= "boolean" then
		return "unfolded must be true or false"
	end
	return nil
end

-- What takes long to check: every point of its route, spots, areas, named
-- points and sources
local function deepProblem(entry)
	if entry.route ~= nil then
		local problem = routeProblem(entry.route)
		if problem then
			return problem
		end
	end
	if entry.spots ~= nil then
		local problem = spotsProblem(entry.spots)
		if problem then
			return problem
		end
	end
	if entry.areas ~= nil then
		local problem = spotsProblem(entry.areas, "areas")
		if problem then
			return problem
		end
	end
	if entry.points ~= nil then
		local problem = pointsProblem(entry.points)
		if problem then
			return problem
		end
	end
	if entry.sources ~= nil then
		return sourcesProblem(entry.sources)
	end
	return nil
end

-- Returns nil if the entry is fine, or what is wrong with it.
local function entryProblem(record, entry)
	return quickProblem(record, entry) or deepProblem(entry)
end
Registry.EntryProblem = entryProblem
Registry.QuickProblem = quickProblem -- /ms debug perf check

-- MapScout's own providers: their entries are built by code the tests check,
-- so the game only checks what is quick (ns.TESTS: the tests check it all)
local trusted = {}

function Registry.Trust(id)
	trusted[id] = true
end

function Registry.IsTrusted(id)
	return trusted[id] == true
end

-- A list longer than this is checked in steps (also MapScout's own: in the
-- game even the quick checks of 9,000 entries took 70 ms at login)
Registry.STEP_ABOVE = 300

-- Saved state ---------------------------------------------------------------

local function savedOptions()
	return ns.db and ns.db.options
end

local function wantsEnabled(record)
	local options = savedOptions()
	local saved = options and options.providers[record.id]
	if saved ~= nil then
		return saved
	end
	return record.spec.defaultEnabled ~= false
end

-- Calling provider code -----------------------------------------------------

local disable -- defined below

-- An error's text, short, for the options (#51): without the path to the
-- AddOns folder, at most ERROR_TEXT characters
Registry.ERROR_TEXT = 160
function Registry.ShortError(err)
	local text = tostring(err or ""):gsub("^.-[Ii]nterface[/\\][Aa]dd[Oo]ns[/\\]", "")
	if #text > Registry.ERROR_TEXT then
		text = text:sub(1, Registry.ERROR_TEXT - 3) .. "..."
	end
	return text
end

-- Calls one of the provider's functions safely. After MAX_ERRORS failures the
-- provider is turned off for this session (not saved) with one chat message;
-- its last error stays in record.lastError (its options row says it, #51).
local function callProvider(record, field, ...)
	local fn = record.spec[field]
	if not fn then
		return true
	end
	if record.failed then
		return false -- turned off after errors: its code doesn't run again this session
	end
	local caught
	local results = { xpcall(fn, function(err)
		caught = err
		return geterrorhandler()(err) -- reported as any error (BugSack...)
	end, ...) }
	if not results[1] then
		record.lastError = Registry.ShortError(caught)
		record.errors = record.errors + 1
		if record.errors >= MAX_ERRORS and not record.failed then
			record.failed = true
			ns.Print(L.PROVIDER_FAILED:format(record.spec.name, record.errors))
			disable(record)
		end
	end
	return unpack(results)
end
Registry.Call = callProvider

-- how: "login" when turned on at login (Registry.ReleaseEnables): other
-- addons are not told of those one by one
local function enable(record, how)
	record.waiting = nil
	if record.enabled or record.failed then
		return
	end
	local started = debugprofilestop()
	record.enabled = true
	notify("toggled", record.id, true, how)
	if record.pendingEntries then -- set before login: older than what OnEnable may push
		local list, options = record.pendingEntries, record.pendingOptions
		record.pendingEntries, record.pendingOptions = nil, nil
		record.handle:SetEntries(list, options)
	end
	callProvider(record, "OnEnable")
	record.enableMs = debugprofilestop() - started -- /ms debug perf
end

function disable(record)
	if not record.enabled then
		return
	end
	record.enabled = false
	record.entries = {}
	record.checking = nil -- a list still being checked is dropped
	record.pendingEntries, record.pendingOptions = nil, nil
	notify("toggled", record.id, false)
	if not record.failed then
		callProvider(record, "OnDisable")
	end
end

-- Provider handle (what RegisterProvider returns) ---------------------------

local Handle = {}
Handle.__index = Handle

-- Checks the job's entries from job.i up to `last`, keeping the good ones
local function checkSome(job, record, last)
	local list, entries = job.list, job.entries
	for i = job.i, last do
		local entry = list[i]
		local problem = quickProblem(record, entry) or (not job.quick and deepProblem(entry)) or nil
		if problem then
			job.skipped = job.skipped + 1
			job.firstProblem = job.firstProblem or problem
		else
			entries[#entries + 1] = job.frozen and entry or ns.CopyTable(entry)
		end
	end
	job.i = last + 1
end

local function finishCheck(record, job)
	record.entries = job.entries
	record.skipped = job.skipped
	if job.skipped > 0 and not record.warnedEntries then
		record.warnedEntries = true
		geterrorhandler()(("MapScout: provider %q: %d entries skipped (first problem: %s)"):format(record.id,
			job.skipped, job.firstProblem))
	end
	notify("entries", record.id)
end

-- Entries per piece of a step: the time is looked at between pieces
Registry.CHECK_PIECE = 25

-- One step of checking a long list: as much as the frame budget lets, then
-- the next frame. Gone when the provider is turned off or gives a new list.
local function checkStep(record, job)
	if record.checking ~= job or not record.enabled then
		return
	end
	local budget = ns.FrameBudget()
	if budget > 0 then
		local started, total = debugprofilestop(), #job.list
		repeat
			checkSome(job, record, math.min(job.i + Registry.CHECK_PIECE - 1, total))
		until job.i > total or debugprofilestop() - started >= budget
		ns.SpendFrameBudget(debugprofilestop() - started, ns.LOADING_SELF) -- still loading (#628)
	end
	if job.i > #job.list then
		record.checking = nil
		finishCheck(record, job)
	else
		C_Timer.After(0, function()
			checkStep(record, job)
		end)
	end
end

function Handle:SetEntries(list, options)
	local record = self.record
	if type(list) ~= "table" then
		error("provider:SetEntries needs a list", 2)
	end
	if options ~= nil and type(options) ~= "table" then
		error("provider:SetEntries: options must be a table", 2)
	end
	if not record.active then
		record.pendingEntries, record.pendingOptions = list, options -- applied when MapScout is ready
		return
	end
	if not record.enabled then
		if record.waiting then -- turned on in a moment (Registry.ReleaseEnables): kept till then
			record.pendingEntries, record.pendingOptions = list, options
		end
		return -- nothing is kept for a disabled provider
	end
	local quick = trusted[record.id] and not ns.TESTS
	local job = { list = list, frozen = options ~= nil and options.frozen == true, quick = quick, i = 1,
		entries = {}, skipped = 0 }
	record.checking = nil -- a newer list replaces one still being checked
	if #list <= Registry.STEP_ABOVE then
		local started = debugprofilestop()
		checkSome(job, record, #list)
		local checked = debugprofilestop()
		finishCheck(record, job)
		record.timing = { check = checked - started, notify = debugprofilestop() - checked } -- /ms debug perf
	else
		record.checking = job
		checkStep(record, job)
	end
end

function Handle:Invalidate(mapID)
	if self.record.active and self.record.enabled then
		notify("invalidate", self.record.id, mapID)
	end
end

function Handle:IsEnabled()
	return self.record.enabled == true
end

-- Registration --------------------------------------------------------------

-- The @ words of a provider or category (filter + filterAliases), normalized
local function filterWords(spec)
	local words, result = { spec.filter }, {}
	for _, alias in ipairs(spec.filterAliases or {}) do
		words[#words + 1] = alias
	end
	for _, word in pairs(words) do
		local normalized = ns.Normalize(word)
		if normalized ~= "" then
			result[#result + 1] = normalized
		end
	end
	return result
end

local function create(id, spec)
	validateSpec(id, spec)
	local existing = providers[id]
	if existing then
		if existing.spec == spec and not existing.active then
			return existing -- the same call, queued before login
		end
		fail(id, "a provider with this id is already registered")
	end
	local record = {
		id = id, spec = spec, enabled = false, errors = 0, entries = {},
		categoryIDs = {}, filters = {}, categoryFilters = {},
	}
	record.filters = filterWords(spec)
	for _, category in ipairs(spec.categories or {}) do
		record.categoryIDs[category.id] = true
		for _, word in ipairs(filterWords(category)) do
			record.categoryFilters[word] = record.categoryFilters[word] or {}
			table.insert(record.categoryFilters[word], category.id)
		end
	end
	record.handle = setmetatable({ record = record }, Handle)
	providers[id] = record
	order[#order + 1] = id
	return record
end

-- At login (Registry.HoldEnables) providers are not turned on as they
-- register: they wait, and Registry.ReleaseEnables turns them on one per frame
-- (#488: all at once took 45 ms in one frame)
local holding

local function activate(id, spec)
	local record = create(id, spec)
	if not record.active then
		record.active = true
		notify("registered", id)
		if wantsEnabled(record) and holding then
			record.waiting = true
			holding[#holding + 1] = record
		elseif wantsEnabled(record) then
			enable(record)
		else
			record.pendingEntries = nil
		end
	end
	return record.handle
end

function Registry.HoldEnables()
	holding = holding or {}
end

-- How often the player chose each provider's results ({ [id] = count }),
-- from the choices remembered (ns.db.frequency, keys "provider:id")
local function uses()
	local count = {}
	for key, frequency in pairs(ns.db and ns.db.frequency or {}) do
		local id = type(key) == "string" and key:match("^([^:]+):")
		if id and type(frequency) == "table" then
			count[id] = (count[id] or 0) + (frequency.count or 0)
		end
	end
	return count
end

-- Turns on the providers that waited, the most used first, one per frame
-- (all at once in the tests: ns.TESTS); then tells "started", once
function Registry.ReleaseEnables()
	local list = holding or {}
	holding = nil
	local count, place = uses(), {}
	for i, record in ipairs(list) do
		place[record] = i
	end
	table.sort(list, function(a, b)
		local ca, cb = count[a.id] or 0, count[b.id] or 0
		if ca ~= cb then
			return ca > cb
		end
		return place[a] < place[b]
	end)
	local i = 0
	local function step()
		i = i + 1
		local record = list[i]
		if not record then
			notify("started") -- every provider on at login is on now (#747)
			return
		end
		-- still registered, and still wanted (the player may have turned it off meanwhile)
		if record.waiting and providers[record.id] == record and wantsEnabled(record) then
			enable(record, "login")
		end
		record.waiting = nil
		if ns.TESTS then
			step()
		else
			C_Timer.After(0, step)
		end
	end
	step()
end

local function unregister(id)
	local record = providers[id]
	if not record then
		return
	end
	disable(record)
	providers[id] = nil
	for i, other in ipairs(order) do
		if other == id then
			table.remove(order, i)
			break
		end
	end
	notify("removed", id)
end

API.Define("RegisterProvider", activate, {
	queue = true,
	early = function(id, spec)
		return create(id, spec).handle
	end,
})
API.Define("UnregisterProvider", unregister, { queue = true })

-- For MapScout itself (search, options) ---------------------------------------

-- Whether the player has a provider on (chosen or by default), even while
-- it waits to be turned on at login (#620: a card says it is loading)
function Registry.IsWanted(id)
	local record = providers[id]
	return record ~= nil and wantsEnabled(record) == true
end

function Registry.Get(id)
	return providers[id]
end

-- Registered providers, in registration order
function Registry.List()
	local list = {}
	for _, id in ipairs(order) do
		list[#list + 1] = providers[id]
	end
	return list
end

-- Turns a provider on or off and saves the choice (the options panel uses it).
function Registry.SetEnabled(id, on)
	local record = providers[id]
	if not record then
		return
	end
	local options = savedOptions()
	if options then
		local default = record.spec.defaultEnabled ~= false
		if on == default then
			options.providers[id] = nil -- only choices that differ from the default are saved
		else
			options.providers[id] = on
		end
	end
	if on then
		enable(record)
	else
		disable(record)
	end
end

function Registry.IsCategoryEnabled(id, categoryID)
	local options = savedOptions()
	return not (options and options.categories[id .. "." .. categoryID] == false)
end

-- Turns one category of a provider on or off (on is the default: only "off"
-- is saved). Its entries stay indexed; searches leave them out.
function Registry.SetCategoryEnabled(id, categoryID, on)
	local options = savedOptions()
	if options then
		if on then
			options.categories[id .. "." .. categoryID] = nil
		else
			options.categories[id .. "." .. categoryID] = false -- ("x and false or nil" is always nil)
		end
	end
	notify("categories", id, categoryID)
end

-- More categories for a provider already registered, after its own
-- (public as MapScoutAPI:AddCategories, API/Settings.lua): a connector
-- adds the kinds of service only it gives to our services. Before its
-- entries are pushed (they are checked against its categories).
-- list: { { id, name, filter, filterAliases }, ... }; ids it has are skipped.
function Registry.AddCategories(id, list)
	local record = providers[id]
	if not record then
		return
	end
	record.spec.categories = record.spec.categories or {}
	for _, category in ipairs(list) do
		if not record.categoryIDs[category.id] then
			table.insert(record.spec.categories, category)
			record.categoryIDs[category.id] = true
			for _, word in ipairs(filterWords(category)) do
				record.categoryFilters[word] = record.categoryFilters[word] or {}
				table.insert(record.categoryFilters[word], category.id)
			end
		end
	end
	notify("categories", id)
end

-- Settings of a provider: on/off choices that change what it gives (which
-- available quests to show...), shown in the options under its categories.
-- For MapScout's own providers for now (not in the public API).
-- list: { { id = "highLevel", name = "...", tooltip = "...", default = false }, ... }
-- Only values that differ from the default are saved ("providerID.settingID").
local settingsOf = {} -- providerID -> list
function Registry.AddSettings(id, list)
	settingsOf[id] = list
end

function Registry.Settings(id)
	return settingsOf[id] or {}
end

local function findSetting(id, settingID)
	for _, setting in ipairs(settingsOf[id] or {}) do
		if setting.id == settingID then
			return setting
		end
	end
end

function Registry.GetSetting(id, settingID)
	local setting = findSetting(id, settingID)
	local options = savedOptions()
	local saved = options and options.settings[id .. "." .. settingID]
	if saved ~= nil then
		return saved
	end
	return setting and setting.default or false
end

function Registry.SetSetting(id, settingID, value)
	local setting = findSetting(id, settingID)
	local options = savedOptions()
	if options then
		if value == (setting and setting.default or false) then
			options.settings[id .. "." .. settingID] = nil
		else
			options.settings[id .. "." .. settingID] = value
		end
	end
	notify("setting", id, settingID)
end

-- Back to the defaults: every saved choice of providers, categories and settings forgotten.
function Registry.ResetChoices()
	local options = savedOptions()
	if options then
		for key in pairs(options.categories) do
			options.categories[key] = nil
		end
		for key in pairs(options.settings) do
			options.settings[key] = nil
		end
	end
	for id in pairs(settingsOf) do
		notify("setting", id)
	end
	for _, id in ipairs(order) do
		local record = providers[id]
		Registry.SetEnabled(id, record.spec.defaultEnabled ~= false)
	end
	notify("categories")
end

-- The providers registered inside another one (spec.parent), in registration order
function Registry.Children(id)
	local list = {}
	for _, other in ipairs(order) do
		local record = providers[other]
		if record.spec.parent == id and other ~= id then
			list[#list + 1] = record
		end
	end
	return list
end

-- A provider's word selects it and the providers inside it (@service: trainers too)
local function addWhole(found, id)
	found[#found + 1] = { provider = id }
	for _, child in ipairs(Registry.Children(id)) do
		found[#found + 1] = { provider = child.id }
	end
end

-- What an @ word selects: a list of { provider = id, category = id or nil }.
-- A provider's word selects the whole provider (and the ones inside it); a
-- category's word, that category.
-- normalized: the word is already normalized (skips doing it again).
function Registry.FindByFilter(word, normalized)
	if not normalized then
		word = ns.Normalize(word)
	end
	local found = {}
	for _, id in ipairs(order) do
		local record = providers[id]
		local whole = false
		for _, filter in ipairs(record.filters) do
			if filter == word then
				whole = true
				addWhole(found, id)
				break
			end
		end
		if not whole then
			for _, categoryID in ipairs(record.categoryFilters[word] or {}) do
				found[#found + 1] = { provider = id, category = categoryID }
			end
		end
	end
	return found
end

-- What an @ word being typed selects: the filters whose word starts with it
-- ("zon" -> zones, zonas). Same list form as FindByFilter.
function Registry.FindByFilterPrefix(start)
	start = ns.Normalize(start)
	local found, seen = {}, {}
	if start == "" then
		return found
	end
	local function add(id, category)
		local key = id .. "." .. tostring(category)
		if not seen[key] then
			seen[key] = true
			found[#found + 1] = { provider = id, category = category }
		end
	end
	for _, id in ipairs(order) do
		local record = providers[id]
		local whole = false
		for _, filter in ipairs(record.filters) do
			if filter:sub(1, #start) == start then
				whole = true
				add(id)
				for _, child in ipairs(Registry.Children(id)) do
					add(child.id)
				end
				break
			end
		end
		if not whole then
			for word, categories in pairs(record.categoryFilters) do
				if word:sub(1, #start) == start then
					for _, categoryID in ipairs(categories) do
						add(id, categoryID)
					end
				end
			end
		end
	end
	return found
end

-- The @ words of a provider or category: the main one to show and the others.
-- The main one is the first that heads a list of the player's language
-- (ns.W: singular, no accents); in English, or for another addon's
-- provider, its filter. The others: the player's language first, then English.
-- The options and the @ suggestions show the main one.
-- (words: the player's language lists, ns.W by default)
local localMain, localWord, madeFrom -- sets of those words, made once
function Registry.Words(spec, words)
	words = words or ns.W
	if madeFrom ~= words then
		localMain, localWord, madeFrom = {}, {}, words
		for _, list in pairs(words) do
			for i, word in ipairs(list) do
				localWord[word:lower()] = true
				if i == 1 then
					localMain[word:lower()] = true
				end
			end
		end
	end
	local all, seen = {}, {}
	for _, word in ipairs({ spec.filter or false, unpack(spec.filterAliases or {}) }) do
		word = type(word) == "string" and word:lower() or ""
		if word ~= "" and not seen[word] then
			seen[word] = true
			all[#all + 1] = word
		end
	end
	local main = all[1]
	for _, word in ipairs(all) do
		if localMain[word] then
			main = word
			break
		end
	end
	local others = {}
	for pass = 1, 2 do -- the player's language first
		for _, word in ipairs(all) do
			if word ~= main and (localWord[word] == true) == (pass == 1) then
				others[#others + 1] = word
			end
		end
	end
	return main, others
end

-- Names and @ words more than one provider or category has (#204), compared
-- as the search compares them (ns.Normalize): { names = { { text, ids } },
-- words = { { word, owners } } }, each sorted. Never an error: names come
-- translated from addons that don't know each other, and an @ word may be
-- shared on purpose (an addon's results next to ours under "@flights").
function Registry.Shared()
	local names, words = {}, {}
	local function note(into, key, owner)
		if key and key ~= "" then
			local list = into[key] or {}
			into[key] = list
			for _, already in ipairs(list) do
				if already == owner then
					return
				end
			end
			list[#list + 1] = owner
		end
	end
	local function norm(text)
		return type(text) == "string" and ns.Normalize(text) or nil
	end
	for _, record in ipairs(Registry.List()) do
		note(names, norm(record.spec.name), record.id)
		local own = { record.spec.filter }
		for _, word in ipairs(record.spec.filterAliases or {}) do
			own[#own + 1] = word
		end
		for _, word in ipairs(own) do
			note(words, norm(word), record.id)
		end
		for _, category in ipairs(record.spec.categories or {}) do
			local catWords = { category.filter }
			for _, word in ipairs(category.filterAliases or {}) do
				catWords[#catWords + 1] = word
			end
			for _, word in ipairs(catWords) do
				note(words, norm(word), record.id .. "/" .. category.id)
			end
		end
	end
	local function several(into)
		local out = {}
		for key, owners in pairs(into) do
			if #owners > 1 then
				table.sort(owners)
				out[#out + 1] = { key, owners }
			end
		end
		table.sort(out, function(a, b) return a[1] < b[1] end)
		return out
	end
	return { names = several(names), words = several(words) }
end

-- /ms debug providers ------------------------------------------------------------

ns.RegisterDebug("providers", function()
	local list = Registry.List()
	if #list == 0 then
		ns.Print(L.DEBUG_PROVIDERS_NONE)
		return
	end
	ns.Print(L.DEBUG_PROVIDERS_TITLE:format(#list))
	for _, record in ipairs(list) do
		local state = record.failed and L.PROVIDER_STATE_FAILED or (record.enabled and L.PROVIDER_STATE_ON or L.PROVIDER_STATE_OFF)
		DEFAULT_CHAT_FRAME:AddMessage(L.DEBUG_PROVIDERS_LINE:format(record.id, record.spec.name, state, #record.entries,
			record.errors, #record.filters > 0 and ("@" .. table.concat(record.filters, " @")) or "-"))
	end
	-- what more than one has (#204): fine, but its authors should know
	local shared = Registry.Shared()
	for _, each in ipairs(shared.names) do
		DEFAULT_CHAT_FRAME:AddMessage(L.DEBUG_PROVIDERS_SAME_NAME:format(each[1], table.concat(each[2], ", ")))
	end
	for _, each in ipairs(shared.words) do
		DEFAULT_CHAT_FRAME:AddMessage(L.DEBUG_PROVIDERS_SAME_WORD:format(each[1], table.concat(each[2], ", ")))
	end
end, L.DEBUG_PROVIDERS)
