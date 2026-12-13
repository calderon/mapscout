-- API/Highlight.lua: which line of the results list another addon lights
describe("API/Highlight.lua", function()
	local ns, Highlight

	-- Every map is one flat world of 1000 yards a side
	local function load()
		-- the game's maps: every one 1000 yards a side, all at the same place of
		-- one continent (ns.Yards and ns.NearestSpot read this)
		StubGlobals({
			CreateVector2D = function(x, y) return { x = x, y = y } end,
			C_Map = { GetWorldPosFromMapPos = function(_, pos)
				return 1, { GetXY = function() return pos.x * 1000, pos.y * 1000 end }
			end },
		})
		ns = LoadAddonFile("Core/Init.lua")
		LoadAddonFile("Core/Util.lua", ns)
		LoadAddonFile("API/MapScoutAPI.lua", ns)
		LoadAddonFile("API/Highlight.lua", ns)
		Highlight = ns.Highlight
	end

	local function result(provider, entry, source)
		return { kind = "result", source = source, result = { item = { provider = provider, entry = entry } } }
	end

	before_each(function()
		ResetWoW()
		load()
	end)

	it("finds a provider's own result by its id", function()
		local lines = {
			{ kind = "group", text = "Elwynn" },
			result("services", { id = 7, mapID = 1, x = 0.5, y = 0.5 }),
			result("bridge", { id = 42, mapID = 1, x = 0.9, y = 0.9 }),
		}
		assert.are.equal(3, Highlight.Find(lines, 1, 0.5, 0.5, { provider = "bridge", id = "42" }))
	end)

	it("otherwise finds the nearest result within the yards", function()
		local lines = {
			result("services", { id = 1, mapID = 1, x = 0.500, y = 0.500 }),
			result("services", { id = 2, mapID = 1, x = 0.503, y = 0.500 }),
		}
		assert.are.equal(2, Highlight.Find(lines, 1, 0.504, 0.5))
		assert.is_nil(Highlight.Find(lines, 1, 0.6, 0.5)) -- 96 yards away
		assert.are.equal(2, Highlight.Find(lines, 1, 0.54, 0.5, { yards = 40 }))
		assert.is_nil(Highlight.Find(lines, 1, 0.6, 0.5, { yards = 500 })) -- never past MAX_YARDS
	end)

	it("measures to a result's nearest spot (a vein, an herb)", function()
		local lines = {
			result("gathering", { id = "copper", mapID = 1, x = 0.1, y = 0.1,
				spots = { { mapID = 1, points = { 0.1, 0.1, 0.7, 0.7 } } } }),
		}
		assert.are.equal(1, Highlight.Find(lines, 1, 0.702, 0.7))
	end)

	it("falls back to the place when the id is not in the list, and source rows count by place", function()
		local lines = {
			result("items", { id = 9, name = "Linen" }),
			result("items", { name = "Vendor", mapID = 1, x = 0.3, y = 0.3 }, true),
		}
		assert.are.equal(2, Highlight.Find(lines, 1, 0.3, 0.3, { provider = "bridge", id = 1 }))
		assert.is_nil(Highlight.Find(lines, nil, nil, nil, { provider = "items", id = 99 }))
	end)
end)
