-- MapScout_QuestieDB/QuestieDB.lua: available quests read from QuestieDB at runtime
describe("MapScout_QuestieDB/QuestieDB.lua", function()
	local ns, frame, map
	local q, qframe -- the connector's own namespace and event frame
	local MAPS = dofile("spec/fixtures/maps.lua")
	local AREAS = { [1537] = "Forjaz", [1] = "Dun Morogh", [9999] = "Un sitio sin mapa" }

	-- A small QuestieDB: quests by id with their fields
	local QUESTS = {
		[1] = { name = "Lista", level = 5, req = 1, starter = { { 100 } }, text = { "Habla con Brann" } },
		[2] = { name = "Demasiado alta", level = 50, req = 45, starter = { { 100 } } },
		[3] = { name = "Otra clase", level = 5, req = 1, classes = 4, starter = { { 100 } } },
		[4] = { name = "Hecha", level = 5, req = 1, starter = { { 100 } } },
		[5] = { name = "En el registro", level = 5, req = 1, starter = { { 100 } } },
		[6] = { name = "Previa sin hacer", level = 5, req = 1, group = { 99 }, starter = { { 100 } } },
		[7] = { name = "Previa hecha", level = 5, req = 1, single = { 4, 98 }, starter = { { 100 } } },
		[8] = { name = "De la Horda", level = 5, req = 1, starter = { { 200 } } },
		[9] = { name = "Excluyente", level = 5, req = 1, exclusive = { 4 }, starter = { { 100 } } },
		[10] = { name = "De profesión", level = 5, req = 1, skill = { 164, 50 }, starter = { { 100 } } },
		[11] = { name = "De un objeto", level = 5, req = 1, starter = { nil, { 300 } } },
		[12] = { name = "Sin sitio", level = 5, req = 1, starter = { { 400 } } },
		[13] = { name = "De temporada", level = 10, req = 1, sort = -22, starter = { { 100 } } },
		[14] = { name = "Muy alta", level = 21, req = 1, starter = { { 100 } } },
		[15] = { name = "Gris", level = 1, req = 1, starter = { { 100 } } },
		[16] = { name = "Algo alta", level = 20, req = 1, starter = { { 100 } } },
		[17] = { name = "Sin nivel", level = 0, req = 0, starter = { { 100 } } },
		[18] = { name = "Repetible", level = 10, req = 1, special = 1, starter = { { 100 } } },
		[19] = { name = "De Halloween", level = 10, req = 1, sort = -21, starter = { { 100 } } },
		[20] = { name = "Libro", level = 5, req = 1, starter = { { 100 }, { 300 } }, finisher = { { 100 } } },
		[21] = { name = "Con cartel", level = 5, req = 1, starter = { { 100 }, { 300 } }, finisher = { { 200 } } },
	}
	local NPCS = {
		[100] = { name = "Brann", friendly = "AH", spawns = { [1537] = { { 30, 60 } } },
			waypoints = {
				[1537] = { { { 20, 20 }, { 30, 20 }, { -1, -1 }, { 30, 40 } }, { { 50, 50 } } }, -- a lone point is no path
				[9999] = { { { 10, 10 }, { 20, 20 } } }, -- an area with no map
			} },
		[200] = { name = "Grunt", friendly = "H", spawns = { [1] = { { 50, 50 } } } },
		[400] = { name = "Perdido", friendly = "AH", spawns = { [9999] = { { 10, 10 } } } },
	}

	local function fakeDB(contract)
		local function field(name)
			return function(id) return QUESTS[id] and QUESTS[id][name] end
		end
		return {
			contractVersion = contract,
			RequireContract = function(n) return n == contract end,
			Enum = { raceMaskById = { [3] = 4, [2] = 2 } }, -- dwarf, orc
			Quest = {
				GetAllIds = function()
					local ids = {}
					for id in pairs(QUESTS) do ids[#ids + 1] = id end
					table.sort(ids)
					return ids
				end,
				name = field("name"), questLevel = field("level"), requiredLevel = field("req"),
				requiredMaxLevel = field("max"), requiredRaces = field("races"), requiredClasses = field("classes"),
				requiredSkill = field("skill"), preQuestGroup = field("group"), preQuestSingle = field("single"),
				exclusiveTo = field("exclusive"), startedBy = field("starter"), finishedBy = field("finisher"), objectivesText = field("text"),
				zoneOrSort = field("sort"), specialFlags = field("special"), nextQuestInChain = field("chainNext"),
			},
			Npc = {
				name = function(id) return NPCS[id].name end,
				friendlyToFaction = function(id) return NPCS[id].friendly end,
				spawns = function(id) return NPCS[id].spawns end,
				waypoints = function(id) return NPCS[id].waypoints end,
			},
			Object = {
				name = function() return "Cartel de se busca" end,
				spawns = function() return { [1] = { { 40, 40 } } } end,
			},
		}
	end

	-- db: QuestieDB's library; ask: its GetLibQuestieDB (nil: a QuestieDB from
	-- before it, read through the LibQuestieDB global); beforeLogin: what else
	-- happens before the login
	local function load(db, ask, beforeLogin)
		ResetWoW()
		StubGlobals({
			GetLibQuestieDB = ask,
			C_Map = {
				GetMapInfo = function(id) return MAPS[id] end,
				GetMapChildrenInfo = function(root)
					if root ~= 947 then return {} end
					local list = {}
					for _, info in pairs(MAPS) do list[#list + 1] = info end
					return list
				end,
				GetAreaInfo = function(areaID) return AREAS[areaID] end,
			},
			C_QuestLog = {
				IsQuestFlaggedCompleted = function(id) return id == 4 end,
				GetNumQuestLogEntries = function() return 1 end,
				GetInfo = function() return { questID = 5, title = "En el registro" } end,
			},
			UnitLevel = function() return 10 end,
			UnitQuestTrivialLevelRange = function() return 6 end, -- gray: 7+ levels below
			UnitRace = function() return "Enano", "Dwarf", 3 end,
			UnitClass = function() return "Guerrero", "WARRIOR", 1 end,
			UnitFactionGroup = function() return "Alliance" end,
			GetLocale = function() return "esES" end,
			LibQuestieDB = db,
		})
		map = CreateFrame("Frame", "WorldMapFrame")
		map.ScrollContainer = CreateFrame("Frame", nil, map)
		map.shown = false
		function map:GetMapID() return 1455 end
		StubGlobals({ WorldMapFrame = map })
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Core/Util.lua", "Core/DB.lua", "API/MapScoutAPI.lua", "API/Registry.lua", "API/Lookups.lua", "API/Callbacks.lua", "API/Utilities.lua",
			"API/Helpers.lua", "API/Extras.lua", "API/Settings.lua",
			"Search/Query.lua", "Search/Index.lua", "Search/Engine.lua", "UI/Map.lua" }) do
			LoadAddonFile(file, ns)
		end
		local made = #FakeFrames
		q = LoadConnector("MapScout_QuestieDB", { "QuestieDB.lua" })
		qframe = FakeFrames[made + 1]
		frame:Fire("ADDON_LOADED", "MapScout")
		if beforeLogin then
			beforeLogin()
		end
		frame:Fire("PLAYER_LOGIN")
	end

	local function build()
		for _ = 1, 20 do
			if PendingTimers() == 0 then
				break
			end
			RunTimers()
		end
	end

	local function names()
		local list = {}
		for _, entry in ipairs(ns.Registry.Get("questiedb").entries) do
			list[#list + 1] = entry.name
		end
		table.sort(list)
		return list
	end

	it("does nothing without QuestieDB or with a contract it can't read", function()
		load(nil)
		assert.is_nil(ns.Registry.Get("questiedb"))
		load(fakeDB(5))
		assert.is_nil(ns.Registry.Get("questiedb"))
	end)

	it("asks QuestieDB for its library with contract 6 and MapScout's name", function()
		local db, asked = fakeDB(6), {}
		load(nil, function(contract, name)
			asked[#asked + 1] = { contract, name }
			return db
		end)
		assert.are.same({ { 6, "MapScout_QuestieDB" } }, asked)
		assert.are.equal(db, q.QuestieAdapter.db)
		assert.is_not_nil(ns.Registry.Get("questiedb"))
	end)

	it("answers MapScout's questions through the public API (#425)", function()
		load(nil, function() return fakeDB(6) end)
		local info, source = ns.Lookups.Ask("questInfo", 1)
		assert.are.equal("questiedb", source)
		assert.are.same({ title = "Lista", level = 5, lines = { "Habla con Brann" } }, info)
		assert.is_nil(ns.Lookups.Ask("questInfo", 999)) -- not a quest it knows
		local who = ns.Lookups.Ask("questWho", 21)
		assert.are.same({ { name = "Brann", kind = "npc", id = 100 }, { name = "Cartel de se busca", kind = "object", id = 300 } },
			who.givers)
		assert.are.same({ { name = "Grunt", kind = "npc", id = 200 } }, who.enders)
		assert.are.equal(1, who.requiredLevel)
		local spot = ns.Lookups.Ask("npcSpot", 100)
		assert.are.same({ 0.3, 0.6 }, { spot[2], spot[3] })
		assert.is_number(spot[1])
		assert.is_nil(ns.Lookups.Ask("npcTitle", 100)) -- this QuestieDB has no titles
		assert.is_nil(ns.Lookups.Ask("objectQuests", 300))
		-- its chain (#605): all of its group, else any of its single ones, and the next
		assert.are.same({ before = { 99 } }, ns.Lookups.Ask("questChain", 6))
		assert.are.same({ before = { 4, 98 } }, ns.Lookups.Ask("questChain", 7))
		assert.is_nil(ns.Lookups.Ask("questChain", 1)) -- none known
		-- a quest it doesn't know: it says nothing, so another source can (#603)
		assert.is_nil(ns.Lookups.Ask("questWho", 999))
		assert.is_nil(ns.Lookups.Ask("questBlocked", 999))
	end)

	it("never reads the global when QuestieDB has GetLibQuestieDB, and stops when it refuses", function()
		load(fakeDB(4), function() return nil, "QuestieDB contract mismatch" end)
		assert.is_nil(q.QuestieAdapter.db)
		assert.is_nil(ns.Registry.Get("questiedb"))
		load(fakeDB(4), function() error("boom") end)
		assert.is_nil(ns.Registry.Get("questiedb"))
	end)

	it("finds the quests the character can take now", function()
		load(fakeDB(4))
		build()
		-- not "De temporada" nor "De Halloween" (seasonal), "Muy alta" (11 above) nor "Gris" (9 below);
		-- "Algo alta" (10 above) is still in
		assert.are.same({ "Algo alta", "Con cartel", "De un objeto", "Libro", "Lista", "Previa hecha" }, names())
		local stats = q.QuestieAdapter.stats
		assert.are.equal(21, stats.quests) -- "Sin nivel" (level 0) and "Repetible" are left out too
		assert.are.equal(2, stats.unplaced) -- the Horde giver and the one with no known map
	end)

	it("shows what the options say: high-level, gray, seasonal and repeatable quests", function()
		load(fakeDB(4))
		build()
		local base = { "Algo alta", "Con cartel", "De un objeto", "Libro", "Lista", "Previa hecha" }
		local function with(...)
			local list = { ... }
			for _, name in ipairs(base) do list[#list + 1] = name end
			table.sort(list)
			return list
		end
		ns.Registry.SetSetting("questiedb", "highLevel", true)
		build() -- rebuilt by itself
		assert.are.same(with("Demasiado alta", "Muy alta"), names())
		ns.Registry.SetSetting("questiedb", "highLevel", false)
		ns.Registry.SetSetting("questiedb", "lowLevel", true)
		build()
		assert.are.same(with("Gris"), names())
		ns.Registry.SetSetting("questiedb", "lowLevel", false)
		ns.Registry.SetSetting("questiedb", "repeatable", true)
		build()
		assert.are.same(with("Repetible"), names())
		ns.Registry.SetSetting("questiedb", "repeatable", false)
		ns.Registry.SetSetting("questiedb", "seasonal", true)
		build()
		assert.are.same(base, names()) -- no holiday on
		q.QuestieAdapter.ActiveHolidays = function() return { HALLOWS_END = true, SEASONAL = true } end
		q.QuestieAdapter.Build()
		build()
		-- "De temporada" (no known holiday) never shows
		assert.are.same(with("De Halloween"), names())
		ns.Registry.ResetChoices()
		build()
		assert.are.same(base, names())
		assert.is_nil(next(ns.db.options.settings)) -- defaults are not saved
	end)

	it("knows which holidays are on from the game's calendar, without moving it", function()
		load(fakeDB(4))
		local opened = 0
		local events = {
			{ calendarType = "HOLIDAY", eventID = 324, sequenceType = "ONGOING" }, -- Hallow's End
			{ calendarType = "HOLIDAY", eventID = 263, sequenceType = "START", startTime = { hour = 10, minute = 0 } },
			{ calendarType = "HOLIDAY", eventID = 1840, sequenceType = "ONGOING" }, -- Call to Arms: no quests
			{ calendarType = "PLAYER", eventID = 141, sequenceType = "ONGOING" }, -- not a holiday
		}
		StubGlobals({
			C_DateAndTime = { GetCurrentCalendarTime = function() return { year = 2026, month = 11, monthDay = 27, hour = 9, minute = 30 } end },
			C_Calendar = {
				OpenCalendar = function() opened = opened + 1 end,
				GetMonthInfo = function() return { year = 2026, month = 10 } end, -- the player looks at October
				GetNumDayEvents = function(offset, day) return (offset == 1 and day == 27) and #events or 0 end,
				GetDayEvent = function(_, _, i) return events[i] end,
			},
		})
		assert.are.same({ HALLOWS_END = true }, q.QuestieAdapter.ActiveHolidays()) -- the faire opens at 10:00
		assert.are.equal(1, opened)
		q.QuestieAdapter.ActiveHolidays()
		assert.are.equal(1, opened) -- asked once
		local isOn = q.QuestieAdapter.EventIsOn
		assert.is_true(isOn({ sequenceType = "START", startTime = { hour = 9, minute = 30 } }, { hour = 9, minute = 30 }))
		assert.is_true(isOn({ sequenceType = "END", endTime = { hour = 10, minute = 0 } }, { hour = 9, minute = 59 }))
		assert.is_false(isOn({ sequenceType = "END", endTime = { hour = 10, minute = 0 } }, { hour = 10, minute = 0 }))
	end)

	it("has no holidays without a calendar", function()
		load(fakeDB(4))
		assert.are.same({}, q.QuestieAdapter.ActiveHolidays())
	end)

	it("says the level a quest needs when the character can't take it yet", function()
		load(fakeDB(4))
		ns.Registry.SetSetting("questiedb", "highLevel", true)
		build()
		for _, entry in ipairs(ns.Registry.Get("questiedb").entries) do
			if entry.name == "Demasiado alta" then
				assert.are.equal("Requiere nivel 45", entry.details[#entry.details])
			end
		end
	end)

	it("tints each quest's icon by its difficulty, and keeps repeatable ones blue", function()
		load(fakeDB(4))
		ns.Registry.SetSetting("questiedb", "highLevel", true)
		ns.Registry.SetSetting("questiedb", "lowLevel", true)
		ns.Registry.SetSetting("questiedb", "repeatable", true)
		build()
		local byName = {}
		for _, entry in ipairs(ns.Registry.Get("questiedb").entries) do
			byName[entry.name] = entry
		end
		local C = ns.QUEST_DIFFICULTY_COLORS
		assert.are.equal(C.standard, byName["Lista"].iconColor) -- level 5 for a level 10
		assert.are.equal(C.trivial, byName["Gris"].iconColor)
		assert.are.equal(C.impossible, byName["Demasiado alta"].iconColor)
		assert.is_nil(byName["Lista"].color) -- the name keeps its color
		assert.are.equal(q.QuestieAdapter.REPEATABLE_ICON, byName["Repetible"].icon)
		assert.is_nil(byName["Repetible"].iconColor)
		assert.are.equal(q.QuestieAdapter.ICON, byName["Lista"].icon)
	end)

	it("places each quest where its giver is, on the matching zone", function()
		load(fakeDB(4))
		build()
		local entry = ns.Registry.Get("questiedb").entries[1]
		assert.are.equal("Lista", entry.name)
		assert.are.same({ 1455, 0.3, 0.6 }, { entry.mapID, entry.x, entry.y })
		assert.are.equal("Disponible · Nivel 5 · Brann", entry.subtitle)
		assert.are.same({ "Habla con Brann", "La da: Brann" }, entry.details)
	end)

	it("carries the route of a giver who walks one, and none for one who stands still", function()
		load(fakeDB(4))
		build()
		local route = { { mapID = 1455, points = { 0.2, 0.2, 0.3, 0.2, 0.3, 0.4 } } }
		assert.are.same(route, q.QuestieAdapter.Route(100))
		assert.is_nil(q.QuestieAdapter.Route(200))
		local byName = {}
		for _, entry in ipairs(ns.Registry.Get("questiedb").entries) do
			byName[entry.name] = entry
		end
		assert.is_true(byName["Lista"].roams)
		assert.are.same(route, byName["Lista"].route)
		assert.is_nil(byName["Libro"].route) -- placed at its book, which doesn't move
		assert.is_nil(byName["Libro"].roams)
	end)

	it("places a book quest at its book, handed in to the NPC who also gives it", function()
		load(fakeDB(4))
		build()
		local byName = {}
		for _, entry in ipairs(ns.Registry.Get("questiedb").entries) do
			byName[entry.name] = entry
		end
		local book = byName["Libro"]
		assert.are.same({ 0.4, 0.4 }, { book.x, book.y })
		assert.are.equal("Disponible · Nivel 5 · Cartel de se busca", book.subtitle)
		assert.are.same({ "Empieza en: Cartel de se busca", "Se entrega a: Brann" }, book.details)
		-- an NPC who gives it but doesn't take it back stays the giver
		local other = byName["Con cartel"]
		assert.are.same({ 1455, 0.3, 0.6 }, { other.mapID, other.x, other.y })
		assert.are.same({ "La da: Brann" }, other.details)
	end)

	it("gives its book quests to Books as books while Books is on, and lists them again when it is off", function()
		load(fakeDB(4))
		local given
		ns.Books = { SetExtra = function(source, books) given = { source, books } end }
		MapScoutAPI:RegisterProvider("books", { name = "Libros" }) -- on by default
		build()
		local function available()
			local list = {}
			for _, result in ipairs(ns.Engine.Search(ns.Query.Parse("@disponible"))) do
				list[#list + 1] = result.item.entry.name
			end
			table.sort(list)
			return list
		end
		-- not the book quest: the one at a sign and the one started only at an object stay
		assert.are.same({ "Algo alta", "Con cartel", "De un objeto", "Lista", "Previa hecha" }, available())
		assert.are.equal("questiedb", given[1])
		local book = given[2][300]
		assert.are.same({ 20 }, book.quests)
		assert.are.equal("Libro", book.title)
		assert.is_true(#book.places > 0)
		ns.Registry.SetEnabled("books", false)
		build()
		assert.are.same({ "Algo alta", "Con cartel", "De un objeto", "Libro", "Lista", "Previa hecha" }, available())
		ns.Books = nil
	end)

	it("builds once at login, after Books comes on later (#747)", function()
		local builds, given = 0, nil
		load(fakeDB(4), nil, function()
			ns.Books = { SetExtra = function(source, books) given = { source, books } end }
			MapScoutAPI:RegisterProvider("books", { name = "Libros" }) -- turned on after it
			local real = q.QuestieAdapter.Build
			q.QuestieAdapter.Build = function()
				builds = builds + 1
				real()
			end
		end)
		build()
		assert.are.equal(1, builds)
		assert.are.same({ 20 }, given[2][300].quests) -- built with Books on
		ns.Registry.SetEnabled("books", false) -- later, the player's choice: built again
		assert.are.equal(2, builds)
		ns.Books = nil
	end)

	it("gives every quest's zone and side for the dungeons' quests (#749)", function()
		QUESTS[30] = { name = "Las guerras de la plataforma", level = 35, req = 30, sort = 1537, races = 2 }
		load(fakeDB(4))
		local zoned
		ns.KnownQuests = { SetExtra = function() end }
		ns.KnownQuestZones = { SetExtra = function(source, list) zoned = { source, list } end }
		MapScoutAPI:RegisterProvider("knownquests", { name = "Conocidas" })
		build()
		assert.are.equal("questiedb", zoned[1])
		local byID = {}
		for _, quest in ipairs(zoned[2]) do
			byID[quest[1]] = quest
		end
		-- its area's name from the game; the side whose races alone may take it
		assert.are.same({ 30, "Las guerras de la plataforma", 35, "Forjaz", "Horde" }, byID[30])
		assert.is_nil(byID[13]) -- a seasonal sort, not an area
		QUESTS[30] = nil
	end)

	it("tells a few creatures that drop an item (#756)", function()
		local fake = fakeDB(4)
		fake.Item = { npcDrops = function(id) return id == 700 and { 200, 100 } or nil end }
		load(fake)
		assert.are.same({ { name = "Grunt", id = 200 }, { name = "Brann", id = 100 } }, q.QuestieAdapter.LOOKUPS.itemDroppedBy(700))
		assert.is_nil(q.QuestieAdapter.LOOKUPS.itemDroppedBy(1))
	end)

	it("tells the side of a quest by the races that may take it", function()
		load(fakeDB(4))
		local A = q.QuestieAdapter
		assert.is_nil(A.FactionOf(0))
		assert.is_nil(A.FactionOf(nil))
		assert.are.equal("Alliance", A.FactionOf(4)) -- dwarf
		assert.are.equal("Horde", A.FactionOf(2)) -- orc
	end)

	it("gives the quests it knows that the character can't take to other known quests, titles only (#556)", function()
		load(fakeDB(4))
		local given
		ns.KnownQuests = { SetExtra = function(source, list) given = { source, list } end }
		MapScoutAPI:RegisterProvider("knownquests", { name = "Conocidas" }) -- on by default
		build()
		assert.are.equal("questiedb", given[1])
		local byID = {}
		for _, quest in ipairs(given[2]) do
			byID[quest[1]] = quest
		end
		assert.are.same({ 2, "Demasiado alta" }, { byID[2][1], byID[2][2] }) -- only the title
		assert.is_not_nil(byID[4]) -- done
		assert.is_nil(byID[1]) -- available: found there
		assert.is_nil(byID[5]) -- in the log
		assert.is_nil(byID[17]) -- no level: QuestieDB hardly knows it
		local who = q.QuestieAdapter.Player()
		assert.are.same({ reason = "level", level = 45 }, q.QuestieAdapter.Blocked(2, who))
		assert.are.same({ reason = "class" }, q.QuestieAdapter.Blocked(3, who))
		assert.are.same({ reason = "prerequisite" }, q.QuestieAdapter.Blocked(6, who))
		assert.is_nil(q.QuestieAdapter.Blocked(4, who)) -- done: MapScout tells that itself
		assert.are.same({ reason = "class" }, ns.Lookups.Ask("questBlocked", 3))
		ns.Registry.SetEnabled("knownquests", false)
		given = nil
		build()
		assert.are.same({ "questiedb" }, given) -- off: none gathered, theirs cleared
		ns.KnownQuests = nil
	end)

	it("prefers the game's title in the player's language", function()
		load(fakeDB(4))
		_G.C_QuestLog.GetTitleForQuestID = function(id) return id == 1 and "Lista (del juego)" or nil end
		q.QuestieAdapter.Build()
		build()
		assert.are.same({ "Algo alta", "Con cartel", "De un objeto", "Libro", "Lista (del juego)", "Previa hecha" }, names())
	end)

	it("builds in steps without freezing", function()
		load(fakeDB(4))
		q.QuestieAdapter.STEP = 3
		q.QuestieAdapter.Build() -- replaces the build started at login
		local steps = 0
		while PendingTimers() > 0 do
			RunTimers()
			steps = steps + 1
		end
		q.QuestieAdapter.STEP = 200
		assert.is_true(steps >= 7) -- 21 quests, 3 per step
		assert.are.equal(6, #ns.Registry.Get("questiedb").entries)
	end)

	it("is found with @disponible and @mision", function()
		load(fakeDB(4))
		build()
		assert.are.equal(6, #(ns.Engine.Search(ns.Query.Parse("@disponible"))))
		assert.are.equal(6, #(ns.Engine.Search(ns.Query.Parse("@mision"))))
		-- the NPC's name finds the quests he gives and the books handed in to him
		local found = {}
		for _, result in ipairs(ns.Engine.Search(ns.Query.Parse("brann"))) do
			found[result.item.entry.name] = true
		end
		assert.is_true(found["Lista"])
		assert.is_true(found["Libro"])
	end)

	it("rebuilds when something changes, waiting for the map if it is closed", function()
		load(fakeDB(4))
		build()
		qframe:Fire("QUEST_ACCEPTED")
		assert.are.equal(0, PendingTimers()) -- map closed: later
		map:Show()
		assert.is_true(PendingTimers() > 0) -- building again
		build()
		map:Show()
		qframe:Fire("PLAYER_LEVEL_UP")
		assert.are.equal(1, PendingTimers()) -- the pause before rebuilding
	end)
end)
