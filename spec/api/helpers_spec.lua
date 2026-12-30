-- API/Helpers.lua: what connectors outside MapScout need, through MapScoutAPI (#422)
describe("API/Helpers.lua", function()
	local ns

	before_each(function()
		ResetWoW()
		ns = LoadAddonFile("Core/Init.lua")
		local frame = FakeFrames[1]
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "Core/DB.lua", "Core/Packs.lua", "API/MapScoutAPI.lua",
			"API/Registry.lua", "API/Utilities.lua", "API/Helpers.lua" }) do
			LoadAddonFile(file, ns)
		end
		frame:Fire("ADDON_LOADED", "MapScout")
		frame:Fire("PLAYER_LOGIN")
	end)

	it("has every helper the adapters use", function()
		for _, name in ipairs({ "FrameBudget", "SpendFrameBudget", "RunInSteps", "StepPause", "StopSteps",
			"Normalize", "Words", "LocalName", "FindMapByName", "Yards", "Area", "AreaMap", "AreaSize", "AreaPoint",
			"AreaPoints", "QuestTrivialGap", "QuestDifficulty", "QuestDifficultyColor", "WithOrigin", "JoinOrigins",
			"PackCategory", "ReleasePackCategory", "IsPackCategoryBuilt", "IsProviderEnabled", "IsCategoryEnabled",
			"IsMapShown" }) do
			assert.is_function(MapScoutAPI[name], name)
		end
	end)

	it("knows which connectors are loading while their steps spend the budget, and when they stop (#569)", function()
		local heard = {}
		ns.ListenLoading(function(names) heard[#heard + 1] = table.concat(names, ",") end)
		MapScoutAPI:SpendFrameBudget(1, "QuestieDB")
		MapScoutAPI.SpendFrameBudget(1, "GatherMate2")
		MapScoutAPI:SpendFrameBudget(1) -- MapScout's own: no name
		assert.are.same({ "GatherMate2", "QuestieDB" }, ns.Loading())
		assert.are.same({ "QuestieDB", "GatherMate2,QuestieDB" }, heard)
		for _ = 1, ns.LOADING_CHECKS - 1 do
			RunTimers()
			MapScoutAPI:SpendFrameBudget(1, "QuestieDB") -- still working
		end
		RunTimers()
		assert.are.same({ "QuestieDB" }, ns.Loading()) -- GatherMate2 has been quiet: done
		for _ = 1, ns.LOADING_CHECKS do
			RunTimers()
		end
		assert.are.same({}, ns.Loading())
		assert.are.equal("", heard[#heard])
		RunTimers() -- the quiet time (#747)
		assert.are.equal(0, PendingTimers()) -- nothing left ticking
	end)

	it("says in the chat when a long load is over, with who loaded, and nothing for a quick one (#628)", function()
		local now, printed = 100, {}
		_G.GetTime = function() return now end
		ns.Print = function(text) printed[#printed + 1] = text end
		MapScoutAPI:SpendFrameBudget(1, "QuestieDB")
		now = 104
		MapScoutAPI:SpendFrameBudget(1, ns.LOADING_SELF)
		now = 112
		MapScoutAPI:SpendFrameBudget(1, "QuestieDB")
		for _ = 1, ns.LOADING_CHECKS + 1 do -- and the quiet time
			RunTimers()
		end
		assert.are.same({ ns.L.LOADED_CHAT:format("MapScout, QuestieDB", 12) }, printed)
		MapScoutAPI:SpendFrameBudget(1, "AllTheThings") -- a later, quick one
		now = 113
		MapScoutAPI:SpendFrameBudget(1, "AllTheThings")
		for _ = 1, ns.LOADING_CHECKS + 1 do
			RunTimers()
		end
		assert.are.equal(1, #printed)
		_G.GetTime = nil
	end)

	-- One run of the checks till nobody is loading, then nothing more (the quiet time not over)
	local function untilNobody()
		for _ = 1, ns.LOADING_CHECKS do
			RunTimers()
		end
	end

	it("keeps a load that starts again within the quiet time as one, with one line (#747)", function()
		local now, printed = 100, {}
		_G.GetTime = function() return now end
		ns.Print = function(text) printed[#printed + 1] = text end
		MapScoutAPI:SpendFrameBudget(1, "QuestieDB")
		now = 108
		MapScoutAPI:SpendFrameBudget(1, "QuestieDB")
		untilNobody()
		assert.are.same({}, ns.Loading())
		now = 111 -- a gap shorter than the quiet time: the next provider turned on
		MapScoutAPI:SpendFrameBudget(1, "GatherMate2")
		now = 113
		MapScoutAPI:SpendFrameBudget(1, ns.LOADING_SELF)
		RunTimers() -- the first quiet time ends: the load went on, no line
		assert.are.same({}, printed)
		untilNobody()
		RunTimers() -- this one is quiet
		assert.are.same({ ns.L.LOADED_CHAT:format("GatherMate2, MapScout, QuestieDB", 13) }, printed)
		assert.are.equal(0, PendingTimers())
		_G.GetTime = nil
	end)

	it("gives a load after the quiet time its own line (#747)", function()
		local now, printed = 100, {}
		_G.GetTime = function() return now end
		ns.Print = function(text) printed[#printed + 1] = text end
		MapScoutAPI:SpendFrameBudget(1, "QuestieDB")
		now = 108
		MapScoutAPI:SpendFrameBudget(1, "QuestieDB")
		untilNobody()
		RunTimers() -- quiet for the whole time: over
		assert.are.same({ ns.L.LOADED_CHAT:format("QuestieDB", 8) }, printed)
		now = 200 -- a provider turned on much later
		MapScoutAPI:SpendFrameBudget(1, "AllTheThings")
		now = 207
		MapScoutAPI:SpendFrameBudget(1, "AllTheThings")
		untilNobody()
		RunTimers()
		assert.are.same({ ns.L.LOADED_CHAT:format("QuestieDB", 8), ns.L.LOADED_CHAT:format("AllTheThings", 7) }, printed)
		_G.GetTime = nil
	end)

	it("words the chat line only for loads long enough to matter (#628)", function()
		assert.is_nil(ns.LoadedNotice(ns.LOADED_NOTICE_AFTER - 0.1, { "QuestieDB" }))
		assert.is_nil(ns.LoadedNotice(30, {}))
		assert.are.equal(ns.L.LOADED_CHAT:format("AllTheThings, QuestieDB", 8),
			ns.LoadedNotice(7.6, { "AllTheThings", "QuestieDB" }))
	end)

	it("gives what MapScout's own functions give, with : or .", function()
		assert.are.equal(ns.Normalize("Árbol Viejo"), MapScoutAPI:Normalize("Árbol Viejo"))
		assert.are.equal(ns.Normalize("Forjaz"), MapScoutAPI.Normalize("Forjaz"))
		assert.are.equal(ns.FrameBudget(), MapScoutAPI:FrameBudget())
		local area = MapScoutAPI:Area(1429, { 0.25, 0.5, 0.75, 0.5 })
		assert.are.same({ 1429, 2 }, { MapScoutAPI:AreaMap(area), MapScoutAPI:AreaSize(area) })
		assert.are.same({ ns.AreaPoint(area, 2) }, { MapScoutAPI:AreaPoint(area, 2) })
		assert.are.equal("Lobo", MapScoutAPI:LocalName({ esES = "Lobo", enUS = "Wolf" }, "esES"))
		assert.are.equal("trivial", MapScoutAPI:QuestDifficulty(5, 1, 30)) -- the game's gap when none is given
		assert.are.equal(ns.QuestDifficultyColor("difficult"), MapScoutAPI:QuestDifficultyColor("difficult"))
		local list = MapScoutAPI:WithOrigin({ { id = 1 } }, "questiedb")
		assert.are.equal("questiedb", list[1].origin)
	end)

	it("runs work in steps sharing MapScout's frame budget", function()
		local done = false
		local job = MapScoutAPI:RunInSteps(function()
			MapScoutAPI:StepPause()
			done = true
		end)
		assert.is_true(done)
		assert.is_true(job.done)
	end)

	it("tells whether a provider and its categories are on", function()
		MapScoutAPI:RegisterProvider("p", { name = "P", categories = { { id = "a", name = "A" } } })
		assert.is_true(MapScoutAPI:IsProviderEnabled("p"))
		assert.is_true(MapScoutAPI:IsCategoryEnabled("p", "a"))
		ns.Registry.SetCategoryEnabled("p", "a", false)
		assert.is_false(MapScoutAPI:IsCategoryEnabled("p", "a"))
		ns.Registry.SetEnabled("p", false)
		assert.is_false(MapScoutAPI:IsProviderEnabled("p"))
		assert.is_false(MapScoutAPI:IsProviderEnabled("nope"))
		assert.is_false(MapScoutAPI:IsMapShown())
	end)
end)
