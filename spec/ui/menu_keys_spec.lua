-- UI/MenuKeys.lua: a result's menu used from the keyboard (Shift+Enter)
describe("UI/MenuKeys.lua", function()
	local ns, ran, Keys

	local function result()
		return { item = { entry = { id = 1, name = "Buzón de Forjaz", mapID = 1455, x = 0.3, y = 0.6 }, provider = "p" } }
	end

	before_each(function()
		ResetWoW()
		StubGlobals({ GameTooltip = CreateFrame("Frame") })
		ns = LoadAddonFile("Core/Init.lua")
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "API/MapScoutAPI.lua", "UI/Menu.lua", "UI/MenuKeys.lua" }) do
			LoadAddonFile(file, ns)
		end
		ns.Map = { layer = CreateFrame("Frame") }
		ns.SearchBar = { Raise = function() end }
		Keys = ns.MenuKeys
		ran = {}
		local function action(id, order)
			return { id = id, text = id, order = order, OnClick = function(r) ran[#ran + 1] = { id, r } end }
		end
		ns.Menu.Add(action("go", 10))
		ns.Menu.Add({ id = "share", text = "Share", order = 20, Submenu = function()
			return {
				{ text = "Party", OnClick = function() ran[#ran + 1] = { "party" } end },
				{ text = "Guild", OnClick = function() ran[#ran + 1] = { "guild" } end },
			}
		end })
		ns.Menu.Add(action("fav", 30))
	end)

	it("opens with the same entries and order as the right-click menu, the first one chosen", function()
		assert.is_true(Keys.Open(CreateFrame("Button"), result()))
		assert.is_true(ns.Menu.IsOpen()) -- a click on it keeps the results list
		local texts = {}
		for i, item in ipairs(Keys.state.items) do
			texts[i] = item.text
		end
		assert.same({ "go", "Share", "fav" }, texts)
		assert.equal(1, Keys.state.index)
	end)

	it("opens nothing when the result's menu is empty", function()
		ns.Menu.Remove("go")
		ns.Menu.Remove("share")
		ns.Menu.Remove("fav")
		assert.is_false(Keys.Open(CreateFrame("Button"), result()))
		assert.is_false(Keys.IsOpen())
	end)

	it("moves with Up and Down, going round, and runs the chosen entry with Enter", function()
		local r = result()
		Keys.Open(CreateFrame("Button"), r)
		Keys.Move(-1)
		assert.equal(3, Keys.state.index)
		Keys.Move(1)
		assert.equal(1, Keys.state.index)
		Keys.Move(1)
		Keys.Move(1)
		Keys.Enter()
		assert.same({ { "fav", r } }, ran)
		assert.is_false(Keys.IsOpen())
	end)

	it("opens a submenu with Right or Enter, goes back with Left, and runs a child", function()
		Keys.Open(CreateFrame("Button"), result())
		assert.is_false(Keys.Right()) -- "go" has no submenu
		Keys.Move(1)
		assert.is_true(Keys.Right())
		assert.equal(2, Keys.state.sub)
		Keys.Move(1)
		assert.equal(2, Keys.state.subIndex)
		Keys.Left()
		assert.is_nil(Keys.state.sub)
		Keys.Enter() -- on "Share": opens it
		assert.equal(2, Keys.state.sub)
		Keys.Move(1)
		Keys.Enter()
		assert.same({ { "guild" } }, ran)
		assert.is_false(Keys.IsOpen())
	end)

	it("closes with the right-click menu's Close, and a right-click menu closes it", function()
		Keys.Open(CreateFrame("Button"), result())
		ns.Menu.Close()
		assert.is_false(Keys.IsOpen())
	end)
end)
