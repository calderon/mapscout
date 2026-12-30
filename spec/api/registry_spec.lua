-- API/Registry.lua: search providers registered through MapScoutAPI
describe("API/Registry.lua", function()
	local ns, frame, Registry, events

	local function load(saved)
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[1]
		for _, file in ipairs({ "Core/Util.lua", "Core/DB.lua", "API/MapScoutAPI.lua", "API/Registry.lua" }) do
			LoadAddonFile(file, ns)
		end
		Registry = ns.Registry
		events = {}
		Registry.Listen(function(what, id, ...)
			if what == "started" then -- its own test
				return
			end
			events[#events + 1] = table.concat({ what, id, tostring((...)) }, " ")
		end)
		_G.MapScoutDB = saved
		frame:Fire("ADDON_LOADED", "MapScout")
	end

	local function login()
		frame:Fire("PLAYER_LOGIN")
	end

	local function entry(id, extra)
		local e = { id = id, name = "Entry " .. id, mapID = 1453, x = 0.5, y = 0.5 }
		for k, v in pairs(extra or {}) do
			e[k] = v
		end
		return e
	end

	before_each(function()
		ResetWoW()
	end)

	describe("registering", function()
		it("waits for login, then enables and calls OnEnable", function()
			load()
			local enabled = 0
			local provider = MapScoutAPI:RegisterProvider("test", { name = "Test", OnEnable = function() enabled = enabled + 1 end })
			assert.is_false(provider:IsEnabled())
			assert.are.equal(0, enabled)
			login()
			assert.is_true(provider:IsEnabled())
			assert.are.equal(1, enabled)
		end)

		it("registers at once after login", function()
			load()
			login()
			local provider = MapScoutAPI:RegisterProvider("late", { name = "Late" })
			assert.is_true(provider:IsEnabled())
			assert.are.equal("Late", Registry.Get("late").spec.name)
		end)

		it("keeps entries set before login and applies them before OnEnable", function()
			load()
			local provider
			provider = MapScoutAPI:RegisterProvider("early", {
				name = "Early",
				OnEnable = function()
					assert.are.equal(1, #Registry.Get("early").entries) -- already there
				end,
			})
			provider:SetEntries({ entry(1) })
			login()
			assert.are.equal(1, #Registry.Get("early").entries)
		end)

		it("lists providers in order", function()
			load()
			login()
			MapScoutAPI:RegisterProvider("a", { name = "A" })
			MapScoutAPI:RegisterProvider("b", { name = "B" })
			assert.are.same({ "a", "b" }, { Registry.List()[1].id, Registry.List()[2].id })
		end)

		it("rejects a bad spec with a clear message", function()
			load()
			local function message(id, spec)
				local ok, err = pcall(MapScoutAPI.RegisterProvider, MapScoutAPI, id, spec)
				assert.is_false(ok)
				return err
			end
			assert.matches("name is required", message("x", {}), 1, true)
			assert.matches("must be a word", message("bad id", { name = "X" }), 1, true)
			assert.matches("OnDisable must be a function", message("x", { name = "X", OnDisable = 1 }), 1, true)
			assert.matches("categories[1] needs an id and a name", message("x", { name = "X", categories = { {} } }), 1, true)
			assert.matches("second argument must be a table", message("x", nil), 1, true)
			MapScoutAPI:RegisterProvider("dup", { name = "Dup" })
			assert.matches("already registered", message("dup", { name = "Dup" }), 1, true)
		end)
	end)

	describe("entries", function()
		it("stores copies of valid entries and tells the listeners", function()
			load()
			login()
			local provider = MapScoutAPI:RegisterProvider("p", { name = "P" })
			local list = { entry(1), entry(2) }
			provider:SetEntries(list)
			list[1].name = "changed later"
			local stored = Registry.Get("p").entries
			assert.are.equal(2, #stored)
			assert.are.equal("Entry 1", stored[1].name)
			assert.are.equal("entries p nil", events[#events])
		end)

		it("keeps frozen entries themselves, still without the invalid ones", function()
			load()
			local provider = MapScoutAPI:RegisterProvider("p", { name = "P" })
			local early = { entry(9) }
			provider:SetEntries(early, { frozen = true }) -- before login: kept for later
			login()
			assert.are.equal(early[1], Registry.Get("p").entries[1])
			local list = { entry(1), { id = 2 }, entry(3) }
			provider:SetEntries(list, { frozen = true })
			local stored = Registry.Get("p").entries
			assert.are.equal(2, #stored)
			assert.are.equal(list[1], stored[1])
			assert.are.equal(list[3], stored[2])
			assert.are_not.equal(list, stored)
			assert.has_error(function() provider:SetEntries(list, true) end)
		end)

		it("skips invalid entries and reports them once", function()
			load()
			login()
			local provider = MapScoutAPI:RegisterProvider("p", { name = "P", categories = { { id = "shops", name = "Shops" } } })
			provider:SetEntries({
				entry(1),
				{ id = 2 }, -- no name
				entry(3, { x = 1.5 }), -- bad coords
				entry(4, { mapID = "x" }),
				entry(5, { category = "nope" }),
				entry(6, { category = "shops" }),
				{ id = 7, name = "No position" }, -- fine: only actions
			})
			local stored = Registry.Get("p").entries
			assert.are.equal(3, #stored)
			assert.are.equal(4, Registry.Get("p").skipped)
			assert.are.equal(1, #ReportedErrors)
			assert.matches("4 entries skipped (first problem: name is required)", ReportedErrors[1], 1, true)
			provider:SetEntries({ { id = 8 } })
			assert.are.equal(1, #ReportedErrors) -- only once per provider
		end)

		it("takes compact places (MapScoutAPI:Area) and tables in areas and spots, and tells a bad one (#418)", function()
			load()
			LoadAddonFile("API/Utilities.lua", ns)
			login()
			local provider = MapScoutAPI:RegisterProvider("p", { name = "P" })
			provider:SetEntries({
				entry(1, { areas = { MapScoutAPI:Area(1429, { 0.1, 0.2, 0.3, 0.4, 0.5, 0.6 }) } }),
				entry(2, { spots = { { mapID = 1429, points = { 0.1, 0.2 } }, MapScoutAPI:Area(1429, { 0.5, 0.5 }) } }),
				entry(3, { areas = { "oops" } }),
			})
			assert.are.equal(2, #Registry.Get("p").entries)
			assert.matches("areas[1]: not a place made by MapScoutAPI:Area", ReportedErrors[1], 1, true)
			assert.is_nil(MapScoutAPI:Area(1429, { 0.1 })) -- odd
			assert.is_nil(MapScoutAPI:Area(0, { 0.1, 0.2 })) -- no map
			assert.is_nil(MapScoutAPI:Area(1429, { "a", 0.2 }))
		end)

		it("checks the roams flag and the route of an entry", function()
			load()
			login()
			local provider = MapScoutAPI:RegisterProvider("p", { name = "P" })
			local route = { { mapID = 1455, points = { 0.1, 0.2, 0.3, 0.4 } } }
			provider:SetEntries({
				entry(1, { roams = true }),
				entry(2, { route = route }),
				entry(3, { roams = "yes" }),
				entry(4, { route = { { mapID = 1455, points = { 0.1, 0.2 } } } }), -- one point
				entry(5, { route = { { points = { 0.1, 0.2, 0.3, 0.4 } } } }), -- no map
				entry(6, { route = { { mapID = 1455, points = { 0.1, 0.2, 3, 0.4 } } } }), -- off the map
				entry(7, { route = { 5 } }),
			})
			local stored = Registry.Get("p").entries
			assert.are.equal(2, #stored)
			assert.are.same(route, stored[2].route)
			assert.are.equal(5, Registry.Get("p").skipped)
			assert.matches("first problem: roams must be true or false", ReportedErrors[1], 1, true)
			assert.is_nil(Registry.RouteProblem(route))
			assert.matches("route[1]: points must be numbers from 0 to 1", Registry.RouteProblem({ { mapID = 1, points = { 0, 0, 2, 0 } } }), 1, true)
		end)

		it("checks the spots of an entry: one point or more on a map", function()
			load()
			login()
			local provider = MapScoutAPI:RegisterProvider("p", { name = "P" })
			local spots = { { mapID = 1429, points = { 0.1, 0.2, 0.3, 0.4 } }, { mapID = 1455, points = { 0.5, 0.5 } } }
			provider:SetEntries({
				entry(1, { spots = spots }),
				entry(2, { spots = {} }), -- none
				entry(3, { spots = { { mapID = 1429, points = { 0.1 } } } }), -- half a point
				entry(4, { spots = { { points = { 0.1, 0.2 } } } }), -- no map
				entry(5, { spots = { { mapID = 1429, points = { 0.1, 1.5 } } } }), -- off the map
			})
			local stored = Registry.Get("p").entries
			assert.are.equal(1, #stored)
			assert.are.same(spots, stored[1].spots)
			assert.are.equal(4, Registry.Get("p").skipped)
			assert.is_nil(Registry.SpotsProblem(spots))
			assert.matches("spots[1]: points must be numbers from 0 to 1",
				Registry.SpotsProblem({ { mapID = 1, points = { 0, 2 } } }), 1, true)
		end)

		it("checks the areas of an entry: outlines or single points on a map", function()
			load()
			login()
			local provider = MapScoutAPI:RegisterProvider("p", { name = "P" })
			local areas = { { mapID = 1429, points = { 0.1, 0.1, 0.2, 0.1, 0.2, 0.3 } }, { mapID = 1455, points = { 0.5, 0.5 } } }
			provider:SetEntries({
				entry(1, { areas = areas }),
				entry(2, { areas = {} }), -- none
				entry(3, { areas = { { mapID = 1429, points = { 0.1, 2 } } } }), -- off the map
			})
			local stored = Registry.Get("p").entries
			assert.are.equal(1, #stored)
			assert.are.same(areas, stored[1].areas)
			assert.are.equal(2, Registry.Get("p").skipped)
			assert.matches("areas[1]: points must be numbers from 0 to 1",
				Registry.SpotsProblem({ { mapID = 1, points = { 0, 2 } } }, "areas"), 1, true)
		end)

		it("checks the sources of an entry: a name each, a place and areas when they have them", function()
			load()
			login()
			local provider = MapScoutAPI:RegisterProvider("p", { name = "P" })
			local sources = {
				{ name = "Minero kóbold", mapID = 1429, x = 0.5, y = 0.5, areas = { { mapID = 1429, points = { 0.5, 0.5 } } } },
				{ name = "Efigie de cera" }, -- a container: no place
			}
			provider:SetEntries({
				entry(1, { sources = sources }),
				entry(2, { sources = { { subtitle = "no name" } } }),
				entry(3, { sources = { { name = "A", mapID = 1429, x = 2, y = 0.5 } } }), -- off the map
				entry(4, { sources = { { name = "A", areas = { { mapID = 1429, points = { 0.1 } } } } } }),
				entry(5, { sources = "none" }),
			})
			local stored = Registry.Get("p").entries
			assert.are.equal(1, #stored)
			assert.are.same(sources, stored[1].sources)
			assert.are.equal(4, Registry.Get("p").skipped)
			assert.matches("sources[1].areas[1] needs a mapID",
				Registry.SourcesProblem({ { name = "A", areas = { { points = { 0.1, 0.1 } } } } }), 1, true)
		end)

		it("checks the named points of an entry: a name and a place each", function()
			load()
			login()
			local provider = MapScoutAPI:RegisterProvider("p", { name = "P" })
			local points = {
				{ name = "Buzón", subtitle = "Mi ruta · 1/2", mapID = 1429, x = 0.5, y = 0.5 },
				{ name = "Herrero", mapID = 1455, x = 0.2, y = 0.3 },
			}
			provider:SetEntries({
				entry(1, { points = points }),
				entry(2, { points = {} }), -- none
				entry(3, { points = { { mapID = 1429, x = 0.5, y = 0.5 } } }), -- no name
				entry(4, { points = { { name = "A", mapID = 1429, x = 2, y = 0.5 } } }), -- off the map
				entry(5, { points = { { name = "A", subtitle = 3, mapID = 1429, x = 0.5, y = 0.5 } } }),
			})
			local stored = Registry.Get("p").entries
			assert.are.equal(1, #stored)
			assert.are.same(points, stored[1].points)
			assert.are.equal(4, Registry.Get("p").skipped)
			assert.matches("points[1] needs a name", Registry.PointsProblem({ { mapID = 1, x = 0, y = 0 } }), 1, true)
		end)

		it("forwards Invalidate to the listeners", function()
			load()
			login()
			MapScoutAPI:RegisterProvider("p", { name = "P" }):Invalidate(1453)
			assert.are.equal("invalidate p 1453", events[#events])
		end)
	end)

	describe("checking entries in steps and trusting our own (#421)", function()
		local function long(n, bad)
			local list = {}
			for i = 1, n do
				list[i] = entry(i, { areas = { { mapID = 1429, points = { 0.1, 0.2, 0.3, 0.4, 0.5, 0.6 } } } })
			end
			for _, i in ipairs(bad or {}) do
				list[i].areas = { { mapID = 1429, points = { 2, 2 } } } -- off the map
			end
			return list
		end

		local function setup()
			load()
			login()
			Registry.STEP_ABOVE, Registry.CHECK_PIECE = 10, 5
			-- every piece takes 1 ms of a 4 ms budget: a few pieces per frame
			local clock = 0
			StubGlobals({ debugprofilestop = function()
				clock = clock + 1
				return clock
			end })
		end

		it("checks another addon's long list in steps, then gives its entries at once", function()
			setup()
			local provider = MapScoutAPI:RegisterProvider("p", { name = "P" })
			provider:SetEntries({ entry("old") })
			events = {}
			provider:SetEntries(long(60, { 7, 40 }))
			assert.are.equal(1, #Registry.Get("p").entries) -- the old ones until the check ends
			assert.are.same({}, events)
			local frames = 0
			while PendingTimers() > 0 do
				RunTimers()
				frames = frames + 1
			end
			assert.is_true(frames > 1)
			assert.are.equal(58, #Registry.Get("p").entries)
			assert.are.equal(2, Registry.Get("p").skipped)
			assert.are.equal(1, #ReportedErrors)
			assert.matches("areas[1]: points must be numbers from 0 to 1", ReportedErrors[1], 1, true)
			assert.are.same({ "entries p nil" }, events)
		end)

		it("checks a short list from another addon at once", function()
			setup()
			local provider = MapScoutAPI:RegisterProvider("p", { name = "P" })
			provider:SetEntries(long(10, { 3 }))
			assert.are.equal(9, #Registry.Get("p").entries)
			assert.are.equal(0, PendingTimers())
		end)

		it("drops a list still being checked when a newer one comes or the provider is turned off", function()
			setup()
			local provider = MapScoutAPI:RegisterProvider("p", { name = "P" })
			provider:SetEntries(long(60))
			provider:SetEntries({ entry("new") })
			while PendingTimers() > 0 do
				RunTimers()
			end
			assert.are.equal(1, #Registry.Get("p").entries)
			assert.are.equal("new", Registry.Get("p").entries[1].id)
			provider:SetEntries(long(60))
			Registry.SetEnabled("p", false)
			while PendingTimers() > 0 do
				RunTimers()
			end
			assert.are.same({}, Registry.Get("p").entries)
		end)

		it("in the game, checks only what is quick for MapScout's own providers, in steps when long", function()
			setup()
			ns.TESTS = nil -- as in the game
			Registry.Trust("own")
			assert.is_true(Registry.IsTrusted("own"))
			local provider = MapScoutAPI:RegisterProvider("own", { name = "Own" })
			local short = long(10, { 3 })
			provider:SetEntries(short, { frozen = true })
			assert.are.equal(0, PendingTimers())
			assert.are.equal(10, #Registry.Get("own").entries) -- the bad areas pass
			local list = long(60, { 7 })
			list[8] = { id = 8 } -- no name: still caught
			provider:SetEntries(list, { frozen = true })
			assert.are.equal(10, #Registry.Get("own").entries) -- the old ones until the check ends
			while PendingTimers() > 0 do
				RunTimers()
			end
			assert.are.equal(59, #Registry.Get("own").entries)
			assert.matches("name is required", ReportedErrors[1], 1, true)
		end)

		it("in the tests, checks MapScout's own providers in full", function()
			setup()
			Registry.Trust("own")
			local provider = MapScoutAPI:RegisterProvider("own", { name = "Own" })
			provider:SetEntries(long(8, { 7 }), { frozen = true })
			assert.are.equal(7, #Registry.Get("own").entries)
		end)
	end)

	describe("turning providers on at login in steps (#488)", function()
		it("turns them on one per frame, the most used first, keeping entries pushed meanwhile", function()
			load({ frequency = { ["b:1"] = { count = 5 }, ["c:1"] = { count = 2 }, ["c:2"] = { count = 1 } } })
			ns.TESTS = nil -- as in the game
			local order = {}
			local a = MapScoutAPI:RegisterProvider("a", { name = "A", OnEnable = function() order[#order + 1] = "a" end })
			MapScoutAPI:RegisterProvider("b", { name = "B", OnEnable = function() order[#order + 1] = "b" end })
			MapScoutAPI:RegisterProvider("c", { name = "C", OnEnable = function() order[#order + 1] = "c" end })
			local hows, started = {}, 0
			Registry.Listen(function(what, id, _, how)
				if what == "toggled" then
					hows[id] = how
				elseif what == "started" then
					started = started + 1
				end
			end)
			login()
			assert.are.same({ "b" }, order) -- one in the frame of login
			a:SetEntries({ entry(1) }) -- before it is on: kept for then
			RunTimers()
			assert.are.same({ "b", "c" }, order)
			assert.is_false(a:IsEnabled())
			RunTimers()
			assert.are.same({ "b", "c", "a" }, order)
			assert.are.equal(0, started) -- told once all are on, in the next frame (#747)
			RunTimers()
			assert.are.equal(1, started)
			assert.are.equal(0, PendingTimers())
			assert.are.equal(1, #Registry.Get("a").entries)
			-- turned on at login: marked so, and other addons are not told one by one (API/Callbacks.lua)
			assert.are.same({ a = "login", b = "login", c = "login" }, hows)
		end)

		it("leaves off one the player turns off while it waits", function()
			load()
			ns.TESTS = nil
			MapScoutAPI:RegisterProvider("a", { name = "A" })
			MapScoutAPI:RegisterProvider("b", { name = "B" })
			login()
			Registry.SetEnabled("b", false)
			while PendingTimers() > 0 do
				RunTimers()
			end
			assert.is_true(Registry.Get("a").enabled)
			assert.is_false(Registry.Get("b").enabled)
		end)
	end)

	describe("turning on and off", function()
		it("drops the entries, calls OnDisable and saves the choice", function()
			load()
			login()
			local calls = {}
			local provider = MapScoutAPI:RegisterProvider("p", {
				name = "P",
				OnEnable = function() calls[#calls + 1] = "on" end,
				OnDisable = function() calls[#calls + 1] = "off" end,
			})
			provider:SetEntries({ entry(1) })
			Registry.SetEnabled("p", false)
			assert.is_false(provider:IsEnabled())
			assert.are.equal(0, #Registry.Get("p").entries)
			assert.is_false(MapScoutDB.options.providers.p)
			provider:SetEntries({ entry(2) }) -- ignored while off
			assert.are.equal(0, #Registry.Get("p").entries)
			Registry.SetEnabled("p", true)
			assert.is_nil(MapScoutDB.options.providers.p) -- back to the default: nothing saved
			assert.are.same({ "on", "off", "on" }, calls)
			assert.matches("toggled p false", table.concat(events, ","), 1, true)
		end)

		it("respects a saved choice and defaultEnabled", function()
			load({ schema = 1, options = { providers = { saved = false } } })
			MapScoutAPI:RegisterProvider("saved", { name = "Saved" })
			MapScoutAPI:RegisterProvider("optin", { name = "Opt-in", defaultEnabled = false })
			login()
			assert.is_false(Registry.Get("saved").enabled)
			assert.is_false(Registry.Get("optin").enabled)
			Registry.SetEnabled("optin", true)
			assert.is_true(MapScoutDB.options.providers.optin)
		end)

		it("knows which categories are turned off", function()
			load({ schema = 1, options = { categories = { ["p.rares"] = false } } })
			assert.is_false(Registry.IsCategoryEnabled("p", "rares"))
			assert.is_true(Registry.IsCategoryEnabled("p", "treasures"))
		end)

		it("unregisters a provider", function()
			load()
			login()
			local off = false
			MapScoutAPI:RegisterProvider("p", { name = "P", OnDisable = function() off = true end })
			MapScoutAPI:UnregisterProvider("p")
			assert.is_true(off)
			assert.is_nil(Registry.Get("p"))
			assert.are.equal(0, #Registry.List())
		end)
	end)

	describe("shared names and @ words (#204)", function()
		it("lists names and @ words more than one provider or category has, compared as the search does", function()
			load()
			login()
			MapScoutAPI:RegisterProvider("a", { name = "Vuelos", filter = "vuelo", filterAliases = { "Flights" } })
			MapScoutAPI:RegisterProvider("b", { name = "vuélos", filter = "flights" })
			MapScoutAPI:RegisterProvider("c", { name = "Otro", filter = "otro",
				categories = { { id = "x", name = "X", filter = "vuelo" } } })
			local shared = Registry.Shared()
			assert.are.same({ { "vuelos", { "a", "b" } } }, shared.names)
			assert.are.same({ { "flights", { "a", "b" } }, { "vuelo", { "a", "c/x" } } }, shared.words)
			assert.are.equal(0, #ChatLog) -- registering never says anything about it
			assert.has_error(function()
				MapScoutAPI:RegisterProvider("a", { name = "Otra vez" })
			end) -- the same id is still refused
		end)
	end)

	describe("errors in provider code", function()
		it("turns a provider off for the session after 3 errors, with one message", function()
			load()
			login()
			MapScoutAPI:RegisterProvider("bad", { name = "Bad", OnDisable = function() error("boom") end })
			local record = Registry.Get("bad")
			for _ = 1, 4 do
				Registry.Call(record, "OnDisable")
			end
			assert.is_true(record.failed)
			assert.is_false(record.enabled)
			assert.are.equal(3, record.errors) -- the 4th call doesn't run: it is off
			assert.are.equal(1, #ChatLog)
			assert.matches('"Bad" failed 3 times', ChatLog[1], 1, true)
			assert.is_nil(MapScoutDB.options.providers.bad) -- not saved: back after a reload
			Registry.SetEnabled("bad", true)
			assert.is_false(record.enabled) -- stays off this session
			assert.matches("boom", record.lastError, 1, true) -- its last error, for its options row (#51)
		end)

		it("keeps an error short, without the path to the AddOns folder", function()
			load()
			local long = "Interface/AddOns/Other/Core.lua:12: " .. string.rep("x", 300)
			local short = Registry.ShortError(long)
			assert.are.equal("Other/Core.lua:12: ", short:sub(1, 19))
			assert.are.equal(Registry.ERROR_TEXT, #short)
		end)

		it("survives an error in OnEnable", function()
			load()
			MapScoutAPI:RegisterProvider("x", { name = "X", OnEnable = function() error("oops") end })
			login()
			assert.are.equal(1, #ReportedErrors)
			assert.are.equal(1, Registry.Get("x").errors)
		end)
	end)

	it("turns filter words into @ filters", function()
		load()
		login()
		MapScoutAPI:RegisterProvider("bridge", { name = "Bridge", filter = "Bridge", filterAliases = { "rutas", "Route" } })
		MapScoutAPI:RegisterProvider("aliasonly", { name = "A", filterAliases = { "Rutas" } })
		assert.are.same({ "bridge", "rutas", "route" }, Registry.Get("bridge").filters)
		assert.are.same({ { provider = "bridge" }, { provider = "aliasonly" } }, Registry.FindByFilter("RUTAS"))
		assert.are.same({}, Registry.FindByFilter("nothing"))
	end)

	it("turns category filter words into @ filters for that category", function()
		load()
		login()
		MapScoutAPI:RegisterProvider("services", {
			name = "Services",
			filter = "services",
			categories = {
				{ id = "mail", name = "Mailboxes", filter = "mailbox", filterAliases = { "buzón" } },
				{ id = "bank", name = "Banks", filter = "bank" },
				{ id = "plain", name = "No words" },
			},
		})
		assert.are.same({ { provider = "services", category = "mail" } }, Registry.FindByFilter("Buzon"))
		assert.are.same({ { provider = "services" } }, Registry.FindByFilter("services"))
		local ok, err = pcall(MapScoutAPI.RegisterProvider, MapScoutAPI, "x",
			{ name = "X", categories = { { id = "a", name = "A", filter = 3 } } })
		assert.is_false(ok)
		assert.matches("filter must be a string", err, 1, true)
	end)

	it("finds the providers inside another one with its @ word", function()
		load()
		login()
		MapScoutAPI:RegisterProvider("services", { name = "Services", filter = "service",
			categories = { { id = "bank", name = "Banks", filter = "bank" } } })
		MapScoutAPI:RegisterProvider("trainers", { name = "Trainers", filter = "trainer", parent = "services" })
		assert.are.same({ { provider = "services" }, { provider = "trainers" } }, Registry.FindByFilter("service"))
		assert.are.same({ { provider = "services" }, { provider = "trainers" } }, Registry.FindByFilterPrefix("serv"))
		assert.are.same({ { provider = "trainers" } }, Registry.FindByFilter("trainer")) -- not the other way
		assert.are.same({ { provider = "services", category = "bank" } }, Registry.FindByFilter("bank"))
		assert.are.same({ "trainers" }, (function()
			local ids = {}
			for i, record in ipairs(Registry.Children("services")) do ids[i] = record.id end
			return ids
		end)())
		local ok, err = pcall(MapScoutAPI.RegisterProvider, MapScoutAPI, "x", { name = "X", parent = 3 })
		assert.is_false(ok)
		assert.matches("parent must be a string", err, 1, true)
	end)

	it("/ms debug providers lists them", function()
		load()
		SlashCmdList.MAPSCOUT("debug providers")
		assert.matches("no search providers", ChatLog[#ChatLog], 1, true)
		login()
		MapScoutAPI:RegisterProvider("p", { name = "P", filter = "pp" }):SetEntries({ entry(1) })
		SlashCmdList.MAPSCOUT("debug providers")
		assert.matches("p (P): on, 1 entries, 0 errors, filters @pp", ChatLog[#ChatLog], 1, true)
	end)
end)
