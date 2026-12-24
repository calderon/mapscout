-- Debug/Coverage.lua: how much of each connector our pack covers (#672)
describe("Debug/Coverage.lua", function()
	local ns

	before_each(function()
		ResetWoW()
		ns = LoadAddonFile("Core/Init.lua")
		local frame = FakeFrames[1]
		for _, file in ipairs({ "Locales/enUS.lua", "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "Core/Packs.lua", "API/MapScoutAPI.lua",
			"API/Registry.lua", "Debug/Coverage.lua" }) do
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

	it("skips connectors that are not loaded and says so", function()
		local said = {}
		ns.Print = function(text) said[#said + 1] = text end
		ns.Coverage.Run()
		assert.are.same({}, MapScoutDB.coverage.connectors)
		assert.are.same({ "questiedb", "gathermate2", "att" }, MapScoutDB.coverage.skipped)
		assert.is_truthy(said[1]:find("questiedb", 1, true))
	end)
end)
