-- MapScout_Inventory/BagBrother.lua: how many of an item each character has, from BagBrother (#676)
describe("MapScout_Inventory/BagBrother.lua", function()
	local cns, Bags, answered

	-- BagBrother's saved bags, as the game writes them (Forever: realm = ruleset)
	local SAVED = {
		PvE = {
			["Baron Sameddi"] = {
				[0] = { items = { "2589;5", "858;2", "2589;20" }, size = 16 },
				[1] = { items = { "6256::::::::27:1487::14:::::::" } },
				[6] = { bankType = 0, items = { "2589;3", "858" } }, -- the bank
				[-1] = {},
				equip = { "6256::::::::27:1487::11:::::::" },
				mail = { [3] = "858;4" },
				money = 31379, level = 27, class = "PRIEST",
			},
			["Iggy Fuegoeterno"] = { [2] = { items = { "2589;7" } }, equip = {}, mail = {} },
			["Cuervos Carmesíes*"] = { [1] = { items = { "2589;99" } } }, -- a guild bank
		},
		account = { [1] = { items = { "2589;50" } } },
	}

	before_each(function()
		ResetWoW()
		answered = {}
		StubGlobals({
			MapScoutAPI = {
				AddDebugTopic = function() end,
				SetLookup = function(_, source, question, fn) answered[question] = { source, fn } return true end,
			},
			UnitName = function() return "Baron" end,
			NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5,
		})
		cns = LoadConnector("MapScout_Inventory", { "BagBrother.lua" })
		Bags = cns.BagBrother
	end)

	after_each(function()
		rawset(_G, "BrotherBags", nil)
	end)

	it("reads an item as BagBrother keeps it", function()
		assert.are.same({ 2589, 5 }, { Bags.Item("2589;5") })
		assert.are.same({ 858, 1 }, { Bags.Item("858") })
		assert.are.same({ 6256, 1 }, { Bags.Item("6256::::::::27:1487::14:::::::") })
		assert.are.same({ 14, 1 }, { Bags.Item(14) })
		assert.is_nil(Bags.Item("junk"))
		assert.is_nil(Bags.Item(nil))
	end)

	it("knows the character playing by its first name, with or without surname", function()
		assert.is_true(Bags.IsMe("Baron Sameddi", "Baron"))
		assert.is_true(Bags.IsMe("Baron", "Baron"))
		assert.is_false(Bags.IsMe("Baronesa Rojo", "Baron"))
		assert.is_falsy(Bags.IsMe("Baron", nil))
	end)

	it("counts each character's bags, bank, what it wears and its mail, leaving guild banks out", function()
		local owners = Bags.Owners(SAVED, 2589, "Baron", 5)
		assert.are.same({
			{ name = "Baron Sameddi", current = true, bags = 25, bank = 3, equipped = 0, mail = 0 },
			{ name = "Iggy Fuegoeterno", bags = 7, bank = 0, equipped = 0, mail = 0 },
		}, owners)
		local thread = Bags.Owners(SAVED, 858, "Baron", 5)
		assert.are.same({ { name = "Baron Sameddi", current = true, bags = 2, bank = 1, equipped = 0, mail = 4 } }, thread)
		assert.are.equal(1, Bags.Owners(SAVED, 6256, "Baron", 5)[1].equipped)
		assert.are.same({}, Bags.Owners(SAVED, 1, "Baron", 5)) -- nobody has it
		assert.are.same({}, Bags.Owners(nil, 2589, "Baron", 5))
	end)

	it("answers MapScout's question only when BagBrother's data is there", function()
		local frame = FakeFrames[#FakeFrames]
		frame:Fire("PLAYER_LOGIN")
		assert.is_nil(answered.itemCount) -- no BrotherBags
		rawset(_G, "BrotherBags", SAVED)
		cns = LoadConnector("MapScout_Inventory", { "BagBrother.lua" })
		FakeFrames[#FakeFrames]:Fire("PLAYER_LOGIN")
		assert.are.equal("bagbrother", answered.itemCount[1])
		local owners = answered.itemCount[2](2589)
		assert.are.equal(2, #owners)
		assert.is_true(owners[1].current)
	end)
end)
