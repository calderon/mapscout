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

	it("shows the result's actions in the menu's order, without 'Show details', favorites apart as an icon", function()
		local texts = {}
		local list, _, icons = ns.CardActions.Items(result())
		for i, item in ipairs(list) do
			texts[i] = item.text
		end
		assert.are.same({ "Set route", "Share with" }, texts)
		assert.are.equal("Add to favorites", icons.favorite.text)
	end)

	it("puts the main action in the top bar and the rest at the bottom, two per row", function()
		ns.SearchBar = { Search = function() end }
		local card = CreateFrame("Frame")
		card:SetWidth(300)
		local height = ns.CardActions.Layout(card, result())
		assert.are.equal(5 + 22 + 3, height) -- one row: share
		local buttons = ns.CardActions.Buttons(card)
		assert.are.equal("Set route", buttons.main.text)
		assert.are.same({ "TOPRIGHT", card, "TOPRIGHT", -11, -11 }, buttons.main.points[1])
		assert.are.equal("Share", buttons[1].text) -- shorter on a card
		assert.are.same({ "BOTTOMLEFT", card, "BOTTOMLEFT", 8, 5 }, buttons[1].points[1])
		-- favorites: a star after "Back", greyed while it isn't one
		local star = buttons.icons.favorite
		assert.is_true(star:IsShown())
		assert.are.same({ "TOPRIGHT", card, "TOPRIGHT", -11 - 22 - 6, -11 }, star.points[1]) -- left of the route
		buttons.main:Run("OnClick")
		buttons[1]:Run("OnClick")
		star:Run("OnClick")
		assert.are.same({ "route", "share", "favorite" }, ran)
	end)

	it("works a submenu out again when its button is clicked: a player targeted since the card opened", function()
		ns.SearchBar = { Search = function() end }
		local channels = { "Guild" }
		ns.Menu.Add({ id = "addon:x-send", order = 40, text = "Send", Submenu = function()
			local list = {}
			for i, text in ipairs(channels) do
				list[i] = { text = text, OnClick = function() end }
			end
			return list
		end })
		local shown = {}
		StubGlobals({ MenuUtil = { CreateContextMenu = function(_, build)
			build(nil, { CreateButton = function(_, text) shown[#shown + 1] = text end })
		end } })
		local card = CreateFrame("Frame")
		card:SetWidth(300)
		ns.CardActions.Layout(card, result())
		channels[2] = "Whisper to Thrall" -- targeted after
		local buttons = ns.CardActions.Buttons(card)
		buttons[2]:Run("OnClick")
		assert.are.same({ "Guild", "Whisper to Thrall" }, shown)
	end)

	it("puts the game's row at the very bottom, in its order, greyed when it can't be used", function()
		ns.SearchBar = { Search = function() end }
		ns.Menu.Add({ id = "questtrack", order = 16, cardRow = 3, text = "Track", cardText = function() return "Seguir" end,
			OnClick = function() end })
		ns.Menu.Add({ id = "questshare", order = 17, cardRow = 2, text = "Share with the party",
			IsEnabled = function() return false end, OnClick = function() end })
		ns.Menu.Add({ id = "questabandon", order = 90, cardRow = 1, text = "Abandon", OnClick = function() end })
		local card = CreateFrame("Frame")
		card:SetWidth(300)
		local height = ns.CardActions.Layout(card, result())
		assert.are.equal(5 + 22 + 3, height) -- the game's row only: its Share stands for ours, favorites a star
		local buttons = ns.CardActions.Buttons(card)
		assert.are.same({ "Abandon", "Share with the party", "Seguir" }, { buttons[1].text, buttons[2].text,
			buttons[3].text })
		assert.are.same({ "BOTTOMLEFT", card, "BOTTOMLEFT", 8, 5 }, buttons[1].points[1])
		assert.is_false(buttons[2]:IsEnabled())
		assert.is_true(buttons[4] == nil or not buttons[4]:IsShown())
		-- in the menu, what can't be used now is left out
		local texts = {}
		for i, item in ipairs(ns.Menu.For(result())) do
			texts[i] = item.text
		end
		assert.is_nil(table.concat(texts, ","):find("Share with the party", 1, true))
	end)

	it("takes no room without actions", function()
		local card = CreateFrame("Frame")
		assert.are.equal(0, ns.CardActions.Layout(card, nil))
	end)
end)
