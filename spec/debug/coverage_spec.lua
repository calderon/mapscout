-- Debug/Coverage.lua: how much of each connector our pack covers (#672)
describe("Debug/Coverage.lua", function()
	local ns

	before_each(function()
		ResetWoW()
		ns = LoadAddonFile("Core/Init.lua")
		local frame = FakeFrames[1]
		for _, file in ipairs({ "Locales/enUS.lua", "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "Core/Packs.lua", "API/MapScoutAPI.lua",
			"API/Registry.lua", "API/Callbacks.lua", "Debug/Coverage.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
	end)

	-- yards on a 1000 x 1000 yards map: 0.01 of it is 10 yards
	local function near(mapA, xa, ya, mapB, xb, yb)
		if mapA ~= mapB then
			return nil
		end
		local dx, dy = (xa - xb) * 1000, (ya - yb) * 1000
		return math.sqrt(dx * dx + dy * dy)
	end

	it("matches by ID, counting what only the connector has by map", function()
		local list = { { id = 1, mapID = 1411 }, { id = 2, mapID = 1411 }, { id = 3, mapID = 1412 }, { id = 4 } }
		local result = ns.Coverage.Compare(list, { ids = { [1] = true, [9] = true } }, near)
		assert.are.same({ total = 4, covered = 1, only = { [1411] = 1, [1412] = 1, [0] = 1 } }, result)
	end)

	it("matches by place within 10 yards on the same map", function()
		local ours = { points = { [1411] = { 0.5, 0.5, 0.2, 0.2 } } }
		local list = {
			{ id = 1, mapID = 1411, x = 0.505, y = 0.5 }, -- 5 yards: the same
			{ id = 2, mapID = 1411, x = 0.52, y = 0.5 }, -- 20 yards: another one
			{ id = 3, mapID = 1412, x = 0.5, y = 0.5 }, -- another map
			{ id = 4 }, -- no place: never matched by place
		}
		local result = ns.Coverage.Compare(list, ours, near)
		assert.are.same({ total = 4, covered = 1, only = { [1411] = 1, [1412] = 1, [0] = 1 } }, result)
		ours.yards = 25 -- farther (spirit healers: 20)
		assert.are.equal(2, ns.Coverage.Compare(list, ours, near).covered)
	end)

	it("reads the pack's IDs and points, x and y 0-10000", function()
		assert.are.same({ [5] = true, [7] = true }, ns.Coverage.Keys({ [5] = {}, [7] = {} }))
		assert.are.same({}, ns.Coverage.Keys(nil))
		-- spirit healers { x, y }, meeting stones { "meetingstone", x, y, ... }
		assert.are.same({ [1411] = { 0.5, 0.25 } }, ns.Coverage.Points({ [1411] = { { 5000, 2500 } } }, 1))
		assert.are.same({ [1426] = { 0.1, 0.2 } },
			ns.Coverage.Points({ [1426] = { { "meetingstone", 1000, 2000, { 800 } } } }, 2))
		local gathering = { maps = { [1420] = { herb = { [1618] = { 1000, 2000, 3000, 4000 } }, ore = { [1731] = { 5000, 5000 } } } } }
		assert.are.same({ [1420] = { 0.1, 0.2, 0.3, 0.4 } }, ns.Coverage.NodePoints(gathering, "herb"))
		assert.are.same({}, ns.Coverage.NodePoints(nil, "ore"))
	end)

	it("matches meeting stones within 20 yards: we keep where the player stood clicking", function()
		local none = { GetAllIds = function() return {} end }
		rawset(_G, "MapScoutQuestieDB", {
			QuestieAdapter = { db = { Npc = none, Quest = none, Item = none, Object = { GetAllIds = function() return { 1, 2 } end } } },
			QuestieMeetingStones = {
				EntriesFor = function(objectID)
					-- 15 yards from ours, and 30
					return { { mapID = 1411, x = objectID == 1 and 0.515 or 0.53, y = 0.5 } }
				end,
			},
		})
		ns.Packs.Get = function(name)
			return name == "meetingstones" and { maps = { [1411] = { { "meetingstone", 5000, 5000, { 800 } } } } } or nil
		end
		ns.Packs.IsBuilt = function() return true end
		ns.Yards = near
		ns.Print = function() end
		ns.Coverage.Run()
		while PendingTimers() > 0 do
			RunTimers()
		end
		rawset(_G, "MapScoutQuestieDB", nil)
		local stones = MapScoutDB.coverage.connectors.questiedb.meetingstones
		assert.are.same({ total = 2, covered = 1, only = { [1411] = 1 } }, stones)
	end)

	describe("results used (#674)", function()
		local function result(provider, key, origin)
			return { provider = provider, key = key, name = key, origin = origin }
		end

		it("says where a result came from: our pack, the player, the game or only a connector", function()
			local C = ns.Coverage
			assert.are.equal("pack", C.SourceOf(result("items", "a", { "mapscout", "questiedb" })))
			assert.are.equal("player", C.SourceOf(result("services", "b", { "learned", "questiedb" })))
			assert.are.equal("questiedb", C.SourceOf(result("creatures", "c", "questiedb")))
			assert.are.equal("game", C.SourceOf(result("places", "d")))
			-- an item's vendor row: its item's origin
			assert.are.equal("questiedb", C.SourceOf({ name = "Vendor", source = true,
				parent = result("items", "e", "questiedb") }))
		end)

		it("counts each result once a session, by source and provider, adding up across sessions", function()
			local C = ns.Coverage
			assert.is_true(C.Use(result("creatures", "wolf", "questiedb")))
			assert.is_false(C.Use(result("creatures", "wolf", "questiedb"))) -- again: once
			assert.is_true(C.Use(result("items", "linen", "mapscout")))
			C.NewSession() -- after /reload
			assert.is_true(C.Use(result("creatures", "wolf", "questiedb")))
			local used = MapScoutDB.coverage.used
			assert.are.same({ questiedb = { creatures = 2 }, pack = { items = 1 } }, used.counts)
			assert.are.same({ "questiedb creatures", "pack items", "questiedb creatures" }, used.last)
			assert.are.same({ total = 3, only = { questiedb = 2 } }, C.Last(used))
		end)

		it("keeps only the latest uses for 'of your last N'", function()
			local C = ns.Coverage
			C.USED_KEEP = 2
			for _, key in ipairs({ "a", "b", "c" }) do
				C.Use(result("items", key, "mapscout"))
			end
			assert.are.equal(2, #MapScoutDB.coverage.used.last)
			assert.are.equal(3, MapScoutDB.coverage.used.counts.pack.items)
		end)

		it("hears results chosen, looked at for a second, and opened in a card", function()
			ns.Callbacks.Fire("RESULT_CHOSEN", result("creatures", "chosen", "questiedb"))
			ns.Callbacks.Fire("RESULT_HOVER", result("creatures", "passed", "questiedb"))
			ns.Callbacks.Fire("RESULT_LEAVE", result("creatures", "passed", "questiedb"))
			ns.Callbacks.Fire("RESULT_HOVER", result("creatures", "looked", "questiedb"))
			RunTimers()
			assert.are.same({ questiedb = { creatures = 2 } }, MapScoutDB.coverage.used.counts)
		end)

		it("keeps the results used when measuring again", function()
			ns.Coverage.Use(result("items", "linen", "gathermate2"))
			ns.Print = function() end
			ns.Coverage.Run()
			while PendingTimers() > 0 do
				RunTimers()
			end
			assert.are.same({ gathermate2 = { items = 1 } }, MapScoutDB.coverage.used.counts)
		end)
	end)

	it("records nothing without the debug tools", function()
		ResetWoW()
		local plain = LoadAddonFile("Core/Init.lua")
		local frame = FakeFrames[1]
		for _, file in ipairs({ "Locales/enUS.lua", "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "API/MapScoutAPI.lua",
			"API/Callbacks.lua" }) do
			LoadAddonFile(file, plain)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
		plain.Callbacks.Fire("RESULT_CHOSEN", { provider = "items", key = "a", origin = "questiedb" })
		assert.is_nil(MapScoutDB.coverage)
	end)

	it("skips connectors that are not loaded and says so", function()
		local said = {}
		ns.Print = function(text) said[#said + 1] = text end
		ns.Coverage.Run()
		assert.are.same({}, MapScoutDB.coverage.connectors)
		assert.are.same({ "questiedb", "gathermate2", "att" }, MapScoutDB.coverage.skipped)
		assert.is_truthy(said[1]:find("questiedb", 1, true))
	end)
end)
