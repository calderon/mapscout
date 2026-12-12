-- UI/CardActions.lua: a details card's buttons, the result's menu actions (#454)
describe("UI/CardActions.lua", function()
	local ns, ran

	before_each(function()
		ResetWoW()
		ran = {}
		ns = LoadAddonFile("Core/Init.lua")
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "API/MapScoutAPI.lua", "API/Callbacks.lua",
			"UI/Menu.lua", "UI/CardActions.lua" }) do
			LoadAddonFile(file, ns)
		end
		ns.Menu.Add({ id = "details", order = 15, text = "Show details", OnClick = function() end })
		ns.Menu.Add({ id = "share", order = 30, text = "Share with", OnClick = function() ran[#ran + 1] = "share" end })
		ns.Menu.Add({ id = "addon:bridge-set-route", order = 10, text = "Set route",
			OnClick = function() ran[#ran + 1] = "route" end })
		ns.Menu.Add({ id = "favorite", order = 20, text = "Add to favorites", keepOpen = true,
			OnClick = function() ran[#ran + 1] = "favorite" end })
	end)

	local function result()
		return { item = { entry = { id = 1, name = "Rane Yorick" }, provider = "questiedb", key = "questiedb:1" } }
	end

	it("shows the result's actions in the menu's order, without 'Show details'", function()
		local texts = {}
		for i, item in ipairs(ns.CardActions.Items(result())) do
			texts[i] = item.text
		end
		assert.are.same({ "Set route", "Add to favorites", "Share with" }, texts)
	end)

	it("puts the main action in the top bar and the rest at the bottom, two per row", function()
		ns.SearchBar = { Search = function() end }
		local card = CreateFrame("Frame")
		card:SetWidth(300)
		local height = ns.CardActions.Layout(card, result())
		assert.are.equal(8 + 22 + 4, height) -- one row: favorites and share
		local buttons = ns.CardActions.Buttons(card)
		assert.are.equal("Set route", buttons.main.text)
		assert.are.same({ "TOPRIGHT", card, "TOPRIGHT", -11, -11 }, buttons.main.points[1])
		assert.are.equal("Add to favorites", buttons[1].text)
		assert.are.equal("Share", buttons[2].text) -- shorter on a card
		assert.are.same({ "BOTTOMLEFT", card, "BOTTOMLEFT", 8, 8 }, buttons[1].points[1])
		buttons.main:Run("OnClick")
		buttons[2]:Run("OnClick")
		assert.are.same({ "route", "share" }, ran)
	end)

	it("takes no room without actions", function()
		local card = CreateFrame("Frame")
		assert.are.equal(0, ns.CardActions.Layout(card, nil))
	end)
end)
