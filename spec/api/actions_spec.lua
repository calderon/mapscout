-- API/Actions.lua: other addons' actions in the right-click menu of a result
describe("API/Actions.lua", function()
	local ns, opened

	local function result(fields, provider)
		local e = { id = 7, name = "Filón de cobre", mapID = 1429, x = 0.4, y = 0.5 }
		for k, v in pairs(fields or {}) do
			e[k] = v
		end
		return { item = { entry = e, provider = provider or "gathering", key = "gathering:7" } }
	end

	-- A fake MenuUtil that remembers what the menu was built with, submenus too
	local function element()
		local el = { items = {} }
		function el:CreateTitle(text) table.insert(self.items, { title = text }) end
		function el:CreateButton(text, fn)
			local child = element()
			child.text, child.fn = text, fn
			table.insert(self.items, child)
			return child
		end
		return el
	end

	before_each(function()
		ResetWoW()
		opened = nil
		StubGlobals({ MenuUtil = { CreateContextMenu = function(owner, build)
			local root = element()
			build(owner, root)
			opened = CreateFrame("Frame")
			opened.root = root
			return opened
		end } })
		ns = LoadAddonFile("Core/Init.lua")
		for _, file in ipairs({ "Core/Caps.lua", "Core/Util.lua", "API/MapScoutAPI.lua", "API/Callbacks.lua",
			"UI/Menu.lua", "API/Actions.lua" }) do
			LoadAddonFile(file, ns)
		end
	end)

	local function texts(list)
		local out = {}
		for i, each in ipairs(list) do
			out[i] = each.text
		end
		return out
	end

	it("adds an action that runs with a copy of the result", function()
		local got
		assert.is_true(MapScoutAPI:RegisterResultAction("bridge-add", {
			text = function(r) return "Add " .. r.name end,
			Run = function(r) got = r; r.name = "changed" end,
		}))
		local res = result()
		assert.is_true(ns.Menu.Open(CreateFrame("Button"), res))
		local button = opened.root.items[2]
		assert.equal("Add Filón de cobre", button.text)
		button.fn()
		assert.equal("gathering", got.provider)
		assert.equal("gathering:7", got.key)
		assert.equal(0.4, got.x)
		assert.equal("Filón de cobre", res.item.entry.name) -- MapScout's own is untouched
	end)

	it("opens a submenu with its entries, and hides it when it gives none", function()
		local ran
		MapScoutAPI:RegisterResultAction("routes", {
			text = "Add to route",
			Submenu = function(r)
				if r.name == "Nothing" then return {} end
				return { { text = "Herbs", Run = function(x) ran = "Herbs " .. x.name end }, { text = "No run" } }
			end,
		})
		assert.is_true(ns.Menu.Open(CreateFrame("Button"), result()))
		local sub = opened.root.items[2]
		assert.equal("Add to route", sub.text)
		assert.is_nil(sub.fn)
		assert.equal(1, #sub.items) -- an entry without Run is left out
		sub.items[1].fn()
		assert.equal("Herbs Filón de cobre", ran)
		assert.same({}, texts(ns.Menu.For(result({ name = "Nothing" }))))
	end)

	it("hides an action while its provider is off, and when IsAvailable says no", function()
		local enabled = true
		ns.Registry = { Get = function(id) return id == "bridge" and { enabled = enabled } or nil end }
		MapScoutAPI:RegisterResultAction("a", { text = "A", provider = "bridge", Run = function() end })
		MapScoutAPI:RegisterResultAction("b", { text = "B", Run = function() end,
			IsAvailable = function(r) return r.provider ~= "bridge" end })
		assert.same({ "A", "B" }, texts(ns.Menu.For(result())))
		enabled = false
		assert.same({ "B" }, texts(ns.Menu.For(result())))
		assert.same({}, texts(ns.Menu.For(result(nil, "bridge"))))
	end)

	it("keeps an action's icon for the cards, and refuses one that is not a texture", function()
		MapScoutAPI:RegisterResultAction("set-route", { text = "Set route", order = 10, Run = function() end,
			icon = "Interface\\AddOns\\Bridge\\Media\\pin" })
		assert.are.equal("Interface\\AddOns\\Bridge\\Media\\pin", ns.Menu.For(result())[1].action.icon)
		assert.has_error(function()
			MapScoutAPI:RegisterResultAction("bad", { text = "Bad", Run = function() end, icon = {} })
		end)
	end)

	it("gives a source row its parent", function()
		local got
		MapScoutAPI:RegisterResultAction("a", { text = "A", Run = function(r) got = r end })
		local item = result({ name = "Linen" }, "items")
		local source = { item = { entry = { name = "Vendor", mapID = 1, x = 0.1, y = 0.2 }, provider = "items" },
			parent = item }
		ns.Menu.Open(CreateFrame("Button"), source)
		opened.root.items[2].fn()
		assert.is_true(got.source)
		assert.equal("Linen", got.parent.name)
	end)

	it("replaces an id registered again, unregisters it and never clashes with MapScout's own", function()
		ns.Menu.Add({ id = "go", text = "Go there", OnClick = function() end })
		MapScoutAPI:RegisterResultAction("go", { text = "Old", Run = function() end })
		MapScoutAPI:RegisterResultAction("go", { text = "New", Run = function() end })
		local list = texts(ns.Menu.For(result()))
		table.sort(list)
		assert.same({ "Go there", "New" }, list)
		MapScoutAPI:UnregisterResultAction("go")
		assert.same({ "Go there" }, texts(ns.Menu.For(result())))
	end)

	it("raises an error for a bad spec", function()
		assert.has_error(function() MapScoutAPI:RegisterResultAction("", { text = "A", Run = function() end }) end)
		assert.has_error(function() MapScoutAPI:RegisterResultAction("a", { Run = function() end }) end)
		assert.has_error(function() MapScoutAPI:RegisterResultAction("a", { text = "A" }) end)
		assert.has_error(function() MapScoutAPI:RegisterResultAction("a", { text = "A", Run = 1 }) end)
	end)
end)
