-- UI/MapIcons.lua: the pure parts of the map icon layer (drawing is tested in
-- the game)
describe("UI/MapIcons.lua", function()
	local ns

	before_each(function()
		ResetWoW()
		ns = {
			L = setmetatable({}, { __index = function(_, key) return key end }),
			Map = { Listen = function() end, GetMapID = function() return nil end, IsShown = function() return false end },
			API = { SafeCall = function(fn, ...) return pcall(fn, ...) end },
			RegisterDebug = function() end,
		}
		LoadAddonFile("UI/MapIcons.lua", ns)
	end)

	describe("Cluster", function()
		it("keeps icons apart when they are far enough", function()
			local groups = ns.MapIcons.Cluster({ { 0, 0 }, { 20, 0 }, { 0, 20 } }, 12)
			assert.are.equal(3, #groups)
		end)

		it("joins icons closer than the distance, the first one leading", function()
			local a, b, c = { 100, 100 }, { 105, 104 }, { 200, 100 }
			local groups = ns.MapIcons.Cluster({ a, b, c }, 12)
			assert.are.equal(2, #groups)
			assert.are.equal(a, groups[1][1])
			assert.are.equal(b, groups[1][2])
			assert.are.equal(c, groups[2][1])
		end)

		it("finds a close group across a cell border", function()
			local groups = ns.MapIcons.Cluster({ { 11, 11 }, { 13, 13 } }, 12)
			assert.are.equal(1, #groups)
		end)

		it("measures from the group's first icon, not chaining", function()
			-- 0 -> 10 -> 20: the third is 20 away from the first
			local groups = ns.MapIcons.Cluster({ { 0, 0 }, { 10, 0 }, { 20, 0 } }, 12)
			assert.are.equal(2, #groups)
		end)
	end)

	describe("Collect", function()
		it("asks each source for the map, each item once, in order", function()
			local a, b, c = {}, {}, {}
			local asked = {}
			ns.MapIcons.AddSource("one", function(mapID)
				asked[#asked + 1] = mapID
				return { a, b }
			end)
			ns.MapIcons.AddSource("two", function() return { b, c } end)
			local list = ns.MapIcons.Collect(1429)
			assert.are.same({ a, b, c }, list)
			assert.are.same({ 1429 }, asked)
		end)

		it("skips a source that fails or gives nothing", function()
			local a = {}
			ns.MapIcons.AddSource("broken", function() error("boom") end)
			ns.MapIcons.AddSource("empty", function() return nil end)
			ns.MapIcons.AddSource("good", function() return { a } end)
			assert.are.same({ a }, ns.MapIcons.Collect(1429))
		end)

		it("forgets a removed source", function()
			ns.MapIcons.AddSource("one", function() return { {} } end)
			ns.MapIcons.RemoveSource("one")
			assert.are.same({}, ns.MapIcons.Collect(1429))
		end)
	end)
end)
