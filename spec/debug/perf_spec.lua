-- Debug/Perf.lua: development-only measuring (#86, #415)
describe("Debug/Perf.lua", function()
	local ns

	before_each(function()
		ResetWoW()
		ns = LoadAddonFile("Core/Init.lua")
		local frame = FakeFrames[1]
		for _, file in ipairs({ "Core/Util.lua", "Core/DB.lua", "API/MapScoutAPI.lua", "API/Registry.lua", "API/Lookups.lua",
			"Search/Query.lua", "Search/Index.lua", "Search/Engine.lua", "Debug/Perf.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
	end)

	describe("Size", function()
		it("counts what another measure already counted only once", function()
			local shared = { points = { 1, 2, 3, 4, 5, 6, 7, 8 }, name = "Kobold Vermin" }
			local creatures = { { shape = shared }, { shape = shared } }
			local items = { { from = shared } }
			local seen = {}
			local sharedKB = ns.Perf.Size(shared, nil, seen)
			local alone = ns.Perf.Size(creatures)
			local withoutShared = ns.Perf.Size(creatures, nil, seen)
			assert.is_true(sharedKB > 0)
			assert.is_true(math.abs(alone - (withoutShared + sharedKB)) < 1e-9)
			-- items, measured after, don't count the shared tables either
			assert.is_true(ns.Perf.Size(items, nil, seen) < ns.Perf.Size(items))
		end)
	end)

	describe("stalls", function()
		before_each(function()
			local now = 100
			StubGlobals({
				date = os.date,
				GetTime = function()
					now = now + 1
					return now
				end,
				debugstack = function()
					return "[Interface/AddOns/MapScout/Adapters/QuestieDB.lua]:570: in function <...>"
				end,
			})
		end)

		it("keeps each piece of work over the stall budget, with what it was", function()
			ns.Perf.Start("test")
			ns.SpendFrameBudget(3) -- a step within budget
			ns.SpendFrameBudget(ns.Perf.STALL_MS + 5) -- one step over it
			ns.Perf.Stop()
			local session = MapScoutDB.perf.test
			assert.are.equal(1, #session.stalls)
			assert.are.equal("step Adapters/QuestieDB.lua:570", session.stalls[1].what)
			assert.are.equal(ns.Perf.STALL_MS + 5, session.stalls[1].ms)
		end)

		it("gives ns.SpendFrameBudget back when it stops", function()
			local original = ns.SpendFrameBudget
			ns.Perf.Start("test")
			assert.are_not.equal(original, ns.SpendFrameBudget)
			ns.Perf.Stop()
			assert.are.equal(original, ns.SpendFrameBudget)
		end)
	end)
end)
