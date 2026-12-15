-- API/Lookups.lua: questions another addon answers (#425)
describe("API/Lookups.lua", function()
	local ns

	before_each(function()
		ResetWoW()
		ns = LoadAddonFile("Core/Init.lua")
		for _, file in ipairs({ "Core/Util.lua", "API/MapScoutAPI.lua", "API/Lookups.lua" }) do
			LoadAddonFile(file, ns)
		end
	end)

	it("asks the sources in the order they came, the first that knows answering", function()
		assert.is_nil(ns.Lookups.Ask("npcTitle", 1214))
		assert.is_false(ns.Lookups.Has("npcTitle"))
		assert.is_true(MapScoutAPI:SetLookup("first", "npcTitle", function(id) return id == 1 and "Banker" or nil end))
		assert.is_true(MapScoutAPI:SetLookup("second", "npcTitle", function() return "Tailoring Supplies" end))
		assert.is_true(ns.Lookups.Has("npcTitle"))
		assert.are.same({ "Banker", "first" }, { ns.Lookups.Ask("npcTitle", 1) })
		assert.are.same({ "Tailoring Supplies", "second" }, { ns.Lookups.Ask("npcTitle", 1214) })
		MapScoutAPI:SetLookup("second", "npcTitle", nil) -- stops answering
		assert.is_nil(ns.Lookups.Ask("npcTitle", 1214))
	end)

	it("takes a failing source or a wrong answer as not knowing", function()
		MapScoutAPI:SetLookup("broken", "npcLevels", function() error("boom") end)
		MapScoutAPI:SetLookup("wrong", "npcLevels", function() return "level 5" end)
		MapScoutAPI:SetLookup("good", "npcLevels", function() return { 5, 7 } end)
		assert.are.same({ 5, 7 }, (ns.Lookups.Ask("npcLevels", 40)))
		assert.are.equal(1, #ReportedErrors) -- the error still goes to the game's handler
	end)

	it("refuses unknown questions and bad sources", function()
		assert.is_false(MapScoutAPI:SetLookup("x", "somethingElse", function() end))
		assert.is_false(MapScoutAPI:SetLookup("", "npcTitle", function() end))
		assert.is_false(MapScoutAPI:SetLookup("mapscout", "npcTitle", function() end))
		assert.is_false(MapScoutAPI:SetLookup("x", "npcTitle", "not a function"))
	end)
end)
