-- MapScout_QuestieDB/QuestieDBCreatures.lua: where creatures are found, from QuestieDB's NPCs
describe("MapScout_QuestieDB/QuestieDBCreatures.lua", function()
	local ns
	local q -- the connector's own namespace
	local MAPS = dofile("spec/fixtures/maps.lua")
	local NPCS = {
		[40] = { name = "Minero kóbold", raw = "Kobold Miner", spawns = { [1] = { { 10, 10 }, { 12, 10 } } } },
		[299] = { name = "Lobo joven", raw = "Young Wolf", spawns = { [1] = { { 50, 50 }, { -1, -1 } } } },
		[727] = { name = "Montaraz de Forjaz", raw = "Ironforge Mountaineer", friendly = "A", spawns = { [1] = { { 30, 30 } } } },
		[3100] = { name = "Grunt", raw = "Grunt", friendly = "H", spawns = { [1] = { { 60, 60 } } } },
		[500] = { name = "Perdido", raw = "Lost", spawns = { [9999] = { { 10, 10 } } } },
		[501] = { name = "Unknown", raw = "Unknown", spawns = { [1] = { { 20, 20 } } } },
		[165189] = { name = "Carrion Bird", raw = "Cat", spawns = { [1] = { { 25, 25 } } } },
	}
	local PACK = {
		creatures = {
			[40] = { names = { esES = "Minero kóbold" }, quests = { 7 }, points = { { 1426, 4000, 4000 } } },
		},
	}

	local function load(withDB)
		ResetWoW()
		rawset(_G, "MapScoutDataForever", nil)
		local db = withDB and {
			RequireContract = function(n) return n == 4 end,
			contractVersion = 4,
			Enum = { npcFlags = {}, raceMaskById = {} },
			Quest = { GetAllIds = function() return {} end },
			Npc = {
				GetAllIds = function()
					local ids = {}
					for id in pairs(NPCS) do ids[#ids + 1] = id end
					table.sort(ids)
					return ids
				end,
				name = function(id) return NPCS[id].name end,
				GetRaw = function(id, key) return key == "name" and NPCS[id].raw or nil end,
				friendlyToFaction = function(id) return NPCS[id].friendly end,
				spawns = function(id) return NPCS[id].spawns end,
			},
		} or nil
		StubGlobals({
			C_Map = {
				GetMapInfo = function(id) return MAPS[id] end,
				GetMapChildrenInfo = function(root)
					if root ~= 947 then return {} end
					local list = {}
					for _, info in pairs(MAPS) do list[#list + 1] = info end
					return list
				end,
				GetAreaInfo = function(areaID) return areaID == 1 and "Dun Morogh" or nil end,
			},
			C_QuestLog = { GetNumQuestLogEntries = function() return 0 end },
			UnitLevel = function() return 10 end,
			UnitRace = function() return "Enano", "Dwarf", 3 end,
			UnitClass = function() return "Guerrero", "WARRIOR", 1 end,
			UnitFactionGroup = function() return "Alliance" end,
			GetLocale = function() return "esES" end,
			LibQuestieDB = db,
			WOW_PROJECT_ID = 18,
			C_XMLUtil = { GetTemplateInfo = function() return {} end },
			C_AddOns = {
				LoadAddOn = function()
					rawset(_G, "MapScoutDataForever", { categories = { creatures = function() return PACK end } })
					return true
				end,
				IsAddOnLoadOnDemand = function() return true end,
				GetAddOnMetadata = function() end,
			},
		})
		local before = #FakeFrames
		ns = LoadAddonFile("Core/Init.lua")
		local frame = FakeFrames[before + 1]
		for _, file in ipairs({ "Locales/enUS.lua", "Locales/esES.lua", "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua",
			"Core/Packs.lua", "Core/Recorder.lua", "Core/RecorderQuests.lua", "Core/RecorderKills.lua",
			"API/MapScoutAPI.lua", "API/Registry.lua", "API/Lookups.lua", "API/Callbacks.lua", "API/Utilities.lua",
			"API/Helpers.lua", "API/Extras.lua", "API/Settings.lua", "Search/Query.lua", "Search/Index.lua", "Search/Engine.lua",
			"Providers/Creatures.lua" }) do
			LoadAddonFile(file, ns)
		end
		q = LoadConnector("MapScout_QuestieDB", { "QuestieDB.lua", "QuestieDBCreatures.lua" })
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
		for _ = 1, 30 do
			if PendingTimers() == 0 then break end
			RunTimers()
		end
	end

	local function byID()
		local list = {}
		for _, e in ipairs(ns.Registry.Get("creatures").entries) do
			list[e.id] = e
		end
		return list
	end

	it("tells a real name from QuestieDB's placeholders", function()
		load(true)
		local real = q.QuestieAdapter.RealName
		assert.is_true(real("Lobo joven"))
		assert.is_false(real("Unknown"))
		assert.is_false(real("Unknown Entity")) -- #477
		assert.is_false(real("Entidad desconocida"))
		assert.is_false(real(""))
		assert.is_false(real(nil))
		rawset(_G, "UNKNOWN", "Desconocido")
		assert.is_false(real("Desconocido"))
		rawset(_G, "UNKNOWN", nil)
	end)

	it("does nothing without QuestieDB", function()
		load(false)
		assert.is_nil(q.QuestieCreatures)
		assert.is_nil(byID()[299])
	end)

	it("adds the creatures that can be fought, named in the player's language and found in English", function()
		load(true)
		local found = byID()
		assert.equal("Lobo joven", found[299].name)
		assert.truthy(table.concat(found[299].keywords, " "):find("young wolf", 1, true))
		assert.is_nil(found[727]) -- friendly to the Alliance
		assert.is_table(found[3100]) -- Horde: can be fought
		assert.is_nil(found[500]) -- no known map
		assert.is_nil(found[501]) -- no real name
		assert.is_nil(found[165189]) -- a placeholder left out by hand
		assert.equal(1, #found[299].areas) -- the spawn off the map is left out
	end)

	it("leaves out its spawns on a map where the pack has that creature", function()
		load(true)
		local kobold = byID()[40]
		local maps = {}
		for _, each in ipairs(AsPlaces(kobold.areas)) do
			maps[#maps + 1] = each.mapID
		end
		assert.same({ 1426 }, maps) -- the pack's point; QuestieDB's on Dun Morogh too
	end)

	it("drops its creatures when Creatures is turned off", function()
		load(true)
		ns.Registry.SetEnabled("creatures", false)
		ns.Registry.SetEnabled("creatures", true)
		for _ = 1, 30 do
			if PendingTimers() == 0 then break end
			RunTimers()
		end
		assert.is_table(byID()[299]) -- built again
	end)

	describe("grouping spawns into areas", function()
		before_each(function() load(true) end)

		it("makes an outline of 3+ spawns close in a chain, and points of the rest", function()
			local Q = q.QuestieCreatures
			-- a 1000 x 1000 yards map: 0.03 is 30 yards
			local spawns = { { 0.10, 0.10 }, { 0.13, 0.10 }, { 0.16, 0.10 }, { 0.80, 0.80 }, { 0.50, 0.50 }, { 0.52, 0.50 },
				{ 0.522, 0.50 } } -- 2 yards from the one before: the same spawn
			local areas = {}
			Q.Shapes(1426, spawns, 1000, 1000, areas)
			assert.equal(4, #areas) -- an outline and three dots
			assert.equal("string", type(areas[1])) -- kept compact (#418)
			local places = AsPlaces(areas)
			assert.equal(1426, places[1].mapID)
			assert.is_true(#places[1].points >= 6) -- at least 3 corners
			assert.same({ mapID = 1426, points = { 0.80, 0.80 } }, places[2])
		end)

		it("keeps an outline's corners at least MIN_EDGE_YARDS apart", function()
			local corners = {}
			for k = 0, 31 do -- a circle of 50 yards, a corner every ~10 yards
				local angle = 2 * math.pi * k / 32
				corners[#corners + 1] = { 0.5 + math.cos(angle) * 0.05, 0.5 + math.sin(angle) * 0.05 }
			end
			assert.equal(64, #q.QuestieCreatures.Simplify(corners, 1000, 1000))
			q.QuestieCreatures.MIN_EDGE_YARDS = 15
			local flat = q.QuestieCreatures.Simplify(corners, 1000, 1000)
			assert.equal(32, #flat) -- every other corner
		end)

		it("keeps every spawn as a dot on a map of unknown size", function()
			local areas = {}
			q.QuestieCreatures.Shapes(1426, { { 0.1, 0.1 }, { 0.1, 0.1 }, { 0.1, 0.1 } }, nil, nil, areas)
			assert.equal(3, #areas)
		end)

		-- #420: the same shapes as before, with less work
		local function cloud(seed, n, spread)
			local state, pts = seed, {}
			local function random() -- the same numbers on every run
				state = (state * 1103515245 + 12345) % 2147483648
				return state / 2147483648
			end
			for i = 1, n do
				local cluster = i % 5
				pts[i] = { 0.1 + cluster * 0.17 + (random() - 0.5) * spread, 0.2 + cluster * 0.1 + (random() - 0.5) * spread }
			end
			return pts
		end

		it("groups through a grid as comparing every pair does", function()
			local Q = q.QuestieCreatures
			for seed = 1, 5 do
				local pts = cloud(seed, 300, 0.12)
				local expected = Q.Groups(pts, function(a, b)
					local dx, dy = (a[1] - b[1]) * 3500, (a[2] - b[2]) * 2300
					return dx * dx + dy * dy < 100 * 100
				end)
				assert.same(expected, Q.GroupsNear(pts, 3500, 2300, 100))
			end
		end)

		it("outlines from the corners of the points' hull as from circles around every point", function()
			local Q = q.QuestieCreatures
			for seed = 1, 5 do
				local pts = cloud(seed, 200, 0.04)
				local around = {}
				for _, point in ipairs(pts) do -- the outline as 1.x made it
					for k = 0, Q.CIRCLE - 1 do
						local angle = 2 * math.pi * k / Q.CIRCLE
						around[#around + 1] = { math.min(1, math.max(0, point[1] + math.cos(angle) * 5 / 3500)),
							math.min(1, math.max(0, point[2] + math.sin(angle) * 5 / 2300)) }
					end
				end
				assert.same(Q.Hull(around), Q.Outline(pts, 3500, 2300, 5))
			end
		end)

		it("finds the convex hull of points", function()
			local hull = q.QuestieCreatures.Hull({ { 0, 0 }, { 1, 0 }, { 0.5, 0.5 }, { 1, 1 }, { 0, 1 } })
			assert.equal(4, #hull)
		end)
	end)
end)
