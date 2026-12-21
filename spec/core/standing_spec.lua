-- Core/Standing.lua: the reputation discount on prices (#618)
describe("Core/Standing.lua", function()
	local ns, reaction, guid

	before_each(function()
		ResetWoW()
		reaction, guid = 6, "Creature-0-1-2-3-3342-0000"
		StubGlobals({
			UnitGUID = function() return guid end,
			UnitReaction = function() return reaction end,
		})
		ns = LoadAddonFile("Core/Init.lua")
		LoadAddonFile("Core/Standing.lua", ns)
		ns.charDB = { standings = {} }
	end)

	it("takes a tenth off from honored, rounded down as the game does", function()
		local Standing = ns.Standing
		assert.are.same({ 25, 23, 113, 450, 483 }, { Standing.Pay(25, 5), Standing.Pay(25, 6), Standing.Pay(125, 6),
			Standing.Pay(500, 7), Standing.Pay(536, 8) })
		assert.are.equal(25, Standing.Pay(25, nil))
	end)

	it("undoes a discount to the base price", function()
		local Standing = ns.Standing
		assert.are.same({ 25, 125, 200, 536, 90 }, { Standing.Base(23, 6), Standing.Base(113, 6), Standing.Base(180, 6),
			Standing.Base(483, 6), Standing.Base(90, 5) })
	end)

	it("learns each NPC's standing and prices with it; none known: the base", function()
		local Standing = ns.Standing
		assert.are.equal(500, Standing.Price(500, 3342))
		Standing.Learn("npc")
		assert.are.equal(6, Standing.Of(3342))
		assert.are.equal(450, Standing.Price(500, 3342))
		reaction = 4 -- neutral: nothing learned
		guid = "Creature-0-1-2-3-3400-0000"
		Standing.Learn("target")
		assert.is_nil(Standing.Of(3400))
		guid = "Player-1-0000" -- not an NPC
		reaction = 6
		Standing.Learn("target")
		assert.are.equal(1, (function() local n = 0 for _ in pairs(ns.charDB.standings) do n = n + 1 end return n end)())
	end)
end)
