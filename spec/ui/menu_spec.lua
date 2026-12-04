-- UI/Menu.lua: the right-click menu of a result
describe("UI/Menu.lua", function()
	local ns, opened

	local function entry(fields)
		local e = { id = 1, name = "Buzón de Forjaz", mapID = 1455, x = 0.3, y = 0.6 }
		for k, v in pairs(fields or {}) do
			if v == false then -- false: without that field
				e[k] = nil
			else
				e[k] = v
			end
		end
		return { item = { entry = e, provider = "p" } }
	end

	-- A fake MenuUtil that remembers what the menu was built with
	local function fakeMenuUtil()
		opened = nil
		return {
			CreateContextMenu = function(owner, build)
				local root = { items = {} }
				function root:CreateTitle(text) table.insert(self.items, { title = text }) end
				function root:CreateButton(text, fn) table.insert(self.items, { text = text, fn = fn }) end
				build(owner, root)
				opened = CreateFrame("Frame")
				opened.root = root
				return opened
			end,
		}
	end

	before_each(function()
		ResetWoW()
		StubGlobals({ MenuUtil = fakeMenuUtil() })
		ns = LoadAddonFile("Core/Init.lua")
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "API/MapScoutAPI.lua", "UI/Menu.lua" }) do
			LoadAddonFile(file, ns)
		end
		ns.Menu.Remove("go") -- each test sets its own actions
	end)

	local function ids(list)
		local out = {}
		for i, each in ipairs(list) do
			out[i] = each.action.id
		end
		return out
	end

	local function noop() end

	it("sorts the actions by order, then by id", function()
		ns.Menu.Add({ id = "b", text = "B", OnClick = noop })
		ns.Menu.Add({ id = "first", text = "First", order = 1, OnClick = noop })
		ns.Menu.Add({ id = "a", text = "A", OnClick = noop })
		assert.same({ "first", "a", "b" }, ids(ns.Menu.For(entry())))
	end)

	it("hides an action when IsAvailable is false", function()
		ns.Menu.Add({ id = "yes", text = "Yes", OnClick = noop, IsAvailable = function() return true end })
		ns.Menu.Add({ id = "no", text = "No", OnClick = noop, IsAvailable = function() return false end })
		ns.Menu.Add({ id = "placed", text = "Placed", OnClick = noop,
			IsAvailable = function(result) return result.item.entry.mapID ~= nil end })
		assert.same({ "placed", "yes" }, ids(ns.Menu.For(entry())))
		assert.same({ "yes" }, ids(ns.Menu.For(entry({ mapID = false }))))
	end)

	it("takes a text from a function of the result", function()
		ns.Menu.Add({ id = "t", text = function(result) return "Share " .. result.item.entry.name end, OnClick = noop })
		assert.equal("Share Buzón de Forjaz", ns.Menu.For(entry())[1].text)
	end)

	it("leaves out an action that fails or has no text, never the menu", function()
		StubGlobals({ geterrorhandler = function() return function() end end })
		ns.Menu.Add({ id = "broken", text = "X", OnClick = noop, IsAvailable = function() error("boom") end })
		ns.Menu.Add({ id = "empty", text = function() return "" end, OnClick = noop })
		ns.Menu.Add({ id = "ok", text = "Ok", OnClick = noop })
		assert.same({ "ok" }, ids(ns.Menu.For(entry())))
	end)

	it("replaces an action added again with the same id", function()
		ns.Menu.Add({ id = "a", text = "Old", OnClick = noop })
		ns.Menu.Add({ id = "a", text = "New", OnClick = noop })
		local list = ns.Menu.For(entry())
		assert.equal(1, #list)
		assert.equal("New", list[1].text)
	end)

	it("opens a menu with the result's name and its actions, and runs the chosen one", function()
		local clicked
		ns.Menu.Add({ id = "a", text = "Do it", OnClick = function(result) clicked = result end })
		local result = entry()
		local row = CreateFrame("Button")
		assert.is_true(ns.Menu.Open(row, result))
		assert.same({ title = "Buzón de Forjaz" }, opened.root.items[1])
		assert.equal("Do it", opened.root.items[2].text)
		assert.is_true(ns.Menu.IsOpen())
		opened.root.items[2].fn()
		assert.equal(result, clicked)
		ns.Menu.Close()
		assert.is_false(ns.Menu.IsOpen())
	end)

	it("opens nothing when no action applies", function()
		ns.Menu.Add({ id = "no", text = "No", OnClick = noop, IsAvailable = function() return false end })
		assert.is_false(ns.Menu.Open(CreateFrame("Button"), entry()))
		assert.is_nil(opened)
	end)

	it("has Go there for a result with a place only", function()
		LoadAddonFile("UI/Menu.lua", ns) -- the built-in actions again
		assert.same({ "go" }, ids(ns.Menu.For(entry())))
		assert.same({}, ids(ns.Menu.For(entry({ x = false }))))
	end)
end)
