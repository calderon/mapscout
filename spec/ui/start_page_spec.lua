-- UI/StartPage.lua: the side panel's start page (#443)
describe("UI/StartPage.lua", function()
	local ns

	before_each(function()
		ResetWoW()
		ns = LoadAddonFile("Core/Init.lua")
		LoadAddonFile("Core/Util.lua", ns)
		ns.Favorites = { STAR = "*" }
		LoadAddonFile("UI/StartPage.lua", ns)
	end)

	local function kinds(lines)
		local list = {}
		for i, line in ipairs(lines) do
			list[i] = line.header or line.clear and "clear" or line.word and line.label or line.label
		end
		return list
	end

	it("lists favorites, recent searches and suggestions, in that order", function()
		local lines = ns.StartPage.Lines(
			{ { key = "services:1", name = "Bank" } },
			{ { key = "herbs:2", name = "Silverleaf", text = "@herb" }, { key = "places:3", name = "Ironforge", text = "ironforge" } },
			{ { word = "herb", name = "Herbs" }, { word = "quest", name = "Quests" } })
		assert.are.same({ ns.L.START_FAVORITES, "* Bank", ns.L.OPTIONS_HISTORY_TITLE, "Silverleaf", "Ironforge", "clear",
			ns.L.START_SUGGESTIONS, "@herb", "@quest" }, kinds(lines))
		assert.are.equal("@herb", lines[4].name) -- what was typed, greyed
		assert.is_nil(lines[5].name) -- the same as the name: not repeated
		assert.are.equal("Herbs", lines[8].name)
	end)

	it("starts with a box saying it is still loading, above the share box, only while it is (#628)", function()
		local words = { { word = "herb", name = "Herbs" } }
		local lines = ns.StartPage.Lines({}, {}, words, 2, true)
		assert.is_true(lines[1].loading)
		assert.are.equal(ns.L.START_LOADING, lines[1].label) -- always the same words
		assert.are.equal(2, lines[2].share)
		assert.is_nil(ns.StartPage.Lines({}, {}, words, 0, false)[1].loading)
		assert.is_nil(ns.StartPage.Lines({}, {}, words)[1].loading)
	end)

	it("starts with a box to share what is waiting to be sent, only when something is (#470)", function()
		local words = { { word = "herb", name = "Herbs" } }
		local lines = ns.StartPage.Lines({}, {}, words, 3)
		assert.are.same({ 3, ns.L.START_SHARE:format(3), ns.L.CARD_SHARE },
			{ lines[1].share, lines[1].label, lines[1].button })
		assert.are.equal(ns.L.START_SUGGESTIONS, lines[2].header)
		local one = ns.StartPage.Lines({}, {}, words, 1)[1]
		assert.are.same({ ns.L.START_SHARE_ONE, ns.L.CARD_SHARE }, { one.label, one.button })
		assert.is_nil(ns.StartPage.Lines({}, {}, words, 0)[1].share)
		assert.is_nil(ns.StartPage.Lines({}, {}, words)[1].share) -- not contributing
	end)

	it("writes a suggestion's @ word in the box, ready to search", function()
		assert.are.equal("@herb ", ns.StartPage.WordText("herb"))
	end)

	it("leaves out empty sections and a favorite among the recent searches", function()
		local lines = ns.StartPage.Lines({ { key = "services:1", name = "Bank" } },
			{ { key = "services:1", name = "Bank", text = "bank" } }, {})
		assert.are.same({ ns.L.START_FAVORITES, "* Bank" }, kinds(lines))
		assert.are.same({}, ns.StartPage.Lines({}, {}, {}))
	end)
end)
